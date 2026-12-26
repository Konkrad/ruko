part of 'assets_paginator_cubit.dart';

@freezed
class AssetsPaginatorState with _$AssetsPaginatorState {
  const factory AssetsPaginatorState({
    @Default([]) List<AssetEntity> assets,

    /// Asset id -> stack, for photos taken together with the ones next to them.
    @Default({}) Map<String, String> stacks,
    @Default(PaginatorStatus.initial) PaginatorStatus status,
    int? currentPage,

    /// Whether there is nothing left to load.
    @Default(false) bool isDone,
  }) = _AssetsPaginatorState;
  const AssetsPaginatorState._();

  /// One card for each stack, and for each asset that isn't in one.
  List<List<AssetEntity>> get cards {
    final cards = <List<AssetEntity>>[];
    String? current;
    for (final asset in assets) {
      final stack = stacks[asset.id];
      if (stack != null && stack == current) {
        cards.last.add(asset);
      } else {
        cards.add([asset]);
      }
      current = stack;
    }
    return cards;
  }

  bool get reachedMax => status == PaginatorStatus.reachedMax;
}
