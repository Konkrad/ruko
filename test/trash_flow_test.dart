import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/generic_swiper_page.dart';
import 'package:ruko/app/gallery/ui/trash_page.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/swiper.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/theme_data.dart';

import 'fake_library.dart';

Finder button(String title) => find.widgetWithText(StyledButton, title);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<TrashCubit> pump(WidgetTester tester, Widget page) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final trash = TrashCubit();
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: trash),
        BlocProvider(create: (_) => KeptCubit()),
        BlocProvider(create: (_) => CountsCubit(trash: trash)),
      ],
      child: Builder(
        builder: (context) => MaterialApp(theme: theme(context), home: page),
      ),
    ),
  );
  await settle(tester);
  return trash;
}

void main() {
  setUp(() => HydratedBloc.storage = MemoryStorage());

  testWidgets('deck: swipe, undo and keep your place after emptying', (
    tester,
  ) async {
    final library = FakeLibrary(6);
    final trash = await pump(tester, GenericSwiperPage(path: library.path));
    Finder card(String id) => find.byKey(ValueKey(id));
    String top() {
      final swiper = tester.widget<AssetSwiper>(find.byType(AssetSwiper));
      final state = tester.state(find.byType(AssetSwiper)) as dynamic;
      return swiper.cards[state.cardIndex as int].first.id;
    }

    await tester.tap(button('delete'));
    await settle(tester);
    expect(trash.state.items.keys, ['0']);

    await tester.tap(find.byIcon(Pixel.cornerdownright));
    await settle(tester);
    expect(trash.state.count, 0);
    expect(top(), '0');

    await tester.drag(card('0'), const Offset(-300, 0));
    await settle(tester);
    await tester.drag(card('1'), const Offset(300, 0));
    await settle(tester);
    await tester.drag(card('2'), const Offset(-300, 0));
    await settle(tester);
    expect(trash.state.items.keys, ['0', '2']);
    expect(library.createdAt, hasLength(6), reason: 'nothing deleted yet');
    expect(top(), '3');

    await tester.runAsync(trash.empty);
    await settle(tester);
    expect(library.createdAt.keys, ['1', '3', '4', '5']);
    expect(top(), '3');

    // The swiper's debouncer runs on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await settle(tester);
  });

  testWidgets('trash page: tap restores, empty deletes the rest', (
    tester,
  ) async {
    final library = FakeLibrary(4);
    TrashCubit()
      ..add(library.asset('0'))
      ..add(library.asset('1'))
      ..add(library.asset('2'));
    final trash = await pump(tester, const TrashPage());

    await tester.tap(find.byKey(const ValueKey('1')));
    await settle(tester);
    expect(trash.state.items.keys, ['0', '2']);

    await tester.tap(button('empty'));
    await settle(tester);
    expect(library.createdAt.keys, ['1', '3']);
    expect(find.text('trash is empty'), findsOneWidget);
  });
}
