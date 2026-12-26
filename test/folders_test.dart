import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/asset_paths_cubit.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/hidden_folders_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/swiper.dart';
import 'package:ruko/app/gallery/utils/filter_options.dart';
import 'package:ruko/app/gallery/utils/folders.dart';
import 'package:ruko/core/router/router.dart';
import 'package:ruko/core/theme/theme_data.dart';

import 'fake_library.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    HydratedBloc.storage = MemoryStorage();
    FilterOptions.sortsByTaken = true;
  });
  tearDown(() => FilterOptions.sortsByTaken = false);

  test('arranges folders with the ones inside of them', () {
    final folders = arrangeFolders({
      'Pictures/Archive/2020/': 3,
      'DCIM/Camera/': 5,
      'Pictures/Archive/': 1,
      'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/': 4,
      'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Video/': 2,
    });
    expect(folders.map((e) => (e.depth, e.name, e.count)), [
      (0, 'Android/media/com.whatsapp/WhatsApp/Media', 6),
      (1, 'WhatsApp Images', 4),
      (1, 'WhatsApp Video', 2),
      (0, 'DCIM', 5),
      (1, 'Camera', 5),
      (0, 'Pictures', 4),
      (1, 'Archive', 4),
      (2, '2020', 3),
    ]);
    expect(folders.last.path, 'Pictures/Archive/2020/');
  });

  test('leaves out empty files', () async {
    final library = FakeLibrary(4)..empty.addAll(['1', '3']);
    final paths = AssetPathsCubit();
    await paths.loadPaths();
    final deck = AssetsPaginatorCubit(
      paths.state.defaultPath!,
      trash: TrashCubit(),
    );
    await deck.loadNextPage();
    expect(deck.state.assets.map((e) => e.id), hasLength(2));
    expect(
      library.empty.intersection({
        for (final asset in deck.state.assets) asset.id,
      }),
      isEmpty,
    );
    await deck.close();
    await paths.close();
  });

  testWidgets('hides a folder everywhere, with everything in it', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1170, 2800)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final library = FakeLibrary(9);
    void put(String album, String folder, List<String> ids) {
      library.albums[album] = ids;
      for (final id in ids) {
        library.folders[id] = folder;
      }
    }

    put('Camera', 'DCIM/Camera/', ['0', '1', '2']);
    put('Archive', "Pictures/Mum's archive/", ['3', '4']);
    put('2020', "Pictures/Mum's archive/2020/", ['5', '6', '7']);
    put('Pictures', 'Pictures/', ['8']);

    final router = AppRouter();
    await tester.pumpWidget(
      Builder(
        builder: (context) => MaterialApp.router(
          theme: theme(context),
          routerConfig: router.config(),
        ),
      ),
    );
    List<String> deck() => [
      for (final card
          in tester.widget<AssetSwiper>(find.byType(AssetSwiper)).cards)
        card.single.id,
    ];
    Future<void> toggleArchive() async {
      await tester.tap(find.byIcon(Pixel.folder));
      await settle(tester);
      await tester.tap(find.text('hide folders'));
      await settle(tester);
      await tester.tap(find.text("Mum's archive"));
      await settle(tester);
    }

    await settle(tester);
    expect(deck(), hasLength(9));

    await toggleArchive();
    // It and the one inside.
    expect(find.text('hidden'), findsNWidgets(2));
    await tester.tap(find.text('2020'));
    expect(HiddenFoldersCubit().state, {"Pictures/Mum's archive/"});
    await tester.tap(find.byIcon(Pixel.close));
    await settle(tester);
    expect(deck(), ['0', '1', '2', '8']);
    expect(find.text('4 of 4 left'), findsOneWidget);

    await tester.tap(find.byIcon(Pixel.folder));
    await settle(tester);
    expect(find.text('1 hidden'), findsOneWidget);
    await tester.tap(find.text('albums'));
    await settle(tester);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Archive'), findsNothing);
    expect(find.text('2020'), findsNothing);
    await tester.tap(find.byIcon(Pixel.close));
    await settle(tester);

    // Still listed, to get it back.
    await tester.tap(find.text('hide folders'));
    await settle(tester);
    await tester.tap(find.text("Mum's archive"));
    await settle(tester);
    expect(find.text('hidden'), findsNothing);
    await tester.tap(find.byIcon(Pixel.close));
    await settle(tester);
    expect(deck(), hasLength(9));
  });
}
