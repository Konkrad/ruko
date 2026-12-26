import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

const _channel = MethodChannel('photo_preview');

/// Why a photo or video can't be shown.
class PreviewException implements Exception {
  PreviewException({required this.reason, this.name, this.size, this.free});

  final String reason;
  final String? name;

  /// Bytes in the file, and those left on the phone.
  final int? size;
  final int? free;

  String get summary => size == 0
      ? 'the file is empty'
      : free != null && free! < 50 * 1024 * 1024
      ? 'your phone is out of space'
      : 'the file may be damaged';

  @override
  String toString() => '$summary (${size ?? '?'} bytes) $reason';
}

/// Loads what photo_manager failed to, in another way.
Future<Uint8List> loadPreview(AssetEntity asset) async {
  const limit = Duration(seconds: 20);
  try {
    final data = await _channel
        .invokeMethod<Uint8List>('load', {
          'id': asset.id,
          'isVideo': asset.type == AssetType.video,
        })
        .timeout(limit);
    if (data != null) return data;
  } on MissingPluginException {
    // Only Android has it.
  } on PlatformException catch (e) {
    final file = e.details as Map? ?? {};
    throw PreviewException(
      reason: e.message ?? e.code,
      name: file['name'] as String?,
      size: file['size'] as int?,
      free: file['free'] as int?,
    );
  }
  final data = await asset.thumbnailData.timeout(limit);
  if (data == null) throw PreviewException(reason: 'no data');
  return data;
}
