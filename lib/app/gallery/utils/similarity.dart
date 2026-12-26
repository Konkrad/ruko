import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/towns.dart';

/// More can't be compared anyway. Files that were copied to the phone can all
/// have the same time, which would put thousands on one card.
const maxStackSize = 30;

/// Seconds between two photos of a stack.
const _maxGap = 60;

/// Generous, as phones are often off by this much indoors.
const _maxDistanceKm = 0.1;

/// Whether the photos were taken shortly after each other.
bool takenTogether(AssetEntity a, AssetEntity b) {
  final (first, second) = (a.createDateSecond ?? 0, b.createDateSecond ?? 0);
  return a.type == AssetType.image &&
      b.type == AssetType.image &&
      first > 0 &&
      second > 0 &&
      (first - second).abs() <= _maxGap;
}

/// Photos without a location only go by the time, as the phone may not have
/// found its position yet.
bool samePlace((double, double)? a, (double, double)? b) =>
    a == null ||
    b == null ||
    distanceKm(a.$1, a.$2, b.$1, b.$2) <= _maxDistanceKm;
