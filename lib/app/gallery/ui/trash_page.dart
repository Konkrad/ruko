import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/utils/system_trash.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/text_extension.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';

@RoutePage()
class TrashPage extends StatefulWidget {
  const TrashPage({super.key});

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  List<AssetEntity>? _assets;
  bool _recoverable = true;
  bool _emptying = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cubit = context.read<TrashCubit>();
    final recoverable = await hasSystemTrash();
    final assets = await cubit.loadAssets();
    if (!mounted) return;
    setState(() {
      _recoverable = recoverable;
      _assets = assets;
    });
  }

  Future<void> _empty() async {
    if (_emptying) return;
    // The system dialog does not say that this can't be undone, and Android 9
    // and older show no dialog at all.
    if (!_recoverable && !await _confirmPermanentDelete()) return;
    if (!mounted) return;

    setState(() => _emptying = true);
    final success = await context.read<TrashCubit>().empty();
    if (!mounted) return;
    setState(() => _emptying = false);
    if (!success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("couldn't empty the trash")),
      );
    }
  }

  Future<bool> _confirmPermanentDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("delete forever?").bodySmall(),
        content: const Text(
          "this phone has no trash of its own, so this can't be undone.",
        ).bodySmall(fontSize: 10),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text("cancel").bodySmall(fontSize: 10),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text("delete").bodySmall(
              fontSize: 10,
              color: Colors.red,
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final trash = context.watch<TrashCubit>().state;
    final assets = _assets?.where((e) => trash.contains(e.id)).toList();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: const CustomAppbar(title: "Trash"),
      body: SafeArea(
        child: switch (assets) {
          null => const Center(child: CircularProgressIndicator()),
          [] => Center(child: const Text("trash is empty").bodySmall()),
          _ => Column(
            children: [
              const Text(
                "tap to restore, hold to view",
              ).bodySmall(fontSize: 10, opacity: 0.75).p(all: 12),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: assets.length,
                  itemBuilder: (context, index) => _TrashTile(
                    key: ValueKey(assets[index].id),
                    asset: assets[index],
                  ),
                ),
              ),
              Text(
                _recoverable
                    ? "emptied items stay in your phone's trash for about 30 days"
                    : "emptied items are deleted forever",
                textAlign: TextAlign.center,
              ).bodySmall(fontSize: 8, opacity: 0.75).p(all: 12),
              Row(
                spacing: 24,
                children: [
                  Flexible(
                    child: StyledButton.filled(
                      title: "restore all",
                      fullWidth: true,
                      isDisabled: _emptying,
                      onPressed: context.read<TrashCubit>().restoreAll,
                    ),
                  ),
                  Flexible(
                    child: StyledButton.filled(
                      title: "empty",
                      fullWidth: true,
                      isLoading: _emptying,
                      onPressed: _empty,
                    ),
                  ),
                ],
              ).p(horizontal: 12, bottom: 12),
            ],
          ),
        },
      ),
    );
  }
}

class _TrashTile extends StatelessWidget {
  const _TrashTile({super.key, required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        context.read<TrashCubit>().restore({asset.id});
      },
      onLongPress: () {
        HapticFeedback.selectionClick();
        context.router.push(
          FSAssetRoute(
            entity: asset,
            option: ThumbnailOption(size: const ThumbnailSize(720, 1560)),
          ),
        );
      },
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
    );
  }
}
