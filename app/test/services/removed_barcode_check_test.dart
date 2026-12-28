import 'dart:async';

import 'package:app/models/product.dart';
import 'package:app/services/barcode_lookup.dart';
import 'package:app/services/removed_barcode_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RemovedBarcodeCheck (#745)', () {
    test('a valid barcode with no results is checked in its canonical form',
        () async {
      final calls = <String>[];
      final check = RemovedBarcodeCheck(isRemoved: (code) async {
        calls.add(code);
        return true;
      });
      expect(await check.check('042100005264', const []), isTrue);
      expect(calls, ['0042100005264']);
    });

    test('a barcode that is not removed answers false', () async {
      final check = RemovedBarcodeCheck(isRemoved: (_) async => false);
      expect(await check.check('7290000066318', const []), isFalse);
    });

    test('rows for the query are not checked', () async {
      final calls = <String>[];
      final check = RemovedBarcodeCheck(isRemoved: (code) async {
        calls.add(code);
        return true;
      });
      expect(
        await check.check(
            '7290000066318', [Product(id: 'p', nameHe: 'במבה')]),
        isFalse,
      );
      expect(calls, isEmpty);
    });

    test('text, an invalid barcode and an in-store code are not checked',
        () async {
      final calls = <String>[];
      final check = RemovedBarcodeCheck(isRemoved: (code) async {
        calls.add(code);
        return true;
      });
      expect(await check.check('במבה', const []), isFalse);
      expect(await check.check('7290000066319', const []), isFalse);
      expect(await check.check('2000000000008', const []), isFalse);
      expect(calls, isEmpty);
    });

    test('a failed check throws', () async {
      final check = RemovedBarcodeCheck(
        isRemoved: (_) async => throw Exception('offline'),
      );
      await expectLater(
        check.check('7290000066318', const []),
        throwsA(isA<Exception>()),
      );
    });

    test('a check with no answer in time throws a TimeoutException', () async {
      final never = Completer<bool>();
      final check = RemovedBarcodeCheck(
        isRemoved: (_) => never.future,
        timeout: const Duration(milliseconds: 10),
      );
      await expectLater(
        check.check('7290000066318', const []),
        throwsA(isA<TimeoutException>()),
      );
    });

    test("the default timeout is the Scan tab's", () {
      expect(RemovedBarcodeCheck.defaultTimeout, BarcodeLookup.defaultTimeout);
      expect(
        RemovedBarcodeCheck(isRemoved: (_) async => false).timeout,
        BarcodeLookup.defaultTimeout,
      );
    });
  });
}
