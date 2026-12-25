import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/widgets/trim_bar.dart';
import 'package:ruko/app/gallery/utils/video_trimmer.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/text_extension.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';
import 'package:video_player/video_player.dart';

/// Cuts off both ends of a video. Saves a copy, moves the original to the
/// trash and pops with true.
@RoutePage()
class TrimVideoPage extends StatefulWidget {
  const TrimVideoPage({super.key, required this.entity});

  final AssetEntity entity;

  @override
  State<TrimVideoPage> createState() => _TrimVideoPageState();
}

class _TrimVideoPageState extends State<TrimVideoPage> {
  /// How much to play after moving the end.
  static const _endPreview = Duration(seconds: 3);

  VideoPlayerController? _controller;
  List<Uint8List> _frames = [];
  Duration _start = Duration.zero;
  Duration _end = Duration.zero;
  bool _failed = false;

  /// Where to play from after moving a handle, and when reaching the end.
  Duration _playFrom = Duration.zero;
  bool _saving = false;
  bool _seeking = false;
  Duration? _nextSeek;

  Duration get _duration => _controller!.value.duration;

  @override
  void initState() {
    super.initState();
    _loadVideo();
    _loadFrames();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _logError(String message, Object error, StackTrace stackTrace) {
    ErrorLogger.instance.capture(
      message: message,
      source: ErrorSource.manual,
      severity: ErrorSeverity.error,
      error: error,
      stackTrace: stackTrace,
      context: 'TrimVideoPage',
      metadata: {'assetId': widget.entity.id},
    );
  }

  Future<void> _loadVideo() async {
    VideoPlayerController? controller;
    try {
      final file = await widget.entity.file;
      controller = VideoPlayerController.file(file!);
      await controller.initialize();
      if (!mounted) return unawaited(controller.dispose());
      controller.addListener(_onTick);
      setState(() {
        _controller = controller;
        _end = controller!.value.duration;
      });
      await controller.play();
    } catch (e, st) {
      _logError('Failed to load video for trimming.', e, st);
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _loadFrames() async {
    try {
      final frames = await loadVideoFrames(widget.entity);
      if (mounted) setState(() => _frames = frames);
    } catch (e, st) {
      // Trimming works without the preview.
      _logError('Failed to load video frames.', e, st);
    }
  }

  void _onTick() {
    if (!mounted || _seeking) return;
    final value = _controller!.value;
    // Loop the part that is looked at.
    if ((value.isPlaying && value.position >= _end) || value.isCompleted) {
      _playSelection();
    }
    setState(() {});
  }

  /// Seeks one at a time, skipping to the latest position while dragging.
  Future<void> _seek(Duration position) async {
    _nextSeek = position;
    if (_seeking) return;
    _seeking = true;
    while (mounted && _nextSeek != null) {
      final target = _nextSeek!;
      _nextSeek = null;
      await _controller!.seekTo(target);
    }
    _seeking = false;
  }

  Future<void> _playSelection() async {
    await _seek(_playFrom);
    if (mounted && !_saving) await _controller!.play();
  }

  void _setStart(Duration value) {
    final max = _end - minTrimLength;
    setState(() => _start = _clamp(value, Duration.zero, max));
    _playFrom = _start;
    _controller!.pause();
    _seek(_start);
  }

  void _setEnd(Duration value) {
    final min = _start + minTrimLength;
    setState(() => _end = _clamp(value, min, _duration));
    _playFrom = _clamp(_end - _endPreview, _start, _end);
    _controller!.pause();
    // Shows the last frame that is kept, and doesn't run into the end.
    _seek(_end - const Duration(milliseconds: 100));
  }

  void _togglePlaying() {
    if (_controller!.value.isPlaying) {
      _controller!.pause();
    } else {
      // Back to looping everything that is kept.
      _playFrom = _start;
      _controller!.play();
    }
  }

  Duration _clamp(Duration value, Duration min, Duration max) {
    if (value > max) value = max;
    return value < min ? min : value;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    _controller!.pause();
    final trash = context.read<TrashCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final router = context.router;
    try {
      await trimVideo(widget.entity, start: _start, end: _end);
      trash.add(widget.entity);
      messenger.showSnackBar(
        const SnackBar(content: Text("saved, original is in the trash")),
      );
      if (mounted) router.popForced(true);
    } catch (e, st) {
      _logError('Failed to trim video.', e, st);
      messenger.showSnackBar(
        const SnackBar(content: Text("couldn't trim the video")),
      );
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: const CustomAppbar(title: "Trim"),
        body: SafeArea(
          child: switch (controller) {
            _ when _failed => Center(
              child: const Text("couldn't load the video").bodySmall(),
            ),
            null => const Center(child: CircularProgressIndicator()),
            _ => _buildEditor(controller),
          },
        ),
      ),
    );
  }

  Widget _buildEditor(VideoPlayerController controller) {
    final value = controller.value;
    final trimmed = _start > Duration.zero || _end < _duration;
    return Column(
      spacing: 16,
      children: [
        Expanded(
          child: GestureDetector(
            onTap: _saving ? null : _togglePlaying,
            child: Center(
              child: AspectRatio(
                aspectRatio: value.aspectRatio,
                child: VideoPlayer(controller),
              ),
            ),
          ),
        ),
        if (_duration > minTrimLength)
          IgnorePointer(
            ignoring: _saving,
            child: Column(
              spacing: 12,
              children: [
                TrimBar(
                  duration: _duration,
                  start: _start,
                  end: _end,
                  position: value.position,
                  frames: _frames,
                  onStartChanged: _setStart,
                  onEndChanged: _setEnd,
                  onChangeEnd: _playSelection,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _Stepper(
                      label: "start",
                      value: _start,
                      onStep: (value) {
                        _setStart(value);
                        _playSelection();
                      },
                    ),
                    _Stepper(
                      label: "end",
                      value: _end,
                      onStep: (value) {
                        _setEnd(value);
                        _playSelection();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        StyledButton.filled(
          title: "save ${formatTrimTime(_end - _start)}",
          fullWidth: true,
          isLoading: _saving,
          isDisabled: !trimmed,
          onPressed: _save,
        ),
        Text(
          "the original goes to the trash",
          textAlign: TextAlign.center,
        ).bodySmall(fontSize: 8, opacity: 0.75),
      ],
    ).p(all: 12);
  }
}

/// Minutes, seconds and tenths, like 1:05.3
String formatTrimTime(Duration time) {
  final seconds = time.inSeconds.remainder(60).toString().padLeft(2, '0');
  final tenths = time.inMilliseconds.remainder(1000) ~/ 100;
  return '${time.inMinutes}:$seconds.$tenths';
}

/// Fine adjustment, as a pixel on the bar can be seconds in a long video.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onStep,
  });

  static const _step = Duration(milliseconds: 200);

  final String label;
  final Duration value;
  final void Function(Duration) onStep;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tooltip, Duration target) => IconButton(
      icon: Icon(icon, color: Colors.white),
      tooltip: tooltip,
      onPressed: () {
        HapticFeedback.selectionClick();
        onStep(target);
      },
    );
    return Row(
      children: [
        button(Pixel.chevronleft, "$label earlier", value - _step),
        Text(formatTrimTime(value)).bodySmall(fontSize: 10),
        button(Pixel.chevronright, "$label later", value + _step),
      ],
    );
  }
}
