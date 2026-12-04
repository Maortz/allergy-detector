// E2E framework spike PoC (issue #426): launch the real app widget tree and
// assert the onboarding screen renders, on both the Android emulator and
// Chrome, capturing one screenshot per platform.
//
// Hermetic by design: Supabase is initialised with an in-process fake HTTP
// client, so no backend (local or hosted) is needed. The real `main()` is not
// called because it reads SUPABASE_URL/SUPABASE_KEY from --dart-define and an
// unreachable backend makes AppShell show its error screen instead of
// onboarding (see `_allergenLoadError` in lib/main.dart). The local Supabase
// stack is a separate sub-issue (#427).
//
// Run (from app/), see docs/testing/e2e-framework-decision.md:
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/e2e_poc_test.dart -d <device>
import 'dart:convert';

import 'package:app/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Minimal allergen catalog served by the fake backend.
const _fakeAllergens = <Map<String, Object?>>[
  {'id': 'gluten', 'name_he': 'גלוטן', 'name_en': 'Gluten', 'emoji': '🌾'},
  {'id': 'milk', 'name_he': 'חלב', 'name_en': 'Milk', 'emoji': '🥛'},
  {'id': 'peanuts', 'name_he': 'בוטנים', 'name_en': 'Peanuts', 'emoji': '🥜'},
];

/// Fake Supabase HTTP backend: serves the allergen catalog for
/// `GET /rest/v1/allergens` and answers everything else with an empty JSON
/// array, so no request ever leaves the process.
///
/// Every response must carry `request:` — postgrest reads
/// `response.request!.method` while parsing and throws on a null request.
http.Client _fakeSupabaseHttpClient() {
  return MockClient((request) async {
    const headers = {'content-type': 'application/json; charset=utf-8'};
    final body = request.url.path == '/rest/v1/allergens'
        ? jsonEncode(_fakeAllergens)
        : '[]';
    return http.Response.bytes(
      utf8.encode(body),
      200,
      headers: headers,
      request: request,
    );
  });
}

/// Screenshot name, suffixed with the platform so the Android and web runs
/// produce distinct files (`onboarding_android.png`, `onboarding_web.png`).
String _screenshotName(String base) =>
    '${base}_${kIsWeb ? 'web' : defaultTargetPlatform.name}';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Fresh, in-memory preferences: has_completed_onboarding is unset, so
    // AppShell must route to OnboardingScreen.
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://supabase.invalid',
      publishableKey: 'e2e-poc-dummy-key',
      httpClient: _fakeSupabaseHttpClient(),
      authOptions: const FlutterAuthClientOptions(
        persistSession: false,
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      debug: false,
    );
  });

  testWidgets('app launches into onboarding', (tester) async {
    await tester.pumpWidget(const MyApp());

    // Never pumpAndSettle in E2E tests: SearchScanScreen's laser runs a
    // perpetual animation. Pump in bounded steps until onboarding appears.
    final title = find.text('ברוכים הבאים ל-SafeBite');
    for (var i = 0; i < 100 && title.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(title, findsOneWidget);
    expect(find.text('שלב 1 מתוך 2'), findsOneWidget);
    expect(find.text('גלוטן'), findsOneWidget);

    // Give the web engine time to download its Hebrew fallback font from the
    // CDN and google_fonts time to fetch Public Sans / Inter, so the
    // screenshot shows glyphs instead of tofu boxes. Bundled fonts (#429)
    // will make this unnecessary.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Android renders to a SurfaceView; it must be converted to an image
    // surface before takeScreenshot can capture it. Not needed on web.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await binding.convertFlutterSurfaceToImage();
      await tester.pump();
    }
    await binding.takeScreenshot(_screenshotName('onboarding'));
  });
}
