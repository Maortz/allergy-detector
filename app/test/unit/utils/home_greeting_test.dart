import 'package:app/utils/home_greeting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HomeGreeting.hello (HD1)', () {
    test('prefixes the display name', () {
      expect(HomeGreeting.hello('דניאל'), 'שלום, דניאל');
    });
    test('trims the display name', () {
      expect(HomeGreeting.hello('  דניאל '), 'שלום, דניאל');
    });
    test('null falls back to the drawer/settings name', () {
      expect(HomeGreeting.hello(null), 'שלום, משתמש');
    });
    test('blank falls back too', () {
      expect(HomeGreeting.hello('   '), 'שלום, משתמש');
      expect(HomeGreeting.hello(''), 'שלום, משתמש');
    });
  });

  group('HomeGreeting.timeOfDay (§7.2 bands)', () {
    test('05-11 morning', () {
      expect(HomeGreeting.timeOfDay(5), 'בוקר טוב!');
      expect(HomeGreeting.timeOfDay(11), 'בוקר טוב!');
    });
    test('12-16 afternoon', () {
      expect(HomeGreeting.timeOfDay(12), 'צהריים טובים!');
      expect(HomeGreeting.timeOfDay(16), 'צהריים טובים!');
    });
    test('17-04 evening, wrapping past midnight', () {
      expect(HomeGreeting.timeOfDay(17), 'ערב טוב!');
      expect(HomeGreeting.timeOfDay(23), 'ערב טוב!');
      expect(HomeGreeting.timeOfDay(0), 'ערב טוב!');
      expect(HomeGreeting.timeOfDay(4), 'ערב טוב!');
    });
    test('every hour maps to exactly the band it falls in', () {
      for (var hour = 0; hour < 24; hour++) {
        final expected = hour >= 5 && hour <= 11
            ? 'בוקר טוב!'
            : hour >= 12 && hour <= 16
                ? 'צהריים טובים!'
                : 'ערב טוב!';
        expect(HomeGreeting.timeOfDay(hour), expected, reason: 'hour $hour');
      }
    });
  });

  group('HomeGreeting.monitoredAllergens (HD4)', () {
    test('plural', () {
      expect(HomeGreeting.monitoredAllergens(5), 'ניטור פעיל של 5 אלרגנים');
      expect(HomeGreeting.monitoredAllergens(2), 'ניטור פעיל של 2 אלרגנים');
    });
    test('singular', () {
      expect(HomeGreeting.monitoredAllergens(1), 'ניטור פעיל של אלרגן אחד');
    });
  });
}
