// Review of #606: a report image's format comes from its magic bytes, and its
// EXIF/GPS (and other metadata) is removed before upload.
import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:app/services/report_image_bytes.dart';
import 'package:flutter_test/flutter_test.dart';

// ── Fixture builders ─────────────────────────────────────────────────────────

/// A string that only appears inside the GPS / XMP / IPTC / text metadata of
/// the fixtures, so "not found in the output" proves the metadata is gone.
const _secret = 'GPS-32.0853N-34.7818E';

List<int> _u16(int v, Endian e) =>
    e == Endian.big ? [v >> 8 & 0xFF, v & 0xFF] : [v & 0xFF, v >> 8 & 0xFF];

List<int> _u32(int v, Endian e) {
  final b = [v >> 24 & 0xFF, v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF];
  return e == Endian.big ? b : b.reversed.toList();
}

/// A TIFF block: IFD0 with Orientation (when given) and a GPSInfo pointer to
/// a GPS IFD whose ASCII value holds [_secret].
List<int> _exifTiff({int? orientation, Endian endian = Endian.big}) {
  final e = endian;
  final entries = <List<int>>[];
  if (orientation != null) {
    entries.add([
      ..._u16(0x0112, e), ..._u16(3, e), ..._u32(1, e),
      ..._u16(orientation, e), 0, 0, //
    ]);
  }
  final ifd0Size = 2 + 12 * (entries.length + 1) + 4;
  final gpsIfd = 8 + ifd0Size;
  entries.add([..._u16(0x8825, e), ..._u16(4, e), ..._u32(1, e), ..._u32(gpsIfd, e)]);
  final secret = [..._secret.codeUnits, 0];
  final secretAt = gpsIfd + 2 + 12 + 4;
  return [
    ...(e == Endian.big ? 'MM'.codeUnits : 'II'.codeUnits),
    ..._u16(42, e), ..._u32(8, e), //
    ..._u16(entries.length, e), for (final x in entries) ...x, ..._u32(0, e),
    // GPS IFD: one GPSLatitudeRef-like ASCII entry pointing at the secret.
    ..._u16(1, e), ..._u16(0x0002, e), ..._u16(2, e),
    ..._u32(secret.length, e), ..._u32(secretAt, e), ..._u32(0, e),
    ...secret,
  ];
}

/// An APP1 EXIF segment holding [_exifTiff].
List<int> _exifApp1({int? orientation, Endian endian = Endian.big}) {
  final payload = [
    ...'Exif'.codeUnits, 0, 0,
    ..._exifTiff(orientation: orientation, endian: endian),
  ];
  return [0xFF, 0xE1, ..._u16(payload.length + 2, Endian.big), ...payload];
}

/// The minimal big-endian TIFF block with only Orientation = [o].
List<int> _minimalTiff(int o) => [
      ...'MM'.codeUnits, 0, 42, 0, 0, 0, 8, 0, 1, //
      0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, o, 0, 0, 0, 0, 0, 0,
    ];

/// A 132-byte ICC profile (header, no tags), with [extra] bytes after it
/// that its header size does not count.
List<int> _iccProfile([List<int> extra = const []]) {
  final p = List<int>.filled(132, 0)
    ..setAll(0, _u32(132, Endian.big))
    ..setAll(36, 'acsp'.codeUnits);
  return [...p, ...extra];
}

List<int> _segment(int marker, List<int> payload) =>
    [0xFF, marker, ..._u16(payload.length + 2, Endian.big), ...payload];

List<int> _iccApp2(int sequence, int count, List<int> data) =>
    _segment(0xE2, [...'ICC_PROFILE'.codeUnits, 0, sequence, count, ...data]);

