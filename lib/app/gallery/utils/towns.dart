import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class Town {
  const Town(this.name, this.country, this.latitude, this.longitude);

  final String name;
  final String country;
  final double latitude;
  final double longitude;
}

/// Finds the closest town without internet, so locations stay on the phone.
/// The list is built by tool/build_towns.py.
class Towns {
  Towns._(this._towns);

  /// From south to north.
  final List<Town> _towns;

  static Future<Towns> load() async {
    final data = await rootBundle.load('assets/places/towns.gz');
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    return Isolate.run(() => Towns._(_parse(bytes)));
  }

  static List<Town> _parse(Uint8List bytes) {
    final lines = utf8.decode(gzip.decode(bytes)).split('\n');
    final countries = lines.first.split('\t');
    return [
      for (final line in lines.skip(1))
        if (line.split('\t') case [
          final name,
          final country,
          final latitude,
          final longitude,
        ])
          Town(
            name,
            countries[int.parse(country)],
            double.parse(latitude),
            double.parse(longitude),
          ),
    ];
  }

  /// The closest town and how far away it is.
  (Town, double km) nearest(double latitude, double longitude) {
    var low = 0;
    var high = _towns.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (_towns[middle].latitude < latitude) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }

    // Walk north and south until the latitude alone is further away than the
    // closest town so far.
    var closest = _towns.first;
    var distance = double.infinity;
    bool check(int index) {
      if (index < 0 || index >= _towns.length) return false;
      final town = _towns[index];
      if ((town.latitude - latitude).abs() * _kmPerDegree > distance) {
        return false;
      }
      final km = _distance(latitude, longitude, town.latitude, town.longitude);
      if (km < distance) {
        distance = km;
        closest = town;
      }
      return true;
    }

    for (var i = low; check(i); i++) {}
    for (var i = low - 1; check(i); i--) {}
    return (closest, distance);
  }

  static const _earthRadius = 6371.0;
  static const _kmPerDegree = _earthRadius * pi / 180;

  static double _distance(double lat1, double lng1, double lat2, double lng2) {
    const radians = pi / 180;
    final a =
        pow(sin((lat2 - lat1) * radians / 2), 2) +
        cos(lat1 * radians) *
            cos(lat2 * radians) *
            pow(sin((lng2 - lng1) * radians / 2), 2);
    return 2 * _earthRadius * asin(sqrt(min(1, a)));
  }
}
