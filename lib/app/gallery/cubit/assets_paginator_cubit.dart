import 'dart:async';
import 'dart:math';

import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/utils/get_deletable_assets.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';
import 'package:ruko/app/gallery/utils/similarity.dart';
import 'package:ruko/core/di/service_locator.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';
import 'package:ruko/core/paginator/paginator.dart';

part 'assets_paginator_cubit.freezed.dart';
part 'assets_paginator_state.dart';

class AssetsPaginatorCubit extends Cubit<AssetsPaginatorState> {
  AssetsPaginatorCubit(
    this.path, {
    required this.trash,
    List<AssetEntity> initialAssets = const [],
    int? pageSize,
    this.shuffle = false,
    this.stack = false,
  }) : pageSize = pageSize ?? 50,
       _source = initialAssets.isEmpty ? null : [...initialAssets],
       super(const AssetsPaginatorState()) {
    _setupPaginatorListener();
    _deletions = trash.deletions.listen(removeAssets);
  }

  final AssetPathEntity path;
  final TrashCubit trash;
  final _locations = sl<PhotoLocations>();
  final int pageSize;
  final bool shuffle;

  /// Whether to put photos of the same moment and place on top of each other.
  final bool stack;

  /// The assets to page through, instead of all in [path].
  final List<AssetEntity>? _source;
  late final paginator = AssetPaginator(
    path: path,
    pageSize: pageSize,
    source: _source,
  );

  late final StreamSubscription<Set<String>> _deletions;
  bool _loading = false;

  /// The end of the last page, as its stack can go on in the next one.
  List<AssetEntity> _held = [];
  final Set<String> _deleted = {};

  /// How many assets were swiped.
  int _index = 0;
  bool get _nearEnd => _index >= state.assets.length - pageSize / 2;

  void _setupPaginatorListener() {
    paginator.statusStream.listen(
      (status) {
        if (isClosed) return;
        emit(state.copyWith(status: status));
      },
    );
  }

  Future<void> loadNextPage() async {
    if (_loading || paginator.hasReachedMax) return;
    _loading = true;
    try {
      final shown = state.assets.length;
      // A page can consist entirely of assets that are in the trash, and more
      // can be swiped while it loads.
      while ((state.assets.length == shown || _nearEnd) &&
          !paginator.hasReachedMax) {
        final known = {
          for (final asset in state.assets) asset.id,
          for (final asset in _held) asset.id,
        };
        final page = await paginator.fetchNextPage();
        if (isClosed || paginator.status == PaginatorStatus.error) return;
        final items = page.where((e) => !known.contains(e.id)).toList();
        if (stack) {
          await _addStacked(items, isLast: paginator.hasReachedMax);
          if (isClosed) return;
        } else {
          if (shuffle) items.shuffle();
          _add([
            for (final item in items) [item],
          ]);
        }
      }
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to load next page of assets.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.error,
        error: e,
        stackTrace: st,
        context: 'AssetsPaginatorCubit.loadNextPage',
        metadata: {'album': path.name, 'page': paginator.currentPage},
      );
    } finally {
      _loading = false;
    }
  }

  void _add(List<List<AssetEntity>> cards) {
    final assets = [...state.assets];
    final stacks = {...state.stacks};
    for (final card in cards) {
      final left = card.where(
        (e) => !trash.state.contains(e.id) && !_deleted.contains(e.id),
      );
      assets.addAll(left);
      if (left.length < 2) continue;
      for (final asset in left) {
        stacks[asset.id] = left.first.id;
      }
    }
    emit(
      state.copyWith(
        assets: assets,
        stacks: stacks,
        currentPage: paginator.currentPage,
      ),
    );
  }

  /// Stacks neighbours, and shows what's ready in the meantime.
  Future<void> _addStacked(
    List<AssetEntity> page, {
    required bool isLast,
  }) async {
    final items = [..._held, ...page];
    _held = [];
    if (items.isEmpty) return;

    final locations = <int, Future<(double, double)?>>{};
    Future<(double, double)?> location(int index) =>
        locations[index] ??= _locations.tryOf(items[index]);

    final ready = <List<AssetEntity>>[];
    var card = [items.first];
    // Of the current card, as far as known.
    (double, double)? place;
    final sinceAdded = Stopwatch()..start();
    for (var i = 1; i < items.length; i++) {
      var similar = false;
      if (takenTogether(items[i - 1], items[i])) {
        // Start on the next ones already, reading them takes the longest.
        for (var j = i + 1; j < min(i + 6, items.length); j++) {
          if (takenTogether(items[j - 1], items[j])) location(j);
        }
        // Compared to the first one, so that a stack can't wander off.
        place ??= await location(i - 1);
        final current = await location(i);
        if (isClosed) return;
        similar = samePlace(place, current);
      }
      if (similar) {
        card.add(items[i]);
        continue;
      }
      ready.add(card);
      card = [items[i]];
      place = null;
      if (sinceAdded.elapsedMilliseconds > 300) {
        _add(ready);
        ready.clear();
        sinceAdded.reset();
      }
    }
    if (isLast) {
      ready.add(card);
    } else {
      _held = card;
    }
    if (ready.isNotEmpty) _add(ready);
  }

  void removeAssets(Set<String> ids) {
    _deleted.addAll(ids);
    _source?.removeWhere((e) => ids.contains(e.id));
    _held.removeWhere((e) => ids.contains(e.id));
    final assets = state.assets.where((e) => !ids.contains(e.id)).toList();
    // Only swiped assets can be deleted.
    _index = max(0, _index - (state.assets.length - assets.length));
    emit(state.copyWith(assets: assets));
    // Deleting shifts the pages, so start over; known assets are skipped.
    paginator.reset();
  }

  void indexChanged(int index) {
    _index = index;
    if (_nearEnd) {
      loadNextPage();
    }
  }

  void toggleFavoriteAsset(String id) {
    try {
      final assets = state.assets.map((e) {
        if (e.id == id) {
          PhotoManager.editor.darwin.favoriteAsset(
            entity: e,
            favorite: !e.isFavorite,
          );
          return e.copyWith(isFavorite: !e.isFavorite);
        }
        return e;
      }).toList();
      emit(state.copyWith(assets: assets));
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to toggle favorite on asset.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.warning,
        error: e,
        stackTrace: st,
        context: 'AssetsPaginatorCubit.toggleFavoriteAsset',
        metadata: {'assetId': id},
      );
    }
  }

  @override
  Future<void> close() {
    _deletions.cancel();
    paginator.dispose();
    return super.close();
  }
}

class AssetPaginator extends Paginator<AssetEntity> {
  AssetPaginator({required this.path, required super.pageSize, this.source});
  final AssetPathEntity path;
  final List<AssetEntity>? source;

  @override
  Future<List<AssetEntity>> fetch(int page) async =>
      source?.skip(page * pageSize).take(pageSize).toList() ??
      await path.getAllDeletableAssets(page: page, size: pageSize);

  /// Pages can have gaps, as photos that are gone or can't be deleted are
  /// left out.
  @override
  Future<bool> isLastPage(int page, List<AssetEntity> items) async =>
      (page + 1) * pageSize >= (source?.length ?? await path.assetCountAsync);
}
