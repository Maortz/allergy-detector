import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/png.dart';

/// A PNG with the given IHDR fields and raw (already filtered) scanlines.
/// CRCs are zero: the decoder does not check them.
Uint8List pngOf(int w, int h, int colorType, List<List<int>> scanlines, {int bitDepth = 8, int interlace = 0}) {
  final b = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> body) {
    b
      ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
      ..add(type.codeUnits)
      ..add(body)
      ..add([0, 0, 0, 0]);
  }

  final ihdr = ByteData(13)
    ..setUint32(0, w)
    ..setUint32(4, h)
    ..setUint8(8, bitDepth)
    ..setUint8(9, colorType)
    ..setUint8(12, interlace);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', zlib.encode([for (final line in scanlines) ...line]));
  chunk('IEND', const []);
  return b.takeBytes();
}

/// 2×2 RGB (10,20,30) (40,50,60) / (70,80,90) (100,110,120) as RGBA.
const _expected = [10, 20, 30, 255, 40, 50, 60, 255, 70, 80, 90, 255, 100, 110, 120, 255];

void main() {
  test('filters Sub (row 0) and Up (row 1)', () {
    final image = decodePng(pngOf(2, 2, 2, [[1, 10, 20, 30, 30, 30, 30], [2, 60, 60, 60, 60, 60, 60]]));
    expect(image.width, 2);
    expect(image.height, 2);
    expect(image.pixels, _expected);
  });
  test('filter Average', () {
    expect(decodePng(pngOf(2, 2, 2, [[0, 10, 20, 30, 40, 50, 60], [3, 65, 70, 75, 45, 45, 45]])).pixels, _expected);
  });
  test('filter Paeth', () {
    expect(decodePng(pngOf(2, 2, 2, [[0, 10, 20, 30, 40, 50, 60], [4, 60, 60, 60, 30, 30, 30]])).pixels, _expected);
  });
  test('Sub wraps modulo 256', () {
    expect(decodePng(pngOf(2, 1, 0, [[1, 200, 100]])).pixels, [200, 200, 200, 255, 44, 44, 44, 255]);
  });
  test('grey and grey+alpha expand to RGBA', () {
    expect(decodePng(pngOf(1, 1, 0, [[0, 128]])).pixels, [128, 128, 128, 255]);
    expect(decodePng(pngOf(1, 1, 4, [[0, 50, 200]])).pixels, [50, 50, 50, 200]);
  });
  test('RGBA passes through', () {
    expect(decodePng(pngOf(1, 1, 6, [[0, 1, 2, 3, 4]])).pixels, [1, 2, 3, 4]);
  });
  test('bad signature / too short throw FormatException', () {
    expect(() => decodePng(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    expect(() => decodePng(Uint8List(0)), throwsFormatException);
    expect(() => decodePng(Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 11])), throwsFormatException);
  });
  test('unsupported colour type / bit depth / interlace throw FormatException', () {
    expect(() => decodePng(pngOf(1, 1, 3, [[0, 0]])), throwsFormatException); // palette
    expect(() => decodePng(pngOf(1, 1, 0, [[0, 0, 0]], bitDepth: 16)), throwsFormatException);
    expect(() => decodePng(pngOf(1, 1, 0, [[0, 0]], interlace: 1)), throwsFormatException);
  });
  test('short image data throws FormatException', () {
    expect(() => decodePng(pngOf(2, 2, 2, [[0, 1, 2, 3, 4, 5, 6]])), throwsFormatException);
  });
  test('crc32 matches the PNG IEND chunk CRC', () {
    expect(crc32('IEND'.codeUnits), 0xAE426082);
  });
  test('encodePng round-trips and ends with a valid IEND chunk', () {
    final bytes = encodePng(RgbaImage(2, 2, Uint8List.fromList(_expected)));
    expect(bytes.sublist(bytes.length - 12), [0, 0, 0, 0, 73, 69, 78, 68, 0xAE, 0x42, 0x60, 0x82]);
    expect(decodePng(bytes).pixels, _expected);
  });
  test('decodes a real Flutter-encoded PNG and round-trips it', () {
    final golden = File('test/goldens/images/home__populated__light__phone.png').readAsBytesSync();
    final image = decodePng(golden);
    expect(image.width, greaterThan(0));
    expect(image.pixels.length, image.width * image.height * 4);
    expect(decodePng(encodePng(image)).pixels, image.pixels);
  });
}
