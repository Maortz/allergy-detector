import 'package:app/e2e/barcode_injector.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/e2e/recording_github_backend.dart';
import 'package:app/e2e/scripted_ai_chat_session.dart';
import 'package:app/services/device_context_service.dart';
import 'package:app/services/github_issue_service.dart';
import 'package:app/services/issue_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ManualClock', () {
    test('returns the initial time and does not drift', () {
      final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
      expect(clock.now(), DateTime.utc(2026, 1, 15, 9));
      expect(clock.now(), DateTime.utc(2026, 1, 15, 9));
    });

    test('advance moves time forward', () {
      final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
      clock.advance(const Duration(hours: 2));
      expect(clock.now(), DateTime.utc(2026, 1, 15, 11));
    });

    test('setNow replaces the current time', () {
      final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
      clock.setNow(DateTime.utc(2027));
      expect(clock.now(), DateTime.utc(2027));
    });
  });

  group('BarcodeInjector', () {
    test('inject with nothing attached throws StateError', () {
      expect(() => BarcodeInjector().inject('1'), throwsStateError);
    });

    test('delivers only to the most recently attached handler (LIFO)', () {
      final injector = BarcodeInjector();
      final a = <String>[];
      final b = <String>[];
      injector.attach(a.add);
      final detachB = injector.attach(b.add);

      injector.inject('729');
      expect(a, isEmpty);
      expect(b, ['729']);

      detachB();
      injector.inject('730');
      expect(a, ['730']);
    });

    test('detaching one of two identical handlers keeps the other', () {
      final injector = BarcodeInjector();
      final received = <String>[];
      void handler(String code) => received.add(code);
      final detachFirst = injector.attach(handler);
      injector.attach(handler);

      detachFirst();
      injector.inject('1');
      expect(received, ['1']);
      expect(injector.hasListener, isTrue);
    });
  });

  group('ScriptedAiChatSession via IssueAiService', () {
    test('asks one question, then finalizes, then repeats the final', () async {
      final session = ScriptedAiChatSession();
      final ai = IssueAiService(session);

      final first = await ai.send('א');
      expect(first.isFinal, isFalse);
      expect(first.text, ScriptedAiChatSession.clarifyingQuestion);

      final second = await ai.send('ב');
      expect(second.isFinal, isTrue);
      expect(
        second.text.startsWith('# ${ScriptedAiChatSession.finalIssueTitle}'),
        isTrue,
      );

      final third = await ai.send('ג');
      expect(third.isFinal, isTrue);
      expect(third.text, second.text);

      expect(session.sentMessages, ['א', 'ב', 'ג']);
    });
  });

  group('RecordingGitHubBackend via real GitHubIssueService', () {
    test('records Hebrew issues and returns sequential numbers', () async {
      final backend = RecordingGitHubBackend();
      final gh = GitHubIssueService(client: backend.createClient(), token: 't');

      final created = await gh.createIssue(title: 'כותרת', body: 'גוף בעברית');
      expect(created.number, 9001);

      final issue = backend.issues.single;
      expect(issue.title, 'כותרת');
      expect(issue.body, 'גוף בעברית');
      expect(issue.uri.host, 'api.github.com');
      expect(issue.uri.path, '/repos/Maortz/allergy-detector/issues');

      final second = await gh.createIssue(title: 'שני', body: 'גוף');
      expect(second.number, 9002);
      gh.close();
    });
  });

  group('E2EAppServices', () {
    test('defaults are hermetic', () {
      final s = E2EAppServices();
      expect(s.cameraEnabled, isFalse);
      expect(s.freezeAnimations, isTrue);
      expect(identical(s.injectedBarcodes, s.barcodeInjector), isTrue);
      expect(s.clock.now(), DateTime.utc(2026, 1, 15, 9));
      expect(s.isIssueAiConfigured, isTrue);
      expect(s.isGitHubIssueConfigured, isTrue);
    });

    test('createIssueAiService exposes the scripted session', () {
      final s = E2EAppServices();
      expect(s.lastAiSession, isNull);
      s.createIssueAiService(DeviceContext.unknown);
      expect(s.lastAiSession, isNotNull);
    });

    test('createGitHubIssueService records into gitHub.issues', () async {
      final s = E2EAppServices();
      final gh = s.createGitHubIssueService();
      await gh.createIssue(title: 'כותרת', body: 'גוף');
      expect(s.gitHub.issues.single.title, 'כותרת');
      gh.close();
    });
  });
}
