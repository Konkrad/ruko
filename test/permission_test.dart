import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:ruko/app/gallery/ui/home_page.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/swiper.dart';
import 'package:ruko/core/router/router.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/theme_data.dart';

import 'fake_library.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('sharing a few images works, and can be extended to all', (
    tester,
  ) async {
    HydratedBloc.storage = MemoryStorage();
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    // Buttons at the bottom of the screen, as on Android.
    tester.view.padding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.reset);
    final library = FakeLibrary(10)
      ..hasAccess = false
      ..limited = true;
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

    int cards() =>
        tester.widget<AssetSwiper>(find.byType(AssetSwiper)).cards.length;

    await tester.tap(find.text('give gallery access'));
    await settle(tester);
    expect(find.byType(HomePage), findsOneWidget);
    expect(cards(), 10);
    expect(find.text('allow all photos'), findsOneWidget);

    // The user allows all photos in the settings and comes back.
    library.limited = false;
    for (var i = 10; i < 30; i++) {
      library.createdAt['$i'] = 1000 + 100 * i;
    }
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
    expect(cards(), 30);
    expect(find.text('allow all photos'), findsNothing);
    expect(
      tester.getBottomLeft(find.widgetWithText(StyledButton, 'keep')).dy,
      lessThanOrEqualTo((2532 - 144) / 3),
    );
  });
}
