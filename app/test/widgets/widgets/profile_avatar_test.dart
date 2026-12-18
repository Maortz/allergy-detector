import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/profile_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const onePxPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

Widget host(Widget child) => MaterialApp(
      theme: buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('renders a 36 pt circle by default', (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(initial: 'א')));
    expect(tester.getSize(find.byType(ProfileAvatar)), const Size(36, 36));
  });

  testWidgets('shows the initial in primary on the primary tint when no photo',
      (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(initial: 'א')));
    final text = tester.widget<Text>(find.text('א'));
    expect(text.style!.color, AppColors.primary);
    expect(text.style!.fontSize, 18);
    expect(text.style!.fontWeight, FontWeight.w600);
    final box = tester.widget<DecoratedBox>(find.descendant(
        of: find.byType(ProfileAvatar), matching: find.byType(DecoratedBox)));
    expect((box.decoration as BoxDecoration).color,
        AppColorsExt.light().primaryTint);
  });

  testWidgets('shows a person icon when there is neither photo nor initial',
      (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar()));
    expect(find.byIcon(Icons.person), findsOneWidget);
  });

  testWidgets('shows the photo when avatarData decodes', (tester) async {
    await tester.pumpWidget(
        host(const ProfileAvatar(avatarData: onePxPng, initial: 'א')));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('א'), findsNothing);
  });

  testWidgets('corrupt avatarData falls back to the initial', (tester) async {
    await tester.pumpWidget(
        host(const ProfileAvatar(avatarData: 'not base64!!', initial: 'א')));
    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsNothing);
    expect(find.text('א'), findsOneWidget);
  });

  testWidgets('re-decodes when avatarData changes', (tester) async {
    await tester.pumpWidget(host(const ProfileAvatar(initial: 'א')));
    expect(find.byType(Image), findsNothing);
    await tester.pumpWidget(
        host(const ProfileAvatar(avatarData: onePxPng, initial: 'א')));
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('initial stays inside the circle at 2.0x text scale',
      (tester) async {
    // The MediaQuery sits inside `home:` because MaterialApp installs its own
    // MediaQuery from the view, which would override an ambient one.
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2.0)),
          child: const Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
                body: Center(child: ProfileAvatar(initial: 'א'))),
          ),
        ),
      ),
    ));
    expect(MediaQuery.of(tester.element(find.text('א'))).textScaler,
        const TextScaler.linear(2.0));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ProfileAvatar)), const Size(36, 36));
    final textRect = tester.getRect(find.text('א'));
    final circle = tester.getRect(find.byType(ProfileAvatar));
    expect(
        circle.contains(textRect.topLeft) &&
            circle.contains(
                textRect.bottomRight - const Offset(0.01, 0.01)),
        isTrue);
  });
}
