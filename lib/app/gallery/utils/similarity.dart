import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:photo_manager/photo_manager.dart';

/// Photos further apart than this are never seen as shots of the same thing.
const _maxGap = 60;

/// Whether it's worth comparing the pictures.
bool takenTogether(AssetEntity a, AssetEntity b) {
  final (first, second) = (a.createDateSecond ?? 0, b.createDateSecond ?? 0);
  return a.type == AssetType.image &&
      b.type == AssetType.image &&
      first > 0 &&
      second > 0 &&
      (first - second).abs() <= _maxGap;
}

/// A tiny grayscale version of a photo, to compare it with others.
class Fingerprint {
  Fingerprint(this._pixels) : assert(_pixels.length == _size * _size);

  static const _size = 16;

  /// How far the camera may have moved between the shots.
  static const _shift = 2;

  /// 1 is the same picture. Different pictures rarely get above 0.6, while
  /// shots of the same thing are mostly above 0.8.
  static const _threshold = 0.8;

  final Float32List _pixels;

  /// Null if the photo can't be loaded.
  static Future<Fingerprint?> of(AssetEntity asset) async {
    try {
      final data = await asset
          .thumbnailDataWithSize(const ThumbnailSize.square(64))
          .timeout(const Duration(seconds: 3));
      if (data == null) return null;
      final codec = await ui.instantiateImageCodec(data);
      final image = (await codec.getNextFrame()).image;
      final (width, height) = (image.width, image.height);
      final bytes = await image.toByteData();
      image.dispose();
      codec.dispose();
      if (bytes == null || width < _size || height < _size) return null;
      return Fingerprint(_shrink(bytes, width, height));
    } catch (_) {
      // The photo is shown on its own then.
      return null;
    }
  }

  /// Averages the pixels. Letting the codec scale skips most of them, which
  /// makes similar photos look different.
  static Float32List _shrink(ByteData rgba, int width, int height) {
    final sums = Float32List(_size * _size);
    final counts = Int32List(_size * _size);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final cell = y * _size ~/ height * _size + x * _size ~/ width;
        final offset = 4 * (y * width + x);
        sums[cell] +=
            0.299 * rgba.getUint8(offset) +
            0.587 * rgba.getUint8(offset + 1) +
            0.114 * rgba.getUint8(offset + 2);
        counts[cell]++;
      }
    }
    for (var i = 0; i < sums.length; i++) {
      sums[i] /= counts[i];
    }
    return sums;
  }

  bool isSimilar(Fingerprint other) {
    for (var dy = -_shift; dy <= _shift; dy++) {
      for (var dx = -_shift; dx <= _shift; dx++) {
        if (_correlation(other, dx, dy) > _threshold) return true;
      }
    }
    return false;
  }

  /// Compares the overlapping part, ignoring the overall brightness.
  double _correlation(Fingerprint other, int dx, int dy) {
    var count = 0;
    var sumA = 0.0, sumB = 0.0, sumAA = 0.0, sumBB = 0.0, sumAB = 0.0;
    for (var y = max(0, dy); y < _size + min(0, dy); y++) {
      for (var x = max(0, dx); x < _size + min(0, dx); x++) {
        final a = _pixels[y * _size + x];
        final b = other._pixels[(y - dy) * _size + x - dx];
        count++;
        sumA += a;
        sumB += b;
        sumAA += a * a;
        sumBB += b * b;
        sumAB += a * b;
      }
    }
    final varianceA = sumAA / count - pow(sumA / count, 2);
    final varianceB = sumBB / count - pow(sumB / count, 2);
    // Blank pictures, like a covered lens, have nothing to compare.
    if (varianceA < 1 || varianceB < 1) return 0;
    return (sumAB / count - sumA * sumB / (count * count)) /
        sqrt(varianceA * varianceB);
  }
}
