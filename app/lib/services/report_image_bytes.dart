import 'dart:typed_data';

/// Byte-level handling of a picked report image (#582, review of #606):
/// detects the real format from the file's magic bytes, and keeps only the
/// image data of a JPEG, PNG or WebP before upload (an allow-list), so EXIF
/// (including GPS), XMP, IPTC, comments, text chunks, thumbnails and any
/// other metadata are removed. HEIC/HEIF is not rewritten (#609).
///
/// Pure Dart, no image codec: the picker has already re-encoded the photo,
/// so only the container is rewritten and the pixel data is copied as is.

/// A format the `report-images` bucket accepts, with its content type and
/// object-name extension.
enum ReportImageFormat {
  jpeg('image/jpeg', 'jpeg'),
  png('image/png', 'png'),
  webp('image/webp', 'webp'),
  heic('image/heic', 'heic'),
  heif('image/heif', 'heif');

  const ReportImageFormat(this.contentType, this.extension);

  final String contentType;
  final String extension;
}

/// The picked file is not an image format the bucket accepts (for example a
/// GIF or AVIF), or its bytes are not a well-formed image of that format.
class UnsupportedReportImageException implements Exception {
  const UnsupportedReportImageException(this.detail);

  final String detail;

  @override
  String toString() => 'UnsupportedReportImageException: $detail';
}

/// HEIF brands (ISO/IEC 23008-12) that carry HEVC-coded images.
const _heicBrands = {'heic', 'heix', 'heim', 'heis', 'hevc', 'hevx', 'hevm',
  'hevs'};

/// Generic HEIF brands.
const _heifBrands = {'mif1', 'msf1', 'heif'};

/// AVIF brands: a HEIF container, but a format the bucket does not accept.
const _avifBrands = {'avif', 'avis'};

/// The format of [bytes] from its magic bytes, or null when it is none of
/// [ReportImageFormat] (GIF, AVIF, BMP, a PDF, ...).
ReportImageFormat? sniffReportImageFormat(Uint8List bytes) {
  bool startsWith(List<int> magic, [int at = 0]) {
    if (bytes.length < at + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[at + i] != magic[i]) return false;
    }
    return true;
  }

  if (startsWith(const [0xFF, 0xD8, 0xFF])) return ReportImageFormat.jpeg;
  if (startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return ReportImageFormat.png;
  }
  if (startsWith('RIFF'.codeUnits) && startsWith('WEBP'.codeUnits, 8)) {
    return ReportImageFormat.webp;
  }
  if (startsWith('ftyp'.codeUnits, 4) && bytes.length >= 12) {
    // ISO BMFF `ftyp` box: size, 'ftyp', major brand, minor version, then
    // compatible brands up to the end of the box.
    final boxEnd = _u32be(bytes, 0).clamp(12, bytes.length);
    final brands = <String>{String.fromCharCodes(bytes, 8, 12)};
    for (var at = 16; at + 4 <= boxEnd; at += 4) {
      brands.add(String.fromCharCodes(bytes, at, at + 4));
    }
    if (brands.any(_avifBrands.contains)) return null;
    if (brands.any(_heicBrands.contains)) return ReportImageFormat.heic;
    if (brands.any(_heifBrands.contains)) return ReportImageFormat.heif;
  }
  return null;
}

