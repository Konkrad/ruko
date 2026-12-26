import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/core/theme/text_extension.dart';

/// How much of the deck is left to go through.
class DeckProgress extends StatefulWidget {
  const DeckProgress({super.key});

  @override
  State<DeckProgress> createState() => _DeckProgressState();
}

class _DeckProgressState extends State<DeckProgress> {
  @override
  void initState() {
    super.initState();
    final deck = context.read<AssetsPaginatorCubit>();
    if (deck.source == null) _count(deck);
  }

  /// Goes through the whole library, so let the first photos load before.
  Future<void> _count(AssetsPaginatorCubit deck) async {
    bool isReady(AssetsPaginatorState state) =>
        state.isDone || state.assets.isNotEmpty;
    if (!isReady(deck.state)) {
      await deck.stream.firstWhere(isReady, orElse: () => deck.state);
    }
    if (mounted) await context.read<CountsCubit>().count(deck.path);
  }

  @override
  Widget build(BuildContext context) {
    final deck = context.read<AssetsPaginatorCubit>();
    final assets =
        deck.source?.map(CountsCubit.counted).toList() ??
        context.watch<CountsCubit>().of(deck.path);
    final kept = context.watch<KeptCubit>().state;
    final trash = context.watch<TrashCubit>().state;
    // Takes its space right away, so that the cards don't jump.
    return SizedBox(
      height: 20,
      child: assets == null || assets.isEmpty
          ? null
          : _buildProgress(
              CountsCubit.left(assets, kept, trash),
              assets.length,
            ),
    );
  }

  Widget _buildProgress(int left, int total) => Column(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        left == 0 ? "all $total done" : "$left of $total left",
      ).bodySmall(fontSize: 10),
      LinearProgressIndicator(
        value: 1 - left / total,
        minHeight: 4,
        color: Colors.white,
        backgroundColor: Colors.white24,
      ),
    ],
  );
}
