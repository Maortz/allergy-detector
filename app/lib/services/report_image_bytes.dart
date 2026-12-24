import 'dart:math' show min;
import 'dart:typed_data';

/// Byte-level handling of a picked report image (#582, review of #606):
/// detects the real format from the file's magic bytes, and keeps only the
/// image data of a JPEG, PNG or WebP before upload (an allow-list), so EXIF
/// (including GPS), XMP, IPTC, comments, text chunks, thumbnails and any
/// other metadata are removed. In a HEIC/HEIF the EXIF and XMP items are
/// overwritten in place (#609).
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
  if (startsWith(_pngSignature)) return ReportImageFormat.png;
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
/// does not know about is removed too. A kept segment or chunk must have
/// exactly the size its own fields define, so no extra bytes ride along in
/// it; fields the decoders ignore (reserved bits, padding, names) are
/// rewritten, and a kept chunk that would repeat one already kept is
/// dropped.
/// - JPEG: parses every segment from SOI to the first EOI, including those
///   between the scans of a progressive JPEG. Keeps one SOFn (baseline,
///   extended, progressive or lossless), DHT, DQT, DAC, DRI and SOS, each
///   exactly as long as its tables, with the entropy-coded data and its RSTn
///   markers (fill bytes removed); a JFIF APP0 (rewritten without its
///   thumbnail); one Adobe APP14 (cut to its 12 defined bytes); and the ICC
///   profile of the header's APP2s, when they number one profile, cut to the
///   size its header declares and written back in chunks. Drops everything
///   else: COM, EXIF and XMP (APP1), JFXX thumbnails (APP0), MPF (APP2),
///   IPTC (APP13), C2PA (APP11), every other APPn, DNL, TEM, unknown
///   segments, and all bytes after the first EOI.
///   When the header's first EXIF APP1 (the first that starts with `Exif\0`
///   and has data after its pad byte, the only one the engine reads) had an
///   Orientation other than 1, a
///   minimal EXIF segment with only that tag is written back, so the photo
///   is not shown rotated. Hierarchical JPEG (DHP, EXP, differential SOFn),
///   which no platform decoder reads, is unsupported.
/// - PNG: every chunk's CRC is checked. Keeps `IHDR` (exactly 13 bytes),
///   the `PLTE` of an indexed image (1-256 entries of 3 bytes, before
///   `IDAT`), `IDAT` (consecutive) and `IEND` (empty); any other size, a bad
///   CRC or order, an indexed image without `PLTE`, or an unknown critical
///   chunk makes the file unsupported. As libpng draws it, an indexed
///   palette over 2^bit depth entries is cut to that many (a new chunk and
///   CRC), and any `PLTE` in a greyscale or truecolour image (well-formed or
///   not, repeated, or after `IDAT`; #625) is dropped. Keeps
///   the rendering chunks `gAMA`, `cHRM`, `sRGB`, `iCCP`, `sBIT`, `cICP`,
///   `tRNS`, `bKGD` and `pHYs` only once each, before `IDAT`, in their
///   specified place, with a valid CRC and at the exact size the colour type
///   defines (`iCCP` at most 1 MiB, its profile name rewritten; a greyscale
///   or RGB `tRNS` rewritten with each sample masked to the bit depth, as
///   decoders read it); otherwise
///   they are dropped. Drops every other chunk (text, `eXIf`, `tIME`, C2PA,
///   APNG frames, private chunks) and any bytes after `IEND`.
/// - WebP: a simple file keeps only its `VP8 ` or `VP8L` chunk, which is all
///   a decoder reads. An extended file keeps `VP8X` (exactly 10 bytes, with
///   its reserved bits cleared and its flags set from what is kept), one
///   `ICCP` (cut to its profile's declared size), one `ANIM` (its 6 bytes),
///   the image (`ALPH` + `VP8 `, or `VP8L`) or the `ANMF` frames (keeping
///   only `ALPH`, `VP8 ` and `VP8L` inside each). Drops every other chunk
///   (`EXIF`, `XMP `, unknown chunks) and any bytes after the RIFF size;
///   padding is zeroed.
///   An EXIF Orientation other than 1 that the engine applies (in the first
///   `EXIF` chunk, under the EXIF flag, a bare TIFF block) is written back
///   as a minimal `EXIF` chunk with only that tag, as for JPEG.
/// - HEIC/HEIF (#609): its EXIF and XMP are items of the `meta` box, whose
///   bytes `iloc` addresses by offset, so they are overwritten in place and
///   no offset changes: the file keeps its size and every other byte. Each
///   `Exif` item keeps its TIFF-header offset (and an `Exif\0\0` prefix) and
///   gets a minimal TIFF block with only the Orientation (when it was not
///   1) or an empty one; the rest of it is zeroed, GPS included. Each `mime`
///   item (XMP) is zeroed. The image items, `irot`/`imir` (which carry the
///   orientation a HEIF decoder applies) and every other box are untouched.
///   The pickers re-encode to JPEG or PNG when downscaling, so HEIC bytes
///   are rare here.
///
/// The pixel data itself (JPEG entropy-coded data, PNG `IDAT` and palette
/// entries, the WebP bitstreams, the HEIF image items) and the contents of
/// the colour profile are copied as is, without decoding.
///
/// This fails closed: a container that does not parse completely
/// (truncated, a bad segment, chunk or box length, a JPEG without EOI, a
/// WebP RIFF size larger than the file, a HEIF without one `meta`, `iinf`
/// and `iloc`, a HEIF item whose data is not in this file's `mdat` or
/// `idat`, an `Exif` or `mime` item that overlaps another item, or more
/// than 65,536 item extents) throws [UnsupportedReportImageException].
/// For JPEG, PNG and WebP no unparsed bytes are ever copied into an
/// upload; for HEIF every byte outside the `Exif` and `mime` items is
/// copied as is.
Uint8List stripReportImageMetadata(Uint8List bytes, ReportImageFormat format) {
  try {
    return switch (format) {
      ReportImageFormat.jpeg => _stripJpeg(bytes),
      ReportImageFormat.png => _stripPng(bytes),
      ReportImageFormat.webp => _stripWebp(bytes),
      ReportImageFormat.heic || ReportImageFormat.heif => _stripHeif(bytes),
    };
  } on RangeError {
    throw UnsupportedReportImageException('truncated ${format.name} file');
  } on FormatException catch (e) {
    throw UnsupportedReportImageException(e.message);
  }
}

// ── EXIF orientation and ICC profiles (JPEG and WebP) ───────────────────────