final _app0 = _segment(0xE0, [...'JFIF'.codeUnits, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
final _xmp = _segment(0xE1, [
  ...'http://ns.adobe.com/xap/1.0/'.codeUnits, 0,
  ...'<x:xmpmeta exif:GPSLatitude="$_secret"/>'.codeUnits,
]);
final _iptc = _segment(0xED, [...'Photoshop 3.0'.codeUnits, 0, ..._secret.codeUnits]);
final _dqt = _segment(0xDB, [0, ...List.filled(64, 7)]);
final _dht = _segment(0xC4, [0x00, 1, ...List.filled(15, 0), 0x05]);
final _sof = _segment(0xC0, [8, 0, 1, 0, 1, 1, 1, 0x11, 0]);
final _sos = _segment(0xDA, [1, 1, 0, 0, 63, 0]);
final _scan = [
  ..._sos,
  0x12, 0xFF, 0x00, 0x34, 0x56, // entropy-coded data with a stuffed 0xFF
  0xFF, 0xD9,
];
final _icc = _iccApp2(1, 1, _iccProfile());
final _adobe = _segment(0xEE, [...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, 2]);

/// SOI, [segments], the frame header and one scan.
Uint8List _jpeg(List<List<int>> segments) => Uint8List.fromList(
    [0xFF, 0xD8, for (final s in segments) ...s, ..._sof, ..._scan]);

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// A PNG chunk with a valid CRC (or [crc] when given).
List<int> _pngChunk(String type, List<int> data, {int? crc}) => [
      ..._u32(data.length, Endian.big), ...type.codeUnits, ...data,
      ..._u32(crc ?? _crc32([...type.codeUnits, ...data]), Endian.big),
    ];

const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// IHDR of a 2x1 image of [colourType] at [bitDepth].
List<int> _ihdr({int colourType = 2, int bitDepth = 8}) => _pngChunk(
    'IHDR', [0, 0, 0, 2, 0, 0, 0, 1, bitDepth, colourType, 0, 0, 0]);

final _idat = _pngChunk('IDAT', [0x78, 0x9C, 9, 8, 7]);
final _iend = _pngChunk('IEND', []);

/// The chunks of a real 2x1 PNG: IHDR, [beforeIdat], one IDAT holding [row]
/// (filter byte and samples), IEND.
List<List<int>> _realPng(int colourType, int bitDepth, List<int> row,
        List<List<int>> beforeIdat) =>
    [
      _ihdr(colourType: colourType, bitDepth: bitDepth),
      ...beforeIdat,
      _pngChunk('IDAT', zlib.encode(row)),
      _iend,
    ];

Uint8List _png(List<List<int>> chunks) =>
    Uint8List.fromList([..._pngSignature, for (final c in chunks) ...c]);

List<int> _riffChunk(String type, List<int> data, {int pad = 0}) => [
      ...type.codeUnits, ..._u32(data.length, Endian.little), ...data,
      if (data.length.isOdd) pad,
    ];

Uint8List _riff(List<List<int>> chunks) {
  final body = [...'WEBP'.codeUnits, for (final c in chunks) ...c];
  return Uint8List.fromList(
    [...'RIFF'.codeUnits, ..._u32(body.length, Endian.little), ...body],
  );
}

/// A `VP8X` chunk with [flags] and a [width] x [height] canvas.
List<int> _vp8x(int flags, {int width = 1, int height = 1}) => _riffChunk('VP8X', [
      flags, 0, 0, 0, //
      ..._u32(width - 1, Endian.little).sublist(0, 3),
      ..._u32(height - 1, Endian.little).sublist(0, 3),
    ]);

/// Real 6x4 WebP bitstreams (Pillow 12.1.1): a `VP8 ` (lossy) and a `VP8L`
/// (lossless) payload.
final _lossy = base64.decode(
    'sAIAnQEqBgAEAAFAJiWwAnS6AfgAlADeRgYT0pTgAP7c33+7D/iFn89PefaUy9f1udnSz/'
    'xh//+v83rc9eaKDFtNjhY0yR/v8Z/8xb/6n3r8S3n5uCo3r1EoPzNv9Q/4Irf8G/0f66+/'
    'xn/82gAAAA==');
final _lossless = base64.decode(
    'LwXAAAA3IBBI8ifbawmBQIrDmWOBQOJvmMEYz39ycQeKIUmSkxaDMijzvnYzov/RXihLAg==');

Uint8List _ftyp(String major, [List<String> compatible = const []]) {
  final box = [
    ...major.codeUnits, 0, 0, 0, 0,
    for (final b in compatible) ...b.codeUnits,
  ];
  return Uint8List.fromList([
    ..._u32(box.length + 8, Endian.big), ...'ftyp'.codeUnits, ...box,
    ..._u32(8, Endian.big), ...'meta'.codeUnits,
  ]);
}

/// An ISO BMFF box, and a full box (version, zero flags).
List<int> _box(String type, List<int> payload) =>
    [..._u32(8 + payload.length, Endian.big), ...type.codeUnits, ...payload];
List<int> _fullBox(String type, int version, List<int> payload) =>
    _box(type, [version, 0, 0, 0, ...payload]);

/// One item of a [_heif] file: its data, in one or more extents, goes into
/// `mdat` (or `idat` when [inIdat]). [method], [dataReference] and [shift]
/// (added to every extent offset) break the `iloc` entry on purpose.
class _HeifItem {
  const _HeifItem(this.id, this.type, this.extents,
      {this.inIdat = false, this.method, this.dataReference = 0, this.shift = 0});

  final int id;
  final String type;
  final List<List<int>> extents;
  final bool inIdat;
  final int? method;
  final int dataReference;
  final int shift;
}

/// A HEIF file: `ftyp`, `meta` (`hdlr`, `pitm`, `iinf` with v2 `infe`s, a v1
/// `iloc`, `iprp` with an `irot`, and an `idat` when an item uses it), then
/// one `mdat`. [dinf] (a whole box) goes into `meta` after `pitm`. Returns
/// the bytes and, per item, the file offset of each of its extents.
({Uint8List bytes, List<List<int>> at}) _heif(List<_HeifItem> items,
    {List<int> dinf = const []}) {
  final ftyp = _box('ftyp', [
    ...'heic'.codeUnits, 0, 0, 0, 0, ...'mif1'.codeUnits, ...'heic'.codeUnits,
  ]);
  final idatData = [
    for (final i in items.where((i) => i.inIdat)) for (final e in i.extents) ...e,
  ];
  final mdatData = [
    for (final i in items.where((i) => !i.inIdat)) for (final e in i.extents) ...e,
  ];

  List<int> meta(int mdatStart) {
    final iloc = <int>[0x44, 0x00, ..._u16(items.length, Endian.big)];
    var inMdat = 0;
    var inIdat = 0;
    for (final i in items) {
      iloc.addAll([
        ..._u16(i.id, Endian.big),
        ..._u16(i.method ?? (i.inIdat ? 1 : 0), Endian.big),
        ..._u16(i.dataReference, Endian.big),
        ..._u16(i.extents.length, Endian.big),
      ]);
      for (final e in i.extents) {
        final offset = i.inIdat ? inIdat : mdatStart + inMdat;
        iloc.addAll([
          ..._u32(offset + i.shift, Endian.big), ..._u32(e.length, Endian.big),
        ]);
        if (i.inIdat) {
          inIdat += e.length;
        } else {
          inMdat += e.length;
        }
      }
    }
    return _fullBox('meta', 0, [
      ..._fullBox('hdlr', 0, [0, 0, 0, 0, ...'pict'.codeUnits, ...List.filled(13, 0)]),
      ..._fullBox('pitm', 0, [0, 1]),
      ...dinf,
      ..._fullBox('iinf', 0, [
        ..._u16(items.length, Endian.big),
        for (final i in items)
          ..._fullBox('infe', 2, [
            ..._u16(i.id, Endian.big), 0, 0, ...i.type.codeUnits, 0,
            if (i.type == 'mime') ...[...'application/rdf+xml'.codeUnits, 0],
          ]),
      ]),
      ..._fullBox('iloc', 1, iloc),
      ..._box('iprp', [
        ..._box('ipco', _box('irot', [1])),
        ..._fullBox('ipma', 0, [0, 0, 0, 1, 0, 1, 1, 0x81]),
      ]),
      if (idatData.isNotEmpty) ..._box('idat', idatData),
    ]);
  }

  final metaLength = meta(0).length;
  final mdatStart = ftyp.length + metaLength + 8;
  final idatStart = ftyp.length + metaLength - idatData.length;
  final at = <List<int>>[];
  var inMdat = 0;
  var inIdat = 0;
  for (final i in items) {
    final starts = <int>[];
    for (final e in i.extents) {
      if (i.inIdat) {
        starts.add(idatStart + inIdat);
        inIdat += e.length;
      } else {
        starts.add(mdatStart + inMdat);
        inMdat += e.length;
      }
    }
    at.add(starts);
  }
  return (
    bytes: Uint8List.fromList(
        [...ftyp, ...meta(mdatStart), ..._box('mdat', mdatData)]),
    at: at,
  );
}

/// A HEVC-like image item payload (opaque bytes to the stripper).
final _hevc = List<int>.generate(40, (k) => k * 7 & 0xFF);

/// A HEIF `Exif` item payload: the offset to the TIFF header (6), the
/// `Exif\0\0` prefix, then a TIFF block with GPS (and [orientation]).
List<int> _heifExif({int? orientation}) => [
      0, 0, 0, 6, ...'Exif'.codeUnits, 0, 0,
      ..._exifTiff(orientation: orientation),
    ];

/// An XMP packet with a GPS position.
final _xmpPacket = '<x:xmpmeta exif:GPSLatitude="$_secret"/>'.codeUnits;

bool _contains(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

/// The size the engine draws [bytes] at, after applying any orientation.
Future<(int, int)> _decodedSize(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final size = (frame.image.width, frame.image.height);
  frame.image.dispose();
  codec.dispose();
  return size;
}

/// The RGBA pixels the engine draws [bytes] as.
Future<List<int>> _decodedPixels(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final data =
      await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.image.dispose();
  codec.dispose();
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

/// A real 6x4 baseline JPEG (Pillow 12.1.1): a JFIF APP0, then the tables,
/// the frame and one scan.
final _realJpeg = base64.decode(
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABALDA4MChAODQ4SERATGCgaGBYWGDEjJR0oOj'
    'M9PDkzODdASFxOQERXRTc4UG1RV19iZ2hnPk1xeXBkeFxlZ2P/2wBDARESEhgVGC8aGi9j'
    'QjhCY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2'
    'P/wAARCAAEAAYDASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAL/xAAZEAEAAgMA'
    'AAAAAAAAAAAAAAAABAUTM0H/xAAUAQEAAAAAAAAAAAAAAAAAAAAD/8QAGxEAAQQDAAAAAA'
    'AAAAAAAAAAAgABAyEEEhP/2gAMAwEAAhEDEQA/AKr6qJj18AHIZbPafEkPiNuv/9k=');

/// The length of the JFIF APP0 segment after the SOI of [_realJpeg].
const _realJpegApp0End = 2 + 18;

/// [_realJpeg] with [segments] inserted after its JFIF APP0.
Uint8List _realJpegWith(List<List<int>> segments) => Uint8List.fromList([
      ..._realJpeg.sublist(0, _realJpegApp0End),
      for (final s in segments) ...s,
      ..._realJpeg.sublist(_realJpegApp0End),
    ]);

final _throwsUnsupported = throwsA(isA<UnsupportedReportImageException>());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('sniffReportImageFormat', () {
    test('detects the accepted formats from their magic bytes', () {
      expect(sniffReportImageFormat(_jpeg([])), ReportImageFormat.jpeg);
      expect(
        sniffReportImageFormat(Uint8List.fromList([..._pngSignature, 0])),
        ReportImageFormat.png,
      );
      expect(sniffReportImageFormat(_riff([])), ReportImageFormat.webp);
      expect(sniffReportImageFormat(_ftyp('heic', ['mif1', 'heic'])),
          ReportImageFormat.heic);
      expect(sniffReportImageFormat(_ftyp('mif1', ['heic'])),
          ReportImageFormat.heic);
      expect(sniffReportImageFormat(_ftyp('mif1', ['miaf'])),
          ReportImageFormat.heif);
    });

    test('rejects GIF, AVIF, PDF, an empty file and a WAV RIFF', () {
      for (final bytes in [
        Uint8List.fromList('GIF89a\x01\x00'.codeUnits),
        _ftyp('avif', ['mif1', 'miaf']),
        _ftyp('mif1', ['avif', 'miaf']),
        Uint8List.fromList('%PDF-1.7'.codeUnits),
        Uint8List(0),
        Uint8List.fromList([...'RIFF'.codeUnits, 4, 0, 0, 0, ...'WAVE'.codeUnits]),
      ]) {
        expect(sniffReportImageFormat(bytes), isNull, reason: '$bytes');
      }
    });

    test('maps each format to the bucket content type and an extension', () {
      expect(
        {for (final f in ReportImageFormat.values) f.contentType: f.extension},
        {
          'image/jpeg': 'jpeg',
          'image/png': 'png',
          'image/webp': 'webp',
          'image/heic': 'heic',
          'image/heif': 'heif',
        },
      );
    });
  });

  group('stripReportImageMetadata JPEG', () {
    test('removes EXIF GPS, XMP and IPTC and keeps the image data', () {
      final input = _jpeg([_app0, _exifApp1(), _xmp, _iptc, _dqt]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

      expect(out, [0xFF, 0xD8, ..._app0, ..._dqt, ..._sof, ..._scan]);
      expect(_contains(out, _secret.codeUnits), isFalse);
    });

    for (final endian in [Endian.big, Endian.little]) {
      test('keeps a non-default Orientation as a minimal EXIF ($endian)', () {
        final input = _jpeg([_app0, _exifApp1(orientation: 6, endian: endian), _dqt]);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(_contains(out, _secret.codeUnits), isFalse);
        final exifAt = 2 + _app0.length;
        expect(out.sublist(exifAt, exifAt + 36), [
          0xFF, 0xE1, 0x00, 0x22, ...'Exif'.codeUnits, 0, 0, ..._minimalTiff(6),
        ]);
        expect(out.sublist(exifAt + 36), [..._dqt, ..._sof, ..._scan]);
      });
    }

    test('drops an Orientation of 1, or one out of range, entirely', () {
      for (final orientation in [1, 0, 9]) {
        final input = _jpeg([_exifApp1(orientation: orientation), _dqt]);

        expect(stripReportImageMetadata(input, ReportImageFormat.jpeg),
            [0xFF, 0xD8, ..._dqt, ..._sof, ..._scan],
            reason: '$orientation');
      }
    });

    test('leaves a JPEG without metadata byte-identical', () {
      final input = _jpeg([_app0, _icc, _adobe, _dqt, _dht]);

      expect(stripReportImageMetadata(input, ReportImageFormat.jpeg), input);
    });

    // Re-review of #606: metadata after the first scan or after EOI used to be
    // copied verbatim with the entropy-coded data.
    test('removes EXIF and IPTC placed between the scans of a progressive JPEG',
        () {
      final scan1 = _segment(0xDA, [1, 1, 0, 0, 0, 0]);
      final scan2 = _segment(0xDA, [1, 1, 0, 1, 63, 0]);
      const data1 = [0x12, 0xFF, 0x00, 0x34, 0xFF, 0xD0, 0x56]; // FF00, RST0
      const data2 = [0x78, 0xFF, 0x00, 0x9A];
      final input = Uint8List.fromList([
        0xFF, 0xD8, ..._app0, ..._dqt, ..._sof, //
        ...scan1, ...data1,
        ..._exifApp1(orientation: 6), ..._iptc, ..._xmp, ..._dht,
        ...scan2, ...data2,
        0xFF, 0xD9,
      ]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

      expect(_contains(out, _secret.codeUnits), isFalse);
      // Orientation is only taken from the header, as decoders do; the
      // between-scans EXIF is dropped without being written back.
      expect(out, [
        0xFF, 0xD8, ..._app0, ..._dqt, ..._sof, //
        ...scan1, ...data1, ..._dht, ...scan2, ...data2,
        0xFF, 0xD9,
      ]);
    });

    test('drops everything after the end-of-image marker', () {
      final trailer = [0xFF, 0xD8, ..._exifApp1(), 0xFF, 0xD9];
      final input = Uint8List.fromList([..._jpeg([_app0, _dqt]), ...trailer]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

      expect(out, _jpeg([_app0, _dqt]));
      expect(_contains(out, _secret.codeUnits), isFalse);
    });

    // Sixth review of #606: the engine applies the Orientation of the first
    // APP1 that starts with `Exif\0` only, so a later EXIF is never used.
    group('the Orientation comes from the first EXIF APP1, as the engine reads it',
        () {
      test('the real fixture strips to itself and is drawn 6x4', () async {
        expect(stripReportImageMetadata(_realJpeg, ReportImageFormat.jpeg),
            _realJpeg);
        expect(await _decodedSize(_realJpeg), (6, 4));
      });

      test('a first EXIF without Orientation hides a second one with 6',
          () async {
        final input = _realJpegWith([_exifApp1(), _exifApp1(orientation: 6)]);
        expect(_contains(input, _secret.codeUnits), isTrue);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(out, _realJpeg); // no orientation written back
        expect(await _decodedSize(input), (6, 4));
        expect(await _decodedSize(out), (6, 4));
      });

      test('XMP then EXIF with Orientation 6 stays rotated', () async {
        final input = _realJpegWith([_xmp, _exifApp1(orientation: 6)]);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(out, _realJpegWith([
          [0xFF, 0xE1, 0x00, 0x22, ...'Exif'.codeUnits, 0, 0, ..._minimalTiff(6)],
        ]));
        expect(await _decodedSize(input), (4, 6));
        expect(await _decodedSize(out), (4, 6));
      });

      test(r'an Exif\0\xFF header is read too, as the engine checks 5 bytes',
          () async {
        final payload = [...'Exif'.codeUnits, 0, 0xFF, ..._exifTiff(orientation: 6)];
        final input = _realJpegWith([_segment(0xE1, payload)]);
        expect(_contains(input, _secret.codeUnits), isTrue);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(_contains(out, _secret.codeUnits), isFalse);
        expect(out, _realJpegWith([
          [0xFF, 0xE1, 0x00, 0x22, ...'Exif'.codeUnits, 0, 0, ..._minimalTiff(6)],
        ]));
        expect(await _decodedSize(input), (4, 6));
        expect(await _decodedSize(out), (4, 6));
      });

      // Seventh review of #606: the engine skips an EXIF APP1 with no TIFF
      // data after `Exif\0` and its pad byte, and reads the next one.
      for (final (name, header) in [
        (r'Exif\0\0', [...'Exif'.codeUnits, 0, 0]),
        (r'Exif\0', [...'Exif'.codeUnits, 0]),
      ]) {
        test('a bare $name first APP1 does not hide a second one with 6',
            () async {
          final input = _realJpegWith(
              [_segment(0xE1, header), _exifApp1(orientation: 6)]);
          expect(_contains(input, _secret.codeUnits), isTrue);

          final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

          expect(_contains(out, _secret.codeUnits), isFalse);
          expect(out, _realJpegWith([
            [0xFF, 0xE1, 0x00, 0x22, ...'Exif'.codeUnits, 0, 0, ..._minimalTiff(6)],
          ]));
          expect(await _decodedSize(input), (4, 6));
          expect(await _decodedSize(out), (4, 6));
        });
      }

      test(r'an Exif\0\0M first APP1 (one TIFF byte) still hides a later one',
          () async {
        final input = _realJpegWith([
          _segment(0xE1, [...'Exif'.codeUnits, 0, 0, 0x4D]),
          _exifApp1(orientation: 6),
        ]);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(out, _realJpeg);
        expect(await _decodedSize(input), (6, 4));
        expect(await _decodedSize(out), (6, 4));
      });
    });

    // Third review of #606: the stripper is an allow-list. Every segment that
    // is not needed to decode the pixels is dropped, wherever it sits.
    group('keeps only the segments a decoder needs', () {
      final dri = _segment(0xDD, [0, 4]);

      final leaks = <String, List<int>>{
        'a COM segment with GPS text': _segment(0xFE, _secret.codeUnits),
        'a JFXX APP0 thumbnail with its own GPS EXIF': _segment(0xE0, [
          ...'JFXX'.codeUnits, 0, 0x10, //
          0xFF, 0xD8, ..._exifApp1(), ..._dqt, ..._scan,
        ]),
        'an APP2 MPF index': _segment(0xE2, [
          ...'MPF'.codeUnits, 0, ...'MM'.codeUnits, 0, 42, ..._secret.codeUnits,
        ]),
        'an APP2 that is not an ICC profile':
            _segment(0xE2, [...'FPXR'.codeUnits, 0, ..._secret.codeUnits]),
        'an APP4 segment': _segment(0xE4, _secret.codeUnits),
        'an APP11 JUMBF (C2PA) segment': _segment(0xEB, [
          ...'JP'.codeUnits, 0, 1, 0, 0, 0, 1, ...'jumb'.codeUnits,
          ..._secret.codeUnits,
        ]),
        'an APP14 that is not Adobe':
            _segment(0xEE, [...'Ducky'.codeUnits, ..._secret.codeUnits]),
        'an APP15 segment': _segment(0xEF, _secret.codeUnits),
        'a reserved JPG extension segment': _segment(0xF5, _secret.codeUnits),
        'a DNL segment (decoders ignore it)': _segment(0xDC, [0, 1]),
      };

      for (final MapEntry(key: name, value: leak) in leaks.entries) {
        test('drops $name', () {
          final input = _jpeg([_app0, _icc, _adobe, leak, _dqt, _dht]);

          final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

          expect(_contains(out, _secret.codeUnits), isFalse);
          expect(out, [
            0xFF, 0xD8, ..._app0, ..._icc, ..._adobe, ..._dqt, ..._dht, //
            ..._sof, ..._scan,
          ]);
        });
      }

      test('drops metadata segments between the scans too', () {
        final scan1 = _segment(0xDA, [1, 1, 0, 0, 0, 0]);
        final input = Uint8List.fromList([
          0xFF, 0xD8, ..._app0, ..._dqt, ..._sof, ...dri, //
          ...scan1, 0x12, 0xFF, 0xD0, 0x34,
          for (final leak in leaks.values) ...leak,
          // Decoders read ICC and Adobe only in the header.
          ..._icc, ..._adobe,
          ..._dht, ..._scan,
        ]);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(_contains(out, _secret.codeUnits), isFalse);
        expect(out, [
          0xFF, 0xD8, ..._app0, ..._dqt, ..._sof, ...dri, //
          ...scan1, 0x12, 0xFF, 0xD0, 0x34, ..._dht, ..._scan,
        ]);
      });

      test('rewrites a JFIF APP0 without its thumbnail', () {
        final withThumb = _segment(0xE0, [
          ...'JFIF'.codeUnits, 0, 1, 2, 1, 0, 72, 0, 72, 1, 1, ...[9, 9, 9], //
        ]);
        final out = stripReportImageMetadata(
            _jpeg([withThumb, _dqt]), ReportImageFormat.jpeg);
        expect(out, [
          0xFF, 0xD8,
          ..._segment(0xE0,
              [...'JFIF'.codeUnits, 0, 1, 2, 1, 0, 72, 0, 72, 0, 0]),
          ..._dqt, ..._sof, ..._scan,
        ]);
      });

      test('keeps only the 12 defined bytes of the first Adobe APP14', () {
        final padded = _segment(0xEE, [
          ...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, 2, ..._secret.codeUnits,
        ]);
        final second = _segment(0xEE, [
          ...'Adobe'.codeUnits, ..._secret.codeUnits.take(7),
        ]);
        final out = stripReportImageMetadata(
            _jpeg([padded, second, _dqt]), ReportImageFormat.jpeg);
        expect(out, [0xFF, 0xD8, ..._adobe, ..._dqt, ..._sof, ..._scan]);
      });

      test('keeps the minimal Orientation EXIF after the JFIF APP0', () {
        final input = _jpeg([
          _app0, leaks.values.first, _exifApp1(orientation: 3), _icc, _dqt,
        ]);
        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);
        expect(_contains(out, _secret.codeUnits), isFalse);
        final exifAt = 2 + _app0.length;
        expect(out.sublist(exifAt + 10, exifAt + 36), _minimalTiff(3));
        expect(out.sublist(exifAt + 36), [..._icc, ..._dqt, ..._sof, ..._scan]);
      });
    });

    // Fifth review of #606: a kept segment carries no bytes beyond its own
    // fields, and ICC chunks must form one profile.
    group('kept segments have exactly their defined size', () {
      final gps = _secret.codeUnits;
      final cases = <String, List<int>>{
        'a DQT with bytes after its table': [
          0xFF, 0xD8, ..._segment(0xDB, [0, ...List.filled(64, 7), ...gps]),
          ..._sof, ..._scan,
        ],
        'a DQT with a table id above 3': [
          0xFF, 0xD8, ..._segment(0xDB, [4, ...List.filled(64, 7)]),
          ..._sof, ..._scan,
        ],
        'a DHT with bytes after its symbols': [
          0xFF, 0xD8, ..._segment(0xC4, [0, 1, ...List.filled(15, 0), 5, ...gps]),
          ..._sof, ..._scan,
        ],
        'a DHT with more than 256 codes': [
          0xFF, 0xD8,
          ..._segment(0xC4, [0, ...List.filled(16, 17), ...List.filled(272, 1)]),
          ..._sof, ..._scan,
        ],
        'an SOF with bytes after its components': [
          0xFF, 0xD8, ..._segment(0xC0, [8, 0, 1, 0, 1, 1, 1, 0x11, 0, ...gps]),
          ..._scan,
        ],
        'an SOS with bytes after its header': [
          0xFF, 0xD8, ..._sof, ..._segment(0xDA, [1, 1, 0, 0, 63, 0, ...gps]),
          0x12, 0xFF, 0xD9,
        ],
        'a DRI with bytes after its interval': [
          0xFF, 0xD8, ..._segment(0xDD, [0, 4, ...gps]), ..._sof, ..._scan,
        ],
        'a DAC of odd length': [
          0xFF, 0xD8, ..._segment(0xCC, [0x00, 0x10, 0x01]), ..._sof, ..._scan,
        ],
        'a second SOF': [0xFF, 0xD8, ..._sof, ..._sof, ..._scan],
        'a scan before the SOF': [0xFF, 0xD8, ..._scan],
        'a hierarchical DHP segment': [
          0xFF, 0xD8, ..._segment(0xDE, [8, 0, 1, 0, 1, 1, 1, 0x11, 0]),
          ..._sof, ..._scan,
        ],
        'a differential SOF5': [
          0xFF, 0xD8, ..._segment(0xC5, [8, 0, 1, 0, 1, 1, 1, 0x11, 0]),
          ..._scan,
        ],
      };
      for (final MapEntry(key: name, value: bytes) in cases.entries) {
        test('$name is unsupported', () {
          expect(
            () => stripReportImageMetadata(
                Uint8List.fromList(bytes), ReportImageFormat.jpeg),
            _throwsUnsupported,
          );
        });
      }

      test('keeps a DAC and a DQT and DHT with two tables', () {
        final dac = _segment(0xCC, [0x00, 0x10, 0x10, 0x05]);
        final dqt2 = _segment(0xDB, [
          0, ...List.filled(64, 7), 0x11, ...List.filled(128, 1), //
        ]);
        final dht2 = _segment(0xC4, [
          0x00, 1, ...List.filled(15, 0), 5, //
          0x13, 0, 2, ...List.filled(14, 0), 1, 2,
        ]);
        final input = _jpeg([dac, dqt2, dht2]);
        expect(stripReportImageMetadata(input, ReportImageFormat.jpeg), input);
      });

      test('an ICC profile is cut to its declared size and re-chunked', () {
        final gps = _secret.codeUnits;
        final half = _iccProfile().sublist(0, 66);
        final rest = [..._iccProfile().sublist(66), ...gps];
        for (final chunks in [
          [_iccApp2(1, 1, _iccProfile(gps))],
          [_iccApp2(2, 2, rest), _iccApp2(1, 2, half)],
        ]) {
          final out = stripReportImageMetadata(
              _jpeg([_app0, ...chunks, _dqt]), ReportImageFormat.jpeg);
          expect(_contains(out, gps), isFalse);
          expect(out, [0xFF, 0xD8, ..._app0, ..._icc, ..._dqt, ..._sof, ..._scan]);
        }
        // A profile over one APP2 is written in chunks of 65519 bytes.
        final big = [
          ..._u32(70000, Endian.big), ..._iccProfile().sublist(4),
          ...List.filled(70000 - 132, 5),
        ];
        final out = stripReportImageMetadata(
          _jpeg([
            _iccApp2(1, 2, big.sublist(0, 40000)),
            _iccApp2(2, 2, [...big.sublist(40000), ...gps]),
          ]),
          ReportImageFormat.jpeg,
        );
        expect(out, _jpeg([
          _iccApp2(1, 2, big.sublist(0, 65519)),
          _iccApp2(2, 2, big.sublist(65519)),
        ]));
      });

      test('ICC chunks that do not form one whole profile are dropped', () {
        final half = _iccProfile().sublist(0, 66);
        final rest = _iccProfile().sublist(66);
        for (final (name, chunks) in [
          ('a declared size beyond the data',
              [_iccApp2(1, 1, _iccProfile().sublist(0, 131))]),
          ('a sequence number above the count',
              [_icc, _iccApp2(2, 1, _secret.codeUnits)]),
          ('a repeated sequence number', [_iccApp2(1, 2, half), _iccApp2(1, 2, rest)]),
          ('a missing chunk', [_iccApp2(1, 2, _iccProfile())]),
          ('no acsp signature', [_iccApp2(1, 1, List.filled(132, 0)..[3] = 132)]),
        ]) {
          final out = stripReportImageMetadata(
              _jpeg([_app0, ...chunks, _dqt]), ReportImageFormat.jpeg);
          expect(out, [0xFF, 0xD8, ..._app0, ..._dqt, ..._sof, ..._scan],
              reason: name);
        }
        final split = _jpeg([_app0, _iccApp2(1, 2, half), _iccApp2(2, 2, rest), _dqt]);
        expect(stripReportImageMetadata(split, ReportImageFormat.jpeg),
            _jpeg([_app0, _icc, _dqt]));
      });

      test('fill bytes in the entropy-coded data are accepted and removed', () {
        final input = Uint8List.fromList([
          0xFF, 0xD8, ..._dqt, ..._sof, ..._sos,
          0x12, 0xFF, 0xFF, 0xD0, 0x34, 0xFF, 0xFF, 0xFF, 0x00, 0x56,
          0xFF, 0xFF, 0xD9,
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.jpeg), [
          0xFF, 0xD8, ..._dqt, ..._sof, ..._sos,
          0x12, 0xFF, 0xD0, 0x34, 0xFF, 0x00, 0x56, 0xFF, 0xD9,
        ]);
      });

      test('drops TEM and restart markers outside a scan', () {
        final input = Uint8List.fromList([
          0xFF, 0xD8, 0xFF, 0x01, ..._dqt, 0xFF, 0xD3, ..._sof, ..._scan,
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.jpeg),
            [0xFF, 0xD8, ..._dqt, ..._sof, ..._scan]);
      });
    });

    test('a truncated or malformed JPEG is unsupported, never uploaded as is',
        () {
      final full = _jpeg([_app0, _exifApp1(), _dqt]);
      for (final bytes in [
        Uint8List.sublistView(full, 0, 30), // cut inside the EXIF segment
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1]), // no length
        Uint8List.fromList([0xFF, 0xD8, 0x00, 0x00, 0x00]), // not a marker
        Uint8List.fromList([0xFF, 0xD8, ..._app0]), // no scan
        Uint8List.sublistView(full, 0, full.length - 2), // no EOI
        // A metadata segment cut off after the first scan.
        Uint8List.fromList([
          0xFF, 0xD8, ..._dqt, ..._sof, ..._sos, 0x12,
          ..._exifApp1().sublist(0, 20),
        ]),
        // A marker the stream cannot contain where a segment is expected.
        Uint8List.fromList([0xFF, 0xD8, ..._dqt, 0xFF, 0xD8, ..._sof, ..._scan]),
      ]) {
        expect(
          () => stripReportImageMetadata(bytes, ReportImageFormat.jpeg),
          _throwsUnsupported,
        );
      }
    });
  });

  group('stripReportImageMetadata PNG', () {
    test('removes eXIf and text chunks and keeps the rest', () {
      final input = _png([
        _ihdr(),
        _pngChunk('eXIf', _exifTiff()),
        _pngChunk('tEXt', [...'Location'.codeUnits, 0, ..._secret.codeUnits]),
        _pngChunk('iTXt', _secret.codeUnits),
        _pngChunk('zTXt', _secret.codeUnits),
        _idat, _iend,
      ]);

      final out = stripReportImageMetadata(input, ReportImageFormat.png);

      expect(out, _png([_ihdr(), _idat, _iend]));
    });

    // Third review of #606: only the critical chunks and a short list of
    // rendering chunks are kept; private, text and unknown chunks are dropped.
    test('keeps only the critical and rendering chunks', () {
      final iccp = _pngChunk('iCCP', [
        ...'ICC profile'.codeUnits, 0, 0, 0x78, 0x9C, 3, 0, //
      ]);
      final beforePalette = [
        _pngChunk('gAMA', [0, 0, 0xB1, 0x8F]),
        _pngChunk('cHRM', List.filled(32, 1)),
        _pngChunk('sRGB', [0]),
        iccp,
        _pngChunk('sBIT', [8, 8, 8]),
        _pngChunk('cICP', [1, 13, 0, 1]),
      ];
      final palette = _pngChunk('PLTE', [1, 2, 3, 4, 5, 6]);
      final afterPalette = [
        _pngChunk('tRNS', [0, 255]),
        _pngChunk('bKGD', [1]),
        _pngChunk('pHYs', [0, 0, 0x0B, 0x13, 0, 0, 0x0B, 0x13, 1]),
      ];
      final dropped = [
        _pngChunk('prVt', _secret.codeUnits), // private ancillary chunk
        _pngChunk('caBX', _secret.codeUnits), // C2PA manifest store
        _pngChunk('tIME', [7, 0xEA, 12, 23, 12, 0, 0]),
        _pngChunk('acTL', [0, 0, 0, 1, 0, 0, 0, 0]),
      ];
      final ihdr = _ihdr(colourType: 3);
      final input = _png([
        ihdr, dropped[0], ...beforePalette, ...dropped.skip(1),
        palette, ...afterPalette, _idat, _iend,
      ]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.png);

      expect(out, _png([
        ihdr, ...beforePalette, palette, ...afterPalette, _idat, _iend,
      ]));
    });

    // Fifth review of #606: a critical chunk is kept only at its exact size,
    // or the file is rejected; extra bytes in IHDR, PLTE or IEND used to
    // ride through.
    group('critical chunks: any other size or a bad CRC is unsupported', () {
      final gps = _secret.codeUnits;
      final palette = _pngChunk('PLTE', [1, 2, 3, 4, 5, 6]);
      final cases = <String, List<List<int>>>{
        'GPS text in IEND': [_ihdr(), _idat, _pngChunk('IEND', gps)],
        'GPS text after the 13 IHDR bytes': [
          _pngChunk('IHDR', [0, 0, 0, 2, 0, 0, 0, 1, 8, 2, 0, 0, 0, ...gps]),
          _idat, _iend,
        ],
        'GPS text in PLTE (not a multiple of 3)': [
          _ihdr(colourType: 3),
          _pngChunk('PLTE', [1, 2, 3, 4, 5, 6, ...gps, ...'x'.codeUnits]),
          _idat, _iend,
        ],
        'a PLTE over 256 entries': [
          _ihdr(colourType: 3), _pngChunk('PLTE', List.filled(771, 1)),
          _idat, _iend,
        ],
        'an empty PLTE': [
          _ihdr(colourType: 3), _pngChunk('PLTE', []), _idat, _iend,
        ],
        'a second PLTE': [_ihdr(colourType: 3), palette, palette, _idat, _iend],
        'a palette image without PLTE': [_ihdr(colourType: 3), _idat, _iend],
        'a PLTE after IDAT': [
          _ihdr(colourType: 3), palette, _idat, palette, _iend,
        ],
        // A greyscale or RGB PLTE is dropped (#625), but only once its CRC
        // proves it is the chunk the file says it is.
        'a bad PLTE CRC in an RGB image': [
          _ihdr(), _pngChunk('PLTE', [1, 2, 3], crc: 0), _idat, _iend,
        ],
        'IDAT runs that are not consecutive': [
          _ihdr(), _idat, _pngChunk('tEXt', gps), _idat, _iend,
        ],
        'no IDAT': [_ihdr(), _iend],
        'a second IHDR': [_ihdr(), _ihdr(), _idat, _iend],
        'an IHDR that is not first': [_pngChunk('gAMA', [0, 0, 0xB1, 0x8F]), _ihdr(), _idat, _iend],
        'an invalid bit depth': [_ihdr(colourType: 2, bitDepth: 4), _idat, _iend],
        'an invalid colour type': [_ihdr(colourType: 5), _idat, _iend],
        'a bad IHDR CRC': [
          _pngChunk('IHDR', [0, 0, 0, 2, 0, 0, 0, 1, 8, 2, 0, 0, 0], crc: 0),
          _idat, _iend,
        ],
        'a bad IDAT CRC': [
          _ihdr(), _pngChunk('IDAT', [0x78, 0x9C, 9, 8, 7], crc: 0), _iend,
        ],
        'a bad IEND CRC': [_ihdr(), _idat, _pngChunk('IEND', [], crc: 0)],
        'an unknown critical chunk': [_ihdr(), _pngChunk('IDOT', gps), _idat, _iend],
        // Chunk types are case-sensitive.
        'an IEND spelled Iend': [_ihdr(), _idat, _pngChunk('Iend', [])],
        'an IEND spelled iEND (no IEND)': [_ihdr(), _idat, _pngChunk('iEND', [])],
        'an IHDR spelled ihdr': [
          _pngChunk('ihdr', [0, 0, 0, 2, 0, 0, 0, 1, 8, 2, 0, 0, 0]),
          _idat, _iend,
        ],
        'a chunk type that is not letters': [
          _ihdr(), _pngChunk('ID T', gps), _idat, _iend,
        ],
      };
      for (final MapEntry(key: name, value: chunks) in cases.entries) {
        test(name, () {
          expect(
            () => stripReportImageMetadata(_png(chunks), ReportImageFormat.png),
            _throwsUnsupported,
          );
        });
      }
    });

    // Fifth review of #606: a rendering chunk is kept only once, before
    // IDAT, in its place, at the size its colour type defines and with a
    // valid CRC; otherwise it is dropped.
    group('rendering chunks: anything but their exact form is dropped', () {
      final gps = _secret.codeUnits;
      final palette = _pngChunk('PLTE', [1, 2, 3, 4, 5, 6]);
      // (name, colour type, chunks before PLTE, chunks after PLTE)
      final cases = <(String, int, List<List<int>>, List<List<int>>)>[
        ('gAMA with GPS after it', 3, [_pngChunk('gAMA', [0, 0, 0xB1, 0x8F, ...gps])], []),
        ('a zero gAMA', 3, [_pngChunk('gAMA', [0, 0, 0, 0])], []),
        ('cHRM of 33 bytes', 3, [_pngChunk('cHRM', List.filled(33, 1))], []),
        ('sRGB of 2 bytes', 3, [_pngChunk('sRGB', [0, 0])], []),
        ('sRGB intent 4', 3, [_pngChunk('sRGB', [4])], []),
        ('cICP of 5 bytes', 3, [_pngChunk('cICP', [1, 13, 0, 1, 0])], []),
        ('cICP with a matrix', 3, [_pngChunk('cICP', [1, 13, 1, 1])], []),
        ('sBIT of 4 bytes in a palette image', 3, [_pngChunk('sBIT', [8, 8, 8, 8])], []),
        ('sBIT above 8 bits', 3, [_pngChunk('sBIT', [8, 9, 8])], []),
        ('pHYs of 10 bytes', 3, [], [_pngChunk('pHYs', [0, 0, 0, 1, 0, 0, 0, 1, 1, 0])]),
        ('pHYs unit 2', 3, [], [_pngChunk('pHYs', [0, 0, 0, 1, 0, 0, 0, 1, 2])]),
        ('tRNS longer than the palette', 3, [], [_pngChunk('tRNS', [0, 1, 2])]),
        ('tRNS before PLTE', 3, [_pngChunk('tRNS', [0])], []),
        ('bKGD of 2 bytes in a palette image', 3, [], [_pngChunk('bKGD', [0, 1])]),
        ('bKGD past the palette', 3, [], [_pngChunk('bKGD', [2])]),
        ('gAMA after PLTE', 3, [], [_pngChunk('gAMA', [0, 0, 0xB1, 0x8F])]),
        ('iCCP after PLTE', 3, [], [_pngChunk('iCCP', [0x41, 0, 0, 0x78, 0x9C])]),
        ('iCCP with compression method 1', 3, [_pngChunk('iCCP', [0x41, 0, 1, 0x78, 0x9C])], []),
        ('iCCP without a zlib header', 3, [_pngChunk('iCCP', [0x41, 0, 0, 0x78, 0x9D])], []),
        ('iCCP with an 80-byte name', 3, [_pngChunk('iCCP', [...List.filled(80, 0x41), 0, 0, 0x78, 0x9C])], []),
        ('iCCP with an empty name', 3, [_pngChunk('iCCP', [0, 0, 0x78, 0x9C])], []),
        ('iCCP over 1 MiB', 3, [_pngChunk('iCCP', [0x41, 0, 0, 0x78, 0x9C, ...List.filled(1 << 20, 0)])], []),
        ('a bad CRC', 3, [_pngChunk('gAMA', [0, 0, 0xB1, 0x8F], crc: 0)], []),
        ('tRNS of 8 bytes in an RGB image', 2, [], [_pngChunk('tRNS', [0, 0, 0, 0, 0, 0, ...gps.take(2)])]),
        ('tRNS in an RGBA image', 6, [], [_pngChunk('tRNS', [0, 0, 0, 0, 0, 0])]),
        ('bKGD of 2 bytes in an RGB image', 2, [], [_pngChunk('bKGD', [0, 1])]),
        // libpng counts the PLTE of an RGB image even though it is dropped.
        ('gAMA after PLTE in an RGB image', 2, [], [_pngChunk('gAMA', [0, 0, 0xB1, 0x8F])]),
      ];
      for (final (name, colourType, before, after) in cases) {
        test(name, () {
          final ihdr = _ihdr(colourType: colourType);
          final withPalette = colourType != 0 && colourType != 4;
          final input = _png([
            ihdr, ...before, if (withPalette) palette, ...after, _idat, _iend,
          ]);
          // Only an indexed image keeps its PLTE (#625).
          expect(
            stripReportImageMetadata(input, ReportImageFormat.png),
            _png([ihdr, if (colourType == 3) palette, _idat, _iend]),
          );
        });
      }

      test('a repeated chunk keeps only the first, and none after IDAT', () {
        final gama = _pngChunk('gAMA', [0, 0, 0xB1, 0x8F]);
        final input = _png([
          _ihdr(), gama, _pngChunk('gAMA', [0x47, 0x50, 0x53, 0x21]), _idat,
          _pngChunk('pHYs', [0, 0, 0, 1, 0, 0, 0, 1, 1]), _iend,
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.png),
            _png([_ihdr(), gama, _idat, _iend]));
      });

      test('a dropped chunk does not hide a valid one after it', () {
        final gama = _pngChunk('gAMA', [0, 0, 0xB1, 0x8F]);
        final input = _png([
          _ihdr(), _pngChunk('gAMA', [0, 0, 0xB1, 0x8F, ...gps]), gama, _idat,
          _iend,
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.png),
            _png([_ihdr(), gama, _idat, _iend]));
      });

      test('keeps RGB and 16-bit greyscale tRNS and bKGD at their sizes', () {
        final rgb = [
          _ihdr(), _pngChunk('tRNS', [0, 1, 0, 2, 0, 3]),
          _pngChunk('bKGD', [0, 255, 0, 0, 0, 7]), _idat, _iend,
        ];
        expect(stripReportImageMetadata(_png(rgb), ReportImageFormat.png),
            _png(rgb));
        final grey16 = [
          _ihdr(colourType: 0, bitDepth: 16), _pngChunk('sBIT', [12]),
          _pngChunk('tRNS', [0xFF, 0xFF]), _pngChunk('bKGD', [0x12, 0x34]),
          _idat, _iend,
        ];
        expect(stripReportImageMetadata(_png(grey16), ReportImageFormat.png),
            _png(grey16));
      });

      test('the iCCP profile name is rewritten, the profile kept', () {
        const stream = [0x78, 0x9C, 3, 0, 0, 0, 0, 1];
        final input = _png([
          _ihdr(), _pngChunk('iCCP', [...gps, 0, 0, ...stream]), _idat, _iend,
        ]);
        expect(_contains(input, gps), isTrue);

        final out = stripReportImageMetadata(input, ReportImageFormat.png);

        expect(out, _png([
          _ihdr(),
          _pngChunk('iCCP', [...'ICC profile'.codeUnits, 0, 0, ...stream]),
          _idat, _iend,
        ]));
      });
    });

    // Sixth review of #606: libpng cuts a palette to 2^bit depth entries and
    // ignores a PLTE in a greyscale image, so the engine draws both. They are
    // rewritten the same way instead of refused, and the bytes the engine
    // does not read (here GPS text) are gone.
    group('a palette the engine cuts or ignores is rewritten, not refused', () {
      final gps = _secret.codeUnits; // 21 bytes: 7 palette entries
      // 16 distinct colours.
      final colours = [
        for (var k = 0; k < 16; k++) ...[k * 16, 255 - k * 16, 64 + k],
      ];

      // (name, bit depth, palette entries kept, entries after them, row)
      for (final (name, bitDepth, keptEntries, extra, row) in [
        ('a 1-bit image with 9 entries', 1, 2, gps, [0, 0x40]),
        (
          'a 4-bit image with 256 entries', 4, 16,
          [...gps, ...List.filled(768 - 48 - gps.length, 7)], [0, 0x1F],
        ),
      ]) {
        test('$name: the palette is cut to 2^bit depth', () async {
          final kept = colours.sublist(0, 3 * keptEntries);
          final input = _png(_realPng(
              3, bitDepth, row, [_pngChunk('PLTE', [...kept, ...extra])]));
          expect(_contains(input, gps), isTrue);

          final out = stripReportImageMetadata(input, ReportImageFormat.png);

          expect(out, _png(_realPng(3, bitDepth, row, [_pngChunk('PLTE', kept)])));
          expect(_contains(out, gps), isFalse);
          expect(await _decodedPixels(out), await _decodedPixels(input));
        });
      }

      for (final (name, colourType, row) in [
        ('greyscale', 0, [0, 10, 200]),
        ('greyscale with alpha', 4, [0, 10, 255, 200, 128]),
      ]) {
        test('a PLTE in a $name image is dropped', () async {
          final input =
              _png(_realPng(colourType, 8, row, [_pngChunk('PLTE', gps)]));
          expect(_contains(input, gps), isTrue);

          final out = stripReportImageMetadata(input, ReportImageFormat.png);

          expect(out, _png(_realPng(colourType, 8, row, [])));
          expect(_contains(out, gps), isFalse);
          expect(await _decodedPixels(out), await _decodedPixels(input));
        });
      }

      test('tRNS and bKGD are bounded by the cut palette', () {
        final kept = colours.sublist(0, 6);
        final input = _png([
          _ihdr(colourType: 3, bitDepth: 1),
          _pngChunk('PLTE', [...kept, ...gps]),
          _pngChunk('tRNS', [0, 255, 128]), // 3 entries: past the cut palette
          _pngChunk('bKGD', [2]), // index 2: past the cut palette
          _idat, _iend,
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.png), _png([
          _ihdr(colourType: 3, bitDepth: 1), _pngChunk('PLTE', kept),
          _idat, _iend,
        ]));
      });
    });

    // #625: the engine draws a greyscale or truecolour PNG whose PLTE is
    // malformed, repeated or after IDAT, so such a PLTE is dropped instead of
    // the file being refused, and its bytes (here GPS text) are gone.
    group('any PLTE in a greyscale or truecolour image is dropped', () {
      final gps = _secret.codeUnits; // 21 bytes: 7 palette entries
      final plte = _pngChunk('PLTE', gps);

      final empty = _pngChunk('PLTE', []);

      // (name, chunks between IHDR and IDAT, chunks between IDAT and IEND)
      final cases = <(String, List<List<int>>, List<List<int>>)>[
        ('a well-formed PLTE', [plte], []),
        ('a PLTE after IDAT', [], [plte]),
        ('a PLTE whose length is not a multiple of 3', [_pngChunk('PLTE', [...gps, 0x78])], []),
        ('a second PLTE', [_pngChunk('PLTE', [1, 2, 3]), plte], []),
        ('an empty PLTE', [empty], []),
        ('a PLTE over 256 entries', [_pngChunk('PLTE', [...gps, ...List.filled(771 - gps.length, 7)])], []),
        ('an empty PLTE, a second PLTE and one after IDAT', [empty, plte], [plte]),
      ];

      // (name, colour type, row: filter byte then two pixels)
      for (final (image, colourType, row) in [
        ('greyscale', 0, [0, 10, 200]),
        ('RGB', 2, [0, 255, 0, 0, 0, 0, 255]),
        ('greyscale with alpha', 4, [0, 10, 255, 200, 128]),
        ('RGBA', 6, [0, 255, 0, 0, 255, 0, 0, 255, 128]),
      ]) {
        for (final (name, before, after) in cases) {
          test('$image: $name', () async {
            final ihdr = _ihdr(colourType: colourType);
            final idat = _pngChunk('IDAT', zlib.encode(row));
            final input = _png([ihdr, ...before, idat, ...after, _iend]);

            final out = stripReportImageMetadata(input, ReportImageFormat.png);

            expect(out, _png([ihdr, idat, _iend]));
            expect(_contains(out, 'PLTE'.codeUnits), isFalse);
            expect(_contains(out, gps), isFalse);
            final pixels = await _decodedPixels(out);
            // The engine refuses an empty PLTE in a truecolour image (it
            // draws one in a greyscale image); the stripped file draws.
            if (!(before.contains(empty) && (colourType == 2 || colourType == 6))) {
              expect(pixels, await _decodedPixels(input));
            }
            expect(stripReportImageMetadata(out, ReportImageFormat.png), out);
          });
        }
      }

      test('the IDAT run still has to be consecutive', () {
        expect(
          () => stripReportImageMetadata(
              _png([_ihdr(), _idat, plte, _idat, _iend]), ReportImageFormat.png),
          _throwsUnsupported,
        );
      });
    });

    // Seventh review of #606: below 16 bits, decoders must mask the unused
    // high bits of a greyscale or RGB tRNS sample (the engine does), so the
    // chunk is kept, rewritten with the masked samples, not dropped.
    group('a greyscale or RGB tRNS with high bits set is masked, not dropped',
        () {
      // (name, colour type, bit depth, row: a transparent pixel then an
      // opaque one, tRNS as written, tRNS masked)
      for (final (name, colourType, bitDepth, row, trns, masked) in [
        ('1-bit greyscale', 0, 1, [0, 0x40], [0x47, 0], [0, 0]),
        ('2-bit greyscale', 0, 2, [0, 0x30], [0x47, 0], [0, 0]),
        ('4-bit greyscale', 0, 4, [0, 0x0F], [0x47, 0], [0, 0]),
        ('8-bit greyscale', 0, 8, [0, 0, 0xFF], [0x47, 0], [0, 0]),
        (
          '8-bit RGB', 2, 8, [0, 255, 0, 0, 0, 255, 0],
          [0x47, 0xFF, 0x50, 0, 0x53, 0], [0, 0xFF, 0, 0, 0, 0],
        ),
      ]) {
        test('$name: drawn the same before and after', () async {
          final input = _png(_realPng(
              colourType, bitDepth, row, [_pngChunk('tRNS', trns)]));

          final out = stripReportImageMetadata(input, ReportImageFormat.png);

          expect(out, _png(_realPng(
              colourType, bitDepth, row, [_pngChunk('tRNS', masked)])));
          final pixels = await _decodedPixels(input);
          expect(pixels[3], 0); // the first pixel is transparent
          expect(pixels[7], 255);
          expect(await _decodedPixels(out), pixels);
          // A masked file is already in its final form.
          expect(stripReportImageMetadata(out, ReportImageFormat.png), out);
        });
      }
    });

    test('a PNG without IEND is unsupported', () {
      expect(
        () => stripReportImageMetadata(_png([_ihdr(), _idat]), ReportImageFormat.png),
        _throwsUnsupported,
      );
    });
  });

  group('stripReportImageMetadata WebP', () {
    test('removes EXIF and XMP chunks, clears their flags, fixes the size', () {
      final vp8 = _riffChunk('VP8 ', [1, 2, 3, 4, 5]); // odd: padded
      final input = _riff([
        _vp8x(0x0C | 0x10),
        vp8,
        _riffChunk('EXIF', _exifTiff()),
        _riffChunk('XMP ', _secret.codeUnits),
      ]);

      final out = stripReportImageMetadata(input, ReportImageFormat.webp);

      expect(out, _riff([_vp8x(0x10), vp8]));
      expect(_contains(out, _secret.codeUnits), isFalse);
    });

    // Third review of #606: only the image chunks are kept, also inside the
    // frames of an animation.
    test('keeps only the image chunks, also inside animation frames', () {
      final iccp = _riffChunk('ICCP', _iccProfile());
      final anim = _riffChunk('ANIM', [0, 0, 0, 0, 0, 0]);
      final alph = _riffChunk('ALPH', [0, 7, 7]);
      final vp8 = _riffChunk('VP8 ', [1, 2, 3, 4, 5]);
      final vp8l = _riffChunk('VP8L', [0x2F, 0, 0, 0, 0]);
      final unknown = _riffChunk('ABCD', _secret.codeUnits);
      const frameHeader = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 100, 0, 0, 0];
      final input = _riff([
        _vp8x(0x3E),
        iccp, anim, unknown,
        _riffChunk('ANMF', [...frameHeader, ...alph, ...vp8, ...unknown]),
        _riffChunk('ANMF', [...frameHeader, ...unknown, ...vp8l]),
        _riffChunk('EXIF', _exifTiff()),
        _riffChunk('XMP ', _secret.codeUnits),
      ]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.webp);

      expect(_contains(out, _secret.codeUnits), isFalse);
      expect(out, _riff([
        _vp8x(0x32),
        iccp, anim,
        _riffChunk('ANMF', [...frameHeader, ...alph, ...vp8]),
        _riffChunk('ANMF', [...frameHeader, ...vp8l]),
      ]));
    });

    // Fifth review of #606: the engine applies a WebP EXIF Orientation, so
    // it is written back as a minimal EXIF chunk, as for JPEG.
    group('keeps the EXIF Orientation', () {
      for (final (kind, type, bits) in [
        ('lossy', 'VP8 ', _lossy),
        ('lossless', 'VP8L', _lossless),
      ]) {
        for (final (orientation, size) in [(6, (4, 6)), (3, (6, 4)), (8, (4, 6))]) {
          test('$kind, orientation $orientation', () async {
            final image = _riffChunk(type, bits);
            final input = _riff([
              _vp8x(0x08 | 0x04, width: 6, height: 4),
              image,
              _riffChunk('EXIF', _exifTiff(orientation: orientation)),
              _riffChunk('XMP ', _secret.codeUnits),
            ]);
            expect(_contains(input, _secret.codeUnits), isTrue);

            final out = stripReportImageMetadata(input, ReportImageFormat.webp);

            expect(_contains(out, _secret.codeUnits), isFalse);
            expect(out, _riff([
              _vp8x(0x08, width: 6, height: 4),
              image,
              _riffChunk('EXIF', _minimalTiff(orientation)),
            ]));
            expect(await _decodedSize(input), size);
            expect(await _decodedSize(out), size);
          });
        }
      }

      test('reads a little-endian EXIF', () async {
        final input = _riff([
          _vp8x(0x08, width: 6, height: 4),
          _riffChunk('VP8L', _lossless),
          _riffChunk('EXIF', _exifTiff(orientation: 6, endian: Endian.little)),
        ]);
        final out = stripReportImageMetadata(input, ReportImageFormat.webp);
        expect(out, _riff([
          _vp8x(0x08, width: 6, height: 4),
          _riffChunk('VP8L', _lossless),
          _riffChunk('EXIF', _minimalTiff(6)),
        ]));
        expect(await _decodedSize(out), (4, 6));
      });

      // The engine reads a WebP EXIF only as a bare TIFF block: one that
      // starts with Exif\0\0 is not applied, so none is written back and the
      // photo stays drawn as before.
      test('an EXIF that starts with Exif\\0\\0 is drawn unrotated, as before',
          () async {
        final input = _riff([
          _vp8x(0x08, width: 6, height: 4),
          _riffChunk('VP8L', _lossless),
          _riffChunk('EXIF', [
            ...'Exif'.codeUnits, 0, 0, ..._exifTiff(orientation: 6),
          ]),
        ]);
        final out = stripReportImageMetadata(input, ReportImageFormat.webp);
        expect(out, _riff([
          _vp8x(0, width: 6, height: 4),
          _riffChunk('VP8L', _lossless),
        ]));
        expect(await _decodedSize(input), (6, 4));
        expect(await _decodedSize(out), (6, 4));
      });

      test('only the first EXIF chunk counts, as the engine reads it',
          () async {
        final input = _riff([
          _vp8x(0x08, width: 6, height: 4),
          _riffChunk('VP8 ', _lossy),
          _riffChunk('EXIF', _exifTiff()),
          _riffChunk('EXIF', _exifTiff(orientation: 6)),
        ]);
        final out = stripReportImageMetadata(input, ReportImageFormat.webp);
        expect(out, _riff([
          _vp8x(0, width: 6, height: 4),
          _riffChunk('VP8 ', _lossy),
        ]));
        expect(await _decodedSize(input), (6, 4));
        expect(await _decodedSize(out), (6, 4));
      });

      test('writes no EXIF without a non-default Orientation or the flag',
          () async {
        final image = _riffChunk('VP8 ', _lossy);
        for (final (name, flags, exif) in [
          ('orientation 1', 0x08, _exifTiff(orientation: 1)),
          ('no orientation', 0x08, _exifTiff()),
          ('orientation 9', 0x08, _exifTiff(orientation: 9)),
          ('no EXIF flag', 0x00, _exifTiff(orientation: 6)),
        ]) {
          final input = _riff([
            _vp8x(flags, width: 6, height: 4), image, _riffChunk('EXIF', exif),
          ]);
          final out = stripReportImageMetadata(input, ReportImageFormat.webp);
          expect(out, _riff([_vp8x(0, width: 6, height: 4), image]),
              reason: name);
          expect(await _decodedSize(out), (6, 4), reason: name);
        }
      });

      test('an animation keeps its Orientation after the frames', () {
        final anim = _riffChunk('ANIM', [0, 0, 0, 0, 0, 0]);
        final frame = _riffChunk('ANMF', [
          ...List.filled(12, 0), 100, 0, 0, 0, ..._riffChunk('VP8L', _lossless),
        ]);
        final input = _riff([
          _vp8x(0x0A), _riffChunk('EXIF', _exifTiff(orientation: 8)), anim,
          frame, frame,
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.webp), _riff([
          _vp8x(0x0A), anim, frame, frame,
          _riffChunk('EXIF', _minimalTiff(8)),
        ]));
      });
    });

    // Fifth review of #606: kept chunks carry no bytes beyond their fields.
    group('kept chunks have exactly their defined size', () {
      final vp8 = _riffChunk('VP8 ', [1, 2, 3, 4, 5]);

      test('a VP8X with bytes after its 10 is unsupported', () {
        final input = _riff([
          _riffChunk('VP8X', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ..._secret.codeUnits]),
          vp8,
        ]);
        expect(() => stripReportImageMetadata(input, ReportImageFormat.webp),
            _throwsUnsupported);
      });

      test('reserved VP8X, ANMF bits and padding bytes are zeroed', () {
        final input = _riff([
          _riffChunk('VP8X', [0xC1 | 0x02, 0x47, 0x50, 0x53, 0, 0, 0, 0, 0, 0]),
          _riffChunk('ANIM', [1, 2, 3, 4, 5, 6, ..._secret.codeUnits]),
          _riffChunk('ANMF', [
            ...List.filled(15, 0), 0xFC | 0x03,
            ..._riffChunk('VP8 ', [1, 2, 3, 4, 5], pad: 0x47),
          ]),
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.webp), _riff([
          _vp8x(0x02),
          _riffChunk('ANIM', [1, 2, 3, 4, 5, 6]),
          _riffChunk('ANMF', [...List.filled(15, 0), 0x03, ...vp8]),
        ]));
      });

      test('a simple file keeps only its image chunk', () {
        final input = _riff([
          _riffChunk('VP8 ', [1, 2, 3, 4, 5], pad: 0x47),
          _riffChunk('EXIF', _exifTiff(orientation: 6)),
          _riffChunk('XMP ', _secret.codeUnits),
        ]);
        expect(stripReportImageMetadata(input, ReportImageFormat.webp),
            _riff([vp8]));
      });

      test('ICCP is kept once, cut to its profile, under the ICC flag', () {
        final iccp = _riffChunk('ICCP', _iccProfile());
        for (final (name, flags, chunks, kept) in [
          ('GPS after the profile (cut)', 0x20,
              [_riffChunk('ICCP', _iccProfile(_secret.codeUnits))], true),
          ('not a profile', 0x20,
              [_riffChunk('ICCP', List.filled(140, 0))], false),
          ('no ICC flag', 0x00, [iccp], false),
          ('a second ICCP', 0x20,
              [iccp, _riffChunk('ICCP', [..._iccProfile()]..[40] = 0x47)], true),
          ('after the image', 0x20, [vp8, iccp], false),
        ]) {
          final input = _riff([
            _vp8x(flags), ...chunks, if (!chunks.contains(vp8)) vp8,
          ]);
          expect(stripReportImageMetadata(input, ReportImageFormat.webp),
              _riff([_vp8x(kept ? 0x20 : 0), if (kept) iccp, vp8]),
              reason: name);
        }
      });

      test('ALPH is kept only right with its VP8 image', () {
        final alph = _riffChunk('ALPH', [0, 7, 7]);
        final vp8l = _riffChunk('VP8L', [0x2F, 0, 0, 0, 0]);
        expect(
          stripReportImageMetadata(
              _riff([_vp8x(0x10), alph, _riffChunk('ALPH', [1]), vp8]),
              ReportImageFormat.webp),
          _riff([_vp8x(0x10), alph, vp8]),
        );
        expect(
          stripReportImageMetadata(
              _riff([_vp8x(0x10), alph, vp8l]), ReportImageFormat.webp),
          _riff([_vp8x(0x10), vp8l]),
        );
      });

      for (final (name, chunks) in [
        ('two images in a still', [_vp8x(0), vp8, vp8]),
        ('no image', [_vp8x(0x08), _riffChunk('EXIF', _exifTiff())]),
        ('a frame in a still', [_vp8x(0), _riffChunk('ANMF', List.filled(16, 0))]),
        ('an animation without ANIM', [
          _vp8x(0x02),
          _riffChunk('ANMF', [...List.filled(16, 0), ...vp8]),
        ]),
        ('a frame without an image', [
          _vp8x(0x02), _riffChunk('ANIM', List.filled(6, 0)),
          _riffChunk('ANMF', List.filled(16, 0)),
        ]),
        ('an ANIM under 6 bytes', [
          _vp8x(0x02), _riffChunk('ANIM', [0, 0]),
          _riffChunk('ANMF', [...List.filled(16, 0), ...vp8]),
        ]),
        ('an unknown first chunk', [_riffChunk('ALPH', [0]), vp8]),
      ]) {
        test('$name is unsupported', () {
          expect(
            () => stripReportImageMetadata(_riff(chunks), ReportImageFormat.webp),
            _throwsUnsupported,
          );
        });
      }
    });

    test('a truncated WebP is unsupported', () {
      final full = _riff([_riffChunk('VP8 ', List.filled(20, 1))]);
      expect(
        () => stripReportImageMetadata(
          Uint8List.sublistView(full, 0, 24),
          ReportImageFormat.webp,
        ),
        _throwsUnsupported,
      );
    });
  });

  group('stripReportImageMetadata robustness', () {
    final samples = <ReportImageFormat, Uint8List>{
      ReportImageFormat.jpeg: Uint8List.fromList([
        0xFF, 0xD8, ..._app0, ..._exifApp1(orientation: 6), ..._dqt, ..._sof,
        ..._segment(0xDA, [1, 1, 0, 0, 0, 0]), 0x12, 0xFF, 0xD3, 0x34,
        ..._iptc, ..._scan,
      ]),
      ReportImageFormat.png: _png([
        _ihdr(), _pngChunk('tEXt', _secret.codeUnits), _idat, _iend,
      ]),
      ReportImageFormat.webp: _riff([
        _vp8x(0x0C),
        _riffChunk('VP8 ', [1, 2, 3, 4, 5]),
        _riffChunk('EXIF', _exifTiff(orientation: 6)),
      ]),
      ReportImageFormat.heic: _heif([
        _HeifItem(1, 'hvc1', [_hevc]),
        _HeifItem(2, 'Exif', [_heifExif(orientation: 6)]),
        _HeifItem(3, 'mime', [_xmpPacket], inIdat: true),
      ]).bytes,
    };

    for (final MapEntry(key: format, value: full) in samples.entries) {
      test('every truncation of a ${format.name} is rejected', () {
        expect(_contains(stripReportImageMetadata(full, format),
            _secret.codeUnits), isFalse);
        for (var n = 0; n < full.length; n++) {
          expect(
            () => stripReportImageMetadata(
                Uint8List.sublistView(full, 0, n), format),
            _throwsUnsupported,
            reason: 'first $n of ${full.length} bytes',
          );
        }
      });

      test('random byte corruption of a ${format.name} never escapes as '
          'another error, and the output is stable', () {
        final random = Random(606);
        for (var round = 0; round < 2000; round++) {
          final bytes = Uint8List.fromList(full);
          for (var k = 1 + random.nextInt(3); k > 0; k--) {
            bytes[random.nextInt(bytes.length)] = random.nextInt(256);
          }
          try {
            final out = stripReportImageMetadata(bytes, format);
            expect(stripReportImageMetadata(out, format), out);
          } on UnsupportedReportImageException {
            // rejected: fine
          }
        }
      });
    }

    test('trailing bytes after a PNG IEND or a WebP RIFF size are dropped', () {
      final png = samples[ReportImageFormat.png]!;
      final webp = samples[ReportImageFormat.webp]!;
      final trailer = [..._exifApp1()];
      for (final (format, bytes) in [
        (ReportImageFormat.png, png),
        (ReportImageFormat.webp, webp),
      ]) {
        final input = Uint8List.fromList([...bytes, ...trailer]);
        final out = stripReportImageMetadata(input, format);
        expect(out, stripReportImageMetadata(bytes, format), reason: '$format');
        expect(_contains(out, _secret.codeUnits), isFalse, reason: '$format');
      }
    });
  });

  // #609: in a HEIF the EXIF and XMP are items that `iloc` addresses by
  // offset, so they are overwritten in place and nothing else changes.
  group('stripReportImageMetadata HEIC/HEIF', () {
    final gps = _secret.codeUnits;

    /// [input] with each extent of [extentsAt] (file offsets of the item's
    /// extents in [items]) replaced by the matching slice of [content].
    Uint8List withItem(Uint8List input, List<int> extentsAt,
        List<List<int>> extents, List<int> content) {
      final out = Uint8List.fromList(input);
      var k = 0;
      for (var x = 0; x < extents.length; x++) {
        out.setRange(extentsAt[x], extentsAt[x] + extents[x].length, content, k);
        k += extents[x].length;
      }
      return out;
    }

    /// The `Exif` item [payload] as the stripper leaves it: offset, prefix,
    /// a minimal TIFF ([orientation] or empty), zeros.
    List<int> cleanedExif(List<int> payload, int? orientation) {
      final tiff = orientation == null
          ? [0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0]
          : _minimalTiff(orientation);
      final head = [0, 0, 0, 6, ...'Exif'.codeUnits, 0, 0, ...tiff];
      return [...head, ...List.filled(payload.length - head.length, 0)];
    }

    /// A `dinf` whose `dref` holds [entries] (whole boxes), and two entries:
    /// a `url ` flagged self-contained ("this file") and one naming a URL.
    List<int> dinf(List<List<int>> entries) => _box('dinf', _fullBox('dref', 0, [
          ..._u32(entries.length, Endian.big),
          for (final e in entries) ...e,
        ]));
    final selfContainedUrl = _box('url ', [0, 0, 0, 1]);
    final externalUrl = _box('url ', [0, 0, 0, 0, ...'https://x/'.codeUnits, 0]);

    for (final format in [ReportImageFormat.heic, ReportImageFormat.heif]) {
      test('${format.name}: GPS and XMP are gone, the image and irot are '
          'byte-identical', () {
        final exif = _heifExif(orientation: 6);
        final items = [
          _HeifItem(1, 'hvc1', [_hevc]),
          _HeifItem(2, 'Exif', [exif]),
          _HeifItem(3, 'mime', [_xmpPacket]),
        ];
        final (:bytes, :at) = _heif(items);
        expect(_contains(bytes, gps), isTrue);

        final out = stripReportImageMetadata(bytes, format);

        var expected = withItem(bytes, at[1], items[1].extents, cleanedExif(exif, 6));
        expected = withItem(expected, at[2], items[2].extents,
            List.filled(_xmpPacket.length, 0));
        expect(out, expected);
        expect(out.length, bytes.length);
        expect(_contains(out, gps), isFalse);
        expect(_contains(out, _hevc), isTrue);
        expect(_contains(out, _box('irot', [1])), isTrue);
        expect(stripReportImageMetadata(out, format), out);
      });
    }

    test('an Exif item without Orientation gets an empty TIFF block', () {
      final exif = _heifExif();
      final items = [_HeifItem(1, 'hvc1', [_hevc]), _HeifItem(2, 'Exif', [exif])];
      final (:bytes, :at) = _heif(items);

      final out = stripReportImageMetadata(bytes, ReportImageFormat.heic);

      expect(out, withItem(bytes, at[1], items[1].extents, cleanedExif(exif, null)));
      expect(_contains(out, gps), isFalse);
    });

    test('an Exif item in idat, or split over two extents, is cleaned', () {
      final exif = _heifExif(orientation: 3);
      for (final item in [
        _HeifItem(2, 'Exif', [exif], inIdat: true),
        _HeifItem(2, 'Exif', [exif.sublist(0, 30), exif.sublist(30)]),
      ]) {
        final items = [_HeifItem(1, 'hvc1', [_hevc]), item];
        final (:bytes, :at) = _heif(items);
        expect(_contains(bytes, gps), isTrue);

        final out = stripReportImageMetadata(bytes, ReportImageFormat.heic);

        expect(out, withItem(bytes, at[1], item.extents, cleanedExif(exif, 3)));
        expect(_contains(out, gps), isFalse);
        expect(stripReportImageMetadata(out, ReportImageFormat.heic), out);
      }
    });

    test('an Exif item with a bad TIFF offset is zeroed after the offset', () {
      final exif = [0, 0, 0x10, 0, ..._exifTiff()]; // TIFF "at" 4100
      final items = [_HeifItem(1, 'hvc1', [_hevc]), _HeifItem(2, 'Exif', [exif])];
      final (:bytes, :at) = _heif(items);

      final out = stripReportImageMetadata(bytes, ReportImageFormat.heic);

      expect(out, withItem(bytes, at[1], items[1].extents,
          [0, 0, 0x10, 0, ...List.filled(exif.length - 4, 0)]));
    });

    test('a HEIF without metadata items is returned byte-identical', () {
      final (:bytes, at: _) = _heif([_HeifItem(1, 'hvc1', [_hevc])]);
      expect(stripReportImageMetadata(bytes, ReportImageFormat.heic), bytes);
    });

    // Review of #629: a `dref` entry that is a self-contained `url ` means
    // "this file", just like data reference 0.
    test('a data reference to a self-contained url entry is this file', () {
      final exif = _heifExif(orientation: 6);
      final items = [
        _HeifItem(1, 'hvc1', [_hevc], dataReference: 2),
        _HeifItem(2, 'Exif', [exif], dataReference: 2),
      ];
      final (:bytes, :at) = _heif(items,
          dinf: dinf([externalUrl, selfContainedUrl]));

      final out = stripReportImageMetadata(bytes, ReportImageFormat.heic);

      expect(out, withItem(bytes, at[1], items[1].extents, cleanedExif(exif, 6)));
      expect(_contains(out, gps), isFalse);
      expect(stripReportImageMetadata(out, ReportImageFormat.heic), out);
    });

    test('image items that overlap each other are still stripped', () {
      final exif = _heifExif(orientation: 6);
      final items = [
        _HeifItem(1, 'hvc1', [_hevc]),
        _HeifItem(4, 'hvc1', [_hevc], shift: -8),
        _HeifItem(2, 'Exif', [exif]),
      ];
      final (:bytes, :at) = _heif(items);

      final out = stripReportImageMetadata(bytes, ReportImageFormat.heic);

      expect(out, withItem(bytes, at[2], items[2].extents, cleanedExif(exif, 6)));
    });

    // Review of #629: the overlap and `mdat` checks were O(n²) and O(n × m),
    // so a crafted `iloc` with many tiny extents froze the UI isolate for
    // seconds to minutes (160,000 extents took 18 s). Each case took more
    // than 2 s before the fix and takes milliseconds after it, so the bound
    // is generous for a slow CI runner and still catches a regression.
    group('a crafted HEIF with many extents or boxes finishes quickly', () {
      const bound = Duration(seconds: 2);

      Duration time(void Function() strip) {
        final watch = Stopwatch()..start();
        strip();
        return watch.elapsed;
      }

      test('160,000 one-byte Exif extents are refused', () {
        final items = [
          _HeifItem(1, 'hvc1', [_hevc]),
          for (var id = 2; id < 6; id++)
            _HeifItem(id, 'Exif', List.generate(40000, (k) => [k & 0xFF])),
        ];
        final (:bytes, at: _) = _heif(items);

        final elapsed = time(() => expect(
            () => stripReportImageMetadata(bytes, ReportImageFormat.heic),
            _throwsUnsupported));

        expect(elapsed, lessThan(bound));
      });

      test('65,536 extents (the cap) are stripped', () {
        final exif = [
          ..._heifExif(orientation: 6),
          ...List.filled(65535 - _heifExif(orientation: 6).length, 7),
        ];
        final items = [
          _HeifItem(1, 'hvc1', [_hevc]),
          _HeifItem(2, 'Exif', [for (final b in exif) [b]]),
        ];
        final (:bytes, :at) = _heif(items);

        late Uint8List out;
        final elapsed = time(
            () => out = stripReportImageMetadata(bytes, ReportImageFormat.heic));

        expect(elapsed, lessThan(bound));
        expect(out, withItem(bytes, at[1], items[1].extents, cleanedExif(exif, 6)));
      });

      test('20,000 Exif extents after 100,000 empty mdat boxes are stripped',
          () {
        const mdats = 100000;
        final exif = [
          ..._heifExif(orientation: 6),
          ...List.filled(20000 - _heifExif(orientation: 6).length, 7),
        ];
        final items = [
          _HeifItem(1, 'hvc1', [_hevc], shift: mdats * 8),
          _HeifItem(2, 'Exif', [for (final b in exif) [b]], shift: mdats * 8),
        ];
        final (bytes: base, :at) = _heif(items);
        // Put the empty boxes right before the one `mdat`, which holds the
        // items: their `iloc` offsets were shifted by as much.
        final mdatAt = base.length - 8 - _hevc.length - exif.length;
        final bytes = Uint8List.fromList([
          ...base.sublist(0, mdatAt),
          for (var k = 0; k < mdats; k++) ...[0, 0, 0, 8, ...'mdat'.codeUnits],
          ...base.sublist(mdatAt),
        ]);
        final exifAt = [for (final a in at[1]) a + mdats * 8];

        late Uint8List out;
        final elapsed = time(
            () => out = stripReportImageMetadata(bytes, ReportImageFormat.heic));

        expect(elapsed, lessThan(bound));
        expect(out, withItem(bytes, exifAt, items[1].extents, cleanedExif(exif, 6)));
      });
    });

    group('a container that does not parse is unsupported', () {
      final hevc = _HeifItem(1, 'hvc1', [_hevc]);
      final exif = _heifExif(orientation: 6);
      final valid = _heif([hevc, _HeifItem(2, 'Exif', [exif])]).bytes;
      // The `meta` box starts right after the 24-byte `ftyp`.
      final ftyp = valid.sublist(0, 24);
      final cases = <String, Uint8List>{
        'only an ftyp': ftyp,
        'no ftyp first': Uint8List.fromList(valid.sublist(24)),
        'the old placeholder (an empty meta)': _ftyp('heic', ['mif1']),
        'a second meta': Uint8List.fromList(
            [...valid, ..._fullBox('meta', 0, [])]),
        'a box past the end of the file': Uint8List.fromList(
            [...valid, ..._u32(64, Endian.big), ...'free'.codeUnits]),
        'Exif data outside mdat': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], shift: 4096),
        ]).bytes,
        'Exif data that starts in mdat and runs past it': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], shift: 1),
        ]).bytes,
        'Exif data in meta (an offset before mdat)': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], shift: -60),
        ]).bytes,
        'Exif data in another file': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], dataReference: 1),
        ]).bytes,
        'Exif data built from another item': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], method: 2),
        ]).bytes,
        'Exif data in idat when there is no idat': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], method: 1),
        ]).bytes,
        'XMP that overlaps the Exif item': _heif([
          hevc, _HeifItem(2, 'Exif', [exif]),
          _HeifItem(3, 'mime', [_xmpPacket], shift: -8),
        ]).bytes,
        // Review of #629: the stripper would overwrite image bytes.
        'Exif that overlaps the image item': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], shift: -8),
        ]).bytes,
        'an image item that overlaps the XMP item': _heif([
          _HeifItem(3, 'mime', [_xmpPacket]),
          _HeifItem(1, 'hvc1', [_hevc], shift: -8),
        ]).bytes,
        // Two `infe`s give item 2 both types, so each of its extents is
        // written twice.
        'one item ID that is both Exif and XMP': _heif([
          hevc, _HeifItem(2, 'Exif', [exif]), _HeifItem(2, 'mime', [_xmpPacket]),
        ]).bytes,
        'Exif data in an external url entry': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], dataReference: 1),
        ], dinf: dinf([externalUrl])).bytes,
        'Exif data in a urn entry': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], dataReference: 1),
        ], dinf: dinf([_box('urn ', [0, 0, 0, 1])])).bytes,
        'a data reference past the dref entries': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], dataReference: 2),
        ], dinf: dinf([selfContainedUrl])).bytes,
        'a dref with fewer entries than it counts': _heif([
          hevc, _HeifItem(2, 'Exif', [exif], dataReference: 1),
        ], dinf: _box('dinf', _fullBox('dref', 0, [
          ..._u32(2, Endian.big), ...selfContainedUrl,
        ]))).bytes,
      };
      for (final MapEntry(key: name, value: bytes) in cases.entries) {
        test(name, () {
          expect(() => stripReportImageMetadata(bytes, ReportImageFormat.heic),
              _throwsUnsupported);
        });
      }
    });
  });
}
