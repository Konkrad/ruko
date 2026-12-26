import 'dart:async';
import 'dart:math';

import 'package:bloc/bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/utils/get_deletable_assets.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';
import 'package:ruko/app/gallery/utils/towns.dart';
import 'package:ruko/core/di/service_locator.dart';
import 'package:ruko/core/enums/status.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';

part 'places_cubit.freezed.dart';
part 'places_state.dart';

/// Groups the photos of an album by the town they were taken in.
class PlacesCubit extends Cubit<PlacesState> {
  PlacesCubit(this.path, {required this.trash, this.kept})
    : super(const PlacesState()) {
    _trashChanges = trash.stream.listen((_) => _group());
    _keptChanges = kept?.stream.listen((_) => _group());
    _deletions = trash.deletions.listen((ids) {
      _deleted.addAll(ids);
      _group();
    });
  }

  static const _batch = 40;
  static const _nearKm = 15;

  final AssetPathEntity path;
  final TrashCubit trash;
  final KeptCubit? kept;
  final _locations = sl<PhotoLocations>();
  late final StreamSubscription<TrashState> _trashChanges;
  late final StreamSubscription<KeptState>? _keptChanges;
  late final StreamSubscription<Set<String>> _deletions;
  final Map<Town, List<(AssetEntity, double)>> _found = {};
  final Set<String> _deleted = {};

  Future<void> load() async {
    emit(state.copyWith(status: TaskStatus.running));
    try {
      if (!await _locations.prepare()) {
        if (isClosed) return;
        return emit(state.copyWith(status: TaskStatus.success, denied: true));
      }
      final towns = await Towns.load();
      final assets = await path.getAllDeletableAssets();
      // Photos of the same spot share the lookup.
      final lookups = <(int, int), (Town, double)>{};
      final sinceEmit = Stopwatch()..start();
      for (var i = 0; i < assets.length; i += _batch) {
        final batch = assets.skip(i).take(_batch).toList();
        final locations = await Future.wait(batch.map(_locations.of));
        if (isClosed) return;
        for (final (index, location) in locations.indexed) {
          if (location == null) continue;
          final (latitude, longitude) = location;
          final (town, km) = lookups.putIfAbsent((
            (latitude * 100).round(),
            (longitude * 100).round(),
          ), () => towns.nearest(latitude, longitude));
          (_found[town] ??= []).add((batch[index], km));
        }
        if (sinceEmit.elapsedMilliseconds > 500) {
          sinceEmit.reset();
          emit(state.copyWith(checked: i + batch.length, total: assets.length));
          _group();
          // Lets the screen draw while everything is cached.
          await Future<void>.delayed(Duration.zero);
        }
      }
      if (isClosed) return;
      _group();
      emit(state.copyWith(status: TaskStatus.success));
      await _locations.save(keep: {for (final asset in assets) asset.id});
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to load places.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.error,
        error: e,
        stackTrace: st,
        context: 'PlacesCubit.load',
        metadata: {'album': path.name},
      );
      if (!isClosed) emit(state.copyWith(status: TaskStatus.error));
    }
  }

  void _group() {
    if (isClosed) return;
    final places = <Place>[];
    for (final MapEntry(key: town, value: photos) in _found.entries) {
      final left = photos.where(
        (e) =>
            !trash.state.contains(e.$1.id) &&
            !_deleted.contains(e.$1.id) &&
            !(kept?.state.contains(e.$1) ?? false),
      );
      if (left.length < 2) continue;
      places.add(
        Place(
          town: town,
          near: left.map((e) => e.$2).reduce(min) > _nearKm,
          assets: [for (final (asset, _) in left) asset],
        ),
      );
    }
    places.sort((a, b) => b.assets.length.compareTo(a.assets.length));
    emit(state.copyWith(places: places));
  }

  @override
  Future<void> close() async {
    await _trashChanges.cancel();
    await _keptChanges?.cancel();
    await _deletions.cancel();
    await super.close();
    // Keeps what was read so far when leaving early.
    await _locations.save();
  }
}
