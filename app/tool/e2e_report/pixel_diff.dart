// Pixel diff between a checkpoint screenshot and its approved baseline
// (#439). Advisory only: goldens stay the gate. `dart:` imports only.
import 'dart:typed_data';

import 'png.dart';

/// Per-channel difference (0–255) at or below which a pixel is unchanged.
const int defaultChannelTolerance = 16;

/// Share of changed pixels above which a checkpoint counts as changed.
const double defaultMaxChangedRatio = 0.001;

/// The result of [diffImages].
final class PixelDiff {
  const PixelDiff({
    required this.changedPixels,
    required this.totalPixels,
    this.sizeChanged = false,
    this.image,
  });

  /// Pixels with at least one channel outside the tolerance.
  final int changedPixels;

  /// Pixels compared (the current image's pixel count).
  final int totalPixels;

  /// Whether the two images have different sizes (nothing was compared).
  final bool sizeChanged;

  /// Visualisation: changed pixels red, the rest a faded grey of the current
  /// image. Null when [sizeChanged].
  final RgbaImage? image;

  /// Share of changed pixels, 0–1.
  double get changedRatio =>
      totalPixels == 0 ? 0 : changedPixels / totalPixels;

  /// Whether this diff counts as a change at [maxChangedRatio].
  bool exceeds(double maxChangedRatio) =>
      sizeChanged || changedRatio > maxChangedRatio;
}

/// Compares [current] against [baseline] pixel by pixel.
PixelDiff diffImages(
  RgbaImage baseline,
  RgbaImage current, {
  int channelTolerance = defaultChannelTolerance,
}) {
  if (baseline.width != current.width || baseline.height != current.height) {
    final total = current.width * current.height;
    return PixelDiff(
      changedPixels: total,
      totalPixels: total,
      sizeChanged: true,
    );
  }
  final a = baseline.pixels;
  final b = current.pixels;
  final out = Uint8List(b.length);
  var changed = 0;
  for (var i = 0; i < b.length; i += 4) {
    final isChanged =
        (a[i] - b[i]).abs() > channelTolerance ||
        (a[i + 1] - b[i + 1]).abs() > channelTolerance ||
        (a[i + 2] - b[i + 2]).abs() > channelTolerance ||
        (a[i + 3] - b[i + 3]).abs() > channelTolerance;
    if (isChanged) {
      changed++;
      out[i] = 255;
      out[i + 1] = 0;
      out[i + 2] = 0;
      out[i + 3] = 255;
    } else {
      final grey = (b[i] * 77 + b[i + 1] * 150 + b[i + 2] * 29) >> 8;
      final faded = 192 + (grey >> 2);
      out[i] = faded;
      out[i + 1] = faded;
      out[i + 2] = faded;
      out[i + 3] = 255;
    }
  }
  return PixelDiff(
    changedPixels: changed,
    totalPixels: current.width * current.height,
    image: RgbaImage(current.width, current.height, out),
  );
}
