/// Why a barcode cannot be saved with a product (#679).
enum BarcodeProblem {
  /// Not 8, 12, 13 or 14 digits with a correct GS1 check digit: a typing
  /// mistake, a QR code's text, or a partial number.
  invalid('מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב.', 'BC001'),

  /// A code a shop or company assigns itself (weighed goods, its own
  /// products): another shop can use the same number for a different product.
  inStore(
    'זה ברקוד שהחנות מדפיסה על מוצרים במשקל, והוא לא מזהה מוצר: חנות אחרת '
        'יכולה להשתמש באותו מספר למוצר אחר.',
    'BC002',
  );

  const BarcodeProblem(this.message, this.serverCode);

  /// Hebrew explanation shown to the user.
  final String message;

  /// The SQLSTATE `add_product_with_allergens` and
  /// `propose_product_correction` raise for this problem (migration
  /// `20261225150000_validate_product_barcodes.sql`).
  final String serverCode;

  /// The problem a server error [code] stands for, or null for any other
  /// code.
  static BarcodeProblem? fromServerCode(String? code) {
    for (final problem in values) {
      if (problem.serverCode == code) return problem;
    }
    return null;
  }
}

/// GS1 product barcodes (GTIN-8, GTIN-12 / UPC-A, GTIN-13 / EAN-13, GTIN-14),
/// the one rule the app and the server share (#679). The server's
/// `public.canonical_barcode` and `public.is_in_store_barcode` are the same
/// rule in SQL.
abstract final class Gtin {
  static final RegExp _digits = RegExp(r'^\d+$');
  static const Set<int> _lengths = {8, 12, 13, 14};
  static const int _zero = 0x30;

  /// GS1 keeps 13-digit codes that start with these zeros for GTIN-8 (and
  /// company RCNs), so they are an EAN-8 padded with zeros.
  static const String _gtin8Padding = '00000';

  /// The canonical form of [raw] when, once trimmed, it has 8, 12, 13 or 14
  /// digits with a correct check digit; null otherwise.
  ///
  /// One product, one form: a 12-digit UPC-A gains a leading zero and a
  /// 14-digit code that starts with 0 loses it, so a UPC-A and the same
  /// number with a leading zero are the same 13-digit code. An EAN-8 padded
  /// with zeros (a 13-digit form that starts with 00000, a range GS1 keeps
  /// for GTIN-8) is its 8 digits (#732), so a padded store code is still an
  /// in-store code. EAN-8 and other EAN-13 codes stay as they are.
  static String? canonical(String raw) {
    final code = raw.trim();
    if (!_digits.hasMatch(code) || !_lengths.contains(code.length)) {
      return null;
    }
    final body = code.substring(0, code.length - 1);
    if (checkDigit(body) != code.codeUnitAt(code.length - 1) - _zero) {
      return null;
    }
    final String form;
    if (code.length == 12) {
      form = '0$code';
    } else if (code.length == 14 && code.startsWith('0')) {
      form = code.substring(1);
    } else {
      form = code;
    }
    if (form.length == 13 && form.startsWith(_gtin8Padding)) {
      return form.substring(_gtin8Padding.length);
    }
    return form;
  }

  /// Whether [raw] is a valid product barcode.
  static bool isValid(String raw) => canonical(raw) != null;

  /// Whether the canonical code [canonical] is an in-store code, a GS1
  /// restricted circulation number another shop or company can reuse for a
  /// different product: 13 digits with prefix 2 (EAN-13) or 02 / 04 (the
  /// UPC-A forms), or 8 digits with prefix 0 or 2 (RCN-8, #700). A scanned
  /// UPC-E is expanded to its UPC-A first (`ScannerService.retailBarcodeOf`),
  /// so it arrives as 13 digits unless its UPC-A starts with 0000, a range
  /// GS1 never assigns to GTIN-12.
  static bool isInStore(String canonical) => switch (canonical.length) {
        13 => canonical.startsWith('2') ||
            canonical.startsWith('02') ||
            canonical.startsWith('04'),
        8 => canonical.startsWith('0') || canonical.startsWith('2'),
        _ => false,
      };

  /// Why [raw] cannot be saved with a product, or null when it can. An empty
  /// barcode can (the barcode is optional).
  static BarcodeProblem? problemForAdding(String raw) {
    if (raw.trim().isEmpty) return null;
    final code = canonical(raw);
    if (code == null) return BarcodeProblem.invalid;
    if (isInStore(code)) return BarcodeProblem.inStore;
    return null;
  }

  /// The GS1 check digit for [body] (every digit but the check digit):
  /// weights 3, 1, 3, ... from the rightmost digit.
  static int checkDigit(String body) {
    var sum = 0;
    for (var i = 0; i < body.length; i++) {
      final digit = body.codeUnitAt(body.length - 1 - i) - _zero;
      sum += digit * (i.isEven ? 3 : 1);
    }
    return (10 - sum % 10) % 10;
  }

  /// The 12-digit UPC-A that an 8-digit UPC-E [upcE] (number system 0 or 1,
  /// six digits, check digit) stands for, or null when [upcE] is not one.
  /// A UPC-E's check digit is the UPC-A's, so it is validated after this
  /// expansion.
  static String? expandUpcE(String upcE) {
    if (upcE.length != 8 || !_digits.hasMatch(upcE)) return null;
    final system = upcE[0];
    if (system != '0' && system != '1') return null;
    final d = upcE.substring(1, 7);
    final last = d[5];
    final String body;
    switch (last) {
      case '0' || '1' || '2':
        body = '${d.substring(0, 2)}${last}0000${d.substring(2, 5)}';
      case '3':
        body = '${d.substring(0, 3)}00000${d.substring(3, 5)}';
      case '4':
        body = '${d.substring(0, 4)}00000${d[4]}';
      default:
        body = '${d.substring(0, 5)}0000$last';
    }
    return '$system$body${upcE[7]}';
  }
}