/// [bytes] (of [format]) without location and other metadata.
///
/// JPEG, PNG and WebP are rewritten from an ALLOW-LIST: only what a decoder
/// needs to draw the pixels is kept, and every other segment or chunk is
/// dropped, whatever it holds and wherever it sits, so metadata this code
/// does not know about is removed too.
/// - JPEG: parses every segment from SOI to the first EOI, including those
///   between the scans of a progressive JPEG. Keeps the structural segments
///   (SOFn, DHT, DAC, DQT, DNL, DRI, DHP, EXP, SOS) with the entropy-coded
///   data and its RSTn markers, a JFIF APP0 (without its thumbnail), ICC
///   profile APP2s and Adobe APP14s (cut to their 12 defined bytes). Drops
///   everything else: COM, EXIF and XMP (APP1), JFXX thumbnails (APP0), MPF
///   (APP2), IPTC (APP13), C2PA (APP11), every other APPn and every unknown
///   segment, and all bytes after the first EOI. When the header EXIF had an
///   Orientation other than 1, a minimal EXIF segment with only that tag is
///   written back, so the photo is not shown rotated.
/// - PNG: keeps `IHDR`, `PLTE`, `IDAT`, `IEND` and the rendering chunks
///   `tRNS`, `gAMA`, `cHRM`, `sRGB`, `iCCP`, `sBIT`, `cICP`, `pHYs` and
///   `bKGD` (fixed-size ones only at a valid size). Drops every other chunk
///   (text, `eXIf`, `tIME`, C2PA, APNG frames, private chunks) and any bytes
///   after `IEND`.
/// - WebP: keeps `VP8 `, `VP8L`, `VP8X` (with its EXIF and XMP flags
///   cleared), `ALPH`, `ANIM`, `ICCP` and `ANMF` (keeping only `ALPH`,
///   `VP8 ` and `VP8L` inside each frame). Drops every other chunk (`EXIF`,
///   `XMP `, unknown chunks) and any bytes after the RIFF size.
/// - HEIC/HEIF: returned unchanged (#609). Its EXIF is an item addressed by
///   byte offsets in the `meta` box, which cannot be removed safely without
///   an ISO BMFF writer. The pickers re-encode to JPEG or PNG when
///   downscaling, so HEIC bytes are rare here.
///
/// For JPEG, PNG and WebP this fails closed: a container that does not parse
/// completely (truncated, a bad segment or chunk length, a JPEG without EOI,
/// a WebP RIFF size larger than the file)
/// throws [UnsupportedReportImageException], so no unparsed bytes are ever
/// copied into an upload.
Uint8List stripReportImageMetadata(Uint8List bytes, ReportImageFormat format) {
  try {
    return switch (format) {
      ReportImageFormat.jpeg => _stripJpeg(bytes),
      ReportImageFormat.png => _stripPng(bytes),
      ReportImageFormat.webp => _stripWebp(bytes),
      ReportImageFormat.heic || ReportImageFormat.heif => bytes,
    };
  } on RangeError {
    throw UnsupportedReportImageException('truncated ${format.name} file');
  } on FormatException catch (e) {
    throw UnsupportedReportImageException(e.message);
  }
}

// ── JPEG ─────────────────────────────────────────────────────────────────────

const _app0 = 0xE0;
const _app1 = 0xE1;
const _app2 = 0xE2;
const _app14 = 0xEE;
const _sos = 0xDA;
const _eoi = 0xD9;

/// `JFIF\0`, `ICC_PROFILE\0` and `Adobe`: the only APPn identifiers kept.
const _jfifId = [0x4A, 0x46, 0x49, 0x46, 0x00];
const _iccId = [
  0x49, 0x43, 0x43, 0x5F, 0x50, 0x52, 0x4F, 0x46, 0x49, 0x4C, 0x45, 0x00, //
];
const _adobeId = [0x41, 0x64, 0x6F, 0x62, 0x65];

/// The JFIF APP0 payload up to and including the thumbnail size bytes.
const _jfifHeaderLength = 14;

/// The Adobe APP14 payload: `Adobe`, version, flags0, flags1, transform.
const _adobeLength = 12;

/// Whether the non-APPn segment [marker] carries image structure a decoder
/// needs: SOFn (C0-C3, C5-C7, C9-CB, CD-CF), DHT (C4), DAC (CC), DQT (DB),
/// DNL (DC), DRI (DD), DHP (DE), EXP (DF) and SOS (DA). Everything else that
/// has a length field (COM, JPGn, the reserved codes) is dropped.
bool _isStructuralJpegSegment(int marker) =>
    (marker >= 0xC0 && marker <= 0xCF && marker != 0xC8) ||
    (marker >= 0xDA && marker <= 0xDF);

