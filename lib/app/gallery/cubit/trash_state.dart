part of 'trash_cubit.dart';

@immutable
class TrashState {
  const TrashState([this.items = const {}]);

  /// Asset id -> creation timestamp, oldest addition first.
  ///
  /// Android can reuse media ids, for example after a backup is restored on
  /// another phone. The timestamp makes sure we never delete a different photo
  /// than the one that was swiped away.
  final Map<String, int?> items;

  int get count => items.length;
  bool contains(String id) => items.containsKey(id);
}
