import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';
import 'package:ruko/core/di/service_locator.dart';

/// A PNG image.
final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Fresh ones for every test.
void registerLocations([PhotoLocations? locations]) {
  if (sl.isRegistered<PhotoLocations>()) sl.unregister<PhotoLocations>();
  sl.registerSingleton(locations ?? PhotoLocations());
}

/// Stands in for the native side of photo_manager.
class FakeLibrary {
  FakeLibrary(int count)
    : createdAt = {for (var i = 0; i < count; i++) '$i': 1000 + 100 * i} {
    registerLocations();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.fluttercandies/photo_manager'),
          _handle,
        );
  }

  /// Far enough apart to not be compared by default.
  final Map<String, int> createdAt;
  final Map<String, Uint8List> pictures = {};
  final Map<String, (double, double)> locations = {};

  /// Only Android has these.
  final Map<String, String> folders = {};

  /// Name -> photos, besides the one with all of them.
  final Map<String, List<String>> albums = {};

  /// Photos without anything in the file.
  final Set<String> empty = {};

  /// Photos that are still listed, but gone from the device.
  final Set<String> missing = {};
  final List<List<String>> deleteRequests = [];
  bool hasAccess = true;

  /// Whether the user only shared some photos.
  bool limited = false;
  bool failDelete = false;

  /// Loading photos from the album fails.
  bool failLoad = false;

  /// Loading any picture fails.
  bool failPictures = false;

  /// How long listing or counting photos takes.
  Duration delay = Duration.zero;

  /// How often photos were listed or counted.
  int requests = 0;

  /// How many delete dialogs the user accepts before cancelling.
  int acceptedDeletes = 1000;

  final path = AssetPathEntity(id: 'all', name: 'all', isAll: true);

  Map<String, dynamic> _asset(String id) => {
    'id': id,
    'type': AssetType.image.index,
    'width': 10,
    'height': 10,
    'duration': 0,
    'orientation': 0,
    'createDt': createdAt[id],
    'modifiedDt': createdAt[id],
    'favorite': false,
    'relativePath': folders[id],
    'lat': locations[id]?.$1 ?? 0.0,
    'lng': locations[id]?.$2 ?? 0.0,
  };

  Iterable<String> _idsOf(dynamic args) {
    // Stands in for the conditions of FilterOptions.
    final where = args['option']['child']['where'] as String? ?? '';
    final hidden = RegExp(
      r"\) != '((?:[^']|'')*)'",
    ).allMatches(where).map((e) => e[1]!.replaceAll("''", "'"));
    final sent = !where.contains('NOT LIKE');
    return (albums[args['id']] ?? createdAt.keys).where((id) {
      if (where.contains('_size > 0') && empty.contains(id)) return false;
      final folder = folders[id] ?? '';
      if (hidden.any(folder.startsWith)) return false;
      if (!where.contains('whatsapp')) return true;
      return folder.contains('WhatsApp') && folder.contains('/Sent/') == sent;
    });
  }

  AssetEntity asset(String id) => AssetEntity(
    id: id,
    typeInt: AssetType.image.index,
    width: 10,
    height: 10,
    createDateSecond: createdAt[id],
    relativePath: folders[id],
  );

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments;
    switch (call.method) {
      case 'getPermissionState':
      case 'requestPermissionExtend':
        if (call.method == 'requestPermissionExtend') hasAccess = true;
        return (!hasAccess
                ? PermissionState.denied
                : limited
                ? PermissionState.limited
                : PermissionState.authorized)
            .index;
      case 'getAssetPathList':
        // Like Android, this leaves out empty albums. There are no videos.
        return {
          'data': [
            if (args['type'] != RequestType.video.value)
              {
                'id': path.id,
                'name': path.name,
                'assetCount': createdAt.length,
                'isAll': true,
              },
            if (args['onlyAll'] != true)
              for (final MapEntry(key: name, value: ids) in albums.entries)
                {
                  'id': name,
                  'name': name,
                  'assetCount': ids.length,
                  'isAll': false,
                },
          ],
        };
      case 'getAssetCountFromPath':
        requests++;
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        return _idsOf(args).length;
      case 'fetchPathProperties':
        return null;
      case 'getAssetListRange':
        requests++;
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        if (failLoad) throw PlatformException(code: 'failed');
        final int start = args['start'], end = args['end'];
        return {
          'data': [
            for (final id in _idsOf(args).skip(start).take(end - start))
              if (!missing.contains(id)) _asset(id),
          ],
        };
      case 'getAssetListPaged':
        requests++;
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        final int page = args['page'], size = args['size'];
        return {
          'data': [
            for (final id in _idsOf(args).skip(page * size).take(size))
              if (!missing.contains(id)) _asset(id),
          ],
        };
      case 'fetchEntityProperties':
        final id = args['id'] as String;
        return createdAt.containsKey(id) ? _asset(id) : null;
      case 'deleteWithIds':
        if (failDelete) throw PlatformException(code: 'failed');
        final ids = (args['ids'] as List).cast<String>();
        deleteRequests.add(ids);
        if (deleteRequests.length > acceptedDeletes) return <String>[];
        ids.forEach(createdAt.remove);
        return ids;
      case 'getThumb':
        if (failPictures) throw PlatformException(code: 'failed');
        return pictures[args['id']] ?? pixel;
    }
    return null;
  }
}

class MemoryStorage implements Storage {
  final Map<String, String> data = {};

  // Encoding like the real storage catches values that aren't JSON.
  @override
  dynamic read(String key) => data[key] == null ? null : jsonDecode(data[key]!);
  @override
  Future<void> write(String key, dynamic value) async =>
      data[key] = jsonEncode(value);
  @override
  Future<void> delete(String key) async => data.remove(key);
  @override
  Future<void> clear() async => data.clear();
  @override
  Future<void> close() async {}
}
