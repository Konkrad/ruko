import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/utils/get_deletable_assets.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';

/// What it takes to tell whether a photo was decided on.
typedef CountedAsset = ({String id, String key});

/// Knows what is in each album, to tell how much is left to go through.
class CountsCubit extends Cubit<Map<String, List<CountedAsset>>> {
  CountsCubit({required TrashCubit trash}) : super(const {}) {
    _deletions = trash.deletions.listen((ids) {
      _deleted.addAll(ids);
      emit(state.map((album, assets) => MapEntry(album, _existing(assets))));
    });
  }

  static const _pageSize = 1000;

  late final StreamSubscription<Set<String>> _deletions;
  final Set<String> _deleted = {};
  final Map<String, Future<void>> _running = {};

  // The id is the same for all photos, all videos and everything of WhatsApp.
  static String _keyOf(AssetPathEntity path) => [
    path.id,
    path.type.value,
    if (path.filterOption case final SqlCustomFilter filter) filter.where,
  ].join(' ');

  static CountedAsset counted(AssetEntity asset) =>
      (id: asset.id, key: KeptState.keyOf(asset));

  static int left(
    Iterable<CountedAsset> assets,
    KeptState kept,
    TrashState trash,
  ) => assets
      .where((e) => !kept.kept.contains(e.key) && !trash.contains(e.id))
      .length;

  /// Null as long as it isn't counted.
  List<CountedAsset>? of(AssetPathEntity path) => state[_keyOf(path)];

  /// Counts again, with the last result staying around in the meantime.
  Future<void> count(AssetPathEntity path) =>
      _running[_keyOf(path)] ??= _count(path).whenComplete(() {
        _running.remove(_keyOf(path));
      });

  Future<void> _count(AssetPathEntity path) async {
    try {
      final total = await path.assetCountAsync;
      final assets = <CountedAsset>[];
      for (var page = 0; page * _pageSize < total; page++) {
        final items = await path.getAllDeletableAssets(
          page: page,
          size: _pageSize,
        );
        if (isClosed) return;
        assets.addAll(items.map(counted));
      }
      if (isClosed) return;
      emit({...state, _keyOf(path): _existing(assets)});
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to count an album.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.warning,
        error: e,
        stackTrace: st,
        context: 'CountsCubit.count',
        metadata: {'album': path.name},
      );
    }
  }

  List<CountedAsset> _existing(List<CountedAsset> assets) => [
    for (final asset in assets)
      if (!_deleted.contains(asset.id)) asset,
  ];

  @override
  Future<void> close() {
    _deletions.cancel();
    return super.close();
  }
}

extension LeftX on int {
  String get asLeft => this == 0 ? 'done' : '$this left';
}
