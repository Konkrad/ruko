import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/places_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';
import 'package:ruko/app/gallery/utils/towns.dart';
import 'package:ruko/core/enums/status.dart';

import 'fake_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HydratedBloc.storage = MemoryStorage());

  test('finds the closest town', () async {
    final towns = await Towns.load();
    (String, String) at(double latitude, double longitude) {
      final (town, _) = towns.nearest(latitude, longitude);
      return (town.name, town.country);
    }

    expect(at(52.50, 13.40), ('Berlin', 'Germany'));
    expect(at(52.40, 13.06), ('Potsdam', 'Germany'));
    expect(at(46.02, 7.75), ('Zermatt', 'Switzerland'));
    expect(at(40.68, -73.97), ('Brooklyn', 'United States'));
    expect(at(-54.8, -68.3), ('Ushuaia', 'Argentina'));

    // Across the date line, Fiji is closer than anything west of Samoa.
    expect(at(-16.8, -179.99).$2, 'Fiji');
    expect(towns.nearest(90, 0).$2, inInclusiveRange(500, 2000));
    expect(towns.nearest(-90, 0).$2, inInclusiveRange(3000, 4500));
  });

  test('groups photos by town and leaves out the trash', () async {
    final library = FakeLibrary(9)
      ..locations.addAll({
        '0': (46.02, 7.75),
        '1': (46.03, 7.74),
        '2': (52.40, 13.06),
        '3': (52.401, 13.059),
        '4': (52.402, 13.06),
        // A lone photo and two at sea.
        '5': (40.68, -73.97),
        '6': (45, -30),
        '7': (45.01, -30),
      });
    final trash = TrashCubit();
    final cubit = PlacesCubit(library.path, trash: trash);
    await cubit.load();
    expect(cubit.state.status, TaskStatus.success);
    List<(String, int)> places() => [
      for (final place in cubit.state.places) (place.name, place.assets.length),
    ];
    expect(places().take(2), [('Potsdam', 3), ('Zermatt', 2)]);
    expect(places(), hasLength(3));
    expect(places().last.$1, startsWith('near '));

    trash
      ..add(library.asset('2'))
      ..add(library.asset('0'));
    await pumpEventQueue();
    expect(places().first, ('Potsdam', 2));
    expect(places(), hasLength(2));

    await trash.empty();
    await pumpEventQueue();
    expect(places().first, ('Potsdam', 2), reason: 'deleted photos stay away');
    await cubit.close();
  });

  test('remembers locations until the photo changes', () async {
    AssetEntity photo(double latitude, int modified) => AssetEntity(
      id: '1',
      typeInt: AssetType.image.index,
      width: 1,
      height: 1,
      latitude: latitude,
      longitude: 5,
      modifiedDateSecond: modified,
    );

    final first = PhotoLocations();
    expect(await first.readFile(photo(10, 1)), (10.0, 5.0));
    await first.save();

    final second = PhotoLocations()..loadCache();
    expect(await second.readFile(photo(20, 1)), (10.0, 5.0));
    expect(await second.readFile(photo(20, 2)), (20.0, 5.0));
    await second.save(keep: {});
    final third = PhotoLocations()..loadCache();
    expect(await third.readFile(photo(30, 2)), (30.0, 5.0));
  });
}
