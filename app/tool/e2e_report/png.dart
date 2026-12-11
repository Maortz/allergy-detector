// Minimal PNG codec for the E2E UX review report (#439).
//
// Only `dart:` imports: the report CLI runs on the plain Dart VM from the
// repo root (`dart scripts/e2e-report.dart`), without a package config.
// Decodes 8-bit, non-interlaced PNGs of colour type 0 (grey), 2 (RGB),
// 4 (grey + alpha) or 6 (RGBA), which is what Flutter's `takeScreenshot`
// and chromedriver produce, into RGBA. Encodes RGBA (for diff images).
import 'dart:io';
import 'dart:typed_data';

/// An 8-bit RGBA raster: row-major, 4 bytes per pixel.
final class RgbaImage {
  RgbaImage(this.width, this.height, this.pixels)
    : assert(pixels.length == width * height * 4);

  /// A transparent-black image of the given size.
  RgbaImage.blank(int width, int height)
    : this(width, height, Uint8List(width * height * 4));

  final int width;
  final int height;
  final Uint8List pixels;
}

const List<int> _signature = [137, 80, 78, 71, 13, 10, 26, 10];

/// Channels per pixel, by PNG colour type.
const Map<int, int> _channelsByColorType = {0: 1, 2: 3, 4: 2, 6: 4};

/// Decodes [bytes] into an [RgbaImage].
///
/// Throws a [FormatException] for anything that is not an 8-bit,
/// non-interlaced grey / RGB / grey-alpha / RGBA PNG.
RgbaImage decodePng(Uint8List bytes) {
  if (bytes.length < _signature.length) {
    throw const FormatException('not a PNG: too short');
  }
  for (var i = 0; i < _signature.length; i++) {
    if (bytes[i] != _signature[i]) {
      throw const FormatException('not a PNG: bad signature');
    }
  }
  final view = ByteData.sublistView(bytes);
  final idat = BytesBuilder(copy: false);
  int? width;
  int? height;
  int? colorType;
  var offset = _signature.length;
  var ended = false;
  while (!ended && offset + 8 <= bytes.length) {
    final length = view.getUint32(offset);
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    final start = offset + 8;
    if (start + length + 4 > bytes.length) {
      throw FormatException('truncated PNG chunk $type');
    }
    final body = Uint8List.sublistView(bytes, start, start + length);
    if (type == 'IHDR') {
      final header = ByteData.sublistView(body);
      width = header.getUint32(0);
      height = header.getUint32(4);
      final bitDepth = body[8];
      colorType = body[9];
      if (bitDepth != 8) {
        throw FormatException('unsupported PNG bit depth $bitDepth');
      }
      if (!_channelsByColorType.containsKey(colorType)) {
        throw FormatException('unsupported PNG colour type $colorType');
      }
      if (body[12] != 0) {
        throw const FormatException('interlaced PNGs are not supported');
      }
    } else if (type == 'IDAT') {
      idat.add(body);
    } else if (type == 'IEND') {
      ended = true;
    }
    offset = start + length + 4; // skip the CRC
  }
  if (width == null || height == null || colorType == null) {
    throw const FormatException('PNG without IHDR');
  }
  final channels = _channelsByColorType[colorType]!;
  final stride = width * channels;
  final raw = zlib.decode(idat.takeBytes());
  if (raw.length < height * (stride + 1)) {
    throw const FormatException('PNG image data too short');
  }
  final rows = _unfilter(raw, width, height, channels);
  return RgbaImage(width, height, _toRgba(rows, width * height, channels));
}

Uint8List _unfilter(List<int> raw, int width, int height, int channels) {
  final stride = width * channels;
  final out = Uint8List(height * stride);
  for (var y = 0; y < height; y++) {
    final filter = raw[y * (stride + 1)];
    if (filter > 4) {
      throw FormatException('bad PNG filter type $filter');
    }
    final src = y * (stride + 1) + 1;
    final row = y * stride;
    final up = row - stride;
    for (var x = 0; x < stride; x++) {
      final a = x >= channels ? out[row + x - channels] : 0;
      final b = y > 0 ? out[up + x] : 0;
      final c = (x >= channels && y > 0) ? out[up + x - channels] : 0;
      final predictor = switch (filter) {
        0 => 0,
        1 => a,
        2 => b,
        3 => (a + b) >> 1,
        _ => _paeth(a, b, c),
      };
      out[row + x] = (raw[src + x] + predictor) & 0xff;
    }
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

Uint8List _toRgba(Uint8List rows, int pixelCount, int channels) {
  if (channels == 4) return rows;
  final rgba = Uint8List(pixelCount * 4);
  for (var p = 0; p < pixelCount; p++) {
    final i = p * channels;
    final o = p * 4;
    switch (channels) {
      case 1:
        rgba[o] = rows[i];
        rgba[o + 1] = rows[i];
        rgba[o + 2] = rows[i];
        rgba[o + 3] = 255;
      case 2:
        rgba[o] = rows[i];
        rgba[o + 1] = rows[i];
        rgba[o + 2] = rows[i];
        rgba[o + 3] = rows[i + 1];
      default: // 3: RGB
        rgba[o] = rows[i];
        rgba[o + 1] = rows[i + 1];
        rgba[o + 2] = rows[i + 2];
        rgba[o + 3] = 255;
    }
  }
  return rgba;
}

/// Encodes [image] as an 8-bit RGBA PNG (filter 0 on every row).
Uint8List encodePng(RgbaImage image) {
  final stride = image.width * 4;
  final raw = Uint8List(image.height * (stride + 1));
  for (var y = 0; y < image.height; y++) {
    final dst = y * (stride + 1) + 1; // raw[dst - 1] stays 0 (filter None)
    raw.setRange(dst, dst + stride, image.pixels, y * stride);
  }
  final header = ByteData(13)
    ..setUint32(0, image.width)
    ..setUint32(4, image.height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6); // colour type RGBA; compression, filter, interlace = 0
  final out = BytesBuilder(copy: false)..add(_signature);
  _writeChunk(out, 'IHDR', header.buffer.asUint8List());
  _writeChunk(out, 'IDAT', Uint8List.fromList(zlib.encode(raw)));
  _writeChunk(out, 'IEND', Uint8List(0));
  return out.takeBytes();
}

void _writeChunk(BytesBuilder out, String type, Uint8List body) {
  final typeBytes = Uint8List.fromList(type.codeUnits);
  final crc = _crcUpdate(_crcUpdate(0xFFFFFFFF, typeBytes), body) ^ 0xFFFFFFFF;
  out
    ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
    ..add(typeBytes)
    ..add(body)
    ..add((ByteData(4)..setUint32(0, crc)).buffer.asUint8List());
}

/// CRC-32 (ISO 3309, as used by PNG chunks) of [bytes].
int crc32(List<int> bytes) => _crcUpdate(0xFFFFFFFF, bytes) ^ 0xFFFFFFFF;

final Uint32List _crcTable = _buildCrcTable();

Uint32List _buildCrcTable() {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}

int _crcUpdate(int crc, List<int> bytes) {
  var c = crc;
  for (final byte in bytes) {
    c = _crcTable[(c ^ byte) & 0xff] ^ (c >> 8);
  }
  return c;
}
