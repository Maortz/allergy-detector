import 'dart:math';

import '../services/issue_ai_service.dart';

/// E2E-only fake (issue #430): a scripted stand-in for the Gemini chat.
///
/// Reached in the app solely via `selectAppServices()` under
/// `--dart-define=E2E=true`. Never touches the network: each [send] returns
/// the next scripted reply, repeating the last one once the script runs out.
class ScriptedAiChatSession implements AiChatSession {
  ScriptedAiChatSession({List<String> script = defaultScript})
    : assert(script.isNotEmpty, 'ScriptedAiChatSession: script is empty'),
      _script = script;

  static const String clarifyingQuestion =
      'תודה! באיזה מסך זה קרה, ומה ציפית שיקרה?';
  static const String finalIssueTitle = 'דיווח בדיקה אוטומטית (E2E)';
  static const String finalMarkdown =
      '${IssueAiService.finalMarkdownTag}\n# $finalIssueTitle\n\n## תיאור\nדיווח שנוצר על ידי Gemini מדומה במצב E2E.';
  static const List<String> defaultScript = [clarifyingQuestion, finalMarkdown];

  final List<String> _script;
  final List<String> _sent = [];

  /// Every message the user sent, in order.
  List<String> get sentMessages => List.unmodifiable(_sent);

  @override
  Future<String> send(String message) async {
    final turn = _sent.length;
    _sent.add(message);
    return _script[min(turn, _script.length - 1)];
  }
}
