import 'dart:io';

import 'package:photo_manager/photo_manager.dart';

/// Whether deleted items can still be recovered from the phone's own trash.
/// Android only has one since Android 11 (API 30).
Future<bool> hasSystemTrash() async {
  if (!Platform.isAndroid) return true;
  return int.parse(await PhotoManager.systemVersion()) >= 30;
}

/// Moves [assets] to the phone's trash, or deletes them for good where there
/// is none. Returns the ids that were removed, empty if the user cancelled.
Future<List<String>> deleteAssets(List<AssetEntity> assets) async {
  // On Android `deleteWithIds` is permanent, unlike on iOS.
  if (Platform.isAndroid && await hasSystemTrash()) {
    return PhotoManager.editor.android.moveToTrash(assets);
  }
  return PhotoManager.editor.deleteWithIds(assets.map((e) => e.id).toList());
}
