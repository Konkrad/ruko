import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/core/theme/text_extension.dart';
import 'package:ruko/core/widgets/common/video_seeker.dart';
import 'package:video_player/video_player.dart';

/// Tap to pause, double tap a side to skip, hold to fast forward, and tap or
/// drag the bar to jump.
class VideoPlayerWidget extends StatefulWidget {
  const VideoPlayerWidget({
    super.key,
    required this.entity,
    this.autoPlay = true,
  });

  final bool autoPlay;
  final AssetEntity entity;

  @override
  State<VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<VideoPlayerWidget> {
  static const _skip = Duration(seconds: 5);

  VideoPlayerController? _controller;
  late VideoSeeker _seeker;
  double? _aspectRatio;
  Timer? _progressTimer;

  /// What the last gesture did.
  String? _hint;
  Timer? _hintTimer;
  double _tapX = 0;
  bool _playAfterDrag = false;
  bool _pausedBeforeHold = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadVideo();
    });
  }

  Future<void> _loadVideo() async {
    final file = await widget.entity.file;
    if (!mounted) return;
    _controller = VideoPlayerController.file(file!);
    _seeker = VideoSeeker(_controller!);
    await _controller!.initialize();
    if (!mounted) return;
    setState(() {
      _aspectRatio = _controller!.value.aspectRatio;
    });

    // Start timer to update progress
    _progressTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (mounted && _controller != null) {
        setState(() {});
      }
    });

    if (widget.autoPlay) {
      await _controller!.setLooping(true);
      await _controller!.play();
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _hintTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlaying() {
    _controller!.value.isPlaying ? _controller!.pause() : _controller!.play();
  }

  void _skipBy(Duration offset) {
    final duration = _controller!.value.duration;
    var target = _seeker.position + offset;
    if (target > duration) target = duration;
    if (target < Duration.zero) target = Duration.zero;
    HapticFeedback.selectionClick();
    _seeker.seek(target);
    setState(() => _hint = offset.isNegative ? "-5s" : "+5s");
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  void _startFastForward() {
    HapticFeedback.selectionClick();
    _pausedBeforeHold = !_controller!.value.isPlaying;
    _controller!.setPlaybackSpeed(2);
    if (_pausedBeforeHold) _controller!.play();
    _hintTimer?.cancel();
    setState(() => _hint = "2x");
  }

  void _stopFastForward() {
    _controller!.setPlaybackSpeed(1);
    if (_pausedBeforeHold) _controller!.pause();
    setState(() => _hint = null);
  }

  void _jumpTo(double fraction) {
    _seeker.seek(_controller!.value.duration * fraction.clamp(0.0, 1.0));
    setState(() {});
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '$hours:${twoDigits(minutes)}:${twoDigits(seconds)}';
    } else {
      return '$minutes:${twoDigits(seconds)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CupertinoActivityIndicator());
    }

    return Column(
      children: [
        _buildProgress(controller),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _togglePlaying,
              onDoubleTapDown: (details) => _tapX = details.localPosition.dx,
              onDoubleTap: () =>
                  _skipBy(_tapX < constraints.maxWidth / 2 ? -_skip : _skip),
              onLongPressStart: (_) => _startFastForward(),
              onLongPressEnd: (_) => _stopFastForward(),
              child: SizedBox.expand(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AspectRatio(
                      aspectRatio: _aspectRatio ?? 16 / 9,
                      child: VideoPlayer(controller),
                    ),
                    if (_hint != null)
                      Container(
                        padding: const EdgeInsets.all(12),
                        color: CupertinoColors.black,
                        child: Text(_hint!).bodySmall(),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProgress(VideoPlayerController controller) {
    final position = _seeker.position;
    final duration = controller.value.duration;
    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        const padding = 16.0;
        final width = constraints.maxWidth - 2 * padding;
        double fraction(Offset position) => (position.dx - padding) / width;
        return GestureDetector(
          key: const ValueKey('progress'),
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            HapticFeedback.selectionClick();
            _jumpTo(fraction(details.localPosition));
          },
          onHorizontalDragStart: (details) {
            _playAfterDrag = controller.value.isPlaying;
            controller.pause();
            _jumpTo(fraction(details.localPosition));
          },
          onHorizontalDragUpdate: (details) =>
              _jumpTo(fraction(details.localPosition)),
          onHorizontalDragEnd: (_) {
            if (_playAfterDrag) controller.play();
          },
          child: Padding(
            // Easier to hit than the thin bar alone.
            padding: const EdgeInsets.fromLTRB(padding, 16, padding, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 16,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(
                        height: 4,
                        color: CupertinoColors.white.withValues(alpha: 0.3),
                      ),
                      Container(
                        height: 4,
                        width: width * progress,
                        color: CupertinoColors.white,
                      ),
                      Positioned(
                        left: (width - 8) * progress,
                        child: Container(
                          width: 8,
                          height: 16,
                          color: CupertinoColors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                // Time labels
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final time in [position, duration])
                      Text(
                        _formatDuration(time),
                        style: const TextStyle(
                          color: CupertinoColors.white,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
