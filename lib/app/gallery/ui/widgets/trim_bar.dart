import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// The shortest video that can be cut.
const minTrimLength = Duration(seconds: 1);

/// A strip of video frames with a handle on both ends to cut them off.
class TrimBar extends StatefulWidget {
  const TrimBar({
    super.key,
    required this.duration,
    required this.start,
    required this.end,
    required this.position,
    required this.frames,
    required this.onStartChanged,
    required this.onEndChanged,
    required this.onChangeEnd,
    required this.onTap,
  });

  final Duration duration;
  final Duration start;
  final Duration end;
  final Duration position;
  final List<Uint8List> frames;
  final void Function(Duration) onStartChanged;
  final void Function(Duration) onEndChanged;
  final VoidCallback onChangeEnd;
  final void Function(Duration) onTap;

  @override
  State<TrimBar> createState() => _TrimBarState();
}

class _TrimBarState extends State<TrimBar> {
  static const _height = 56.0;
  static const _handle = 16.0;

  bool _draggingStart = false;

  /// Keeps the handle under the finger, wherever it was grabbed.
  double _grabOffset = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * _handle;
        double toX(Duration time) =>
            width *
            time.inMilliseconds /
            max(1, widget.duration.inMilliseconds);
        final startX = toX(widget.start);
        final endX = toX(widget.end);
        final positionX = toX(widget.position).clamp(startX, endX);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            final x = details.localPosition.dx - _handle;
            widget.onTap(widget.duration * (x / width).clamp(0.0, 1.0));
          },
          onHorizontalDragDown: (details) {
            final x = details.localPosition.dx - _handle;
            _draggingStart = x < (startX + endX) / 2;
            _grabOffset = x - (_draggingStart ? startX : endX);
          },
          onHorizontalDragUpdate: (details) {
            final x = details.localPosition.dx - _handle - _grabOffset;
            final time = widget.duration * (x / width).clamp(0.0, 1.0);
            _draggingStart
                ? widget.onStartChanged(time)
                : widget.onEndChanged(time);
          },
          onHorizontalDragEnd: (_) => widget.onChangeEnd(),
          child: SizedBox(
            height: _height,
            child: Stack(
              children: [
                Positioned.fill(
                  left: _handle,
                  right: _handle,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final frame in widget.frames)
                        Expanded(
                          child: Image.memory(
                            frame,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                    ],
                  ),
                ),
                _shade(left: _handle, width: startX),
                _shade(left: _handle + endX, width: width - endX),
                Positioned(
                  left: startX,
                  width: endX - startX + 2 * _handle,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.symmetric(
                        horizontal: BorderSide(color: Colors.white, width: 3),
                        vertical: BorderSide(
                          color: Colors.white,
                          width: _handle,
                        ),
                      ),
                    ),
                  ),
                ),
                _grip(left: startX),
                _grip(left: endX + _handle),
                Positioned(
                  left: _handle + positionX - 1,
                  width: 2,
                  top: 0,
                  bottom: 0,
                  child: const ColoredBox(color: Colors.red),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _shade({required double left, required double width}) => Positioned(
    left: left,
    width: max(0, width),
    top: 0,
    bottom: 0,
    child: ColoredBox(color: Colors.black.withValues(alpha: 0.7)),
  );

  Widget _grip({required double left}) => Positioned(
    left: left + _handle / 2 - 1,
    width: 2,
    top: _height / 3,
    bottom: _height / 3,
    child: const ColoredBox(color: Colors.black),
  );
}
