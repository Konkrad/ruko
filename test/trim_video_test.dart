import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/trim_video_page.dart';
import 'package:ruko/app/gallery/ui/widgets/swiper/swiper.dart';
import 'package:ruko/app/gallery/ui/widgets/trim_bar.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/theme_data.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_library.dart';

/// A ten second video that doesn't move on its own.
class FakePlayer extends VideoPlayerPlatform {
  final positions = <int, Duration>{};
  final playing = <int>{};
  int _nextId = 0;

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async {
    positions[_nextId] = Duration.zero;
    return _nextId++;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) =>
      create(options.dataSource);
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    // Without onCancel, cancelling never completes in the test's fake time.
    final events = StreamController<VideoEvent>(onCancel: () async {});
    events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 10),
        size: const Size(90, 160),
      ),
    );
    return events.stream;
  }

  @override
  Future<void> dispose(int playerId) async {
    positions.remove(playerId);
    playing.remove(playerId);
  }

  @override
  Future<void> play(int playerId) async => playing.add(playerId);
  @override
  Future<void> pause(int playerId) async => playing.remove(playerId);
  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      positions[playerId] = position;
  @override
  Future<Duration> getPosition(int playerId) async => positions[playerId]!;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Widget buildView(int playerId) => const ColoredBox(color: Colors.black);
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);
}

/// photo_manager only provides files on phones.
class _Video extends AssetEntity {
  const _Video(String id)
    : super(id: id, typeInt: 2, width: 90, height: 160, duration: 10);

  @override
  Future<File?> get file async => File('/video.mp4');
}

class _Router extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(page: GenericSwiperRoute.page, initial: true),
    AutoRoute(page: FSAssetRoute.page),
    AutoRoute(page: TrimVideoRoute.page),
  ];
}

Finder button(String title) => find.widgetWithText(StyledButton, title);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late FakePlayer player;
  late List<Map<Object?, Object?>> trims;
  var failTrim = false;

  setUp(() {
    HydratedBloc.storage = MemoryStorage();
    VideoPlayerPlatform.instance = player = FakePlayer();
    trims = [];
    failTrim = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('video_trimmer'), (
          call,
        ) async {
          if (call.method == 'frames') return List.filled(10, pixel);
          if (failTrim) throw PlatformException(code: 'video_trimmer');
          trims.add(call.arguments as Map);
          return 'new';
        });
  });

  /// Opens the first video of a deck full screen, then the trim page.
  Future<TrashCubit> openTrim(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final library = FakeLibrary(0);
    final trash = TrashCubit();
    final router = _Router();
    await tester.pumpWidget(
      BlocProvider.value(
        value: trash,
        child: Builder(
          builder: (context) => MaterialApp.router(
            theme: theme(context),
            // flutter_animate's adapters in the card assert that they aren't
            // built twice, which a hero flight does.
            builder: (_, child) => HeroControllerScope.none(child: child!),
            routerConfig: router.config(
              deepLinkBuilder: (_) => DeepLink([
                GenericSwiperRoute(
                  path: library.path,
                  initialAssets: const [_Video('0'), _Video('1'), _Video('2')],
                ),
              ]),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('0')));
    await settle(tester);
    await tester.tap(button('trim'));
    await settle(tester);
    expect(find.byType(TrimVideoPage), findsOneWidget);
    return trash;
  }

  String topCard(WidgetTester tester) {
    final finder = find.byType(AssetSwiper);
    final state = tester.state(finder) as dynamic;
    return tester
        .widget<AssetSwiper>(finder)
        .cards[state.cardIndex as int]
        .first
        .id;
  }

  Future<void> finish(WidgetTester tester) async {
    // The swiper's debouncer runs on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await settle(tester);
  }

  testWidgets('cuts both ends, trashes the original and moves on', (
    tester,
  ) async {
    final trash = await openTrim(tester);
    expect(player.positions, hasLength(1), reason: 'only the editor plays');
    expect(
      tester.widget<StyledButton>(find.byType(StyledButton).last).isDisabled,
      isTrue,
      reason: 'nothing cut off yet',
    );

    final bar = tester.getRect(find.byType(TrimBar));
    final second = (bar.width - 32) / 10;
    final left = await tester.startGesture(bar.centerLeft + const Offset(8, 0));
    await left.moveBy(const Offset(30, 0));
    await left.moveBy(Offset(2 * second - 30, 0));
    await tester.pump();
    expect(player.playing, isEmpty, reason: 'paused while dragging');
    expect(player.positions.values.single.inMilliseconds, closeTo(2000, 50));
    await left.up();
    await settle(tester);
    expect(player.playing, isNotEmpty);

    await tester.dragFrom(
      bar.centerRight - const Offset(8, 0),
      Offset(-3 * second, 0),
    );
    await settle(tester);
    expect(
      player.positions.values.single.inMilliseconds,
      closeTo(4000, 50),
      reason: 'plays the last seconds',
    );
    expect(player.playing, isNotEmpty);

    // They repeat until playback is restarted.
    Future<void> playToEnd() async {
      player.positions[player.positions.keys.single] = const Duration(
        milliseconds: 7100,
      );
      await settle(tester);
    }

    await playToEnd();
    expect(player.positions.values.single.inMilliseconds, closeTo(4000, 50));
    await tester.tapAt(tester.getCenter(find.byType(VideoPlayer)));
    await tester.pump();
    expect(player.playing, isEmpty);
    await tester.tapAt(tester.getCenter(find.byType(VideoPlayer)));
    await playToEnd();
    expect(player.positions.values.single.inMilliseconds, closeTo(2000, 50));

    await tester.tap(find.byTooltip('end earlier'));
    await settle(tester);
    expect(player.positions.values.single.inMilliseconds, closeTo(3800, 50));
    await tester.tap(find.byTooltip('end later'));

    await tester.tap(find.byTooltip('start later'));
    await settle(tester);
    await tester.tap(find.textContaining('save'));
    await settle(tester);

    expect(trims.single['id'], '0');
    expect(trims.single['startMs'], closeTo(2200, 50));
    expect(trims.single['endMs'], closeTo(7000, 50));
    expect(trash.state.items.keys, ['0']);
    expect(find.byType(TrimVideoPage), findsNothing);
    expect(topCard(tester), '1');
    await finish(tester);
  });

  testWidgets('the handles stay apart and inside the video', (tester) async {
    await openTrim(tester);
    final bar = tester.getRect(find.byType(TrimBar));
    await tester.dragFrom(
      bar.centerLeft + const Offset(8, 0),
      Offset(bar.width * 2, 0),
    );
    await settle(tester);
    expect(find.text('0:09.0'), findsOneWidget);
    expect(find.text('0:10.0'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('keeps the original if trimming fails', (tester) async {
    failTrim = true;
    final trash = await openTrim(tester);
    await tester.tap(find.byTooltip('start later'));
    await settle(tester);
    await tester.tap(find.textContaining('save'));
    await settle(tester);
    expect(find.text("couldn't trim the video"), findsOneWidget);
    expect(find.byType(TrimVideoPage), findsOneWidget);
    expect(trash.state.count, 0);
    await finish(tester);
  });
}
