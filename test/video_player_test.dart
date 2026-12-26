import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/ui/fs_asset_page.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_player.dart';

void main() {
  testWidgets('jumps, skips and fast forwards', (tester) async {
    final player = FakePlayer();
    VideoPlayerPlatform.instance = player;
    await tester.pumpWidget(
      const MaterialApp(
        home: FSAssetPage(
          entity: FakeVideo('0'),
          option: ThumbnailOption(size: ThumbnailSize.square(100)),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    int position() => player.positions.values.single.inMilliseconds;
    final bar = tester.getRect(find.byKey(const ValueKey('progress')));
    final width = bar.width - 32;
    Offset at(double fraction) =>
        bar.centerLeft + Offset(16 + width * fraction, 0);
    expect(player.playing, isNotEmpty);

    // Tapping the bar jumps and keeps playing.
    await tester.tapAt(at(0.4));
    await settle();
    expect(position(), closeTo(4000, 50));
    expect(player.playing, isNotEmpty);

    // Dragging it pauses until the finger is lifted.
    final drag = await tester.startGesture(at(0.4));
    await drag.moveBy(Offset(width * 0.1, 0));
    await drag.moveBy(Offset(width * 0.1, 0));
    await settle();
    expect(position(), closeTo(6000, 50));
    expect(player.playing, isEmpty);
    await drag.up();
    await settle();
    expect(player.playing, isNotEmpty);

    final video = tester.getRect(find.byType(VideoPlayer));
    Future<void> doubleTap(double dx) async {
      final spot = video.center + Offset(dx, 0);
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(spot);
      await tester.pump();
    }

    await doubleTap(-50);
    expect(find.text('-5s'), findsOneWidget);
    await settle();
    expect(position(), closeTo(1000, 50));
    expect(find.text('-5s'), findsNothing);
    await doubleTap(-50);
    await settle();
    expect(position(), 0);
    await doubleTap(50);
    await settle();
    expect(position(), 5000);

    final hold = await tester.startGesture(video.center);
    await tester.pump(const Duration(milliseconds: 700));
    expect(player.speed, 2);
    expect(find.text('2x'), findsOneWidget);
    await hold.up();
    await tester.pump();
    expect(player.speed, 1);
    expect(find.text('2x'), findsNothing);

    await tester.tapAt(video.center);
    await settle();
    expect(player.playing, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
