import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/camera_copier.dart';
import 'package:ruko/core/theme/text_extension.dart';

/// Name of the folder a photo is in, or who sent it. Only Android has these.
class FolderTag extends StatelessWidget {
  const FolderTag(this.asset, {super.key});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    final folder = isFromWhatsApp(asset)
        ? 'whatsapp received'
        : isSentOverWhatsApp(asset)
        ? 'whatsapp sent'
        : asset.relativePath
              ?.split('/')
              .lastWhere((e) => e.isNotEmpty, orElse: () => '');
    if (folder == null || folder.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.all(4),
        color: Colors.black,
        child: Text(
          folder.toLowerCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ).bodySmall(fontSize: 10),
      ),
    );
  }
}
