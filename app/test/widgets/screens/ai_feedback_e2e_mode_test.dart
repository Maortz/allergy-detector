import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/scripted_ai_chat_session.dart';
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:app/services/device_context_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubDeviceContextService extends DeviceContextService {
  @override
  Future<DeviceContext> gather() async => DeviceContext.unknown;
}

void main() {
  testWidgets('E2E services drive the full report flow with no real clients',
      (tester) async {
    final s = E2EAppServices();
    await tester.pumpWidget(
      AppServicesScope(
        services: s,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: AiFeedbackScreen(
            deviceContextService: _StubDeviceContextService(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('העוזר החכם אינו מוגדר בגרסה זו.'), findsNothing);

    await tester.enterText(find.byType(TextField), 'הכפתור לא עובד');
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(
      find.text(ScriptedAiChatSession.clarifyingQuestion),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'במסך הסריקה');
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(find.text('צור דיווח'), findsOneWidget);

    await tester.tap(find.text('צור דיווח'));
    await tester.pumpAndSettle();

    expect(
      s.gitHub.issues.single.title,
      ScriptedAiChatSession.finalIssueTitle,
    );
    expect(
      s.gitHub.issues.single.body,
      startsWith('# ${ScriptedAiChatSession.finalIssueTitle}'),
    );
    expect(find.text('הדיווח נפתח בהצלחה (#9001).'), findsOneWidget);
    expect(s.lastAiSession!.sentMessages, ['הכפתור לא עובד', 'במסך הסריקה']);
  });
}
