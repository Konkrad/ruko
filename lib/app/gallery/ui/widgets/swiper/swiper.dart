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
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/widgets/asset_entity_image.dart';
import 'package:ruko/app/gallery/ui/widgets/deck_progress.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/custom_controller.dart';
import 'package:ruko/app/gallery/ui/widgets/trash_badge.dart';
import 'package:ruko/app/gallery/utils/camera_copier.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/limiters/throttler.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/text_extension.dart';
import 'package:ruko/core/paginator/paginator.dart';

class AssetSwiper extends StatefulWidget {
  const AssetSwiper({
    super.key,
    required this.cards,
  });

  /// Similar photos share a card.
  final List<List<AssetEntity>> cards;

  @override
  State<AssetSwiper> createState() => _AssetSwiperState();
}

class _AssetSwiperState extends State<AssetSwiper> {
  final controller = CustomSwiperController();
  final throttler = Throttler(225.ms);
  late final StreamSubscription<Set<String>> _deletions;

  /// First asset of a card -> the assets that were picked as the best.
  final Map<String, Set<String>> _picks = {};

  /// How many cards are gone. The controller can't be listened to for this, as
  /// it also notifies while building.
  int _swiped = 0;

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
    final removed = widget.cards
        .take(index)
        .where((card) => card.every((e) => ids.contains(e.id)))
        .length;
    setState(() => _swiped -= removed);
    controller.setCardIndex(index - removed);
  }

  void _onSwipeEnd(int nextIndex, SwiperActivity activity) {
    setState(() => _swiped = nextIndex);
    context.read<AssetsPaginatorCubit>().indexChanged(
      widget.cards.take(nextIndex).fold(0, (sum, card) => sum + card.length),
    );
    final trash = context.read<TrashCubit>();
    final kept = context.read<KeptCubit>();
    // Not using the previous index, it's outdated when swiping quickly.
    final swiped = switch (activity) {
      Swipe() => widget.cards.elementAtOrNull(nextIndex - 1),
      Unswipe() => widget.cards.elementAtOrNull(nextIndex),
      _ => null,
    };
    if (swiped == null) return;
    final picks = _picks.remove(swiped.first.id);
    if (activity is Swipe && activity.direction == AxisDirection.left) {
      kept.forget(swiped);
      trash.addAll(swiped);
    } else if (activity is Swipe && picks != null) {
      trash.restore({...picks});
      final rest = swiped.where((e) => !picks.contains(e.id));
      kept.forget(rest);
      trash.addAll(rest);
      kept.keep(swiped.where((e) => picks.contains(e.id)));
    } else {
      trash.restore({for (final asset in swiped) asset.id});
      activity is Swipe ? kept.keep(swiped) : kept.forget(swiped);
    }
  }

  Future<void> _pickBest(List<AssetEntity> card) async {
    HapticFeedback.selectionClick();
    final picks = await context.router.push<Set<String>>(
      PickBestRoute(assets: card),
    );
    if (!mounted || picks == null) return;
    _picks[card.first.id] = picks;
    controller.swipeRight();
  }

  Future<void> _startOver() async {
    HapticFeedback.selectionClick();
    final cubit = context.read<AssetsPaginatorCubit>();
    context.read<KeptCubit>().forget(cubit.keptAssets);
    cubit.clear();
    _swiped = 0;
    // Lets go of the old cards, so that the new ones start from the first.
    await WidgetsBinding.instance.endOfFrame;
    if (!cubit.isClosed) await cubit.loadNextPage();
  }

  Widget _buildDone(AssetsPaginatorState state) {
    if (state.status == PaginatorStatus.error) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 24,
          children: [
            const Text("couldn't load the photos").bodySmall(),
            StyledButton.filled(
              title: "try again",
              onPressed: context.read<AssetsPaginatorCubit>().loadNextPage,
            ),
          ],
        ),
      );
    }
    if (!state.isDone) {
      final paginator = context.read<AssetsPaginatorCubit>().paginator;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 24,
          children: [
            const CircularProgressIndicator(),
            if (paginator.checked > 0 && paginator.total != null)
              Text(
                "checked ${paginator.checked} of ${paginator.total}",
              ).bodySmall(fontSize: 10, opacity: 0.75),
          ],
        ),
      );
    }
    final keptAssets = context.read<AssetsPaginatorCubit>().keptAssets;
    final kept = keptAssets.length;
    final settled = context.watch<KeptCubit>().state.settled;
    final toCopy = keptAssets
        .where(
          (e) => canCopyToCamera(e) && !settled.contains(KeptState.keyOf(e)),
        )
        .toList();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 24,
        children: [
          const Text("all done!").bodySmall(),
          if (kept > 0) ...[
            Text(
              "you kept $kept here",
            ).bodySmall(fontSize: 10, opacity: 0.75),
            if (toCopy.isNotEmpty)
              StyledButton.filled(
                title: "copy ${toCopy.length} to camera",
                onPressed: () =>
                    context.router.push(CopyToCameraRoute(assets: toCopy)),
              ),
            StyledButton.filled(title: "go again", onPressed: _startOver),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AssetsPaginatorCubit>().state;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            Column(
              spacing: 24,
              children: [
                const DeckProgress(),
                Flexible(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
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
                          final card =
                              widget.cards[index % widget.cards.length];
                          final asset = card.first;

                          return ImageItemWidget(
                            key: ValueKey(asset.id),
                            entity: asset,
                            index: index,
                            similar: card.length,
                            onPickBest: () => _pickBest(card),
                            option: ThumbnailOption.ios(
                              size: ThumbnailSize(720, 1560),
                            ),
                            controller: controller,
                          );
                        },
                        cardCount: widget.cards.length,
                      ).animate().fadeIn(
                        curve: Curves.fastOutSlowIn,
                        duration: 850.ms,
                      ),
                      if (_swiped >= widget.cards.length) _buildDone(state),
                    ],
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
                                  index >= widget.cards.length) {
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
                            if (controller.cardIndex! >= widget.cards.length) {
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
        ).fallback(_buildDone(state), when: widget.cards.isEmpty),
      ),
    );
  }
}
