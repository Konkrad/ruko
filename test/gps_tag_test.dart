import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/ui/widgets/gps_tag.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';

import 'fake_library.dart';

/// Like Android before the user allowed access to locations.
class _Locked extends PhotoLocations {
  @override
  Future<GpsStatus> statusOf(AssetEntity asset) async =>
      allowed.value ? GpsStatus.tagged : GpsStatus.notAllowed;

  @override
  Future<bool> prepare() async => allowed.value = true;
}

void main() {
  AssetEntity photo(String id, {double? latitude}) => AssetEntity(
    id: id,
    typeInt: AssetType.image.index,
    width: 1,
    height: 1,
    latitude: latitude,
    longitude: latitude,
  );

  Future<void> show(WidgetTester tester, List<AssetEntity> assets) async {
    await tester.pumpWidget(
      MaterialApp(home: Column(children: [for (final a in assets) GpsTag(a)])),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('tells whether a photo has a location', (tester) async {
    registerLocations();
    await show(tester, [
      photo('1', latitude: 52.4),
      photo('2', latitude: 0),
      photo('3'),
    ]);
    expect(find.text('gps'), findsOneWidget);
    expect(find.text('no gps'), findsNWidgets(2));
  });

  testWidgets('never claims there is none without access', (tester) async {
    registerLocations(_Locked());
    await show(tester, [photo('1'), photo('2')]);
    expect(find.text('gps?'), findsNWidgets(2));

    // Allowing it once updates all of them.
    await tester.tap(find.text('gps?').first);
    await tester.pumpAndSettle();
    expect(find.text('gps'), findsNWidgets(2));
  });
}
