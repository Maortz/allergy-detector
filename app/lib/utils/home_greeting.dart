/// Copy rules for the Home dashboard greeting and the monitored-allergen
/// count label.
///
/// Spec ref: `home-dashboard.md §7.1` (hello line) and `§7.2` (time-of-day
/// bands), issue #472 HD1 (greeting) and HD4 (count label).
///
/// [fallbackName] matches the drawer header (`drawer_user_screen.dart`) and
/// Settings, so a user without a display name is greeted the same everywhere.
abstract final class HomeGreeting {
  /// Name used when the profile has no (or a blank) display name.
  static const String fallbackName = 'משתמש';

  /// "שלום, {name}" with the trimmed display name, or [fallbackName] when the
  /// name is null or blank.
  static String hello(String? displayName) {
    final trimmed = displayName?.trim() ?? '';
    final name = trimmed.isEmpty ? fallbackName : trimmed;
    return 'שלום, $name';
  }

  /// Time-of-day headline: 05-11 morning, 12-16 afternoon, 17-04 evening
  /// (the resolved §7.2 bands; the evening band wraps past midnight).
  static String timeOfDay(int hour) {
    if (hour < 5) return 'ערב טוב!';
    if (hour < 12) return 'בוקר טוב!';
    if (hour < 17) return 'צהריים טובים!';
    return 'ערב טוב!';
  }

  /// "ניטור פעיל של {N} אלרגנים", with the singular form for one allergen.
  static String monitoredAllergens(int count) {
    if (count == 1) return 'ניטור פעיל של אלרגן אחד';
    return 'ניטור פעיל של $count אלרגנים';
  }
}
