import 'package:video_player/video_player.dart';

/// Seeks one at a time, skipping to the latest position while dragging.
class VideoSeeker {
  VideoSeeker(this._controller);

  final VideoPlayerController _controller;
  Duration? _next;
  Duration? _current;

  bool get isSeeking => _current != null;

  /// Where the video is, or is about to be.
  Duration get position => _next ?? _current ?? _controller.value.position;

  Future<void> seek(Duration position) async {
    _next = position;
    if (isSeeking) return;
    try {
      while (_next != null) {
        _current = _next;
        _next = null;
        await _controller.seekTo(_current!);
      }
    } finally {
      _current = null;
    }
  }
}
