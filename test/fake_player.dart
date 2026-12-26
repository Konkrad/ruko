import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A ten second video that doesn't move on its own.
class FakePlayer extends VideoPlayerPlatform {
  final positions = <int, Duration>{};
  final playing = <int>{};
  double speed = 1;
  int _nextId = 0;

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async {
    positions[_nextId] = Duration.zero;
    return _nextId++;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) =>
      create(options.dataSource);
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    // Without onCancel, cancelling never completes in the test's fake time.
    final events = StreamController<VideoEvent>(onCancel: () async {});
    events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 10),
        size: const Size(90, 160),
      ),
    );
    return events.stream;
  }

  @override
  Future<void> dispose(int playerId) async {
    positions.remove(playerId);
    playing.remove(playerId);
  }

  @override
  Future<void> play(int playerId) async => playing.add(playerId);
  @override
  Future<void> pause(int playerId) async => playing.remove(playerId);
  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      positions[playerId] = position;
  @override
  Future<Duration> getPosition(int playerId) async => positions[playerId]!;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      this.speed = speed;
  @override
  Widget buildView(int playerId) => const ColoredBox(color: Colors.black);
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);
}

/// photo_manager only provides files on phones.
class FakeVideo extends AssetEntity {
  const FakeVideo(String id)
    : super(id: id, typeInt: 2, width: 90, height: 160, duration: 10);

  @override
  Future<File?> get file async => File('/video.mp4');
}
