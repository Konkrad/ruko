import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/generic_swiper_page.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/swiper.dart';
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
    FakeLibrary(30).albums['Camera'] = ids(5, 12);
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
    await tester.tap(find.text('camera'));
    await settle(tester);
    final deck = find.descendant(
      of: find.byType(GenericSwiperPage),
      matching: find.byType(AssetSwiper),
    );
    expect(
      tester.widget<AssetSwiper>(deck).cards.map((e) => e.single.id),
      ids(5, 12),
    );
  });
}
