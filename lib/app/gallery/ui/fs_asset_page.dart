import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/ui/widgets/asset_entity_image.dart';
import 'package:ruko/app/gallery/ui/widgets/widget_zoom_fullscreen.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/widgets/common/video_player.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';

/// Pops with true if the video was trimmed.
@RoutePage()
class FSAssetPage extends StatefulWidget {
  const FSAssetPage({
    super.key,
    required this.entity,
    required this.option,
  });

  final AssetEntity entity;
  final ThumbnailOption option;

  @override
  State<FSAssetPage> createState() => FSPageState();
}

class FSPageState extends State<FSAssetPage> {
  bool _trimming = false;

  Future<void> _trim() async {
    // Unmounts the player, so it doesn't keep playing behind the editor.
    setState(() => _trimming = true);
    final trimmed = await context.router.push<bool>(
      TrimVideoRoute(entity: widget.entity),
    );
    if (!mounted) return;
    if (trimmed ?? false) {
      context.router.maybePop(true);
    } else {
      setState(() => _trimming = false);
    }
  }

  Widget buildPreview() {
    if (widget.entity.type == AssetType.image) {
      return AssetEntityImage(
        widget.entity,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            FallbackImage(thumbnailData: widget.entity.thumbnailData),
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame == null) {
            return const SizedBox.shrink();
          }
          return Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: Colors.white,
                width: 4,
              ),
            ),
            child: child,
          );
        },
        thumbnailSize: ThumbnailSize(720, 1560),
      ).p(all: 4).p(horizontal: 8);
    }
    if (widget.entity.type == AssetType.video) {
      if (_trimming) return const SizedBox.shrink();
      return VideoPlayerWidget(entity: widget.entity);
    }
    throw Exception('Unsupported asset type: ${widget.entity.type}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppbar(),
      backgroundColor: Colors.black,
      bottomNavigationBar: widget.entity.type == AssetType.video
          ? SafeArea(
              child: StyledButton.filled(
                title: "trim",
                leading: Icon(Pixel.cut, color: Colors.white),
                fullWidth: true,
                onPressed: _trim,
              ).p(horizontal: 12, vertical: 12),
            )
          : null,
      body: WidgetZoom(
        zoomWidget: Center(
          child: buildPreview(),
        ),
        minScale: 1,
        maxScale: 3,
        // Skips in a video.
        withDoubleTapZoom: widget.entity.type != AssetType.video,
        heroAnimationTag: widget.entity.id,
      ),
    );
  }
}