/// `Exif\0\0`, the header of a JPEG APP1 EXIF (and of some WebP EXIF chunks).
const _exifHeader = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00];

/// `Exif\0`: the engine takes a JPEG APP1 as EXIF from these 5 bytes alone.
const _exifId = [0x45, 0x78, 0x69, 0x66, 0x00];

/// The Orientation (tag 0x0112, 1-8) in IFD0 of the TIFF block [tiff], or
/// null when there is none, it is out of range, or [tiff] is not TIFF.
int? _tiffOrientation(Uint8List tiff) {
  if (tiff.length < 8) return null;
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
        final value = data.getUint16(entry + 8, endian);
        return value >= 1 && value <= 8 ? value : null;
      }
    }
  } on RangeError {
    return null;
  }
  return null;
}

/// A big-endian TIFF block with one IFD0 entry: Orientation = [orientation].
/// The payload of a WebP `EXIF` chunk, and of a JPEG EXIF after `Exif\0\0`.
List<int> _minimalTiff(int orientation) => [
      0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // "MM", 42, IFD0 at 8
      0x00, 0x01, // one entry
      0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, // Orientation, SHORT, 1
      0x00, orientation, 0x00, 0x00, // value, padding
      0x00, 0x00, 0x00, 0x00, // no next IFD
    ];

/// The ICC profile at the start of [data], cut to the size its header
/// declares (so no bytes after it ride along), or null when [data] does not
/// hold one: shorter than the 128-byte header and the tag count, a declared
/// size beyond [data], no `acsp` signature, or a tag outside the profile.
Uint8List? _iccProfile(Uint8List data) {
  const headerLength = 128;
  if (data.length < headerLength + 4) return null;
  final size = _u32be(data, 0);
  if (size < headerLength + 4 || size > data.length) return null;
  final profile = Uint8List.sublistView(data, 0, size);
  if (String.fromCharCodes(profile, 36, 40) != 'acsp') return null;
  final tags = _u32be(profile, headerLength);
  final tableEnd = headerLength + 4 + 12 * tags;
  if (tableEnd > size) return null;
  for (var t = headerLength + 4; t < tableEnd; t += 12) {
    final offset = _u32be(profile, t + 4);
    if (offset < tableEnd || offset + _u32be(profile, t + 8) > size) {
      return null;
    }
  }
  return profile;
}

// ── JPEG ─────────────────────────────────────────────────────────────────────

const _app0 = 0xE0;
const _app1 = 0xE1;
const _app2 = 0xE2;
const _app14 = 0xEE;
const _dht = 0xC4;
const _dac = 0xCC;
const _sos = 0xDA;
const _dqt = 0xDB;
const _dri = 0xDD;
const _eoi = 0xD9;

/// The SOFn the platform decoders read: baseline, extended, progressive and
/// lossless, Huffman (C0-C3) or arithmetic (C9-CB) coded.
const _sofMarkers = {0xC0, 0xC1, 0xC2, 0xC3, 0xC9, 0xCA, 0xCB};

/// Hierarchical-mode segments: the differential SOFn (C5-C7, CD-CF), DHP
/// (DE) and EXP (DF). libjpeg-turbo rejects them, so they are unsupported.
bool _isHierarchical(int marker) =>
    (marker >= 0xC5 && marker <= 0xC7) ||
    (marker >= 0xCD && marker <= 0xCF) ||
    marker == 0xDE ||
    marker == 0xDF;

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

/// An ICC APP2 payload: `ICC_PROFILE\0`, sequence number, count, then data.
const _iccChunkHeaderLength = 14;

/// Walks the whole JPEG marker stream, from SOI to the first EOI, including
/// the segments between the scans of a progressive JPEG (where APPn segments
/// are allowed too), and keeps only what an ALLOW-LIST names (see
/// [stripReportImageMetadata]). Anything that does not parse as such a
/// stream, including a missing EOI or a structural segment whose length does
/// not match its tables, throws, so nothing unparsed is ever copied.
Uint8List _stripJpeg(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
    throw const FormatException('not a JPEG');
  }
  Uint8List? jfif; // the JFIF APP0, if it comes before any kept segment
  Uint8List? adobe; // the first Adobe APP14 of the header
  final icc = <Uint8List>[]; // the ICC APP2 payloads of the header
  final body = BytesBuilder(copy: false); // structural segments and scans
  var seenOther = false;
  var seenFrame = false;
  var seenScan = false;
  var seenExif = false;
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
      body.add(const [0xFF, _eoi]); // and nothing after it
      break;
    }
    // Standalone markers outside a scan (TEM, a stray RSTn) mean nothing to
    // a decoder: dropped.
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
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
    var structural = true;
    if (_sofMarkers.contains(marker)) {
      if (seenFrame) throw const FormatException('a second JPEG frame');
      _checkJpegSof(payload);
      seenFrame = true;
    } else if (marker == _dht) {
      _checkJpegDht(payload);
    } else if (marker == _dqt) {
      _checkJpegDqt(payload);
    } else if (marker == _dac) {
      _checkJpegDac(payload);
    } else if (marker == _dri) {
      if (payload.length != 2) throw const FormatException('bad JPEG DRI');
    } else if (marker == _sos) {
      if (!seenFrame) throw const FormatException('a JPEG scan before SOF');
      _checkJpegSos(payload);
    } else if (_isHierarchical(marker)) {
      throw const FormatException('hierarchical JPEG');
    } else {
      structural = false;
    }
    if (structural) {
      seenOther = true;
      body.add(segment);
    } else if (marker == _app0) {
      // Only a JFIF APP0 that comes before every kept segment; a JFXX
      // extension (a thumbnail that can carry its own EXIF) or any later
      // APP0 is dropped.
      if (!seenOther &&
          jfif == null &&
          _startsWith(payload, _jfifId) &&
          payload.length >= _jfifHeaderLength) {
        jfif = _jfifWithoutThumbnail(payload);
      }
    } else if (!seenScan) {
      // Decoders read APP2 ICC, APP14 Adobe and the EXIF Orientation only in
      // the header, before the first scan; after it they are dropped.
      if (marker == _app2 && _startsWith(payload, _iccId)) {
        seenOther = true;
        icc.add(payload);
      } else if (marker == _app14 &&
          adobe == null &&
          _startsWith(payload, _adobeId) &&
          payload.length >= _adobeLength) {
        seenOther = true;
        adobe = _jpegSegment(
            _app14, Uint8List.sublistView(payload, 0, _adobeLength));
      } else if (marker == _app1 &&
          !seenExif &&
          payload.length > _exifHeader.length &&
          _startsWith(payload, _exifId)) {
        // EXIF (like XMP and every other APP1) is dropped; its Orientation
        // is written back below. The engine reads it only from the first
        // APP1 that starts with `Exif\0` and has data after the pad byte (it
        // skips an empty one), so later ones are not looked at.
        seenExif = true;
        orientation = _exifOrientation(payload);
      }
    }
    // Anything else (COM, other APPn, DNL, reserved codes): dropped.
    i = end;
    if (marker == _sos) {
      seenScan = true;
      i = _copyEntropyCoded(bytes, i, body);
    }
  }
  final out = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  if (jfif != null) out.add(jfif);
  if (orientation != null && orientation >= 2) {
    out.add(_jpegSegment(
        _app1, Uint8List.fromList([..._exifHeader, ..._minimalTiff(orientation)])));
  }
  final profile = _joinedIccProfile(icc);
  if (profile != null) {
    // Re-chunked, as libjpeg writes it: at most 65519 profile bytes each.
    const chunkData = 0xFFFF - 2 - _iccChunkHeaderLength;
    final count = (profile.length + chunkData - 1) ~/ chunkData;
    for (var k = 0; k < count; k++) {
      final part = Uint8List.sublistView(profile, k * chunkData,
          k == count - 1 ? profile.length : (k + 1) * chunkData);
      out.add(_jpegSegment(
          _app2, Uint8List.fromList([..._iccId, k + 1, count, ...part])));
    }
  }
  if (adobe != null) out.add(adobe);
  out.add(body.takeBytes());
  return out.takeBytes();
}