/// Walks the whole JPEG marker stream, from SOI to the first EOI, including
/// the segments between the scans of a progressive JPEG (where APPn segments
/// are allowed too), and keeps only what an ALLOW-LIST names:
/// - the structural segments ([_isStructuralJpegSegment]) and the
///   entropy-coded data after each SOS, with its RSTn markers, as is;
/// - one JFIF APP0 (`JFIF\0`) at the start, rewritten without its thumbnail;
/// - ICC profile APP2 segments (`ICC_PROFILE\0`), which colour needs;
/// - Adobe APP14 segments (`Adobe`), which CMYK/YCCK colour needs, cut to
///   their 12 defined bytes.
/// Everything else is dropped wherever it sits: COM, APP1 (EXIF, XMP), a
/// JFXX APP0 (a thumbnail with its own EXIF), APP2 MPF and other APP2s,
/// APP3-APP13 (APP11 holds C2PA content credentials, APP13 IPTC), APP15,
/// any other APP14, and every reserved or unknown segment. Bytes after the
/// first EOI (vendor trailers, MPF secondary images) are dropped too.
/// Anything that does not parse as such a stream, including a missing EOI,
/// throws, so nothing unparsed is ever copied.
Uint8List _stripJpeg(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
    throw const FormatException('not a JPEG');
  }
  final leading = BytesBuilder(copy: false); // the JFIF APP0, if first
  final rest = BytesBuilder(copy: false);
  var seenOther = false;
  var seenScan = false;
  int? orientation;
  var i = 2;
  while (true) {
    if (i >= bytes.length) throw const FormatException('no JPEG EOI');
    if (bytes[i] != 0xFF) throw const FormatException('bad JPEG marker');
    // Fill bytes: any number of 0xFF before the marker code.
    var m = i + 1;
    while (m < bytes.length && bytes[m] == 0xFF) {
      m++;
    }
    if (m >= bytes.length) throw const FormatException('no JPEG EOI');
    final marker = bytes[m];
    if (marker == _eoi) {
      if (!seenScan) throw const FormatException('no JPEG scan');
      rest.add(const [0xFF, _eoi]); // and nothing after it
      break;
    }
    // Standalone markers (TEM, RSTn) have no length field.
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      rest.add(Uint8List.sublistView(bytes, m - 1, m + 1));
      i = m + 1;
      continue;
    }
    // A stuffed zero or a second SOI cannot start a segment.
    if (marker == 0x00 || marker == 0xD8) {
      throw const FormatException('bad JPEG marker');
    }
    if (m + 2 >= bytes.length) {
      throw const FormatException('bad JPEG segment length');
    }
    final length = (bytes[m + 1] << 8) | bytes[m + 2];
    final end = m + 1 + length;
    if (length < 2 || end > bytes.length) {
      throw const FormatException('bad JPEG segment length');
    }
    final segment = Uint8List.sublistView(bytes, m - 1, end);
    final payload = Uint8List.sublistView(bytes, m + 3, end);
    if (_isStructuralJpegSegment(marker)) {
      seenOther = true;
      rest.add(segment);
    } else if (marker == _app0) {
      // Only a JFIF APP0 that comes first; a JFXX extension (a thumbnail
      // that can carry its own EXIF) or any later APP0 is dropped.
      if (!seenOther &&
          leading.isEmpty &&
          _startsWith(payload, _jfifId) &&
          payload.length >= _jfifHeaderLength) {
        leading.add(_jfifWithoutThumbnail(payload));
      }
    } else if (marker == _app2) {
      // Only ICC profile chunks; MPF and anything else is dropped.
      if (_startsWith(payload, _iccId)) {
        seenOther = true;
        rest.add(segment);
      }
    } else if (marker == _app14) {
      // Only the 12 defined bytes of an Adobe segment.
      if (_startsWith(payload, _adobeId) && payload.length >= _adobeLength) {
        seenOther = true;
        rest.add(_jpegSegment(
            _app14, Uint8List.sublistView(payload, 0, _adobeLength)));
      }
    } else if (marker == _app1 && !seenScan) {
      // EXIF, XMP: dropped. Decoders only honour the Orientation of an EXIF
      // in the header, before the first scan; it is written back below.
      orientation ??= _exifOrientation(payload);
    }
    // Anything else (COM, other APPn, reserved codes): dropped.
    i = end;
    if (marker == _sos) {
      seenScan = true;
      i = _entropyCodedEnd(bytes, i);
      rest.add(Uint8List.sublistView(bytes, end, i));
    }
  }
  final out = BytesBuilder(copy: false)
    ..add(const [0xFF, 0xD8])
    ..add(leading.takeBytes());
  if (orientation != null && orientation >= 2 && orientation <= 8) {
    out.add(_minimalExifSegment(orientation));
  }
  out.add(rest.takeBytes());
  return out.takeBytes();
}

bool _startsWith(Uint8List bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var k = 0; k < prefix.length; k++) {
    if (bytes[k] != prefix[k]) return false;
  }
  return true;
}

