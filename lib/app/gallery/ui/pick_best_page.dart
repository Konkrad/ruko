import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/ui/widgets/gps_tag.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';

/// Compares similar photos. Pops with the ids of the ones to keep.
@RoutePage()
class PickBestPage extends StatefulWidget {
  const PickBestPage({super.key, required this.assets});

  final List<AssetEntity> assets;

  @override
  State<PickBestPage> createState() => _PickBestPageState();
}

class _PickBestPageState extends State<PickBestPage> {
  static const _thumbnail = 64.0;

  // Shared by all photos, so they can be compared zoomed in.
  final _zoom = TransformationController();
  final _strip = ScrollController();
  final Set<String> _kept = {};
  int _index = 0;
  bool _pinching = false;

  AssetEntity get _asset => widget.assets[_index];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preload();
  }

  @override
  void dispose() {
    _zoom.dispose();
    _strip.dispose();
    super.dispose();
  }

  ImageProvider _photo(AssetEntity asset) => AssetEntityImageProvider(
    asset,
    isOriginal: false,
    thumbnailSize: const ThumbnailSize.square(2000),
  );

  /// Loads the neighbours, so that switching is instant.
  void _preload() {
    for (final index in [_index + 1, _index - 1]) {
      final asset = widget.assets.elementAtOrNull(index < 0 ? 1 : index);
      if (asset != null) {
        precacheImage(_photo(asset), context, onError: (_, _) {});
      }
    }
  }

  void _show(int index) {
    if (index < 0 || index >= widget.assets.length || index == _index) return;
    HapticFeedback.selectionClick();
    setState(() => _index = index);
    _preload();
    final position = _strip.position;
    _strip.animateTo(
      ((index + 0.5) * (_thumbnail + 8) - position.viewportDimension / 2).clamp(
        0,
        position.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_kept.remove(_asset.id)) _kept.add(_asset.id);
    });
  }

  void _onInteractionEnd(ScaleEndDetails details) {
    // Zoomed in, dragging moves the photo instead.
    final velocity = details.velocity.pixelsPerSecond;
    if (!_pinching &&
        _zoom.value.getMaxScaleOnAxis() < 1.05 &&
        velocity.dx.abs() > 200 &&
        velocity.dx.abs() > velocity.dy.abs()) {
      _show(velocity.dx < 0 ? _index + 1 : _index - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kept = _kept.contains(_asset.id);
    final rest = widget.assets.length - _kept.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: const CustomAppbar(title: "Pick the best"),
      body: SafeArea(
        child: Column(
          spacing: 16,
          children: [
            Expanded(
              child: Stack(
                children: [
                  InteractiveViewer(
                    transformationController: _zoom,
                    maxScale: 8,
                    onInteractionStart: (_) => _pinching = false,
                    onInteractionUpdate: (details) {
                      if (details.pointerCount > 1) _pinching = true;
                    },
                    onInteractionEnd: _onInteractionEnd,
                    child: SizedBox.expand(
                      child: Image(
                        image: _photo(_asset),
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const Icon(
                          Pixel.image,
                          size: 48,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Align(alignment: Alignment.topLeft, child: GpsTag(_asset)),
                ],
              ),
            ),
            SizedBox(
              height: _thumbnail,
              child: ListView.separated(
                controller: _strip,
                scrollDirection: Axis.horizontal,
                itemCount: widget.assets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) => _buildThumbnail(index),
              ),
            ),
            StyledButton.filled(
              title: kept ? "keeping this one" : "keep this one",
              leading: Icon(
                kept ? Pixel.check : Pixel.plus,
                color: Colors.white,
              ),
              fullWidth: true,
              onPressed: _toggle,
            ),
            StyledButton.filled(
              title: _kept.isEmpty
                  ? "pick at least one"
                  : rest == 0
                  ? "keep all"
                  : "keep ${_kept.length}, trash $rest",
              fullWidth: true,
              isDisabled: _kept.isEmpty,
              onPressed: () => context.router.maybePop({..._kept}),
            ),
          ],
        ).p(all: 12),
      ),
    );
  }

  Widget _buildThumbnail(int index) {
    final asset = widget.assets[index];
    return GestureDetector(
      key: ValueKey(asset.id),
      onTap: () => _show(index),
      child: Container(
        width: _thumbnail,
        foregroundDecoration: BoxDecoration(
          border: Border.all(
            color: Colors.white.withValues(alpha: index == _index ? 1 : 0.25),
            width: index == _index ? 3 : 1,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AssetEntityImage(
              asset,
              isOriginal: false,
              thumbnailSize: const ThumbnailSize.square(200),
              fit: BoxFit.cover,
            ),
            if (_kept.contains(asset.id))
              const Align(
                alignment: Alignment.bottomRight,
                child: ColoredBox(
                  color: Colors.white,
                  child: Icon(Pixel.check, size: 20, color: Colors.black),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
