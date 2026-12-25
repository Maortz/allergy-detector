import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/main.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fixtures/e2e_fixtures.dart';
import 'e2e_backend.dart';
import 'e2e_waits.dart';

/// Launches the real app for one E2E case (#432).
///
/// * [launch] bootstraps the backend once, replaces SharedPreferences with
///   the persona's, registers [TestTextInput] (so no real soft keyboard
///   covers buttons), pins the platform brightness to light (so device dark
///   mode cannot leak into appearance cases) and mounts
///   `MyApp(services: E2EAppServices())` (frozen Scan laser, #430).
/// * [relaunch] stands for an app restart, which would otherwise end the test
///   process: it unmounts the whole tree, re-reads the platform preferences
///   store (`SharedPreferences.reload()`: localStorage on web, the prefs file
///   on Android) and mounts a fresh `MyApp` with fresh services, so `AppShell`
///   re-runs its cold-start load. Call [waitForPrefs] on the exact key a case
///   asserts first: `AppShell` persists keys one after another,
///   asynchronously.
final class E2eApp {
  E2eApp._(this.tester, this.services);

  final WidgetTester tester;
  final E2EAppServices services;

  static Future<E2eApp> launch(
    WidgetTester tester, {
    required E2ePersona persona,
  }) async {
    await E2eBackend.ensureInitialized();
    await persona.applyTo(await SharedPreferences.getInstance());
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    return _mount(tester);
  }

  Future<E2eApp> relaunch() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await (await SharedPreferences.getInstance()).reload();
    return _mount(tester);
  }

  static Future<E2eApp> _mount(WidgetTester tester) async {
    final services = E2EAppServices();
    await tester.pumpWidget(MyApp(services: services));
    await pumpUntil(
      tester,
      () =>
          find.byType(OnboardingScreen).evaluate().isNotEmpty ||
          find.byType(MainContainer).evaluate().isNotEmpty ||
          find
              .widgetWithText(ElevatedButton, 'נסה שוב')
              .evaluate()
              .isNotEmpty,
      reason: 'app shell to finish loading',
    );
    // The catalog loads in the background after onboarding (#692): wait until
    // Home no longer shows its chip skeleton.
    await pumpUntilGone(tester, find.byKey(HomeScreen.catalogLoadingKey));
    // Let the shell finish its first data loads (the Home skeleton waits for
    // the local scan history) and MaterialApp's 200 ms theme animation to the
    // saved appearance.
    await settle(tester);
    return E2eApp._(tester, services);
  }

  /// Pumps frames until [predicate] holds for the stored preferences.
  Future<void> waitForPrefs(
    bool Function(SharedPreferences prefs) predicate, {
    required String reason,
  }) async {
    final watch = Stopwatch()..start();
    while (!predicate(await SharedPreferences.getInstance())) {
      if (watch.elapsed > kE2eTimeout) {
        throw TestFailure('Timed out after $kE2eTimeout waiting for $reason');
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}
