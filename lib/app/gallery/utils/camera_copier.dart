import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

const _channel = MethodChannel('camera_copier');

/// Whether someone sent this over WhatsApp. Only Android has folders.
bool isFromWhatsApp(AssetEntity asset) {
  final folder = _folderOf(asset);
  return folder.contains('whatsapp') && !folder.contains('/sent/');
}

/// Whether the user sent this over WhatsApp, which has a folder for these.
bool isSentOverWhatsApp(AssetEntity asset) {
  final folder = _folderOf(asset);
  return folder.contains('whatsapp') && folder.contains('/sent/');
}

/// WhatsApp removes the location from everything.
bool hasNoLocation(AssetEntity asset) => _folderOf(asset).contains('whatsapp');

/// Whether this is in another folder than the one of the camera. Only
/// Android 10+ tells, and can copy it there.
bool canCopyToCamera(AssetEntity asset) =>
    asset.relativePath != null && !_folderOf(asset).startsWith('/dcim/camera/');

String _folderOf(AssetEntity asset) =>
    '/${asset.relativePath ?? ''}/'.toLowerCase();

/// Copies the asset into the folder of the camera, with its original date.
/// Returns the id of the copy.
Future<String> copyToCamera(AssetEntity asset) async {
  final id = await _channel.invokeMethod<String>('copy', {
    'id': asset.id,
    'isVideo': asset.type == AssetType.video,
    'withLocation': !hasNoLocation(asset),
  });
  return id!;
}
