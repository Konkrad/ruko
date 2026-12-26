import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';

enum GpsStatus { tagged, untagged, notAllowed, unknown }

/// Tells where photos were taken.
///
/// iOS has the location at hand. Android 10+ only has it inside of the photo
/// itself, so it's read once per photo and remembered.
class PhotoLocations {
  static const _key = 'photo_locations';

  /// Asset id -> modification timestamp, latitude and longitude.
  final Map<String, List<num>> _known = {};
  bool _inFiles = false;
  bool _changed = false;

  /// Whether the user lets us read locations.
  final allowed = ValueNotifier(false);

  late final Future<void> _ready = () async {
    _inFiles =
        Platform.isAndroid &&
        int.parse(await PhotoManager.systemVersion()) >= 29;
    if (_inFiles) loadCache();
    allowed.value = !_inFiles || await Permission.accessMediaLocation.isGranted;
  }();

  /// Returns false if the user doesn't allow access to locations.
  Future<bool> prepare() async {
    await _ready;
    if (!allowed.value) {
      allowed.value = await Permission.accessMediaLocation.request().isGranted;
    }
    return allowed.value;
  }

  /// Doesn't ask the user for access.
  Future<GpsStatus> statusOf(AssetEntity asset) async {
    try {
      await _ready;
      if (_inFiles && asset.type != AssetType.image) return GpsStatus.unknown;
      if (!allowed.value) return GpsStatus.notAllowed;
      return await of(asset) == null ? GpsStatus.untagged : GpsStatus.tagged;
    } catch (_) {
      return GpsStatus.unknown;
    }
  }

  /// Doesn't ask the user for access either, and is null if it's unknown.
  Future<(double, double)?> tryOf(AssetEntity asset) async {
    try {
      await _ready;
      if (!allowed.value) return null;
      return await of(asset).timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
    }
  }

  void loadCache() {
    final stored = HydratedBloc.storage.read(_key) as Map?;
    stored?.forEach((id, value) {
      _known[id as String] = (value as List).cast<num>();
    });
  }

  Future<(double, double)?> of(AssetEntity asset) => _inFiles
      ? readFile(asset)
      : Future.value(_valid(asset.latitude, asset.longitude));

  Future<(double, double)?> readFile(AssetEntity asset) async {
    // photo_manager can't read the location of videos on Android.
    if (asset.type != AssetType.image) return null;
    final modified = asset.modifiedDateSecond ?? 0;
    var entry = _known[asset.id];
    if (entry == null || entry[0] != modified) {
      final location = await asset.latlngAsync();
      entry = [modified, location.latitude ?? 0, location.longitude ?? 0];
      _known[asset.id] = entry;
      _changed = true;
    }
    return _valid(entry[1].toDouble(), entry[2].toDouble());
  }

  /// Both platforms use 0, 0 for photos without a location.
  (double, double)? _valid(double? latitude, double? longitude) =>
      latitude == null || longitude == null || (latitude == 0 && longitude == 0)
      ? null
      : (latitude, longitude);

  /// Forgets everything but [keep], if given.
  Future<void> save({Set<String>? keep}) async {
    if (!_changed) return;
    _changed = false;
    if (keep != null) _known.removeWhere((id, _) => !keep.contains(id));
    await HydratedBloc.storage.write(_key, Map.of(_known));
  }
}