/// SOFn: precision, height, width, Nf, then Nf × (id, sampling, table).
void _checkJpegSof(Uint8List p) {
  if (p.length < 6 || p[5] == 0 || p.length != 6 + 3 * p[5]) {
    throw const FormatException('bad JPEG SOF');
  }
}

/// SOS: Ns (1-4), Ns × (component, tables), Ss, Se, Ah/Al.
void _checkJpegSos(Uint8List p) {
  if (p.isEmpty || p[0] < 1 || p[0] > 4 || p.length != 4 + 2 * p[0]) {
    throw const FormatException('bad JPEG SOS');
  }
}

/// DQT: one or more tables of Pq/Tq (Pq 0-1, Tq 0-3) and 64 or 128 bytes.
void _checkJpegDqt(Uint8List p) {
  if (p.isEmpty) throw const FormatException('bad JPEG DQT');
  var k = 0;
  while (k < p.length) {
    final precision = p[k] >> 4;
    if (precision > 1 || (p[k] & 0x0F) > 3) {
      throw const FormatException('bad JPEG DQT');
    }
    k += 1 + 64 * (precision + 1);
  }
  if (k != p.length) throw const FormatException('bad JPEG DQT');
}

/// DHT: one or more tables of Tc/Th (Tc 0-1, Th 0-3), 16 code counts (at
/// most 256 codes) and that many symbols.
void _checkJpegDht(Uint8List p) {
  if (p.isEmpty) throw const FormatException('bad JPEG DHT');
  var k = 0;
  while (k < p.length) {
    if (k + 17 > p.length || p[k] >> 4 > 1 || (p[k] & 0x0F) > 3) {
      throw const FormatException('bad JPEG DHT');
    }
    var codes = 0;
    for (var j = 1; j <= 16; j++) {
      codes += p[k + j];
    }
    if (codes > 256) throw const FormatException('bad JPEG DHT');
    k += 17 + codes;
  }
  if (k != p.length) throw const FormatException('bad JPEG DHT');
}

/// DAC: one or more Tc/Tb (Tc 0-1, Tb 0-3) and conditioning value pairs.
void _checkJpegDac(Uint8List p) {
  if (p.isEmpty || p.length.isOdd) throw const FormatException('bad JPEG DAC');
  for (var k = 0; k < p.length; k += 2) {
    final value = p[k + 1];
    final valid = switch (p[k] >> 4) {
      0 => (p[k] & 0x0F) <= 3 && (value & 0x0F) <= value >> 4, // DC: L <= U
      1 => (p[k] & 0x0F) <= 3 && value >= 1 && value <= 63, // AC: Kx
      _ => false,
    };
    if (!valid) throw const FormatException('bad JPEG DAC');
  }
}

