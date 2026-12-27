// Which SECURITY DEFINER functions in `public` the client roles may run,
// read from SQL text (issue #699). security_definer_grants_test.dart runs it
// on supabase/schema.sql and on supabase/migrations/ replayed in order.
//
// The model, after Postgres and Supabase defaults:
//   - a new function is executable by PUBLIC (Postgres) and directly by anon
//     and authenticated (Supabase's default privileges in `public`);
//   - a role may run a function when it holds EXECUTE itself or via PUBLIC;
//   - GRANT / REVOKE {EXECUTE | ALL [PRIVILEGES]} ON FUNCTION change that in
//     statement order; CREATE OR REPLACE keeps an existing function's
//     privileges and takes its new SECURITY clause; DROP FUNCTION removes it;
//   - functions are told apart by name and number of input arguments.
// SQL the model does not follow throws UnsupportedError, so a test fails
// instead of trusting a wrong answer: ALTER DEFAULT PRIVILEGES, ALTER
// FUNCTION ... SECURITY, a grant naming several functions or all functions,
// a grant with CASCADE / GRANT OPTION, and function grants in a DO block.

/// The roles a client request runs as.
const clientRoles = ['anon', 'authenticated'];

class _Statement {
  _Statement(this.text, this.bodies);

  /// Comments dropped, literals `''`, bodies `$$`, one space, lower case.
  final String text;

  /// The raw text of each dollar-quoted body in the statement.
  final List<String> bodies;
}

class _Function {
  _Function(this.securityDefiner);

  bool securityDefiner;
  final Set<String> grantees = {'public', 'anon', 'authenticated'};
}

final _whitespace = RegExp(r'\s+');
final _dollarTag = RegExp(r'\$(?:[A-Za-z_][A-Za-z0-9_]*)?\$');
final _identifierChar = RegExp(r'[A-Za-z0-9_$]');

String _normalize(String text) =>
    text.replaceAll(_whitespace, ' ').trim().toLowerCase();

List<_Statement> _split(String sql) {
  final statements = <_Statement>[];
  final buffer = StringBuffer();
  var bodies = <String>[];

  void finish() {
    final text = _normalize(buffer.toString());
    if (text.isNotEmpty) statements.add(_Statement(text, bodies));
    buffer.clear();
    bodies = <String>[];
  }

  var i = 0;
  while (i < sql.length) {
    if (sql.startsWith('--', i)) {
      final newline = sql.indexOf('\n', i);
      i = newline < 0 ? sql.length : newline;
      buffer.write(' ');
      continue;
    }
    if (sql.startsWith('/*', i)) {
      final end = sql.indexOf('*/', i + 2);
      if (end < 0) throw UnsupportedError('unterminated /* comment');
      i = end + 2;
      buffer.write(' ');
      continue;
    }
    final char = sql[i];
    if (char == "'") {
      var j = i + 1;
      while (true) {
        if (j >= sql.length) {
          throw UnsupportedError('unterminated string literal');
        }
        if (sql[j] == "'") {
          if (j + 1 < sql.length && sql[j + 1] == "'") {
            j += 2;
            continue;
          }
          break;
        }
        j++;
      }
      i = j + 1;
      buffer.write("''");
      continue;
    }
    if (char == r'$' &&
        (i == 0 || !_identifierChar.hasMatch(sql[i - 1]))) {
      final tag = _dollarTag.matchAsPrefix(sql, i);
      if (tag != null) {
        final delimiter = tag[0]!;
        final end = sql.indexOf(delimiter, tag.end);
        if (end < 0) {
          throw UnsupportedError('unterminated $delimiter body');
        }
        bodies.add(sql.substring(tag.end, end));
        buffer.write(r' $$ ');
        i = end + delimiter.length;
        continue;
      }
    }
    if (char == ';') {
      finish();
      i++;
      continue;
    }
    buffer.write(char);
    i++;
  }
  finish();
  return statements;
}

/// The statements of [sql]: comments dropped, every string literal written
/// as `''`, every dollar-quoted body as `$$`, whitespace collapsed to one
/// space, trimmed, lower case. Empty statements are skipped.
List<String> sqlStatements(String sql) =>
    [for (final statement in _split(sql)) statement.text];

final _create =
    RegExp(r'^create (?:or replace )?function (?:(\w+) ?\. ?)?(\w+) ?\(');
final _drop = RegExp(
    r'^drop function (?:if exists )?(?:(\w+) ?\. ?)?(\w+) ?(?:\(([^)]*)\))?');
