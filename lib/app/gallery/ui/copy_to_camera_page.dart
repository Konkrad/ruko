import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/utils/camera_copier.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';
import 'package:ruko/core/di/service_locator.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/text_extension.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';

/// Copies kept photos and videos to the camera folder, as that's often the only
/// one that is backed up.
@RoutePage()
class CopyToCameraPage extends StatefulWidget {
  const CopyToCameraPage({super.key, this.assets});

  /// Otherwise all WhatsApp media that was kept and not copied yet.
  final List<AssetEntity>? assets;

  @override
  State<CopyToCameraPage> createState() => _CopyToCameraPageState();
}

class _CopyToCameraPageState extends State<CopyToCameraPage> {
  List<AssetEntity>? _assets;
  final Set<String> _leftOut = {};
  bool _saving = false;

  /// The user declined access to locations.
  bool _losesLocation = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final assets =
        widget.assets ?? await context.read<KeptCubit>().loadUnsaved();
    if (mounted) setState(() => _assets = assets);
  }

  Future<void> _save(List<AssetEntity> assets) async {
    if (_saving) return;
    setState(() => _saving = true);
    final kept = context.read<KeptCubit>();
    final messenger = ScaffoldMessenger.of(context);
    if (!_losesLocation &&
        assets.any((e) => !_leftOut.contains(e.id) && !hasNoLocation(e))) {
      // Android leaves the location out of what we read without it.
      final allowed = await sl<PhotoLocations>().prepare();
      if (!mounted) return;
      if (!allowed) {
        return setState(() {
          _saving = false;
          _losesLocation = true;
        });
      }
    }
    var failed = 0;
    for (final asset in assets) {
      if (_leftOut.contains(asset.id)) {
        kept.settle([asset]);
      } else if (!await kept.save(asset)) {
        failed++;
      }
      // Leaving keeps the rest for later.
      if (!mounted) return;
    }
    setState(() => _saving = false);
    if (failed > 0) {
      messenger.showSnackBar(
        SnackBar(content: Text("couldn't copy $failed, try again")),
      );
    }
  }

  void _toggle(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_leftOut.remove(id)) _leftOut.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settled = context.watch<KeptCubit>().state.settled;
    final assets = _assets
        ?.where((e) => !settled.contains(KeptState.keyOf(e)))
        .toList();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: const CustomAppbar(title: "Copy to camera"),
      body: SafeArea(
        child: switch (assets) {
          null => const Center(child: CircularProgressIndicator()),
          [] => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                const Text("nothing left to copy").bodySmall(),
                if (widget.assets == null)
                  const Text(
                    "what you keep in whatsapp received shows up here",
                    textAlign: TextAlign.center,
                  ).bodySmall(fontSize: 10, opacity: 0.75),
              ],
            ).p(all: 24),
          ),
          _ => _buildList(assets),
        },
      ),
    );
  }

  Widget _buildList(List<AssetEntity> assets) {
    final count = assets.where((e) => !_leftOut.contains(e.id)).length;
    return Column(
      spacing: 12,
      children: [
        const Text(
          "copies what you kept to your camera folder, so your backup gets it",
          textAlign: TextAlign.center,
        ).bodySmall(fontSize: 10, opacity: 0.75),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: assets.length,
            itemBuilder: (context, index) => _buildTile(assets[index]),
          ),
        ),
        Text(
          _losesLocation
              ? "ruko can't read locations, so the copies won't have gps"
              : "tap to leave one out",
          textAlign: TextAlign.center,
        ).bodySmall(fontSize: 8, opacity: 0.75),
        StyledButton.filled(
          title: _saving
              ? "$count left"
              : count == 0
              ? "copy none"
              : _losesLocation
              ? "copy $count without gps"
              : "copy $count to camera",
          fullWidth: true,
          isLoading: _saving,
          onPressed: () => _save(assets),
        ),
      ],
    ).p(all: 12);
  }

  Widget _buildTile(AssetEntity asset) {
    final leftOut = _leftOut.contains(asset.id);
    return GestureDetector(
      key: ValueKey(asset.id),
      onTap: _saving ? null : () => _toggle(asset.id),
      child: Opacity(
        opacity: leftOut ? 0.3 : 1,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AssetEntityImage(
                asset,
                isOriginal: false,
                thumbnailSize: const ThumbnailSize.square(300),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Pixel.image),
              ),
              if (asset.type == AssetType.video)
                const Center(child: Icon(Pixel.play, size: 24)),
            ],
          ),
        ),
      ),
    );
  }
}