/// The ICC profile the APP2 [payloads] hold together ([_iccProfile]), when
/// every chunk is numbered 1..count exactly once with the same count, as
/// decoders require; otherwise null, and they are all dropped (a decoder
/// would ignore them too).
Uint8List? _joinedIccProfile(List<Uint8List> payloads) {
  if (payloads.isEmpty) return null;
  final parts = List<Uint8List?>.filled(payloads.length, null);
  for (final p in payloads) {
    if (p.length <= _iccChunkHeaderLength) return null;
    final sequence = p[12];
    if (p[13] != payloads.length ||
        sequence < 1 ||
        sequence > payloads.length ||
        parts[sequence - 1] != null) {
      return null;
    }
    parts[sequence - 1] = Uint8List.sublistView(p, _iccChunkHeaderLength);
  }
  final joined = BytesBuilder(copy: false);
  for (final part in parts) {
    joined.add(part!);
  }
  return _iccProfile(joined.takeBytes());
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

/// Copies the entropy-coded data that starts at [from] into [out], and
/// returns the offset of the marker that ends it: a 0xFF that is not a
/// stuffed `FF 00` and not a restart marker `FF D0`-`FF D7` (those belong to
/// the data). Fill bytes (extra 0xFF before a stuffed zero or an RSTn) are
/// left out, as decoders skip them. Throws when the file ends first.
int _copyEntropyCoded(Uint8List bytes, int from, BytesBuilder out) {
  var start = from;
  var p = from;
  while (p < bytes.length) {
    if (bytes[p] != 0xFF) {
      p++;
      continue;
    }
    var q = p + 1;
    while (q < bytes.length && bytes[q] == 0xFF) {
      q++;
    }
    if (q >= bytes.length) break;
    final next = bytes[q];
    if (next == 0x00 || (next >= 0xD0 && next <= 0xD7)) {
      if (q - 1 > p) {
        // Leave out the fill bytes p .. q-2, keep the 0xFF at q-1.
        out.add(Uint8List.sublistView(bytes, start, p));
        start = q - 1;
      }
      p = q + 1;
      continue;
    }
    out.add(Uint8List.sublistView(bytes, start, p));
    return p;
  }
  throw const FormatException('no JPEG EOI');
}

/// The Orientation in an EXIF APP1 payload: `Exif\0`, one more byte (the
/// engine does not check it), then a TIFF block. Null when there is none.
int? _exifOrientation(Uint8List payload) =>
    payload.length > _exifHeader.length
        ? _tiffOrientation(Uint8List.sublistView(payload, _exifHeader.length))
        : null;

// ── PNG ──────────────────────────────────────────────────────────────────────

const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// The largest chunk length the PNG specification allows.
const _maxPngChunkLength = 0x7FFFFFFF;

/// The largest `iCCP` chunk kept. A compressed colour profile is a few KB;
/// anything larger is dropped.
const _maxIccpLength = 1 << 20;

/// The `iCCP` profile name written in place of the original one (free text
/// of up to 79 bytes that decoders ignore).
const _iccpName = 'ICC profile';

/// Valid bit depths per PNG colour type.
const _pngBitDepths = {
  0: {1, 2, 4, 8, 16}, // greyscale
  2: {8, 16}, // truecolour
  3: {1, 2, 4, 8}, // indexed
  4: {8, 16}, // greyscale with alpha
  6: {8, 16}, // truecolour with alpha
};

/// The `IHDR` fields that decide which ancillary chunk sizes are valid.
typedef _PngHeader = ({int colourType, int bitDepth});

/// Walks every chunk from the signature to `IEND` and keeps the chunks named
/// in [stripReportImageMetadata]: critical chunks at their exact size (or
/// the file is unsupported), rendering chunks only when valid (or they are
/// dropped).
Uint8List _stripPng(Uint8List bytes) {
  if (!_startsWith(bytes, _pngSignature)) {
    throw const FormatException('not a PNG');
  }
  final out = BytesBuilder(copy: false)..add(_pngSignature);
  final seen = <String>{};
  _PngHeader? header;
  var paletteEntries = 0;
  var idat = 0; // 0: none yet, 1: in the IDAT run, 2: after it
  var i = _pngSignature.length;
  while (true) {
    if (i + 12 > bytes.length) throw const FormatException('no PNG IEND');
    final length = _u32be(bytes, i);
    if (length > _maxPngChunkLength || i + 12 + length > bytes.length) {
      throw const FormatException('bad PNG chunk length');
    }
    final typeBytes = Uint8List.sublistView(bytes, i + 4, i + 8);
    if (!typeBytes.every(_isAsciiLetter)) {
      throw const FormatException('bad PNG chunk type');
    }
    final type = String.fromCharCodes(typeBytes);
    final dataEnd = i + 8 + length;
    final data = Uint8List.sublistView(bytes, i + 8, dataEnd);
    final crcOk = _crc32(bytes, i + 4, dataEnd) == _u32be(bytes, dataEnd);
    final chunk = Uint8List.sublistView(bytes, i, dataEnd + 4);
    i = dataEnd + 4;
    if (header == null && type != 'IHDR') {
      throw const FormatException('PNG does not start with IHDR');
    }
    if (idat == 1 && type != 'IDAT') idat = 2;
    switch (type) {
      case 'IHDR':
        if (header != null || length != 13 || !crcOk) {
          throw const FormatException('bad PNG IHDR');
        }
        header = _checkPngHeader(data);
        out.add(chunk);
      case 'PLTE':
        if (!crcOk) throw const FormatException('bad PNG PLTE');
        if (header!.colourType != 3) {
          // Greyscale or truecolour (#625): the engine draws without the
          // PLTE (at most a suggested palette), so any PLTE is dropped, even
          // one that is malformed, repeated or after IDAT. Its bytes are
          // never copied. One before IDAT still counts as seen, as libpng
          // counts it, so the colour-space chunks after it stay dropped.
          break;
        }
        final entries = length ~/ 3;
        if (seen.contains(type) ||
            idat != 0 ||
            length == 0 ||
            length % 3 != 0 ||
            entries > 256) {
          throw const FormatException('bad PNG PLTE');
        }
        // libpng cuts an indexed palette to 2^bit depth entries; the pixel
        // indices cannot reach past that, so the image is drawn the same.
        paletteEntries = min(entries, 1 << header.bitDepth);
        out.add(paletteEntries == entries
            ? chunk
            : _pngChunk(
                'PLTE', Uint8List.sublistView(data, 0, 3 * paletteEntries)));
      case 'IDAT':
        if (idat == 2 ||
            !crcOk ||
            (header!.colourType == 3 && paletteEntries == 0)) {
          throw const FormatException('bad PNG IDAT');
        }
        idat = 1;
        out.add(chunk);
      case 'IEND':
        if (length != 0 || idat == 0 || !crcOk) {
          throw const FormatException('bad PNG IEND');
        }
        out.add(chunk);
        return out.takeBytes();
      default:
        // An unknown critical chunk (upper-case first letter): a decoder
        // could not draw the file either.
        if (typeBytes[0] < 0x61) {
          throw FormatException('unknown critical PNG chunk $type');
        }
        // Only the first valid one is kept, as decoders read it.
        if (crcOk &&
            idat == 0 &&
            !seen.contains(type) &&
            _isKeptPngAncillary(type, data, header!, paletteEntries,
                afterPalette: seen.contains('PLTE'))) {
          out.add(switch (type) {
            'iCCP' => _renamedIccp(data),
            'tRNS' when header.colourType != 3 =>
              _maskedTrns(chunk, data, header.bitDepth),
            _ => chunk,
          });
          seen.add(type);
        }
        continue;
    }
    seen.add(type);
  }
}

bool _isAsciiLetter(int b) => (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A);

_PngHeader _checkPngHeader(Uint8List d) {
  final width = _u32be(d, 0);
  final height = _u32be(d, 4);
  final bitDepth = d[8];
  final colourType = d[9];
  if (width == 0 ||
      height == 0 ||
      width > _maxPngChunkLength ||
      height > _maxPngChunkLength ||
      !(_pngBitDepths[colourType]?.contains(bitDepth) ?? false) ||
      d[10] != 0 || // compression
      d[11] != 0 || // filter
      d[12] > 1) {
    // interlace
    throw const FormatException('bad PNG IHDR');
  }
  return (colourType: colourType, bitDepth: bitDepth);
}

/// Whether the ancillary chunk [type] with [data] is one of the rendering
/// chunks kept, at the exact size and in the place the PNG specification
/// gives it for this image. The colour-space chunks come before `PLTE`;
/// `tRNS` and `bKGD` are bounded by the colour type and the palette.
bool _isKeptPngAncillary(
  String type,
  Uint8List data,
  _PngHeader header,
  int paletteEntries, {
  required bool afterPalette,
}) {
  final n = data.length;
  final colourType = header.colourType;
  // Greyscale or RGB samples, two bytes each, below 2^bit depth.
  bool samples(int count) {
    if (n != 2 * count) return false;
    for (var k = 0; k < n; k += 2) {
      if ((data[k] << 8 | data[k + 1]) >= 1 << header.bitDepth) return false;
    }
    return true;
  }

  return switch (type) {
    'gAMA' => !afterPalette && n == 4 && _u32be(data, 0) != 0,
    'cHRM' => !afterPalette && n == 32,
    'sRGB' => !afterPalette && n == 1 && data[0] <= 3,
    'cICP' => !afterPalette && n == 4 && data[2] == 0 && data[3] <= 1,
    'iCCP' => !afterPalette && n <= _maxIccpLength && _iccpStream(data) != null,
    'sBIT' => !afterPalette &&
        n == const {0: 1, 2: 3, 3: 3, 4: 2, 6: 4}[colourType] &&
        data.every((b) => b >= 1 && b <= (colourType == 3 ? 8 : header.bitDepth)),
    // Any sample value: decoders mask it to the bit depth (see _maskedTrns).
    'tRNS' => switch (colourType) {
        0 => n == 2,
        2 => n == 6,
        3 => n >= 1 && n <= paletteEntries,
        _ => false, // forbidden with an alpha channel
      },
    'bKGD' => switch (colourType) {
        3 => n == 1 && data[0] < paletteEntries,
        0 || 4 => samples(1),
        _ => samples(3),
      },
    'pHYs' => n == 9 && data[8] <= 1,
    _ => false,
  };
}

/// The offset of the zlib stream in an `iCCP` [data]: after a profile name
/// of 1-79 printable Latin-1 bytes, its NUL and compression method 0, with a
/// valid deflate zlib header. Null when [data] is not that.
int? _iccpStream(Uint8List data) {
  final nul = data.indexOf(0);
  if (nul < 1 || nul > 79 || nul + 4 > data.length || data[nul + 1] != 0) {
    return null;
  }
  for (var k = 0; k < nul; k++) {
    final b = data[k];
    if (b < 0x20 || (b > 0x7E && b < 0xA1)) return null;
  }
  final cmf = data[nul + 2];
  final flg = data[nul + 3];
  if (cmf & 0x0F != 8 || cmf >> 4 > 7 || (cmf << 8 | flg) % 31 != 0 ||
      flg & 0x20 != 0) {
    return null;
  }
  return nul + 2;
}

/// An `iCCP` chunk with the profile of [data] under the name [_iccpName].
Uint8List _renamedIccp(Uint8List data) => _pngChunk('iCCP', [
      ..._iccpName.codeUnits, 0, 0, // name, NUL, compression method
      ...Uint8List.sublistView(data, _iccpStream(data)!),
    ]);

/// A greyscale or RGB `tRNS` [chunk] with each two-byte sample of [data]
/// masked to [bitDepth], as the PNG specification tells decoders to read it
/// (the engine does): a new chunk and CRC when a high bit was set, else
/// [chunk] itself (always at 16 bits).
Uint8List _maskedTrns(Uint8List chunk, Uint8List data, int bitDepth) {
  final mask = (1 << bitDepth) - 1;
  final masked = Uint8List(data.length);
  var changed = false;
  for (var k = 0; k < data.length; k += 2) {
    final sample = data[k] << 8 | data[k + 1];
    changed |= sample & mask != sample;
    masked[k] = (sample & mask) >> 8;
    masked[k + 1] = sample & mask & 0xFF;
  }
  return changed ? _pngChunk('tRNS', masked) : chunk;
}

/// A PNG chunk: length, [type], [data], CRC.
Uint8List _pngChunk(String type, List<int> data) {
  final chunk = Uint8List(12 + data.length);
  final view = ByteData.sublistView(chunk)..setUint32(0, data.length);
  chunk.setAll(4, type.codeUnits);
  chunk.setAll(8, data);
  view.setUint32(8 + data.length, _crc32(chunk, 4, 8 + data.length));
  return chunk;
}

/// The CRC-32 table of the PNG specification (polynomial 0xEDB88320).
final _crcTable = Uint32List.fromList(List.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
}));

