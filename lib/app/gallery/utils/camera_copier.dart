import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

const _channel = MethodChannel('camera_copier');

/// Whether someone sent this over WhatsApp. Only Android has folders.
bool isFromWhatsApp(AssetEntity asset) {
  final folder = '/${asset.relativePath ?? ''}/'.toLowerCase();
  return folder.contains('whatsapp') && !folder.contains('/sent/');
}

/// Copies the asset into the folder of the camera, with its original date.
/// Returns the id of the copy.
Future<String> copyToCamera(AssetEntity asset) async {
  final id = await _channel.invokeMethod<String>('copy', {
    'id': asset.id,
    'isVideo': asset.type == AssetType.video,
  });
  return id!;
}
