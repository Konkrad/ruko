import 'package:collection/collection.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/filter_options.dart';
import 'package:ruko/app/gallery/utils/get_deletable_assets.dart';

class Folder {
  Folder({
    required this.path,
    required this.name,
    required this.depth,
    required this.count,
  });

  /// Ends with a slash.
  final String path;
  final String name;

  /// How many folders it is in.
  final int depth;

  /// Photos and videos in it, and in the folders inside of it.
  final int count;
}

/// Lists all folders with photos, the hidden ones as well. Each comes right
/// before the ones inside of it.
Future<List<Folder>> loadFolders() async {
  // Rather fail here than on the next start, should a phone refuse to hide.
  await PhotoManager.getAssetPathList(
    onlyAll: true,
    filterOption: await FilterOptions.newestFirst(hidden: {'Pictures/'}),
  );
  final albums = await PhotoManager.getAssetPathList(
    filterOption: await FilterOptions.newestFirst(),
  );
  final counts = <String, int>{};
  for (final batch in albums.where((e) => !e.isAll).slices(8)) {
    await Future.wait(
      batch.map((album) async {
        final path = await _pathOf(album);
        if (path == null) return;
        final count = await album.assetCountAsync;
        // An SD card can have the same folders.
        counts[path] = (counts[path] ?? 0) + count;
      }),
    );
  }
  return arrangeFolders(counts);
}

Future<String?> _pathOf(AssetPathEntity album) async {
  // The newest ones can be gone from the device already.
  for (final size in [3, 100]) {
    final assets = await album.getAllDeletableAssets(page: 0, size: size);
    final path = assets.firstOrNull?.relativePath;
    if (path != null) return path.endsWith('/') ? path : '$path/';
  }
  return null;
}

/// [counts] has the number of photos directly in each folder.
List<Folder> arrangeFolders(Map<String, int> counts) {
  final totals = <String, int>{};
  final inside = <String, Set<String>>{};
  for (final MapEntry(key: path, value: count) in counts.entries) {
    var parent = '';
    for (final name in path.split('/').where((e) => e.isNotEmpty)) {
      final folder = '$parent$name/';
      totals[folder] = (totals[folder] ?? 0) + count;
      (inside[parent] ??= {}).add(folder);
      parent = folder;
    }
  }

  final folders = <Folder>[];
  void add(String parent, int depth) {
    final children = (inside[parent] ?? {}).sortedBy((e) => e.toLowerCase());
    for (var path in children) {
      // Apps keep theirs deep down, with nothing on the way there.
      while (path.startsWith('Android/') &&
          !counts.containsKey(path) &&
          inside[path]?.length == 1) {
        path = inside[path]!.first;
      }
      folders.add(
        Folder(
          path: path,
          name: path.substring(parent.length, path.length - 1),
          depth: depth,
          count: totals[path]!,
        ),
      );
      add(path, depth + 1);
    }
  }

  add('', 0);
  return folders;
}