/// The CRC-32 of `bytes[start, end)`, as a PNG chunk stores it.
int _crc32(Uint8List bytes, int start, int end) {
  var c = 0xFFFFFFFF;
  for (var k = start; k < end; k++) {
    c = _crcTable[(c ^ bytes[k]) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

// ── WebP ─────────────────────────────────────────────────────────────────────

const _vp8xIccFlag = 0x20;
const _vp8xAlphaFlag = 0x10;
const _vp8xExifFlag = 0x08;
const _vp8xAnimationFlag = 0x02;

/// The `VP8X` payload: flags, 3 reserved bytes, canvas width and height.
const _vp8xLength = 10;

/// The `ANIM` payload: background colour and loop count.
const _animLength = 6;

/// The 16-byte header of an `ANMF` payload: offsets, size, duration, flags.
const _anmfHeaderLength = 16;

typedef _RiffChunk = ({String type, Uint8List payload});

Uint8List _stripWebp(Uint8List bytes) {
  const headerLength = 12; // "RIFF", size, "WEBP"
  if (bytes.length < headerLength ||
      !_startsWith(bytes, 'RIFF'.codeUnits) ||
      String.fromCharCodes(bytes, 8, 12) != 'WEBP') {
    throw const FormatException('not a WebP');
  }
  final riffEnd = 8 + _u32le(bytes, 4);
  if (riffEnd < headerLength || riffEnd > bytes.length) {
    throw const FormatException('bad WebP RIFF size');
  }
  final chunks = _riffChunks(bytes, headerLength, riffEnd);
  if (chunks.isEmpty) throw const FormatException('no WebP image');
  final first = chunks.first;
  final List<_RiffChunk> kept = switch (first.type) {
    // A simple file: decoders read only this chunk.
    'VP8 ' || 'VP8L' => [first],
    'VP8X' => _extendedWebp(first.payload, chunks.skip(1)),
    _ => throw const FormatException('bad WebP first chunk'),
  };
  final out = BytesBuilder(copy: false)
    ..add('RIFF'.codeUnits)
    ..add(const [0, 0, 0, 0]) // size, set below
    ..add('WEBP'.codeUnits);
  for (final chunk in kept) {
    out.add(_riffChunkBytes(chunk));
  }
  final result = out.takeBytes();
  ByteData.sublistView(result).setUint32(4, result.length - 8, Endian.little);
  return result;
}

/// The chunks kept from an extended WebP with [vp8x] and the chunks after
/// it: `VP8X` (flags recomputed), `ICCP`, `ANIM`, the image or the frames,
/// and a minimal `EXIF` with the Orientation, in the order the WebP
/// container specification gives.
List<_RiffChunk> _extendedWebp(Uint8List vp8x, Iterable<_RiffChunk> rest) {
  if (vp8x.length != _vp8xLength) throw const FormatException('bad WebP VP8X');
  final flags = vp8x[0];
  final animated = flags & _vp8xAnimationFlag != 0;
  _RiffChunk? iccp;
  _RiffChunk? anim;
  _RiffChunk? alph;
  final image = <_RiffChunk>[]; // ALPH + VP8, VP8L, or the ANMF frames
  int? orientation;
  var seenExif = false;
  for (final c in rest) {
    switch (c.type) {
      case 'ICCP':
        // Decoders read it only with the ICC flag; one, before the image.
        final profile = _iccProfile(c.payload);
        if (flags & _vp8xIccFlag != 0 &&
            iccp == null &&
            image.isEmpty &&
            profile != null) {
          iccp = (type: 'ICCP', payload: profile);
        }
      case 'ANIM':
        if (!animated || anim != null) break;
        if (c.payload.length < _animLength) {
          throw const FormatException('bad WebP ANIM');
        }
        anim = (
          type: 'ANIM',
          payload: Uint8List.sublistView(c.payload, 0, _animLength),
        );
      case 'ANMF':
        if (!animated) throw const FormatException('WebP frame in a still');
        image.add(_stripAnmf(c.payload));
      case 'ALPH':
        if (!animated && image.isEmpty) alph ??= c;
      case 'VP8 ' || 'VP8L':
        if (animated || image.isNotEmpty) {
          throw const FormatException('bad WebP image chunk');
        }
        if (c.type == 'VP8 ' && alph != null) image.add(alph);
        image.add(c);
      case 'EXIF':
        // Decoders read only the first, and only with the EXIF flag.
        if (!seenExif && flags & _vp8xExifFlag != 0) {
          orientation = _webpExifOrientation(c.payload);
        }
        seenExif = true;
      // XMP and unknown chunks: dropped.
    }
  }
  if (image.isEmpty || (animated && anim == null)) {
    throw const FormatException('no WebP image');
  }
  final exif = orientation != null && orientation >= 2
      ? (type: 'EXIF', payload: Uint8List.fromList(_minimalTiff(orientation)))
      : null;
  final header = Uint8List(_vp8xLength)
    ..[0] = flags & (_vp8xAlphaFlag | _vp8xAnimationFlag) |
        (iccp != null ? _vp8xIccFlag : 0) |
        (exif != null ? _vp8xExifFlag : 0)
    // bytes 1-3 are reserved: zero
    ..setRange(4, _vp8xLength, vp8x, 4); // canvas width and height
  return [
    (type: 'VP8X', payload: header),
    ?iccp,
    ?anim,
    ...image,
    ?exif,
  ];
}

/// The Orientation in a WebP `EXIF` payload, read as the engine reads it:
/// only from a payload that is a TIFF block. Some writers put `Exif\0\0`
/// first; the engine (Skia) does not apply that Orientation, so the photo is
/// drawn unrotated and none is written back.
int? _webpExifOrientation(Uint8List payload) => _tiffOrientation(payload);

/// An `ANMF` chunk with the frame header of [payload] (reserved bits
/// cleared) and only its image: `ALPH` + `VP8 `, or `VP8L`.
_RiffChunk _stripAnmf(Uint8List payload) {
  if (payload.length < _anmfHeaderLength) {
    throw const FormatException('bad WebP ANMF chunk');
  }
  final header = Uint8List.fromList(payload.sublist(0, _anmfHeaderLength));
  header[15] &= 0x03; // blending and disposal; the rest is reserved
  _RiffChunk? alph;
  _RiffChunk? bitstream;
  for (final c in _riffChunks(payload, _anmfHeaderLength, payload.length)) {
    switch (c.type) {
      case 'ALPH':
        if (bitstream == null) alph ??= c;
      case 'VP8 ' || 'VP8L':
        if (bitstream != null) {
          throw const FormatException('bad WebP ANMF chunk');
        }
        bitstream = c;
      // Unknown chunks: dropped.
    }
  }
  if (bitstream == null) throw const FormatException('bad WebP ANMF chunk');
  final frame = BytesBuilder(copy: false)..add(header);
  if (bitstream.type == 'VP8 ' && alph != null) {
    frame.add(_riffChunkBytes(alph));
  }
  frame.add(_riffChunkBytes(bitstream));
  return (type: 'ANMF', payload: frame.takeBytes());
}

/// Every RIFF chunk in `bytes[from, to)`. Throws when a chunk does not fit
/// exactly.
List<_RiffChunk> _riffChunks(Uint8List bytes, int from, int to) {
  final chunks = <_RiffChunk>[];
  var i = from;
  while (i < to) {
    if (i + 8 > to) throw const FormatException('bad WebP chunk');
    final type = String.fromCharCodes(bytes, i, i + 4);
    final size = _u32le(bytes, i + 4);
    final end = i + 8 + size + (size & 1); // chunks are padded to even size
    if (end > to) throw const FormatException('bad WebP chunk');
    chunks.add((
      type: type,
      payload: Uint8List.sublistView(bytes, i + 8, i + 8 + size),
    ));
    i = end;
  }
  return chunks;
}

/// [chunk] as bytes: type, little-endian size, payload, a zero pad byte
/// when the size is odd.
Uint8List _riffChunkBytes(_RiffChunk chunk) {
  final size = chunk.payload.length;
  final bytes = Uint8List(8 + size + (size & 1));
  bytes.setAll(0, chunk.type.codeUnits);
  ByteData.sublistView(bytes).setUint32(4, size, Endian.little);
  bytes.setAll(8, chunk.payload);
  return bytes;
}

// ── HEIC/HEIF ────────────────────────────────────────────────────────────────

/// An ISO BMFF box: its type, where its payload starts (after the size,
/// type, any 64-bit size and any `uuid` extended type) and where it ends.
typedef _Box = ({String type, int dataStart, int end});

/// A run of bytes in the file: `[start, start + length)`.
typedef _Extent = ({int start, int length});

/// Every box in `bytes[from, to)`. Throws when a box does not fit exactly.
List<_Box> _boxes(Uint8List bytes, int from, int to) {
  final boxes = <_Box>[];
  var i = from;
  while (i < to) {
    if (i + 8 > to) throw const FormatException('bad HEIF box');
    var size = _u32be(bytes, i);
    final type = String.fromCharCodes(bytes, i + 4, i + 8);
    var header = 8;
    if (size == 1) {
      // A 64-bit size: an upload is at most a few MB, so its high half is 0.
      if (i + 16 > to || _u32be(bytes, i + 8) != 0) {
        throw const FormatException('bad HEIF box');
      }
      size = _u32be(bytes, i + 12);
      header = 16;
    } else if (size == 0) {
      size = to - i; // to the end of the enclosing box or file
    }
    if (type == 'uuid') header += 16;
    if (size < header || i + size > to) {
      throw const FormatException('bad HEIF box');
    }
    boxes.add((type: type, dataStart: i + header, end: i + size));
    i += size;
  }
  return boxes;
}

/// The only box of [type] in [boxes]; throws when there is none or several.
_Box _onlyBox(List<_Box> boxes, String type) {
  final found = boxes.where((b) => b.type == type).toList();
  if (found.length != 1) throw FormatException('not one HEIF $type box');
  return found.single;
}

/// Reads big-endian fields of one box, and throws when a field would run
/// past the box's end.
class _BoxReader {
  _BoxReader(this._bytes, this._at, this._end);

  final Uint8List _bytes;
  int _at;
  final int _end;

  int get position => _at;

  int _take(int n) {
    if (_at + n > _end) throw const FormatException('bad HEIF box');
    final at = _at;
    _at += n;
    return at;
  }

  int u8() => _bytes[_take(1)];
  int u16() {
    final at = _take(2);
    return _bytes[at] << 8 | _bytes[at + 1];
  }

  int u32() => _u32be(_bytes, _take(4));
  String fourCc() {
    final at = _take(4);
    return String.fromCharCodes(_bytes, at, at + 4);
  }

  /// An `iloc` field of [size] bytes (0, 4 or 8; a 64-bit value must fit in
  /// 32 bits).
  int sized(int size) => switch (size) {
        0 => 0,
        4 => u32(),
        8 => u32() == 0 ? u32() : throw const FormatException('bad HEIF iloc'),
        _ => throw const FormatException('bad HEIF iloc'),
      };
}

/// [bytes] with the EXIF and XMP items of its `meta` box overwritten in
/// place (see [stripReportImageMetadata]). Every other byte is copied as is.
Uint8List _stripHeif(Uint8List bytes) {
  final top = _boxes(bytes, 0, bytes.length);
  if (top.isEmpty || top.first.type != 'ftyp') {
    throw const FormatException('HEIF does not start with ftyp');
  }
  final meta = _onlyBox(top, 'meta');
  // `meta` is a full box: version and flags, then its children.
  if (meta.end - meta.dataStart < 4) throw const FormatException('bad HEIF meta');
  final children = _boxes(bytes, meta.dataStart + 4, meta.end);
  final idats = children.where((b) => b.type == 'idat').toList();
  if (idats.length > 1) throw const FormatException('a second HEIF idat');

  final exifItems = <int>{};
  final mimeItems = <int>{};
  _readItemTypes(bytes, _onlyBox(children, 'iinf'), exifItems, mimeItems);

  final exif = <List<_Extent>>[];
  final mime = <List<_Extent>>[];
  // Every extent, once per metadata role it plays (so an item that is both
  // `Exif` and `mime` overlaps itself), or once as other item data.
  final spans = <({int start, int end, bool metadata})>[];
  final mdats = top.where((b) => b.type == 'mdat').toList();
  final iloc = _onlyBox(children, 'iloc');
  for (final (id, extents) in _itemExtents(bytes, iloc, children, mdats, idats)) {
    final isExif = exifItems.contains(id);
    final isMime = mimeItems.contains(id);
    if (isExif) exif.add(extents);
    if (isMime) mime.add(extents);
    for (final e in extents) {
      final end = e.start + e.length;
      if (isExif) spans.add((start: e.start, end: end, metadata: true));
      if (isMime) spans.add((start: e.start, end: end, metadata: true));
      if (!isExif && !isMime) {
        spans.add((start: e.start, end: end, metadata: false));
      }
    }
  }

  // A metadata extent that overlaps another metadata extent would make the
  // result depend on the order of the writes below, and one that overlaps
  // other item data (the image) would be overwritten: unsupported. Sorted
  // by start, an extent overlaps an earlier one exactly when it starts
  // before the furthest end so far (every length is at least 1), so one
  // sweep finds every such pair in O(n log n), however many extents a
  // crafted file declares. Two non-metadata extents may overlap.
  spans.sort((a, b) => a.start.compareTo(b.start));
  var metadataEnd = 0;
  var anyEnd = 0;
  for (final s in spans) {
    if (s.start < metadataEnd || s.metadata && s.start < anyEnd) {
      throw const FormatException('HEIF metadata that overlaps another item');
    }
    if (s.metadata && s.end > metadataEnd) metadataEnd = s.end;
    if (s.end > anyEnd) anyEnd = s.end;
  }

  final out = Uint8List.fromList(bytes);
  for (final extents in mime) {
    for (final e in extents) {
      out.fillRange(e.start, e.start + e.length, 0);
    }
  }
  for (final extents in exif) {
    final data = BytesBuilder(copy: false);
    for (final e in extents) {
      data.add(Uint8List.sublistView(bytes, e.start, e.start + e.length));
    }
    final cleaned = _cleanHeifExif(data.takeBytes());
    var at = 0;
    for (final e in extents) {
      out.setRange(e.start, e.start + e.length, cleaned, at);
      at += e.length;
    }
  }
  return out;
}

/// Adds to [exif] and [mime] the IDs of the `Exif` and `mime` (XMP) items
/// that the `infe` entries of [iinf] declare.
void _readItemTypes(
    Uint8List bytes, _Box iinf, Set<int> exif, Set<int> mime) {
  final r = _BoxReader(bytes, iinf.dataStart, iinf.end);
  final version = r.u8();
  r.u8();
  r.u16(); // flags
  final count = version == 0 ? r.u16() : r.u32();
  final entries = _boxes(bytes, r.position, iinf.end);
  if (entries.length != count || entries.any((b) => b.type != 'infe')) {
    throw const FormatException('bad HEIF iinf');
  }
  for (final infe in entries) {
    final e = _BoxReader(bytes, infe.dataStart, infe.end);
    final v = e.u8();
    e.u8();
    e.u16(); // flags
    // Versions 0 and 1 have no item type, so no Exif or mime item.
    if (v < 2) continue;
    if (v > 3) throw const FormatException('bad HEIF infe');
    final id = v == 2 ? e.u16() : e.u32();
    e.u16(); // item_protection_index
    switch (e.fourCc()) {
      case 'Exif':
        exif.add(id);
      case 'mime':
        mime.add(id);
    }
  }
}

/// The most item extents a HEIF may declare. A phone HEIC has a few dozen
/// (one per grid tile, plus Exif and XMP); the cap keeps a crafted `iloc`
/// from costing time or memory without bound.
const _maxHeifExtents = 1 << 16;

/// Each item of [iloc] with the extents of its data in the file. An extent
/// in this file (data reference 0, or a `dref` entry of the `dinf` among
/// [metaChildren] that is a self-contained `url `) must lie inside the
/// payload of one of [mdats] (construction method 0) or of the `idat` in
/// [idats] (method 1); anything else (method 2, an external file, a zero
/// "to the end" length, an extent outside those boxes, more than
/// [_maxHeifExtents] extents) throws.
List<(int, List<_Extent>)> _itemExtents(Uint8List bytes, _Box iloc,
    List<_Box> metaChildren, List<_Box> mdats, List<_Box> idats) {
  // Read only when an item names a data reference.
  late final inThisFile = _selfContainedReferences(bytes, metaChildren);
  final r = _BoxReader(bytes, iloc.dataStart, iloc.end);
  final version = r.u8();
  r.u8();
  r.u16(); // flags
  if (version > 2) throw const FormatException('bad HEIF iloc');
  final sizes = r.u16();
  final offsetSize = sizes >> 12;
  final lengthSize = sizes >> 8 & 0x0F;
  final baseOffsetSize = sizes >> 4 & 0x0F;
  final indexSize = version == 0 ? 0 : sizes & 0x0F;
  final count = version < 2 ? r.u16() : r.u32();
  final items = <(int, List<_Extent>)>[];
  var total = 0;
  for (var k = 0; k < count; k++) {
    final id = version < 2 ? r.u16() : r.u32();
    final method = version == 0 ? 0 : r.u16() & 0x0F;
    final dataReference = r.u16();
    final baseOffset = r.sized(baseOffsetSize);
    final extentCount = r.u16();
    total += extentCount;
    if (total > _maxHeifExtents) {
      throw const FormatException('too many HEIF item extents');
    }
    final extents = <_Extent>[];
    for (var x = 0; x < extentCount; x++) {
      r.sized(indexSize);
      final offset = r.sized(offsetSize);
      final length = r.sized(lengthSize);
      if (length == 0 ||
          dataReference != 0 &&
              (dataReference > inThisFile.length ||
                  !inThisFile[dataReference - 1])) {
        throw const FormatException('HEIF item data outside the file');
      }
      final List<_Box> holders;
      final int start;
      switch (method) {
        case 0:
          holders = mdats;
          start = baseOffset + offset;
        case 1 when idats.isNotEmpty:
          holders = idats;
          start = idats.single.dataStart + baseOffset + offset;
        default:
          throw const FormatException('bad HEIF item construction');
      }
      if (!_inPayload(holders, start, start + length)) {
        throw const FormatException('HEIF item data outside mdat and idat');
      }
      extents.add((start: start, length: length));
    }
    items.add((id, extents));
  }
  return items;
}

/// Whether `[start, end)` lies inside the payload of one of [boxes], which
/// are siblings in file order (so sorted and disjoint). Only the last box
/// whose payload starts at or before [start] can hold it, so a binary
/// search finds it in O(log n), however many boxes a crafted file has.
bool _inPayload(List<_Box> boxes, int start, int end) {
  var lo = 0;
  var hi = boxes.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (boxes[mid].dataStart <= start) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo > 0 && end <= boxes[lo - 1].end;
}

/// For each entry of the `dref` in the `dinf` among [metaChildren] (which
/// `iloc` numbers from 1), whether it says "this file": a `url ` entry with
/// the self-contained flag. Throws when there is no such `dref`, or it does
/// not parse.
List<bool> _selfContainedReferences(
    Uint8List bytes, List<_Box> metaChildren) {
  final dinf = _onlyBox(metaChildren, 'dinf');
  final dref = _onlyBox(_boxes(bytes, dinf.dataStart, dinf.end), 'dref');
  final r = _BoxReader(bytes, dref.dataStart, dref.end);
  r.u32(); // version and flags
  final count = r.u32();
  final entries = _boxes(bytes, r.position, dref.end);
  if (entries.length != count) throw const FormatException('bad HEIF dref');
  return [
    for (final e in entries)
      e.type == 'url ' &&
          e.end - e.dataStart >= 4 &&
          bytes[e.dataStart] == 0 && // version
          bytes[e.dataStart + 3] & 1 == 1, // flags: self-contained
  ];
}

/// An empty big-endian TIFF block: no IFD0 entries, no next IFD.
const _emptyTiff = [0x4D, 0x4D, 0x00, 0x2A, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0];

/// The HEIF `Exif` item [data] with only its Orientation: the 4-byte offset
/// of its TIFF header and an `Exif\0\0` prefix are kept, then a minimal TIFF
/// block with the Orientation when it was not 1 (or an empty one), and zeros
/// to the end. When that does not fit, every byte after the offset is zero.
Uint8List _cleanHeifExif(Uint8List data) {
  final out = Uint8List(data.length);
  if (data.length < 4) return out;
  out.setRange(0, 4, data);
  final tiffStart = 4 + _u32be(data, 0);
  if (tiffStart > data.length) return out;
  final prefix = Uint8List.sublistView(data, 4, tiffStart);
  if (prefix.length == _exifHeader.length && _startsWith(prefix, _exifHeader)) {
    out.setRange(4, tiffStart, prefix);
  }
  final orientation =
      _tiffOrientation(Uint8List.sublistView(data, tiffStart)) ?? 1;
  for (final tiff in [if (orientation >= 2) _minimalTiff(orientation), _emptyTiff]) {
    if (tiffStart + tiff.length <= data.length) {
      out.setAll(tiffStart, tiff);
      break;
    }
  }
  return out;
}

int _u32be(Uint8List b, int at) =>
    ByteData.sublistView(b).getUint32(at, Endian.big);

int _u32le(Uint8List b, int at) =>
    ByteData.sublistView(b).getUint32(at, Endian.little);
