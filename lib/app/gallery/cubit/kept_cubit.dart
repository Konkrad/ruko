import 'package:flutter/foundation.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/camera_copier.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';

part 'kept_state.dart';

/// Remembers which photos were kept, so that they don't come up again.
/// Persisted across restarts.
class KeptCubit extends HydratedCubit<KeptState> {
  KeptCubit() : super(const KeptState());

  void keep(Iterable<AssetEntity> assets) => emit(
    state.copyWith(
      kept: {...state.kept, ...assets.map(KeptState.keyOf)},
      unsaved: {
        ...state.unsaved,
        for (final asset in assets)
          if (isFromWhatsApp(asset) &&
              !state.settled.contains(KeptState.keyOf(asset)))
            asset.id: asset.createDateSecond,
      },
    ),
  );

  void forget(Iterable<AssetEntity> assets) {
    if (!assets.any(state.contains)) return;
    final ids = {for (final asset in assets) asset.id};
    emit(
      state.copyWith(
        kept: state.kept.difference(assets.map(KeptState.keyOf).toSet()),
        unsaved: {
          for (final MapEntry(:key, :value) in state.unsaved.entries)
            if (!ids.contains(key)) key: value,
        },
      ),
    );
  }

  /// WhatsApp media still waits to be saved, as it isn't about what to show.
  void forgetAll() => emit(state.copyWith(kept: {}));

  /// Loads the media of [KeptState.unsaved], most recently kept first.
  Future<List<AssetEntity>> loadUnsaved() async {
    // Without access every lookup fails, which must not drop anything.
    final permission = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(),
    );
    if (!permission.hasAccess) return [];
    final items = state.unsaved.entries.toList().reversed;
    final found = await Future.wait(
      items.map((e) => AssetEntity.fromId(e.key)),
    );
    final assets = [
      for (final (index, item) in items.indexed)
        if (found[index]?.createDateSecond == item.value) ?found[index],
    ];
    final ids = {for (final asset in assets) asset.id};
    final gone = items.map((e) => e.key).toSet().difference(ids);
    if (gone.isNotEmpty) {
      emit(
        state.copyWith(
          unsaved: {
            for (final MapEntry(:key, :value) in state.unsaved.entries)
              if (!gone.contains(key)) key: value,
          },
        ),
      );
    }
    return assets;
  }

  /// Copies the asset to the camera folder. Returns false on failure.
  Future<bool> save(AssetEntity asset) async {
    try {
      final id = await copyToCamera(asset);
      settle([asset]);
      // The copy was decided on as well.
      final copy = await AssetEntity.fromId(id);
      if (copy != null) keep([copy]);
      return true;
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to copy to the camera folder.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.error,
        error: e,
        stackTrace: st,
        context: 'KeptCubit.save',
        metadata: {'assetId': asset.id},
      );
      return state.settled.contains(KeptState.keyOf(asset));
    }
  }

  /// Doesn't offer to save these again.
  void settle(Iterable<AssetEntity> assets) {
    final ids = {for (final asset in assets) asset.id};
    emit(
      state.copyWith(
        settled: {...state.settled, ...assets.map(KeptState.keyOf)},
        unsaved: {
          for (final MapEntry(:key, :value) in state.unsaved.entries)
            if (!ids.contains(key)) key: value,
        },
      ),
    );
  }

  // One long text is a lot faster to store than thousands of short ones.
  static Set<String> _split(Object? text) => {
    for (final key in (text as String? ?? '').split('\n'))
      if (key.isNotEmpty) key,
  };

  @override
  KeptState fromJson(Map<String, dynamic> json) => KeptState(
    kept: _split(json['kept']),
    unsaved: Map<String, int?>.from(json['unsaved'] as Map? ?? {}),
    settled: _split(json['settled']),
  );

  @override
  Map<String, dynamic> toJson(KeptState state) => {
    'kept': state.kept.join('\n'),
    'unsaved': state.unsaved,
    'settled': state.settled.join('\n'),
  };
}
