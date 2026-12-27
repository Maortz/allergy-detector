import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

const _inStoreMessage =
    'זה ברקוד שהחנות מדפיסה על מוצרים במשקל, והוא לא מזהה מוצר: חנות אחרת '
    'יכולה להשתמש באותו מספר למוצר אחר.';

void main() {
  group('canonical', () {
    test('valid codes keep or gain their canonical form', () {
      expect(Gtin.canonical('7290000066318'), '7290000066318');
      expect(Gtin.canonical('96385074'), '96385074');
      expect(Gtin.canonical('042100005264'), '0042100005264');
      expect(Gtin.canonical('0042100005264'), '0042100005264');
      expect(Gtin.canonical('09520428000037'), '9520428000037');
      expect(Gtin.canonical('19520428000034'), '19520428000034');
      expect(Gtin.canonical('  7290000066318  '), '7290000066318');
      expect(Gtin.canonical('0000000000000'), '00000000');
    });

    test('a wrong check digit is null', () {
      expect(Gtin.canonical('7290000066319'), isNull);
      expect(Gtin.canonical('2990428000003'), isNull);
      expect(Gtin.canonical('72900001'), isNull);
    });

    test('a wrong length is null', () {
      for (final code in [
        '123',
        '1234567',
        '123456789',
        '12345678901',
        '123456789012345',
        '',
      ]) {
        expect(Gtin.canonical(code), isNull, reason: code);
      }
    });

    test('anything that is not digits is null', () {
      expect(Gtin.canonical('https://example.com/promo?id=1'), isNull);
      expect(Gtin.canonical('abc45678'), isNull);
      expect(Gtin.canonical('7290000 066318'), isNull);
    });

    test('a zero-padded EAN-8 is its 8 digits (#732)', () {
      const expected = {
        '0000020000004': '20000004', // 13 digits
        '00000020000004': '20000004', // 14 digits
        '000020000004': '20000004', // 12 digits (UPC-A form)
        '0000072900000': '72900000',
        '00000072900000': '72900000',
        '0000096385074': '96385074',
      };
      for (final MapEntry(key: code, value: canonical) in expected.entries) {
        expect(Gtin.canonical(code), canonical, reason: code);
      }
    });

    test('only five leading zeros mark a padded EAN-8 (#732)', () {
      expect(Gtin.canonical('0000100000009'), '0000100000009');
      expect(Gtin.canonical('0042100005264'), '0042100005264');
    });

    test('a padded EAN-8 with a wrong check digit is null (#732)', () {
      expect(Gtin.canonical('0000072900001'), isNull);
    });
  });

  test('isValid', () {
    expect(Gtin.isValid('042100005264'), isTrue);
    expect(Gtin.isValid('123'), isFalse);
  });

  group('isInStore', () {
    test('2, 02 and 04 prefixes are in-store codes', () {
      for (final code in [
        '2900000123458',
        '2000000000015',
        '0200000000011',
        '0420000000013',
      ]) {
        expect(Gtin.isInStore(code), isTrue, reason: code);
      }
    });

    test('other codes are not', () {
      for (final code in [
        '7290000066318',
        '96385074',
        '9520428000037',
        '19520428000034',
      ]) {
        expect(Gtin.isInStore(code), isFalse, reason: code);
      }
    });

    test('an 8-digit code that starts with 0 or 2 is an in-store code '
        '(RCN-8, #700)', () {
      for (final code in ['20000004', '29000005', '01234565']) {
        expect(Gtin.isInStore(code), isTrue, reason: code);
      }
    });

    test('an 8-digit code with another first digit is not (#700)', () {
      for (final code in ['72900000', '96385074', '10000007']) {
        expect(Gtin.isInStore(code), isFalse, reason: code);
      }
    });

    test('a UPC-E is expanded first, so it is not an in-store code (#700)', () {
      final upcA = Gtin.canonical(Gtin.expandUpcE('04252614')!)!;
      expect(upcA, '0042100005264');
      expect(Gtin.isInStore(upcA), isFalse);
    });
  });

  test('problemForAdding', () {
    expect(Gtin.problemForAdding(''), isNull);
    expect(Gtin.problemForAdding('   '), isNull);
    expect(Gtin.problemForAdding('123'), BarcodeProblem.invalid);
    expect(Gtin.problemForAdding('7290000066319'), BarcodeProblem.invalid);
    expect(Gtin.problemForAdding('2900000123458'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('200000000011'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('042100005264'), isNull);
    expect(Gtin.problemForAdding('20000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding(' 20000004 '), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('01234565'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('72900000'), isNull);
    expect(Gtin.problemForAdding('96385074'), isNull);
    expect(Gtin.problemForAdding('0042100005264'), isNull);
    // A zero-padded RCN-8 is still a store code; a padded EAN-8 is not (#732).
    expect(Gtin.problemForAdding('0000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('00000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('0000072900000'), isNull);
    // Typed 8 digits are read as EAN-8: a UPC-E typed by hand fails its check.
    expect(Gtin.problemForAdding('04252614'), BarcodeProblem.invalid);
  });

  test('checkDigit', () {
    expect(Gtin.checkDigit('952042800003'), 7);
    expect(Gtin.checkDigit('729000006631'), 8);
  });

  group('expandUpcE', () {
    test('expands each UPC-E pattern to its UPC-A', () {
      expect(Gtin.expandUpcE('04252614'), '042100005264');
      expect(Gtin.expandUpcE('01234531'), '012300000451');
      expect(Gtin.expandUpcE('01234543'), '012340000053');
      expect(Gtin.expandUpcE('01234572'), '012345000072');
    });

    test('is null for anything that is not a UPC-E', () {
      expect(Gtin.expandUpcE('24252614'), isNull);
      expect(Gtin.expandUpcE('1234'), isNull);
      expect(Gtin.expandUpcE('0425261a'), isNull);
    });

    test('the expansion canonicalizes to the 13-digit form', () {
      expect(Gtin.canonical(Gtin.expandUpcE('04252614')!), '0042100005264');
    });
  });

  group('BarcodeProblem', () {
    test('fromServerCode', () {
      expect(BarcodeProblem.fromServerCode('BC001'), BarcodeProblem.invalid);
      expect(BarcodeProblem.fromServerCode('BC002'), BarcodeProblem.inStore);
      expect(BarcodeProblem.fromServerCode('23505'), isNull);
      expect(BarcodeProblem.fromServerCode(null), isNull);
    });

    test('messages', () {
      expect(
        BarcodeProblem.invalid.message,
        'מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב.',
      );
      expect(BarcodeProblem.inStore.message, _inStoreMessage);
    });
  });
}
