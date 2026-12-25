import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';

const _channel = MethodChannel('video_trimmer');

/// Loads [count] small JPEG frames spread evenly over the video.
Future<List<Uint8List>> loadVideoFrames(
  AssetEntity video, {
  int count = 10,
}) async {
  final frames = await _channel.invokeListMethod<Uint8List>('frames', {
    'id': video.id,
    'count': count,
  });
  return frames ?? [];
}

/// Saves the part between [start] and [end] as a new video in the library,
/// with the date and location of the original, which is left untouched.
Future<void> trimVideo(
  AssetEntity video, {
  required Duration start,
  required Duration end,
}) async {
  if (Platform.isAndroid) {
    // Trimming works without it, but the copy then has no location.
    await Permission.accessMediaLocation.request();
  }
  await _channel.invokeMethod<String>('trim', {
    'id': video.id,
    'startMs': start.inMilliseconds,
    'endMs': end.inMilliseconds,
  });
}
