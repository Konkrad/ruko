import 'dart:async';

import 'package:appinio_swiper/appinio_swiper.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/widgets/asset_entity_image.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/custom_controller.dart';
import 'package:ruko/app/gallery/ui/widgets/trash_badge.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/limiters/throttler.dart';
import 'package:ruko/core/theme/button.dart';

class AssetSwiper extends StatefulWidget {
  const AssetSwiper({
    super.key,
    required this.assets,
    this.paginate = true,
  });

  final bool paginate;
  final List<AssetEntity> assets;

  @override
  State<AssetSwiper> createState() => _AssetSwiperState();
}

class _AssetSwiperState extends State<AssetSwiper> {
  final controller = CustomSwiperController();
  final throttler = Throttler(225.ms);
  late final StreamSubscription<Set<String>> _deletions;

  int? get cardIndex => controller.cardIndex;

  @override
  void initState() {
    super.initState();
    _deletions = context.read<TrashCubit>().deletions.listen(_onDeleted);
  }

  @override
  void dispose() {
    _deletions.cancel();
    super.dispose();
  }

  /// The paginator drops deleted cards, so stay on the same card.
  void _onDeleted(Set<String> ids) {
    final index = cardIndex;
    if (index == null) return;
    final removed = widget.assets
        .take(index)
        .where((e) => ids.contains(e.id))
        .length;
    controller.setCardIndex(index - removed);
  }

  void _onSwipeEnd(int nextIndex, SwiperActivity activity) {
    if (widget.paginate) {
      context.read<AssetsPaginatorCubit>().indexChanged(nextIndex);
    }
    final trash = context.read<TrashCubit>();
    // Not using the previous index, it's outdated when swiping quickly.
    final swiped = switch (activity) {
      Swipe() => widget.assets.elementAtOrNull(nextIndex - 1),
      Unswipe() => widget.assets.elementAtOrNull(nextIndex),
      _ => null,
    };
    if (swiped == null) return;
    if (activity is Swipe && activity.direction == AxisDirection.left) {
      trash.add(swiped);
    } else {
      trash.restore(swiped.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            Column(
              spacing: 24,
              children: [
                Flexible(
                  child:
                      AppinioSwiper(
                        controller: controller,
                        swipeOptions: SwipeOptions.symmetric(
                          horizontal: true,
                          vertical: false,
                        ),
                        loop: false,
                        duration: 175.ms,
                        onSwipeEnd: (_, nextIndex, activity) =>
                            _onSwipeEnd(nextIndex, activity),
                        backgroundCardCount: 4,
                        backgroundCardOffset: Offset(25, 25),
                        cardBuilder: (BuildContext context, int index) {
                          final asset =
                              widget.assets[index % widget.assets.length];

                          return ImageItemWidget(
                            key: ValueKey(asset.id),
                            entity: asset,
                            index: index,
                            option: ThumbnailOption.ios(
                              size: ThumbnailSize(720, 1560),
                            ),
                            controller: controller,
                          );
                        },
                        cardCount: widget.assets.length,
                      ).animate().fadeIn(
                        curve: Curves.fastOutSlowIn,
                        duration: 850.ms,
                      ),
                ),
                Row(
                  spacing: 24,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: GestureDetector(
                        onLongPress: () {
                          HapticFeedback.lightImpact();
                          context.router.push(const TrashRoute());
                        },
                        child: TrashBadge(
                          child: StyledButton.filled(
                            title: "delete",
                            fullWidth: true,
                            onPressed: () {
                              final index = cardIndex;
                              if (index == null ||
                                  index >= widget.assets.length) {
                                return;
                              }
                              controller.swipeLeft();
                            },
                          ),
                        ),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.white,
                            offset: Offset(3, 3),
                          ),
                        ],
                      ),
                      child: IconButton(
                        icon: const Icon(
                          Pixel.cornerdownright,
                          color: Colors.white,
                        ),
                        onPressed: () {
                          throttler.run(() async {
                            HapticFeedback.selectionClick();
                            if (cardIndex == null) return;
                            if (cardIndex! == 0) return;
                            await controller.unswipe();
                          });
                        },
                      ),
                    ),
                    Flexible(
                      child: StyledButton.filled(
                        title: "keep",
                        fullWidth: true,
                        onPressed: () async {
                          throttler.run(() {
                            if (controller.cardIndex == null) {
                              return;
                            }
                            if (controller.cardIndex! >= widget.assets.length) {
                              return;
                            }
                            controller.swipeRight();
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ).fallback(const SizedBox.shrink(), when: widget.assets.isEmpty),
      ),
    );
  }
}
