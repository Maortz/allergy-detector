// Product Details share → clipboard fallback outcomes (#501, #391).
import 'package:app/screens/product_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_fixtures.dart';

const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
const _unavailable = 'dev.fluttercommunity.plus/share/unavailable';
const _copiedToast = 'הקישור הועתק ללוח';
const _failedToast = 'שגיאה לא צפויה. נסה שוב.';

void main() {
  group('share fallback (#501)', () {
    late List<MethodCall> clipboardWrites;

    setUp(() {
      // The favorite toggle reads SharedPreferences on mount.
      SharedPreferences.setMockInitialValues({});
      clipboardWrites = [];
    });

    /// share_plus answers [reply], or throws when [reply] is an exception.
    void mockShare(WidgetTester tester, Object reply) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_shareChannel, (call) async {
        if (reply is Exception) throw reply;
        return reply;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_shareChannel, null));
    }

    /// Records `Clipboard.setData`; throws `copy_fail` like headless Chrome.
    /// Other platform calls (e.g. the tap click sound) answer null.
    void mockClipboard(WidgetTester tester, {required bool fails}) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardWrites.add(call);
          if (fails) {
            throw PlatformException(
              code: 'copy_fail',
              message: 'Clipboard.setData failed.',
            );
          }
        }
        return null;
      });
      addTearDown(
          () => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    }

    Future<void> tapShare(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: ProductDetailsScreen(
          // No image URL: keeps the hero slot off the network.
          product: TestFixtures.createProduct(nameHe: 'פסטו בולו'),
          userProfile: TestFixtures.sampleProfile,
        ),
      ));
      await tester.ensureVisible(find.byIcon(Icons.share));
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
    }

    testWidgets('unavailable share + clipboard ok shows the copied toast',
        (tester) async {
      mockShare(tester, _unavailable);
      mockClipboard(tester, fails: false);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, hasLength(1));
      expect((clipboardWrites.single.arguments as Map)['text'],
          contains('פסטו בולו'));
      expect(find.text(_copiedToast), findsOneWidget);
      expect(find.text(_failedToast), findsNothing);
    });

    testWidgets(
        'unavailable share + clipboard copy_fail shows the error toast and '
        'throws nothing', (tester) async {
      mockShare(tester, _unavailable);
      mockClipboard(tester, fails: true);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, hasLength(1),
          reason: 'one clipboard attempt, not a second fallback (#501)');
      expect(find.text(_failedToast), findsOneWidget);
      expect(find.text(_copiedToast), findsNothing);
    });

    testWidgets(
        'share PlatformException + clipboard copy_fail shows the error toast',
        (tester) async {
      mockShare(tester, PlatformException(code: 'share_fail'));
      mockClipboard(tester, fails: true);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, hasLength(1));
      expect(find.text(_failedToast), findsOneWidget);
    });

    testWidgets('native share success shows no toast and skips the clipboard',
        (tester) async {
      mockShare(tester, 'com.example.target');
      mockClipboard(tester, fails: false);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
