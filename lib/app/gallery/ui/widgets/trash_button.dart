import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/ui/widgets/trash_badge.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/button.dart';

class TrashButton extends StatelessWidget {
  const TrashButton({super.key});

  @override
  Widget build(BuildContext context) {
    return TrashBadge(
      child: StyledButton.icon(
        icon: Pixel.trash,
        onPressed: () => context.router.push(const TrashRoute()),
      ),
    );
  }
}
