import 'dart:async';
import 'dart:math';

import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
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
    this.kept,
    List<AssetEntity> initialAssets = const [],
    int? pageSize,
    this.shuffle = false,
    this.stack = false,
  }) : pageSize = pageSize ?? 50,
       _source = initialAssets.isEmpty ? null : [...initialAssets],
       super(const AssetsPaginatorState()) {
    _setupPaginatorListener();
    _deletions = trash.deletions.listen(removeAssets);
    _keptChanges = kept?.stream.listen((_) => _dropKept());
  }

  final AssetPathEntity path;
  final TrashCubit trash;

  /// Leaves out what was kept before, if given.
  final KeptCubit? kept;
  final _locations = sl<PhotoLocations>();
  final int pageSize;
  final bool shuffle;

  /// Whether to put photos of the same moment and place on top of each other.
  final bool stack;

  /// The assets to page through, instead of all in [path].
  final List<AssetEntity>? _source;
  List<AssetEntity>? get source => _source;
  late final paginator = AssetPaginator(
    path: path,
    pageSize: pageSize,
    source: _source,
  );

  late final StreamSubscription<Set<String>> _deletions;
  late final StreamSubscription<KeptState>? _keptChanges;
  bool _loading = false;

  /// The end of the last page, as its stack can go on in the next one.
  List<AssetEntity> _held = [];
  final Set<String> _deleted = {};

  /// Assets that weren't shown as they were kept before.
  final List<AssetEntity> _hidden = [];

  /// How many assets were swiped.
  int _index = 0;
  bool get _nearEnd => _index >= state.assets.length - min(pageSize, 50) / 2;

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
          for (final asset in _hidden) asset.id,
        };
        final page = await paginator.fetchNextPage();
        if (isClosed || paginator.status == PaginatorStatus.error) return;
        final items = <AssetEntity>[];
        for (final asset in page) {
          if (known.contains(asset.id)) continue;
          (_isKept(asset) ? _hidden : items).add(asset);
        }
        if (stack) {
          await _addStacked(items, isLast: paginator.hasReachedMax);
          if (isClosed) return;
        } else {
          if (shuffle) items.shuffle();
          _add([
            for (final item in items) [item],
          ]);
        }
        paginator.adjustSize(foundSome: state.assets.length > shown);
      }
      if (paginator.hasReachedMax) emit(state.copyWith(isDone: true));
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
      if (isClosed) return;
      // To be able to try again; known assets are skipped.
      paginator.reset();
      emit(state.copyWith(status: PaginatorStatus.error));
    } finally {
      _loading = false;
    }
  }

  bool _isKept(AssetEntity asset) => kept?.state.contains(asset) ?? false;

  /// Drops upcoming assets that were kept in another deck in the meantime.
  void _dropKept() {
    final upcoming = state.assets.skip(_index);
    if (!upcoming.any(_isKept)) return;
    _hidden.addAll(upcoming.where(_isKept));
    emit(
      state.copyWith(
        assets: [
          ...state.assets.take(_index),
          ...upcoming.where((e) => !_isKept(e)),
        ],
      ),
    );
    if (_nearEnd) loadNextPage();
  }

  /// Everything in this deck that was kept, now or before.
  List<AssetEntity> get keptAssets => [
    ..._hidden,
    ...state.assets,
  ].where(_isKept).toList();

  /// Empties the deck. Call [loadNextPage] to fill it again.
  void clear() {
    _hidden.clear();
    _held = [];
    _index = 0;
    paginator.reset();
    emit(state.copyWith(assets: [], stacks: {}, isDone: false));
  }

  void _add(List<List<AssetEntity>> cards) {
    final assets = [...state.assets];
    final stacks = {...state.stacks};
    for (final card in cards) {
      final left = card.where(
        (e) =>
            !trash.state.contains(e.id) &&
            !_deleted.contains(e.id) &&
            !_isKept(e),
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
    // Reading them can take long, so at some point only go by the time.
    final waiting = Stopwatch();
    bool canWait() => waiting.elapsedMilliseconds < 1000;
    Future<(double, double)?> waitFor(int index) async {
      if (!canWait()) return null;
      waiting.start();
      try {
        return await location(
          index,
        ).timeout(const Duration(seconds: 1), onTimeout: () => null);
      } finally {
        waiting.stop();
      }
    }

    final ready = <List<AssetEntity>>[];
    var card = [items.first];
    // Of the current card, as far as known.
    (double, double)? place;
    final sinceAdded = Stopwatch()..start();
    for (var i = 1; i < items.length; i++) {
      var similar = false;
      if (card.length < maxStackSize && takenTogether(items[i - 1], items[i])) {
        // Start on the next ones already, reading them takes the longest.
        for (var j = i + 1; canWait() && j < min(i + 6, items.length); j++) {
          if (takenTogether(items[j - 1], items[j])) location(j);
        }
        // Compared to the first one, so that a stack can't wander off.
        place ??= await waitFor(i - 1);
        final current = await waitFor(i);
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
    _hidden.removeWhere((e) => ids.contains(e.id));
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
    _keptChanges?.cancel();
    paginator.dispose();
    return super.close();
  }
}

class AssetPaginator extends Paginator<AssetEntity> {
  AssetPaginator({required this.path, required super.pageSize, this.source});

  static const _maxSize = 2000;

  final AssetPathEntity path;
  final List<AssetEntity>? source;

  /// How many were looked at, of [total].
  int get checked => _checked;
  int _checked = 0;
  int? get total => _total;
  int? _total;
  late int _size = pageSize;

  Future<int> _count() async => source?.length ?? await path.assetCountAsync;

  /// Loads more at once as long as there is nothing to show, as every page
  /// makes the phone go through its whole library.
  void adjustSize({required bool foundSome}) =>
      _size = foundSome ? pageSize : max(_size, min(_size * 2, _maxSize));

  @override
  Future<List<AssetEntity>> fetch(int page) =>
      // Rather fail than wait forever.
      _fetch().timeout(const Duration(minutes: 1));

  Future<List<AssetEntity>> _fetch() async {
    final start = _checked;
    final total = _total ??= await _count();
    final end = min(start + _size, total);
    if (end <= start) return [];
    final items =
        source?.sublist(start, end) ?? await path.getDeletableRange(start, end);
    // Unless it was reset in the meantime.
    if (_checked == start && _total != null) _checked = end;
    return items;
  }

  /// Pages can have gaps, as photos that are gone or can't be deleted are
  /// left out.
  @override
  Future<bool> isLastPage(int page, List<AssetEntity> items) async {
    final total = _total;
    if (total == null || _checked < total) return false;
    // There can be new ones by now.
    return _checked >= (_total = await _count());
  }

  @override
  void reset() {
    super.reset();
    _checked = 0;
    _total = null;
    _size = pageSize;
  }
}
