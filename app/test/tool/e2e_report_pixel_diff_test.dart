import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/pixel_diff.dart';
import '../../tool/e2e_report/png.dart';

RgbaImage solid(int w, int h, List<int> rgba) =>
    RgbaImage(w, h, Uint8List.fromList([for (var i = 0; i < w * h; i++) ...rgba]));

void main() {
  test('identical images: nothing changed', () {
    final d = diffImages(solid(2, 2, [0, 0, 0, 255]), solid(2, 2, [0, 0, 0, 255]));
    expect(d.changedPixels, 0);
    expect(d.totalPixels, 4);
    expect(d.sizeChanged, isFalse);
    expect(d.changedRatio, 0);
    expect(d.exceeds(defaultMaxChangedRatio), isFalse);
  });
  test('differences within the tolerance (16) are ignored', () {
    expect(diffImages(solid(2, 2, [0, 0, 0, 255]), solid(2, 2, [16, 16, 16, 255])).changedPixels, 0);
  });
  test('one channel off by 17 changes that pixel; diff image is red there, faded grey elsewhere', () {
    final current = solid(2, 2, [0, 0, 0, 255]);
    current.pixels[0] = 17;
    final d = diffImages(solid(2, 2, [0, 0, 0, 255]), current);
    expect(d.changedPixels, 1);
    expect(d.changedRatio, 0.25);
    expect(d.exceeds(defaultMaxChangedRatio), isTrue);
    expect(d.image!.pixels.sublist(0, 4), [255, 0, 0, 255]);
    expect(d.image!.pixels.sublist(4, 8), [192, 192, 192, 255]);
  });
  test('alpha differences count', () {
    expect(diffImages(solid(1, 1, [0, 0, 0, 255]), solid(1, 1, [0, 0, 0, 0])).changedPixels, 1);
  });
  test('a custom tolerance of 0 counts every difference', () {
    expect(diffImages(solid(1, 1, [0, 0, 0, 255]), solid(1, 1, [1, 0, 0, 255]), channelTolerance: 0).changedPixels, 1);
  });
  test('different sizes: sizeChanged, no image, ratio 1, always exceeds', () {
    final d = diffImages(solid(2, 2, [0, 0, 0, 255]), solid(3, 2, [0, 0, 0, 255]));
    expect(d.sizeChanged, isTrue);
    expect(d.image, isNull);
    expect(d.changedRatio, 1.0);
    expect(d.exceeds(1.0), isTrue);
  });
}
