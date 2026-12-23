// Review of #606: a report image's format comes from its magic bytes, and its
// EXIF/GPS (and other metadata) is removed before upload.
import 'dart:math';
import 'dart:typed_data';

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

/// An APP1 EXIF segment: IFD0 with Orientation (when given) and a GPSInfo
/// pointer to a GPS IFD whose ASCII value holds [_secret].
List<int> _exifApp1({int? orientation, Endian endian = Endian.big}) {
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
  final tiff = [
    ...(e == Endian.big ? 'MM'.codeUnits : 'II'.codeUnits),
    ..._u16(42, e), ..._u32(8, e), //
    ..._u16(entries.length, e), for (final x in entries) ...x, ..._u32(0, e),
    // GPS IFD: one GPSLatitudeRef-like ASCII entry pointing at the secret.
    ..._u16(1, e), ..._u16(0x0002, e), ..._u16(2, e),
    ..._u32(secret.length, e), ..._u32(secretAt, e), ..._u32(0, e),
    ...secret,
  ];
  final payload = [...'Exif'.codeUnits, 0, 0, ...tiff];
  return [0xFF, 0xE1, ..._u16(payload.length + 2, Endian.big), ...payload];
}

List<int> _segment(int marker, List<int> payload) =>
    [0xFF, marker, ..._u16(payload.length + 2, Endian.big), ...payload];

final _app0 = _segment(0xE0, [...'JFIF'.codeUnits, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]);
final _xmp = _segment(0xE1, [
  ...'http://ns.adobe.com/xap/1.0/'.codeUnits, 0,
  ...'<x:xmpmeta exif:GPSLatitude="$_secret"/>'.codeUnits,
]);
final _iptc = _segment(0xED, [...'Photoshop 3.0'.codeUnits, 0, ..._secret.codeUnits]);
final _dqt = _segment(0xDB, List.filled(65, 7));
final _scan = [
  ..._segment(0xDA, [1, 1, 0, 0, 63, 0]),
  0x12, 0xFF, 0x00, 0x34, 0x56, // entropy-coded data with a stuffed 0xFF
  0xFF, 0xD9,
];

Uint8List _jpeg(List<List<int>> segments) =>
    Uint8List.fromList([0xFF, 0xD8, for (final s in segments) ...s, ..._scan]);

List<int> _pngChunk(String type, List<int> data) => [
      ..._u32(data.length, Endian.big), ...type.codeUnits, ...data,
      0xDE, 0xAD, 0xBE, 0xEF, // CRC (not checked)
    ];

const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

List<int> _riffChunk(String type, List<int> data) => [
      ...type.codeUnits, ..._u32(data.length, Endian.little), ...data,
      if (data.length.isOdd) 0,
    ];

Uint8List _riff(List<List<int>> chunks) {
  final body = [...'WEBP'.codeUnits, for (final c in chunks) ...c];
  return Uint8List.fromList(
    [...'RIFF'.codeUnits, ..._u32(body.length, Endian.little), ...body],
  );
}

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

