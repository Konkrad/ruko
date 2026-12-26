import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/categories/albums_page.dart';
import 'package:ruko/app/gallery/ui/generic_swiper_page.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/swiper.dart';
import 'package:ruko/app/gallery/utils/filter_options.dart';
import 'package:ruko/core/router/router.dart';
import 'package:ruko/core/theme/theme_data.dart';

import 'fake_library.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HydratedBloc.storage = MemoryStorage());

  List<String> ids(int from, int to) => [
    for (var i = from; i < to; i++) '$i',
  ];

  test('lists the camera first, even if its newest photos are gone', () async {
    final library = FakeLibrary(200)
      ..albums.addAll({
        'Download': ids(120, 125),
        'WhatsApp Images': ids(125, 200),
        'Camera': ids(0, 20),
        'Broken': ids(20, 22),
      })
      ..missing.addAll([...ids(0, 6), ...ids(20, 22)]);
    final cubit = AlbumsCubit();
    await cubit.loadAlbums();
    expect(cubit.state.albums.map((e) => e.name), [
      'all',
      'Camera',
      'WhatsApp Images',
      'Download',
      'Broken',
    ]);
    expect(cubit.state.camera!.previewAssets.first.id, '6');
    expect(library.missing, isNotEmpty);
    await cubit.close();
  });

  test('keeps going after photos that are gone', () async {
    final library = FakeLibrary(30)..missing.addAll(['2', ...ids(10, 20)]);
    final cubit = AssetsPaginatorCubit(
      library.path,
      trash: TrashCubit(),
      pageSize: 10,
    );
    for (var i = 0; i < 4; i++) {
      await cubit.loadNextPage();
    }
    expect(cubit.state.assets, hasLength(19));
    expect(cubit.state.assets.last.id, '29');
    await cubit.close();
  });

  testWidgets('opens the camera folder from the menu', (tester) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FakeLibrary(30)
      ..albums['Camera'] = ids(15, 22)
      ..folders['15'] = 'DCIM/Camera/';
    final router = AppRouter();
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp.router(
          theme: theme(context),
          routerConfig: router.config(),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byIcon(Pixel.folder));
    await settle(tester);
    expect(find.text('7 left'), findsOneWidget);
    expect(find.text('30 left'), findsNWidgets(2), reason: 'shuffled, oldest');
    await tester.tap(find.text('camera'));
    await settle(tester);
    expect(find.text('7 of 7 left'), findsOneWidget);
    expect(find.text('camera'), findsOneWidget, reason: 'on the card');
    final deck = find.descendant(
      of: find.byType(GenericSwiperPage),
      matching: find.byType(AssetSwiper),
    );
    expect(
      tester.widget<AssetSwiper>(deck).cards.map((e) => e.single.id),
      ids(15, 22),
    );
  });

  testWidgets('separates what was received and sent over WhatsApp', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FilterOptions.sortsByTaken = true;
    addTearDown(() => FilterOptions.sortsByTaken = false);
    const media = 'Android/media/com.whatsapp/WhatsApp/Media';
    FakeLibrary(30).folders.addAll({
      '20': '$media/WhatsApp Images/',
      '21': '$media/WhatsApp Video/',
      '22': '$media/WhatsApp Images/',
      '23': '$media/WhatsApp Images/Sent/',
      '24': '$media/WhatsApp Video/Sent/',
    });
    final router = AppRouter();
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp.router(
          theme: theme(context),
          routerConfig: router.config(),
        ),
      ),
    );
    Future<void> open(String mode, List<String> ids) async {
      expect(find.text('${ids.length} left'), findsOneWidget);
      expect(find.text('30 left'), findsNWidgets(2));
      await tester.tap(find.text(mode));
      await settle(tester);
      final deck = find.descendant(
        of: find.byType(GenericSwiperPage),
        matching: find.byType(AssetSwiper),
      );
      expect(
        tester.widget<AssetSwiper>(deck).cards.map((e) => e.single.id),
        ids,
      );
      expect(find.text(mode), findsWidgets, reason: 'on the cards');
      expect(
        find.text('${ids.length} of ${ids.length} left'),
        findsOneWidget,
      );
    }

    await settle(tester);
    await tester.tap(find.byIcon(Pixel.folder));
    await settle(tester);
    await open('whatsapp received', ['20', '21', '22']);
    // Closing the deck leads back to the menu.
    await tester.tap(find.byIcon(Pixel.close));
    await settle(tester);
    await open('whatsapp sent', ['23', '24']);
  });

  testWidgets('tells how much is left in each album', (tester) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final library = FakeLibrary(30)
      ..albums.addAll({'Camera': ids(5, 12), 'Download': ids(0, 3)});
    final trash = TrashCubit()..add(library.asset('5'));
    final kept = KeptCubit()
      ..keep([
        for (final id in ['0', '1', '2', '6']) library.asset(id),
      ]);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: trash),
          BlocProvider.value(value: kept),
          BlocProvider(create: (_) => CountsCubit(trash: trash)),
          BlocProvider(
            create: (_) => AlbumsCubit()..loadAlbums(),
            lazy: false,
          ),
        ],
        child: Builder(
          builder: (context) => MaterialApp(
            home: Navigator(
              key: const ValueKey('nav'),
              onGenerateRoute: (_) => MaterialPageRoute(
                builder: (_) => const Scaffold(),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    tester
        .state<NavigatorState>(find.byKey(const ValueKey('nav')))
        .push(
          MaterialPageRoute<void>(builder: (_) => const AlbumsPage()),
        );
    await settle(tester);
    expect(find.text('25 left'), findsOneWidget);
    expect(find.text('5 left'), findsOneWidget);
    expect(find.text('done'), findsOneWidget);
    expect(find.text('7 in total'), findsOneWidget);

    // Emptying the trash doesn't bring its photos back into the numbers.
    await tester.runAsync(trash.empty);
    await settle(tester);
    expect(find.text('5 left'), findsOneWidget);
  });
}
