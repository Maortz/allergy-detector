import 'dart:typed_data';

/// Byte-level handling of a picked report image (#582, review of #606):
/// detects the real format from the file's magic bytes, and removes the
/// metadata (EXIF, including GPS, XMP, IPTC, text chunks) before upload.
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
/// - JPEG: parses every segment from SOI to the first EOI, including those
///   between the scans of a progressive JPEG, and drops every APP1 (EXIF,
///   XMP) and APP13 (IPTC) segment among them. Bytes after the first EOI are
///   dropped. When the header EXIF had an Orientation other than 1, a
///   minimal EXIF segment with only that tag is written back, so the photo
///   is not shown rotated.
/// - PNG: drops the `eXIf`, `tEXt`, `zTXt` and `iTXt` chunks, and any bytes
///   after `IEND`.
/// - WebP: drops the `EXIF` and `XMP ` chunks, clears their `VP8X` flags,
///   and drops any bytes after the RIFF size.
/// - HEIC/HEIF: returned unchanged. Its EXIF is an item addressed by byte
///   offsets in the `meta` box, which cannot be removed safely without an
///   ISO BMFF writer. The pickers re-encode to JPEG or PNG when downscaling,
///   so HEIC bytes are rare here.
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
const _app13 = 0xED;
const _sos = 0xDA;
const _eoi = 0xD9;

/// Walks the whole JPEG marker stream, from SOI to the first EOI, including
/// the segments between the scans of a progressive JPEG (where APPn segments
/// are allowed too). Entropy-coded data after each SOS is copied as is, up to
/// the next marker. Bytes after the first EOI (vendor trailers, MPF secondary
/// images) are dropped. Anything that does not parse as such a stream,
/// including a missing EOI, throws, so nothing unparsed is ever copied.
Uint8List _stripJpeg(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
    throw const FormatException('not a JPEG');
  }
  final leading = BytesBuilder(copy: false); // APP0 (JFIF) segments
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
    if (marker == _app1) {
      // EXIF, XMP: dropped wherever they are. Decoders only honour the
      // Orientation of an EXIF in the header, before the first scan.
      if (!seenScan) {
        orientation ??=
            _exifOrientation(Uint8List.sublistView(bytes, m + 3, end));
      }
    } else if (marker == _app13) {
      // IPTC / Photoshop: dropped.
    } else if (marker == _app0 && !seenOther) {
      leading.add(segment);
    } else {
      seenOther = true;
      rest.add(segment);
    }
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

const _pngMetadataChunks = {'eXIf', 'tEXt', 'zTXt', 'iTXt'};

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
    if (!_pngMetadataChunks.contains(type)) {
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

Uint8List _stripWebp(Uint8List bytes) {
  const headerLength = 12; // "RIFF", size, "WEBP"
  final riffEnd = 8 + _u32le(bytes, 4);
  if (riffEnd < headerLength || riffEnd > bytes.length) {
    throw const FormatException('bad WebP RIFF size');
  }
  final out = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(bytes, 0, headerLength));
  var i = headerLength;
  while (i < riffEnd) {
    if (i + 8 > riffEnd) throw const FormatException('bad WebP chunk');
    final type = String.fromCharCodes(bytes, i, i + 4);
    final size = _u32le(bytes, i + 4);
    final end = i + 8 + size + (size & 1); // chunks are padded to even size
    if (end > riffEnd) throw const FormatException('bad WebP chunk');
    if (type == 'VP8X') {
      final chunk = Uint8List.fromList(bytes.sublist(i, end));
      chunk[8] &= ~(_vp8xExifFlag | _vp8xXmpFlag) & 0xFF;
      out.add(chunk);
    } else if (type != 'EXIF' && type != 'XMP ') {
      out.add(Uint8List.sublistView(bytes, i, end));
    }
    i = end;
  }
  final result = out.takeBytes();
  ByteData.sublistView(result).setUint32(4, result.length - 8, Endian.little);
  return result;
}

int _u32be(Uint8List b, int at) =>
    ByteData.sublistView(b).getUint32(at, Endian.big);

int _u32le(Uint8List b, int at) =>
    ByteData.sublistView(b).getUint32(at, Endian.little);
