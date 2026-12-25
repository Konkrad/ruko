import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/core/widgets/common/widgets/text_swapper.dart';

/// Shows how many items are in the trash on top of [child].
class TrashBadge extends StatelessWidget {
  const TrashBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final count = context.select((TrashCubit cubit) => cubit.state.count);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -6,
          top: -6,
          child:
              IgnorePointer(
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        border: Border.all(color: Colors.white, width: 1),
                      ),
                      child: Row(
                        children: [
                          for (final char in "$count".padLeft(2, '0').split(''))
                            TextSwapper(char, style: TextStyle(fontSize: 8)),
                        ],
                      ),
                    ),
                  )
                  .animate(target: count > 0 ? 1 : 0)
                  .moveY(curve: Curves.fastOutSlowIn, begin: -20, end: 0)
                  .fadeIn(curve: Curves.fastOutSlowIn),
        ),
      ],
    );
  }
}
