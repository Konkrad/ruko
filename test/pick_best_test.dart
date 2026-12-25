import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/pick_best_page.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/swiper.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/theme_data.dart';

import 'fake_library.dart';

/// A bright ball in front of a wall, seen from slightly different spots. The
/// fine stripes only disappear if all pixels are looked at.
Future<Uint8List> picture(Offset ball, {double moved = 0}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(4)
    ..drawColor(const Color(0xFF203040), BlendMode.src)
    ..translate(moved, moved / 2)
    ..drawRect(
      const Rect.fromLTWH(-10, 48, 84, 30),
      Paint()..color = const Color(0xFF806040),
    )
    ..drawCircle(ball, 14, Paint()..color = const Color(0xFFFFFFFF));
  for (var x = -10.0; x < 74; x += 0.7) {
    canvas.drawRect(
      Rect.fromLTWH(x, -10, 0.35, 84),
      Paint()..color = const Color(0xB0000000),
    );
  }
  final image = await recorder.endRecording().toImage(256, 256);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Photos 1 to 3 are similar, 0 and 4 aren't, and 5 looks the same as 4 but
/// was taken much later.
Future<FakeLibrary> library() async {
  final library = FakeLibrary(6);
  library.createdAt.addAll({
    '0': 1000,
    '1': 1010,
    '2': 1012,
    '3': 1015,
    '4': 1030,
    '5': 9000,
  });
  library.pictures.addAll({
    '0': await picture(const Offset(12, 40)),
    '1': await picture(const Offset(32, 20)),
    '2': await picture(const Offset(32, 20), moved: 3),
    '3': await picture(const Offset(33, 21), moved: -2),
    '4': await picture(const Offset(54, 50)),
    '5': await picture(const Offset(54, 50)),
  });
  return library;
}

class _Router extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(page: GenericSwiperRoute.page, initial: true),
    AutoRoute(page: PickBestRoute.page),
  ];
}

Finder button(String title) => find.widgetWithText(StyledButton, title);

/// Pictures are decoded in real time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => HydratedBloc.storage = MemoryStorage());

  List<List<String>> ids(List<List<AssetEntity>> cards) => [
    for (final card in cards) [for (final asset in card) asset.id],
  ];

  testWidgets('stacks similar photos, also across pages', (tester) async {
    await tester.runAsync(() async {
      final photos = await library();
      for (final pageSize in [1, 2, 3, 6, 50]) {
        final cubit = AssetsPaginatorCubit(
          photos.path,
          trash: TrashCubit(),
          pageSize: pageSize,
          stack: true,
        );
        for (var i = 0; i < 10; i++) {
          await cubit.loadNextPage();
        }
        expect(ids(cubit.state.cards), [
          ['0'],
          ['1', '2', '3'],
          ['4'],
          ['5'],
        ], reason: 'page size $pageSize');

        // The rest of a stack doesn't join the card before it.
        cubit.removeAssets({'1'});
        expect(ids(cubit.state.cards).take(2), [
          ['0'],
          ['2', '3'],
        ]);
        await cubit.close();
      }
    });
  });

  testWidgets('keeps loading when swiping faster than it compares', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final photos = await library();
      final cubit = AssetsPaginatorCubit(
        photos.path,
        trash: TrashCubit(),
        pageSize: 2,
        stack: true,
      );
      final loading = cubit.loadNextPage();
      cubit.indexChanged(6);
      await loading;
      expect(cubit.state.assets, hasLength(6));
      await cubit.close();
    });
  });

  testWidgets('picks the best, and undo brings all back', (tester) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final photos = (await tester.runAsync(library))!;
    final trash = TrashCubit();
    final router = _Router();
    await tester.pumpWidget(
      BlocProvider.value(
        value: trash,
        child: Builder(
          builder: (context) => MaterialApp.router(
            theme: theme(context),
            builder: (_, child) => HeroControllerScope.none(child: child!),
            routerConfig: router.config(
              deepLinkBuilder: (_) =>
                  DeepLink([GenericSwiperRoute(path: photos.path)]),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    int top() =>
        (tester.state(find.byType(AssetSwiper)) as dynamic).cardIndex as int;

    await tester.drag(find.byKey(const ValueKey('0')), const Offset(300, 0));
    await settle(tester);
    expect(top(), 1);
    expect(find.text('3 similar'), findsOneWidget);

    Future<void> pick() async {
      await tester.tap(find.text('3 similar'), warnIfMissed: false);
      await settle(tester);
      expect(find.byType(PickBestPage), findsOneWidget);
    }

    // Closing without a choice changes nothing.
    await pick();
    await tester.tap(find.byIcon(Pixel.close).last);
    await settle(tester);
    expect(top(), 1);
    expect(trash.state.count, 0);

    await pick();
    expect(button('pick at least one'), findsOneWidget);
    // Flicking shows the next one.
    await tester.fling(
      find.byType(InteractiveViewer),
      const Offset(-200, 0),
      1000,
    );
    await settle(tester);
    await tester.tap(button('keep this one'));
    await settle(tester);
    expect(button('keeping this one'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('3')).last);
    await settle(tester);
    expect(button('keep this one'), findsOneWidget);
    await tester.tap(button('keep 1, trash 2'));
    await settle(tester);
    expect(find.byType(PickBestPage), findsNothing);
    expect(trash.state.items.keys, ['1', '3']);
    expect(top(), 2);

    await tester.tap(find.byIcon(Pixel.cornerdownright));
    await settle(tester);
    expect(top(), 1);
    expect(trash.state.count, 0);

    // Swiping applies to the whole stack.
    await tester.tap(button('delete'));
    await settle(tester);
    expect(trash.state.items.keys, ['1', '2', '3']);

    // The swiper's debouncer runs on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await settle(tester);
  });
}
