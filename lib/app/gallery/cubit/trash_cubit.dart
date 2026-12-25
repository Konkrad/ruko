import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/system_trash.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';

part 'trash_state.dart';

/// Ruko's own trash bin. Swiped away assets stay here, untouched on the device,
/// until the bin is emptied. Persisted across restarts.
class TrashCubit extends HydratedCubit<TrashState> {
  TrashCubit({
    Future<AssetEntity?> Function(String id) resolve = AssetEntity.fromId,
    Future<List<String>> Function(List<AssetEntity>) delete = deleteAssets,
    Future<bool> Function()? hasAccess,
    int? deleteBatchSize,
  }) : _resolve = resolve,
       _delete = delete,
       _hasAccess = hasAccess ?? _hasLibraryAccess,
       _deleteBatchSize = deleteBatchSize ?? (Platform.isAndroid ? 500 : null),
       super(const TrashState());

  final Future<AssetEntity?> Function(String id) _resolve;
  final Future<List<String>> Function(List<AssetEntity>) _delete;
  final Future<bool> Function() _hasAccess;

  /// Android limits how many items fit in one request.
  final int? _deleteBatchSize;

  final _deletions = StreamController<Set<String>>.broadcast();

  /// Ids that were just removed from the device.
  Stream<Set<String>> get deletions => _deletions.stream;

  static Future<bool> _hasLibraryAccess() async {
    final permission = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(),
    );
    return permission.hasAccess;
  }

  void add(AssetEntity asset) => addAll([asset]);

  void addAll(Iterable<AssetEntity> assets) => emit(
    TrashState({
      ...state.items,
      for (final asset in assets) asset.id: asset.createDateSecond,
    }),
  );

  void restore(Set<String> ids) => _remove(ids);

  void restoreAll() => emit(const TrashState());

  void _remove(Set<String> ids) {
    if (!ids.any(state.contains)) return;
    emit(
      TrashState({
        for (final MapEntry(:key, :value) in state.items.entries)
          if (!ids.contains(key)) key: value,
      }),
    );
  }

  /// Loads the assets in the bin, most recently added first, and forgets the
  /// ones that no longer exist on the device.
  Future<List<AssetEntity>> loadAssets() async {
    // Without access every lookup fails, which must not wipe the bin.
    if (!await _hasAccess()) return [];

    final items = state.items.entries.toList().reversed.toList();
    final assets = <AssetEntity>[];
    final gone = <String>{};
    for (var i = 0; i < items.length; i += 50) {
      final chunk = items.skip(i).take(50).toList();
      final resolved = await Future.wait(chunk.map((e) => _resolve(e.key)));
      for (final (index, asset) in resolved.indexed) {
        final MapEntry(:key, :value) = chunk[index];
        if (asset != null && asset.createDateSecond == value) {
          assets.add(asset);
        } else {
          gone.add(key);
        }
      }
    }
    _remove(gone);
    return assets;
  }

  /// Removes everything in the bin from the device. The system asks the user
  /// to confirm; cancelling keeps the bin as it is. Returns false on failure.
  Future<bool> empty() async {
    try {
      final assets = await loadAssets();
      final size = _deleteBatchSize ?? assets.length;
      for (var i = 0; i < assets.length; i += size) {
        final deleted = {
          ...await _delete(assets.skip(i).take(size).toList()),
        };
        if (deleted.isEmpty) break;
        _remove(deleted);
        _deletions.add(deleted);
      }
      return true;
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to empty the trash.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.error,
        error: e,
        stackTrace: st,
        context: 'TrashCubit.empty',
        metadata: {'assetCount': state.count},
      );
      return false;
    }
  }

  @override
  TrashState fromJson(Map<String, dynamic> json) =>
      TrashState(Map<String, int?>.from(json['items'] as Map));

  @override
  Map<String, dynamic> toJson(TrashState state) => {'items': state.items};

  @override
  Future<void> close() {
    _deletions.close();
    return super.close();
  }
}
