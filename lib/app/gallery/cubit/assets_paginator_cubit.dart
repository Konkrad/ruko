import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/utils/get_deletable_assets.dart';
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
  }) : pageSize = pageSize ?? 50,
       super(
         AssetsPaginatorState(
           assets: initialAssets
               .where((e) => !trash.state.contains(e.id))
               .toList(),
         ),
       ) {
    _setupPaginatorListener();
    _deletions = trash.deletions.listen(removeAssets);
  }

  final AssetPathEntity path;
  final TrashCubit trash;
  final int pageSize;
  final bool shuffle;
  late final paginator = AssetPaginator(path: path, pageSize: pageSize);

  late final StreamSubscription<Set<String>> _deletions;
  bool _loading = false;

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
      final known = {for (final asset in state.assets) asset.id};
      final items = <AssetEntity>[];
      // A page can consist entirely of assets that are in the trash.
      while (items.isEmpty && !paginator.hasReachedMax) {
        final page = await paginator.fetchNextPage();
        if (isClosed || paginator.status == PaginatorStatus.error) return;
        items.addAll(
          page.where(
            (e) => !known.contains(e.id) && !trash.state.contains(e.id),
          ),
        );
      }
      if (shuffle) {
        items.shuffle();
      }
      emit(
        state.copyWith(
          assets: [...state.assets, ...items],
          currentPage: paginator.currentPage,
        ),
      );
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

  void removeAssets(Set<String> ids) {
    final assets = state.assets.where((e) => !ids.contains(e.id)).toList();
    emit(state.copyWith(assets: assets));
    // Deleting shifts the pages, so start over; known assets are skipped.
    paginator.reset();
  }

  void indexChanged(int index) {
    if (index >= state.assets.length - pageSize / 2) {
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
  AssetPaginator({required this.path, required super.pageSize});
  final AssetPathEntity path;

  @override
  Future<List<AssetEntity>> fetch(int page) async =>
      path.getAllDeletableAssets(page: page, size: pageSize);
}