/// A JPEG segment: marker, big-endian length, [payload].
Uint8List _jpegSegment(int marker, Uint8List payload) {
  final length = payload.length + 2;
  return Uint8List.fromList(
      [0xFF, marker, length >> 8, length & 0xFF, ...payload]);
}

/// A JFIF APP0 segment with the version, units and density of [payload] and
/// no thumbnail (an uncompressed RGB copy of the photo the app does not need).
Uint8List _jfifWithoutThumbnail(Uint8List payload) {
  final header = Uint8List.fromList(payload.sublist(0, _jfifHeaderLength));
  header[12] = 0; // thumbnail width
  header[13] = 0; // thumbnail height
  return _jpegSegment(_app0, header);
}

/// The offset of the first marker after the entropy-coded data that starts at
/// [from]: a 0xFF that is not a stuffed `FF 00` and not a restart marker
/// `FF D0`-`FF D7` (those belong to the data). Throws when the file ends
/// first.
int _entropyCodedEnd(Uint8List bytes, int from) {
  for (var p = from; p + 1 < bytes.length; p++) {
    if (bytes[p] != 0xFF) continue;
    final next = bytes[p + 1];
    if (next == 0x00 || (next >= 0xD0 && next <= 0xD7)) {
      p++; // part of the data
      continue;
    }
    return p;
  }
  throw const FormatException('no JPEG EOI');
}

/// The Orientation (tag 0x0112) in IFD0 of an APP1 payload that starts with
/// `Exif\0\0`, or null when there is none or the payload is not EXIF.
int? _exifOrientation(Uint8List payload) {
  const header = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]; // "Exif\0\0"
  if (payload.length < header.length + 8) return null;
  for (var k = 0; k < header.length; k++) {
    if (payload[k] != header[k]) return null;
  }
  final tiff = Uint8List.sublistView(payload, header.length);
  final Endian endian;
  if (tiff[0] == 0x49 && tiff[1] == 0x49) {
    endian = Endian.little;
  } else if (tiff[0] == 0x4D && tiff[1] == 0x4D) {
    endian = Endian.big;
  } else {
    return null;
  }
  final data = ByteData.sublistView(tiff);
  try {
    if (data.getUint16(2, endian) != 42) return null;
    final ifd0 = data.getUint32(4, endian);
    final count = data.getUint16(ifd0, endian);
    for (var e = 0; e < count; e++) {
      final entry = ifd0 + 2 + e * 12;
      if (data.getUint16(entry, endian) == 0x0112 &&
          data.getUint16(entry + 2, endian) == 3) {
        return data.getUint16(entry + 8, endian);
      }
    }
  } on RangeError {
    return null;
  }
  return null;
}

/// An APP1 segment holding a big-endian EXIF with one IFD0 entry:
/// Orientation = [orientation].
Uint8List _minimalExifSegment(int orientation) => Uint8List.fromList([
      0xFF, _app1, 0x00, 0x22, // marker, length 34
      0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // "Exif\0\0"
      0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // "MM", 42, IFD0 at 8
      0x00, 0x01, // one entry
      0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, // Orientation, SHORT, 1
      0x00, orientation, 0x00, 0x00, // value, padding
      0x00, 0x00, 0x00, 0x00, // no next IFD
    ]);

// ── PNG ──────────────────────────────────────────────────────────────────────

/// The PNG chunks kept, an ALLOW-LIST: the critical chunks, and the chunks
/// that change how the pixels render. A chunk whose size is fixed by the PNG
/// specification is kept only at a valid size, so no other data rides along.
/// Everything else is dropped: text (`tEXt`, `zTXt`, `iTXt`), `eXIf`, `tIME`,
/// C2PA (`caBX`), APNG frames (the default image stays), and every private or
/// unknown chunk.
final _pngKeptChunks = <String, bool Function(int length)>{
  'IHDR': (_) => true,
  'PLTE': (_) => true,
  'IDAT': (_) => true,
  'IEND': (_) => true,
  'tRNS': (n) => n <= 256,
  'gAMA': (n) => n == 4,
  'cHRM': (n) => n == 32,
  'sRGB': (n) => n == 1,
  'iCCP': (_) => true,
  'sBIT': (n) => n >= 1 && n <= 4,
  'cICP': (n) => n == 4,
  'pHYs': (n) => n == 9,
  'bKGD': (n) => n == 1 || n == 2 || n == 6,
};

