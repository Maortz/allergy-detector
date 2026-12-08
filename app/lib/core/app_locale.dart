import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// The app's locale configuration (Hebrew only).
///
/// The Hebrew locale is what makes every route RTL: `MaterialApp` installs
/// `Directionality` from [GlobalWidgetsLocalizations] above its `Navigator`,
/// so dialogs, sheets and pushed routes inherit RTL too. Shared by
/// `MyApp` and the UX-guideline test harness (issue #438) so the tests
/// exercise the production configuration.
abstract final class AppLocale {
  static const Locale locale = Locale('he');

  static const List<Locale> supportedLocales = <Locale>[locale];

  static const List<LocalizationsDelegate<Object>> localizationsDelegates =
      <LocalizationsDelegate<Object>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ];
}
