import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/categories/months_page.dart';
import 'package:ruko/app/gallery/ui/widgets/photos_card.dart';
import 'package:ruko/app/gallery/ui/generic_swiper_page.dart';
import 'package:ruko/app/gallery/ui/copy_to_camera_page.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/theme_data.dart';

import 'fake_library.dart';

const _whatsApp = 'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/';

/// The user declines access to locations.
class _NoLocations extends PhotoLocations {
  @override
  Future<bool> prepare() async => false;
}

Finder button(String title) => find.widgetWithText(StyledButton, title);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HydratedBloc.storage = MemoryStorage());

  Future<List<String>> deck(FakeLibrary library, KeptCubit kept) async {
    final cubit = AssetsPaginatorCubit(
      library.path,
      trash: TrashCubit(),
      kept: kept,
      pageSize: 2,
      stack: true,
    );
    while (!cubit.state.isDone) {
      await cubit.loadNextPage();
    }
    await cubit.close();
    return [for (final asset in cubit.state.assets) asset.id];
  }

  test('skips kept photos, also after a restart', () async {
    final library = FakeLibrary(7);
    final kept = KeptCubit()
      ..keep([for (final id in '01235'.split('')) library.asset(id)]);
    expect(await deck(library, kept), ['4', '6']);

    // Another photo that got the id of a kept one.
    library.createdAt['1'] = 5000;
    final restarted = KeptCubit();
    expect(await deck(library, restarted), ['1', '4', '6']);
    restarted.forget([library.asset('2')]);
    expect(await deck(library, KeptCubit()), ['1', '2', '4', '6']);
    restarted.forgetAll();
    expect(await deck(library, KeptCubit()), hasLength(7));
  });

  test('drops what was kept in another deck, but only ahead', () async {
    final library = FakeLibrary(6);
    final kept = KeptCubit();
    final cubit = AssetsPaginatorCubit(
      library.path,
      trash: TrashCubit(),
      kept: kept,
    );
    await cubit.loadNextPage();
    cubit.indexChanged(2);
    kept.keep([library.asset('1'), library.asset('3')]);
    await pumpEventQueue();
    expect(cubit.state.assets.map((e) => e.id), ['0', '1', '2', '4', '5']);
    expect(cubit.keptAssets.map((e) => e.id), unorderedEquals(['1', '3']));
    await cubit.close();
  });

  testWidgets('remembers swipes, and can go again', (tester) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final library = FakeLibrary(4);
    final trash = TrashCubit();
    final kept = KeptCubit()..keep([library.asset('0')]);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: trash),
          BlocProvider.value(value: kept),
          BlocProvider(create: (_) => CountsCubit(trash: trash)),
        ],
        child: Builder(
          builder: (context) => MaterialApp(
            theme: theme(context),
            home: GenericSwiperPage(path: library.path),
          ),
        ),
      ),
    );
    await settle(tester);
    // The buttons are throttled on the real clock.
    Future<void> tap(Finder finder) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.tap(finder);
      await settle(tester);
    }

    Set<String> keptIds() => {
      for (final key in kept.state.kept) key.split('@').first,
    };

    expect(find.text('3 of 4 left'), findsOneWidget);
    await tap(button('keep'));
    expect(keptIds(), {'0', '1'});
    expect(find.text('2 of 4 left'), findsOneWidget);
    await tap(find.byIcon(Pixel.cornerdownright));
    expect(keptIds(), {'0'});
    await tap(button('keep'));
    await tap(button('delete'));
    expect(find.text('all done!'), findsNothing);
    await tap(button('keep'));
    expect(keptIds(), {'0', '1', '3'});
    expect(trash.state.items.keys, ['2']);

    expect(find.text('all done!'), findsOneWidget);
    expect(find.text('all 4 done'), findsOneWidget);
    await tap(button('go again'));
    expect(find.text('3 of 4 left'), findsOneWidget);
    expect(find.text('all done!'), findsNothing);
    expect(keptIds(), isEmpty);
    // All but the one in the trash, from the first.
    for (final left in [2, 1, 0]) {
      await tap(button('keep'));
      expect(
        find.text('all done!'),
        left == 0 ? findsOneWidget : findsNothing,
      );
    }
    expect(keptIds(), {'0', '1', '3'});

    // The swiper's debouncer runs on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await settle(tester);
  });

  testWidgets('months: only counts what is undecided', (tester) async {
    final library = FakeLibrary(3);
    final kept = KeptCubit()..keep([library.asset('0')]);
    Future<void> show() async {
      await tester.pumpWidget(
        MultiBlocProvider(
          key: UniqueKey(),
          providers: [
            BlocProvider(create: (_) => TrashCubit()),
            BlocProvider.value(value: kept),
            BlocProvider(create: (_) => AlbumsCubit()..loadAlbums()),
          ],
          child: const MaterialApp(home: MonthsPage()),
        ),
      );
      await settle(tester);
    }

    await show();
    expect(tester.widget<PhotosCard>(find.byType(PhotosCard)).length, 2);
    kept.keep([library.asset('1'), library.asset('2')]);
    await show();
    expect(find.byType(PhotosCard), findsNothing);
    expect(find.text('all done!'), findsOneWidget);
  });

  testWidgets('offers to copy what was kept at the end of a deck', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final library = FakeLibrary(4)
      ..folders.addAll({
        '0': _whatsApp,
        '1': 'Pictures/Archive/',
        '2': 'Pictures/Archive/',
        '3': 'DCIM/Camera/',
      });
    final trash = TrashCubit();
    final kept = KeptCubit();
    Future<void> show() async {
      await tester.pumpWidget(
        MultiBlocProvider(
          key: UniqueKey(),
          providers: [
            BlocProvider.value(value: trash),
            BlocProvider.value(value: kept),
            BlocProvider(create: (_) => CountsCubit(trash: trash)),
          ],
          child: MaterialApp(home: GenericSwiperPage(path: library.path)),
        ),
      );
      await settle(tester);
    }

    // All that was kept is in there already.
    trash.addAll([for (final id in '012'.split('')) library.asset(id)]);
    kept.keep([library.asset('3')]);
    await show();
    expect(find.text('all done!'), findsOneWidget);
    expect(find.textContaining('to camera'), findsNothing);

    trash.restore({'0', '1'});
    kept.keep([library.asset('0'), library.asset('1')]);
    await show();
    expect(button('copy 2 to camera'), findsOneWidget);
    // Not the ones that were copied before.
    kept.settle([library.asset('0')]);
    await show();
    expect(button('copy 1 to camera'), findsOneWidget);
  });

  testWidgets('never loses the location without telling', (tester) async {
    final library = FakeLibrary(2)
      ..folders.addAll({'0': _whatsApp, '1': 'Pictures/Archive/'});
    registerLocations(_NoLocations());
    final copied = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('camera_copier'),
      (call) async {
        copied.add(call.arguments as Map);
        return 'copy';
      },
    );
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => KeptCubit(),
        child: MaterialApp(
          home: CopyToCameraPage(
            assets: [library.asset('0'), library.asset('1')],
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(button('copy 2 to camera'));
    await settle(tester);
    expect(copied, isEmpty);
    await tester.tap(button('copy 2 without gps'));
    await settle(tester);
    expect(copied.map((e) => e['withLocation']), [false, true]);
    expect(find.text('nothing left to copy'), findsOneWidget);
  });

  testWidgets('copies kept WhatsApp photos to the camera folder', (
    tester,
  ) async {
    final library = FakeLibrary(6)
      ..folders.addAll({
        '0': 'DCIM/Camera/',
        for (final id in ['1', '2', '3', '4']) id: _whatsApp,
        '5': '${_whatsApp}Sent/',
      });
    final copied = <String>[];
    var broken = '3';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('camera_copier'),
      (call) async {
        final id = call.arguments['id'] as String;
        if (id == broken) throw PlatformException(code: 'camera_copier');
        copied.add(id);
        library.createdAt['copy$id'] = library.createdAt[id]!;
        library.folders['copy$id'] = 'DCIM/Camera/';
        return 'copy$id';
      },
    );
    final all = [for (var i = 0; i < 6; i++) library.asset('$i')];
    final kept = KeptCubit()..keep(all);
    expect(kept.state.unsaved.keys, ['1', '2', '3', '4']);
    kept.forget([all[4]]);
    expect(kept.state.unsaved.keys, ['1', '2', '3']);

    await tester.pumpWidget(
      BlocProvider.value(
        value: kept,
        child: const MaterialApp(home: CopyToCameraPage()),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('2')));
    await tester.pump();
    await tester.tap(button('copy 2 to camera'));
    await settle(tester);
    expect(copied, ['1']);
    expect(kept.state.unsaved.keys, ['3']);
    expect(find.textContaining("couldn't copy 1"), findsOneWidget);

    broken = '';
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await tester.tap(button('copy 1 to camera'));
    await settle(tester);
    expect(copied, ['1', '3']);
    expect(find.text('nothing left to copy'), findsOneWidget);
    expect(kept.state.contains(library.asset('copy1')), isTrue);

    // Keeping them again doesn't copy them again.
    kept
      ..forgetAll()
      ..keep(all.take(4));
    expect(kept.state.unsaved, isEmpty);
    expect(KeptCubit().state.settled, hasLength(3));
  });
}
