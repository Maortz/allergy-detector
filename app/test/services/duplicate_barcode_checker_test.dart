import 'dart:async';

import 'package:app/models/product.dart';
import 'package:app/services/duplicate_barcode_checker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const _known = '2990428000003';
Product _product(String code) =>
    Product(id: 'id-$code', nameHe: 'חטיף תירס בוטנים', barcode: code);

// `testWidgets` (not `test`) so the checker's Timers run on fake time and
// advance with `tester.pump(duration)`.
void main() {
  testWidgets('debounces typed input', (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return _product(code);
      },
      onDuplicate: found.add,
    );

    checker.check(_known);
    await tester.pump(const Duration(milliseconds: 499));
    expect(calls, isEmpty);

    await tester.pump(const Duration(milliseconds: 1));
    expect(calls, [_known]);
    expect(found.single.barcode, _known);

    checker.dispose();
  });

  testWidgets('only the last of rapid edits is looked up', (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return null;
      },
      onDuplicate: found.add,
    );

    checker.check('299042800000');
    await tester.pump(const Duration(milliseconds: 100));
    checker.check(_known);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    expect(calls, [_known]);

    checker.dispose();
  });

  testWidgets('ignores non-GTIN input', (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return _product(code);
      },
      onDuplicate: found.add,
    );

    for (final value in const [
      '',
      '   ',
      '1234567',
      '123456789',
      '12345678901',
      '123456789012345',
      'abc45678',
      '2990428 000003',
    ]) {
      checker.check(value);
      checker.check(value, immediate: true);
    }
    await tester.pump(const Duration(seconds: 1));
    expect(calls, isEmpty);
    expect(found, isEmpty);

    checker.dispose();
  });

  testWidgets('accepts GTIN lengths 8, 12, 13 and 14', (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return null;
      },
      onDuplicate: found.add,
    );

    const codes = ['72900001', '299042800000', _known, '12990428000003'];
    for (final code in codes) {
      checker.check(code, immediate: true);
      await tester.pump();
    }
    expect(calls, codes);

    calls.clear();
    // Input is trimmed before the GTIN guard.
    checker.check('  $_known  ', immediate: true);
    await tester.pump();
    expect(calls, [_known]);

    checker.dispose();
  });

  testWidgets('immediate skips the debounce', (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return _product(code);
      },
      onDuplicate: found.add,
    );

    checker.check(_known, immediate: true);
    await tester.pump();
    expect(calls, [_known]);
    expect(found, hasLength(1));

    checker.dispose();
  });

  testWidgets('no match does not call onDuplicate', (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return null;
      },
      onDuplicate: found.add,
    );

    checker.check(_known, immediate: true);
    await tester.pump();
    expect(calls, [_known]);
    expect(found, isEmpty);

    checker.dispose();
  });

  testWidgets('stale response for an edited barcode is ignored',
      (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final gate = Completer<Product?>();
    final checker = DuplicateBarcodeChecker(
      lookup: (code) {
        calls.add(code);
        return code == _known ? gate.future : Future.value(null);
      },
      onDuplicate: found.add,
    );

    checker.check(_known, immediate: true);
    await tester.pump();
    checker.check('2990428999999', immediate: true);
    gate.complete(_product(_known));
    await tester.pump();
    expect(calls, [_known, '2990428999999']);
    expect(found, isEmpty);

    checker.dispose();
  });

  testWidgets('clearing the field cancels a pending lookup', (tester) async {
    final calls = <String>[];
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return _product(code);
      },
      onDuplicate: found.add,
    );

    checker.check(_known);
    checker.check('');
    await tester.pump(const Duration(seconds: 1));
    expect(calls, isEmpty);
    expect(found, isEmpty);

    checker.dispose();
  });

  testWidgets('lookup errors are swallowed (async and sync throws)',
      (tester) async {
    final lookups = <BarcodeLookup>[
      (_) async => throw Exception('offline'),
      // A synchronous throw, like an uninitialised `Supabase.instance`.
      (_) => throw StateError('no client'),
    ];
    for (final lookup in lookups) {
      final found = <Product>[];
      final checker = DuplicateBarcodeChecker(
        lookup: lookup,
        onDuplicate: found.add,
      );

      checker.check(_known, immediate: true);
      await tester.pump();
      expect(found, isEmpty);
      expect(tester.takeException(), isNull);

      checker.dispose();
    }
  });

  testWidgets('the failure log does not contain the barcode', (tester) async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) => logs.add('$message');
    addTearDown(() => debugPrint = original);
    final checker = DuplicateBarcodeChecker(
      lookup: (_) async => throw Exception('offline'),
      onDuplicate: (_) {},
    );

    checker.check(_known, immediate: true);
    await tester.pump();
    checker.dispose();
    debugPrint = original;

    expect(logs, isNotEmpty);
    expect(logs.any((line) => line.contains(_known)), isFalse);
  });

  testWidgets('dispose cancels pending and in-flight lookups', (tester) async {
    // (a) A debounced lookup that has not fired yet.
    final calls = <String>[];
    final found = <Product>[];
    final pending = DuplicateBarcodeChecker(
      lookup: (code) async {
        calls.add(code);
        return _product(code);
      },
      onDuplicate: found.add,
    );
    pending.check(_known);
    pending.dispose();
    await tester.pump(const Duration(seconds: 1));
    expect(calls, isEmpty);
    expect(found, isEmpty);

    // (b) A lookup already in flight when the checker is disposed.
    final gate = Completer<Product?>();
    final inFlight = DuplicateBarcodeChecker(
      lookup: (code) {
        calls.add(code);
        return gate.future;
      },
      onDuplicate: found.add,
    );
    inFlight.check(_known, immediate: true);
    await tester.pump();
    expect(calls, [_known]);
    inFlight.dispose();
    gate.complete(_product(_known));
    await tester.pump();
    expect(found, isEmpty);

    // A disposed checker ignores further input.
    inFlight.check(_known, immediate: true);
    await tester.pump();
    expect(calls, [_known]);
  });
}