Uint8List _stripPng(Uint8List bytes) {
  const signatureLength = 8;
  final out = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(bytes, 0, signatureLength));
  var i = signatureLength;
  while (true) {
    if (i + 8 > bytes.length) throw const FormatException('no PNG IEND');
    final length = _u32be(bytes, i);
    final type = String.fromCharCodes(bytes, i + 4, i + 8);
    final end = i + 12 + length; // length, type, data, CRC
    if (end > bytes.length) throw const FormatException('bad PNG chunk');
    if (_pngKeptChunks[type]?.call(length) ?? false) {
      out.add(Uint8List.sublistView(bytes, i, end));
    }
    i = end;
    if (type == 'IEND') break;
  }
  return out.takeBytes();
}

// ── WebP ─────────────────────────────────────────────────────────────────────

const _vp8xExifFlag = 0x08;
const _vp8xXmpFlag = 0x04;

/// The top-level WebP chunks kept, an ALLOW-LIST. Everything else (`EXIF`,
/// `XMP `, unknown chunks) is dropped.
const _webpKeptChunks = {'VP8 ', 'VP8L', 'VP8X', 'ALPH', 'ANIM', 'ANMF', 'ICCP'};

/// The chunks kept inside an `ANMF` frame, after its 16-byte header.
const _webpKeptFrameChunks = {'VP8 ', 'VP8L', 'ALPH'};

/// The 16-byte header of an `ANMF` payload: offsets, size, duration, flags.
const _anmfHeaderLength = 16;

Uint8List _stripWebp(Uint8List bytes) {
  const headerLength = 12; // "RIFF", size, "WEBP"
  final riffEnd = 8 + _u32le(bytes, 4);
  if (riffEnd < headerLength || riffEnd > bytes.length) {
    throw const FormatException('bad WebP RIFF size');
  }
  final out = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(bytes, 0, headerLength));
  _forEachRiffChunk(bytes, headerLength, riffEnd, (type, chunk, payload) {
    if (!_webpKeptChunks.contains(type)) return;
    if (type == 'VP8X') {
      final copy = Uint8List.fromList(chunk);
      copy[8] &= ~(_vp8xExifFlag | _vp8xXmpFlag) & 0xFF;
      out.add(copy);
    } else if (type == 'ANMF') {
      out.add(_stripAnmf(payload));
    } else {
      out.add(chunk);
    }
  });
  final result = out.takeBytes();
  ByteData.sublistView(result).setUint32(4, result.length - 8, Endian.little);
  return result;
}

/// An `ANMF` chunk with the frame header of [payload] and only its
/// [_webpKeptFrameChunks].
Uint8List _stripAnmf(Uint8List payload) {
  if (payload.length < _anmfHeaderLength) {
    throw const FormatException('bad WebP ANMF chunk');
  }
  final frame = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(payload, 0, _anmfHeaderLength));
  _forEachRiffChunk(payload, _anmfHeaderLength, payload.length,
      (type, chunk, _) {
    if (_webpKeptFrameChunks.contains(type)) frame.add(chunk);
  });
  final body = frame.takeBytes();
  return Uint8List.fromList([
    ...'ANMF'.codeUnits,
    body.length & 0xFF, body.length >> 8 & 0xFF, //
    body.length >> 16 & 0xFF, body.length >> 24 & 0xFF,
    ...body,
    if (body.length.isOdd) 0,
  ]);
}

/// Calls [visit] with the type, the whole chunk (header, payload, padding)
/// and the payload of every RIFF chunk in `bytes[from, to)`. Throws when a
/// chunk does not fit exactly.
void _forEachRiffChunk(
  Uint8List bytes,
  int from,
  int to,
  void Function(String type, Uint8List chunk, Uint8List payload) visit,
) {
  var i = from;
  while (i < to) {
    if (i + 8 > to) throw const FormatException('bad WebP chunk');
    final type = String.fromCharCodes(bytes, i, i + 4);
    final size = _u32le(bytes, i + 4);
    final end = i + 8 + size + (size & 1); // chunks are padded to even size
    if (end > to) throw const FormatException('bad WebP chunk');
    visit(type, Uint8List.sublistView(bytes, i, end),
        Uint8List.sublistView(bytes, i + 8, i + 8 + size));
    i = end;
  }
}

int _u32be(Uint8List b, int at) =>
    ByteData.sublistView(b).getUint32(at, Endian.big);

int _u32le(Uint8List b, int at) =>
    ByteData.sublistView(b).getUint32(at, Endian.little);