void main() {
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

      expect(out, [0xFF, 0xD8, ..._app0, ..._dqt, ..._scan]);
      expect(_contains(out, _secret.codeUnits), isFalse);
    });

    for (final endian in [Endian.big, Endian.little]) {
      test('keeps a non-default Orientation as a minimal EXIF ($endian)', () {
        final input = _jpeg([_app0, _exifApp1(orientation: 6, endian: endian), _dqt]);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(_contains(out, _secret.codeUnits), isFalse);
        final exifAt = 2 + _app0.length;
        expect(out.sublist(exifAt, exifAt + 10),
            [0xFF, 0xE1, 0x00, 0x22, ...'Exif'.codeUnits, 0, 0]);
        // Orientation tag 0x0112 = 6 in the big-endian minimal IFD0.
        expect(out.sublist(exifAt + 20, exifAt + 32),
            [0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0]);
        expect(out.sublist(exifAt + 36), [..._dqt, ..._scan]);
      });
    }

    test('drops an Orientation of 1 entirely', () {
      final input = _jpeg([_exifApp1(orientation: 1), _dqt]);

      expect(stripReportImageMetadata(input, ReportImageFormat.jpeg),
          [0xFF, 0xD8, ..._dqt, ..._scan]);
    });

    test('leaves a JPEG without metadata byte-identical', () {
      final input = _jpeg([_app0, _dqt]);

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
      final dht = _segment(0xC4, List.filled(17, 0));
      final input = Uint8List.fromList([
        0xFF, 0xD8, ..._app0, ..._dqt, //
        ...scan1, ...data1,
        ..._exifApp1(orientation: 6), ..._iptc, ..._xmp, ...dht,
        ...scan2, ...data2,
        0xFF, 0xD9,
      ]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

      expect(_contains(out, _secret.codeUnits), isFalse);
      // Orientation is only taken from the header, as decoders do; the
      // between-scans EXIF is dropped without being written back.
      expect(out, [
        0xFF, 0xD8, ..._app0, ..._dqt, //
        ...scan1, ...data1, ...dht, ...scan2, ...data2,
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

    // Third review of #606: the stripper is an allow-list. Every segment that
    // is not needed to decode the pixels is dropped, wherever it sits.
    group('keeps only the segments a decoder needs', () {
      final icc = _segment(0xE2, [
        ...'ICC_PROFILE'.codeUnits, 0, 1, 1, ...List.filled(20, 3), //
      ]);
      final adobe =
          _segment(0xEE, [...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, 2]);
      final dht = _segment(0xC4, List.filled(17, 0));
      final sof = _segment(0xC0, [8, 0, 1, 0, 1, 1, 1, 0x11, 0]);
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
      };

      for (final MapEntry(key: name, value: leak) in leaks.entries) {
        test('drops $name', () {
          final input = _jpeg([_app0, icc, adobe, leak, _dqt, sof, dht]);
          expect(_contains(input, _secret.codeUnits), isTrue);

          final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

          expect(_contains(out, _secret.codeUnits), isFalse);
          expect(out, [
            0xFF, 0xD8, ..._app0, ...icc, ...adobe, ..._dqt, ...sof, ...dht, //
            ..._scan,
          ]);
        });
      }

      test('drops metadata segments between the scans too', () {
        final scan1 = _segment(0xDA, [1, 1, 0, 0, 0, 0]);
        final input = Uint8List.fromList([
          0xFF, 0xD8, ..._app0, ..._dqt, ...sof, ...dri, //
          ...scan1, 0x12, 0xFF, 0xD0, 0x34,
          for (final leak in leaks.values) ...leak,
          ...dht, ..._scan,
        ]);

        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);

        expect(_contains(out, _secret.codeUnits), isFalse);
        expect(out, [
          0xFF, 0xD8, ..._app0, ..._dqt, ...sof, ...dri, //
          ...scan1, 0x12, 0xFF, 0xD0, 0x34, ...dht, ..._scan,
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
          ..._dqt, ..._scan,
        ]);
      });

      test('keeps only the 12 defined bytes of an Adobe APP14', () {
        final padded = _segment(0xEE, [
          ...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, 2, ..._secret.codeUnits,
        ]);
        final out = stripReportImageMetadata(
            _jpeg([padded, _dqt]), ReportImageFormat.jpeg);
        expect(out, [0xFF, 0xD8, ...adobe, ..._dqt, ..._scan]);
      });

      test('keeps the minimal Orientation EXIF after the JFIF APP0', () {
        final input = _jpeg([
          _app0, leaks.values.first, _exifApp1(orientation: 3), icc, _dqt,
        ]);
        final out = stripReportImageMetadata(input, ReportImageFormat.jpeg);
        expect(_contains(out, _secret.codeUnits), isFalse);
        final exifAt = 2 + _app0.length;
        expect(out.sublist(exifAt + 20, exifAt + 32),
            [0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 3, 0, 0]);
        expect(out.sublist(exifAt + 36), [...icc, ..._dqt, ..._scan]);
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
          0xFF, 0xD8, ..._dqt, ..._segment(0xDA, [1, 1, 0, 0, 63, 0]), 0x12,
          ..._exifApp1().sublist(0, 20),
        ]),
        // A marker the stream cannot contain where a segment is expected.
        Uint8List.fromList([0xFF, 0xD8, ..._dqt, 0xFF, 0xD8, ..._scan]),
      ]) {
        expect(
          () => stripReportImageMetadata(bytes, ReportImageFormat.jpeg),
          throwsA(isA<UnsupportedReportImageException>()),
        );
      }
    });
  });

  group('stripReportImageMetadata PNG', () {
    test('removes eXIf and text chunks and keeps the rest', () {
      final ihdr = _pngChunk('IHDR', List.filled(13, 1));
      final idat = _pngChunk('IDAT', [9, 8, 7]);
      final iend = _pngChunk('IEND', []);
      final input = Uint8List.fromList([
        ..._pngSignature, ...ihdr,
        ..._pngChunk('eXIf', _exifApp1().sublist(10)),
        ..._pngChunk('tEXt', [...'Location'.codeUnits, 0, ..._secret.codeUnits]),
        ..._pngChunk('iTXt', _secret.codeUnits),
        ..._pngChunk('zTXt', _secret.codeUnits),
        ...idat, ...iend,
      ]);

      final out = stripReportImageMetadata(input, ReportImageFormat.png);

      expect(out, [..._pngSignature, ...ihdr, ...idat, ...iend]);
    });

    // Third review of #606: only the critical chunks and a short list of
    // rendering chunks are kept; private, text and unknown chunks are dropped.
    test('keeps only the critical and rendering chunks', () {
      final kept = [
        _pngChunk('IHDR', [0, 0, 0, 2, 0, 0, 0, 1, 8, 3, 0, 0, 0]),
        _pngChunk('gAMA', [0, 0, 0xB1, 0x8F]),
        _pngChunk('cHRM', List.filled(32, 1)),
        _pngChunk('sRGB', [0]),
        _pngChunk('iCCP', [...'icc'.codeUnits, 0, 0, 0x78, 0x9C, 3, 0]),
        _pngChunk('sBIT', [8, 8, 8]),
        _pngChunk('cICP', [1, 13, 0, 1]),
        _pngChunk('PLTE', [1, 2, 3, 4, 5, 6]),
        _pngChunk('tRNS', [0, 255]),
        _pngChunk('bKGD', [1]),
        _pngChunk('pHYs', [0, 0, 0x0B, 0x13, 0, 0, 0x0B, 0x13, 1]),
        _pngChunk('IDAT', [9, 8, 7]),
      ];
      final dropped = [
        _pngChunk('prVt', _secret.codeUnits), // private ancillary chunk
        _pngChunk('caBX', _secret.codeUnits), // C2PA manifest store
        _pngChunk('tIME', [7, 0xEA, 12, 23, 12, 0, 0]),
        _pngChunk('acTL', [0, 0, 0, 1, 0, 0, 0, 0]),
        _pngChunk('gAMA', [0, 0, 0xB1, 0x8F, ..._secret.codeUnits]), // oversize
        _pngChunk('pHYs', [..._secret.codeUnits]), // wrong size
      ];
      final iend = _pngChunk('IEND', []);
      final input = Uint8List.fromList([
        ..._pngSignature, ...kept[0], ...dropped[0], //
        for (final c in kept.skip(1)) ...c,
        for (final c in dropped.skip(1)) ...c,
        ...iend,
      ]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.png);

      expect(out, [..._pngSignature, for (final c in kept) ...c, ...iend]);
    });

    test('a PNG without IEND is unsupported', () {
      final input = Uint8List.fromList(
        [..._pngSignature, ..._pngChunk('IHDR', List.filled(13, 1))],
      );
      expect(
        () => stripReportImageMetadata(input, ReportImageFormat.png),
        throwsA(isA<UnsupportedReportImageException>()),
      );
    });
  });

  group('stripReportImageMetadata WebP', () {
    test('removes EXIF and XMP chunks, clears their flags, fixes the size', () {
      final vp8 = _riffChunk('VP8 ', [1, 2, 3, 4, 5]); // odd: padded
      final input = _riff([
        _riffChunk('VP8X', [0x0C | 0x10, 0, 0, 0, 1, 0, 0, 1, 0, 0]),
        vp8,
        _riffChunk('EXIF', _exifApp1().sublist(10)),
        _riffChunk('XMP ', _secret.codeUnits),
      ]);

      final out = stripReportImageMetadata(input, ReportImageFormat.webp);

      expect(out, _riff([
        _riffChunk('VP8X', [0x10, 0, 0, 0, 1, 0, 0, 1, 0, 0]),
        vp8,
      ]));
      expect(_contains(out, _secret.codeUnits), isFalse);
    });

    // Third review of #606: only the image chunks are kept, also inside the
    // frames of an animation.
    test('keeps only the image chunks, also inside animation frames', () {
      final iccp = _riffChunk('ICCP', [1, 2, 3, 4]);
      final anim = _riffChunk('ANIM', [0, 0, 0, 0, 0, 0]);
      final alph = _riffChunk('ALPH', [0, 7, 7]);
      final vp8 = _riffChunk('VP8 ', [1, 2, 3, 4, 5]);
      final vp8l = _riffChunk('VP8L', [0x2F, 0, 0, 0, 0]);
      final unknown = _riffChunk('ABCD', _secret.codeUnits);
      const frameHeader = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 100, 0, 0, 0];
      final input = _riff([
        _riffChunk('VP8X', [0x3E, 0, 0, 0, 1, 0, 0, 1, 0, 0]),
        iccp, anim, unknown,
        _riffChunk('ANMF', [...frameHeader, ...alph, ...vp8, ...unknown]),
        _riffChunk('ANMF', [...frameHeader, ...unknown, ...vp8l]),
        _riffChunk('EXIF', _exifApp1().sublist(10)),
        _riffChunk('XMP ', _secret.codeUnits),
      ]);
      expect(_contains(input, _secret.codeUnits), isTrue);

      final out = stripReportImageMetadata(input, ReportImageFormat.webp);

      expect(_contains(out, _secret.codeUnits), isFalse);
      expect(out, _riff([
        _riffChunk('VP8X', [0x32, 0, 0, 0, 1, 0, 0, 1, 0, 0]),
        iccp, anim,
        _riffChunk('ANMF', [...frameHeader, ...alph, ...vp8]),
        _riffChunk('ANMF', [...frameHeader, ...vp8l]),
      ]));
    });

    test('a truncated WebP is unsupported', () {
      final full = _riff([_riffChunk('VP8 ', List.filled(20, 1))]);
      expect(
        () => stripReportImageMetadata(
          Uint8List.sublistView(full, 0, 24),
          ReportImageFormat.webp,
        ),
        throwsA(isA<UnsupportedReportImageException>()),
      );
    });
  });

  group('stripReportImageMetadata robustness', () {
    final ihdr = _pngChunk('IHDR', List.filled(13, 1));
    final samples = <ReportImageFormat, Uint8List>{
      ReportImageFormat.jpeg: Uint8List.fromList([
        0xFF, 0xD8, ..._app0, ..._exifApp1(orientation: 6), ..._dqt,
        ..._segment(0xDA, [1, 1, 0, 0, 0, 0]), 0x12, 0xFF, 0xD3, 0x34,
        ..._iptc, ..._scan,
      ]),
      ReportImageFormat.png: Uint8List.fromList([
        ..._pngSignature, ...ihdr,
        ..._pngChunk('tEXt', _secret.codeUnits),
        ..._pngChunk('IDAT', [9, 8, 7]), ..._pngChunk('IEND', []),
      ]),
      ReportImageFormat.webp: _riff([
        _riffChunk('VP8X', [0x0C, 0, 0, 0, 1, 0, 0, 1, 0, 0]),
        _riffChunk('VP8 ', [1, 2, 3, 4, 5]),
        _riffChunk('EXIF', _exifApp1().sublist(10)),
      ]),
    };

    for (final MapEntry(key: format, value: full) in samples.entries) {
      test('every truncation of a ${format.name} is rejected', () {
        expect(_contains(stripReportImageMetadata(full, format),
            _secret.codeUnits), isFalse);
        for (var n = 0; n < full.length; n++) {
          expect(
            () => stripReportImageMetadata(
                Uint8List.sublistView(full, 0, n), format),
            throwsA(isA<UnsupportedReportImageException>()),
            reason: 'first $n of ${full.length} bytes',
          );
        }
      });

      test('random byte corruption of a ${format.name} never escapes as '
          'another error', () {
        final random = Random(606);
        for (var round = 0; round < 2000; round++) {
          final bytes = Uint8List.fromList(full);
          for (var k = 1 + random.nextInt(3); k > 0; k--) {
            bytes[random.nextInt(bytes.length)] = random.nextInt(256);
          }
          try {
            stripReportImageMetadata(bytes, format);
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

  test('HEIC/HEIF is returned unchanged (follow-up issue)', () {
    final heic = _ftyp('heic', ['mif1']);
    expect(stripReportImageMetadata(heic, ReportImageFormat.heic), heic);
  });
}
