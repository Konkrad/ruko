part of 'kept_cubit.dart';

@immutable
class KeptState {
  const KeptState({
    this.kept = const {},
    this.unsaved = const {},
    this.settled = const {},
  });

  /// See [keyOf].
  final Set<String> kept;

  /// Kept WhatsApp media that isn't in the camera folder yet: asset id ->
  /// creation timestamp.
  final Map<String, int?> unsaved;

  /// WhatsApp media that was copied to the camera folder, or left out.
  final Set<String> settled;

  /// Android can reuse media ids. The timestamp makes sure we never skip a
  /// different photo than the one that was kept.
  static String keyOf(AssetEntity asset) =>
      '${asset.id}@${asset.createDateSecond}';

  bool contains(AssetEntity asset) => kept.contains(keyOf(asset));

  KeptState copyWith({
    Set<String>? kept,
    Map<String, int?>? unsaved,
    Set<String>? settled,
  }) => KeptState(
    kept: kept ?? this.kept,
    unsaved: unsaved ?? this.unsaved,
    settled: settled ?? this.settled,
  );
}