final _privilege = RegExp(
    r'^(grant|revoke) (?:execute|all(?: privileges)?) on function '
    r'(?:(\w+) ?\. ?)?(\w+) ?\(([^)]*)\) (?:to|from) ([\w ,]+)$');
final _functionPrivilege = RegExp(
    r'\b(?:grant|revoke)\b.*?\bon (?:all )?(?:functions?|routines?|procedures?)\b');
final _securityDefiner = RegExp(r'\bsecurity definer\b');
final _role = RegExp(r'^\w+$');

bool _isPublic(String? schema) => schema == null || schema == 'public';

/// The number of input arguments in a comma-separated argument list
/// (top level only; OUT arguments are not counted).
int _inputCount(String arguments) {
  final parts = <String>[];
  var depth = 0;
  final part = StringBuffer();
  for (var i = 0; i < arguments.length; i++) {
    final char = arguments[i];
    if (char == '(' || char == '[') depth++;
    if (char == ')' || char == ']') depth--;
    if (char == ',' && depth == 0) {
      parts.add(part.toString());
      part.clear();
    } else {
      part.write(char);
    }
  }
  parts.add(part.toString());
  return parts
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty && !p.startsWith('out '))
      .length;
}

/// The balanced `( ... )` of [text] that opens at [open], without the
/// parentheses.
String _parenthesized(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final char = text[i];
    if (char == '(' || char == '[') depth++;
    if (char == ')' || char == ']') {
      depth--;
      if (depth == 0) return text.substring(open + 1, i);
    }
  }
  throw UnsupportedError('unbalanced argument list: $text');
}

Map<String, _Function> _model(String sql) {
  final functions = <String, _Function>{};
  for (final statement in _split(sql)) {
    final text = statement.text;
    if (text.startsWith('do ')) {
      for (final body in statement.bodies) {
        final normalized = _normalize(body);
        if (_functionPrivilege.hasMatch(normalized) ||
            normalized.contains('alter default privileges')) {
          throw UnsupportedError('function privileges in a DO block: $text');
        }
      }
      continue;
    }
    if (text.startsWith('alter default privileges') ||
        (text.startsWith('alter function') && text.contains(' security '))) {
      throw UnsupportedError('not modelled: $text');
    }
    final create = _create.firstMatch(text);
    if (create != null) {
      if (!_isPublic(create[1])) continue;
      final count = _inputCount(_parenthesized(text, create.end - 1));
      final definer = _securityDefiner.hasMatch(text);
      (functions['${create[2]}/$count'] ??= _Function(definer))
          .securityDefiner = definer;
      continue;
    }
    final drop = _drop.firstMatch(text);
    if (drop != null) {
      if (!_isPublic(drop[1])) continue;
      final name = drop[2]!;
      final types = drop[3];
      if (types != null) {
        functions.remove('$name/${_inputCount(types)}');
      } else {
        functions.removeWhere((key, _) => key.split('/').first == name);
      }
      continue;
    }
    final privilege = _privilege.firstMatch(text);
    if (privilege != null) {
      final roles = privilege[5]!.split(',').map((r) => r.trim()).toList();
      if (roles.any((r) => !_role.hasMatch(r))) {
        throw UnsupportedError('not modelled: $text');
      }
      if (!_isPublic(privilege[2])) continue;
      final function =
          functions['${privilege[3]}/${_inputCount(privilege[4]!)}'];
      if (function == null) continue;
      if (privilege[1] == 'grant') {
        function.grantees.addAll(roles);
      } else {
        function.grantees.removeAll(roles);
      }
      continue;
    }
    if ((text.startsWith('grant ') || text.startsWith('revoke ')) &&
        _functionPrivilege.hasMatch(text)) {
      throw UnsupportedError('not modelled: $text');
    }
  }
  return functions;
}

/// Function name -> the client roles that may run it, sorted and joined
/// with `', '`. Only SECURITY DEFINER functions in `public` that at least
/// one client role may run are present; overloads are merged.
Map<String, String> clientExecutableSecurityDefiners(String sql) {
  final roles = <String, Set<String>>{};
  _model(sql).forEach((key, function) {
    if (!function.securityDefiner) return;
    final name = key.split('/').first;
    final set = roles.putIfAbsent(name, () => <String>{});
    for (final role in clientRoles) {
      if (function.grantees.contains(role) ||
          function.grantees.contains('public')) {
        set.add(role);
      }
    }
  });
  return {
    for (final MapEntry(:key, :value) in roles.entries)
      if (value.isNotEmpty) key: (value.toList()..sort()).join(', '),
  };
}
