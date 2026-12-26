import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/generic_swiper_page.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/theme_data.dart';

import 'fake_library.dart';

int _photos = 0;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HydratedBloc.storage = MemoryStorage());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<TrashCubit> open(
    WidgetTester tester,
    Future<Object?> Function(MethodCall call)? preview,
  ) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('photo_preview'),
      preview,
    );
    // The image provider remembers photos across tests.
    final id = 'broken ${_photos++}';
    final library = FakeLibrary(0)
      ..createdAt[id] = 1000
      ..failPictures = true;
    final trash = TrashCubit();
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: trash),
          BlocProvider(create: (_) => KeptCubit()),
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
    return trash;
  }

  testWidgets('loads a photo in another way', (tester) async {
    await open(tester, (call) async => pixel);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.byWidgetPredicate((e) => e is Image && e.image is MemoryImage),
      findsOneWidget,
    );
  });

  testWidgets('tells what is wrong, and can still be swiped', (tester) async {
    final trash = await open(
      tester,
      (call) async => throw PlatformException(
        code: 'photo_preview',
        message: 'DecodeException: Input was incomplete',
        details: {'name': 'IMG_1.jpg', 'size': 0, 'free': 1 << 40},
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('the file is empty'), findsOneWidget);
    expect(find.text('IMG_1.jpg'), findsOneWidget);

    await tester.tap(find.widgetWithText(StyledButton, 'delete'));
    await settle(tester);
    expect(trash.state.count, 1);
    // The swiper's debouncer runs on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await settle(tester);
  });

  testWidgets('never spins forever', (tester) async {
    await open(tester, null);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("can't open this one"), findsOneWidget);
  });
}
