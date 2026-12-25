part of 'places_cubit.dart';

@freezed
class PlacesState with _$PlacesState {
  const factory PlacesState({
    @Default(TaskStatus.initial) TaskStatus status,

    /// Whether the user didn't allow access to the location of photos.
    @Default(false) bool denied,

    /// How many photos were checked for a location, out of [total].
    @Default(0) int checked,
    @Default(0) int total,

    /// The places with most photos first.
    @Default([]) List<Place> places,
  }) = _PlacesState;
}

/// The photos that were taken in or around a town.
class Place {
  const Place({required this.town, required this.near, required this.assets});

  final Town town;

  /// Whether all photos were taken well outside of the town.
  final bool near;
  final List<AssetEntity> assets;

  String get name => near ? 'near ${town.name}' : town.name;
}
