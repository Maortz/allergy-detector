// Argument parsing for the admin moderation CLI, scripts/moderate.dart
// (issue #656): the commands, their usage text and the admin_* function and
// parameters each one calls.
//
// Pure: no I/O and no imports, so it runs on the plain Dart VM and is unit
// tested in `test/tool/moderation_command_test.dart`.

/// A usage or configuration error (CLI exit code 2).
final class ModerationUsageException implements Exception {
  const ModerationUsageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What the CLI was asked to do.
sealed class ModerationCommand {
  const ModerationCommand();
}

/// Print [moderationUsage].
final class ShowModerationUsage extends ModerationCommand {
  const ShowModerationUsage();
}

/// One call of an `admin_*` database function. Without [apply] the function
/// only reports the change it would make (a dry run).
final class ModerationAction extends ModerationCommand {
  const ModerationAction({
    required this.name,
    required this.subject,
    required this.function,
    required this.params,
    required this.apply,
  });

  /// 'founder grant', 'founder revoke', 'merge', 'remove', 'restore',
  /// 'discontinue', 'undiscontinue' or 'revert'.
  final String name;

  /// The email, the product id, `<source> into <target>` or the revision id.
  final String subject;

  /// The `admin_*` function to call.
  final String function;

  /// The named parameters of [function], without `p_apply`.
  final Map<String, Object?> params;

  final bool apply;

  /// [params] with `p_apply`, as sent to the function.
  Map<String, Object?> get rpcParams => {...params, 'p_apply': apply};
}

/// List the open work (`admin_open_work`).
final class ListOpenWork extends ModerationCommand {
  const ListOpenWork({this.limit = 100});

  final int limit;
}

const String moderationUsage = '''
Usage: dart scripts/moderate.dart <command> [arguments] [--note <text>] [--apply]

Admin moderation of the product database (#656). Every command except
open-work is a dry run: it shows what would change and changes nothing until
it is run again with --apply. Running an applied command again changes
nothing.

Commands:
  founder grant <email>          make the account a founder (+500 reputation)
  founder revoke <email>         undo a founder grant (-500 reputation)
  merge <source-id> <target-id>  merge a duplicate into the product to keep
  remove <product-id>            hide a product from search and scan; it is
                                 never shown as checked
  restore <product-id> [--contains <allergen>[,...]]...
                                 bring a removed product back, unchecked,
                                 optionally adding allergens as "contains"
  discontinue <product-id>       mark a product as no longer made (still found)
  undiscontinue <product-id>     clear the discontinued mark
  revert <revision-id>           put back the values an accepted correction
                                 replaced; the product must be checked again
  open-work [--limit <n>]        list credible allergen corrections, products
                                 reported as not existing and allergen reports

Options:
  --apply              change data; without it, only show what would change
  --note <text>        stored with the product revision (product commands)
  --contains <list>    restore only: allergen ids or English or Hebrew names,
                       comma separated or repeated
  --limit <n>          open-work only: 1-500, default 100
  -h, --help           show this help

Environment:
  SUPABASE_URL               https://<project>.supabase.co, or
                             http://127.0.0.1:<port> / http://localhost:<port>
                             for a local stack
  SUPABASE_SERVICE_ROLE_KEY  the service-role key; never written or printed

Exit codes: 0 ok, help or dry run; 1 the server refused or a request failed; 2 usage or configuration error.''';

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

ModerationUsageException _usageError(String reason) =>
    ModerationUsageException('$reason\n\n$moderationUsage');

/// Parses the CLI arguments. Throws [ModerationUsageException] (with the
/// usage text) for an unknown command or flag, a missing or malformed
/// argument, a flag the command does not take, or a repeated flag.
ModerationCommand parseModerationArgs(List<String> args) {
  final positionals = <String>[];
  final contains = <String>[];
  final flags = <String>{};
  var apply = false;
  String? note;
  String? limit;

  String valueOf(String flag, int i) {
    if (i >= args.length) throw _usageError('$flag needs a value');
    return args[i];
  }

  void once(String flag) {
    if (!flags.add(flag)) throw _usageError('$flag may be given only once');
  }

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '-h' || '--help':
        return const ShowModerationUsage();
      case '--apply':
        once(arg);
        apply = true;
      case '--note':
        once(arg);
        note = valueOf(arg, ++i);
      case '--limit':
        once(arg);
        limit = valueOf(arg, ++i);
      case '--contains':
        flags.add(arg);
        for (final entry in valueOf(arg, ++i).split(',')) {
          final name = entry.trim();
          if (name.isEmpty) {
            throw _usageError('--contains has an empty allergen entry');
          }
          contains.add(name);
        }
      default:
        if (arg.startsWith('-')) throw _usageError('unknown option "$arg"');
        positionals.add(arg);
    }
  }

  if (positionals.isEmpty) {
    if (flags.isEmpty) return const ShowModerationUsage();
    throw _usageError('a command is required');
  }

  final command = positionals.first;

  void allow(Set<String> allowed) {
    for (final flag in flags) {
      if (!allowed.contains(flag)) {
        throw _usageError('$command does not take $flag');
      }
    }
  }

  void arity(int count, String shape) {
    if (positionals.length != count) {
      throw _usageError('usage: $shape');
    }
  }

  String uuid(String value, String what) {
    if (!_uuid.hasMatch(value)) {
      throw _usageError('$what "$value" is not a UUID');
    }
    return value;
  }

  ModerationAction productAction(
    String name,
    String function,
    Map<String, Object?> extra,
  ) {
    final id = uuid(positionals[1], 'product id');
    return ModerationAction(
      name: name,
      subject: id,
      function: function,
      params: {'p_product_id': id, ...extra, 'p_note': note},
      apply: apply,
    );
  }

  switch (command) {
    case 'founder':
      allow({'--apply'});
      arity(3, 'founder <grant|revoke> <email>');
      final verb = positionals[1];
      if (verb != 'grant' && verb != 'revoke') {
        throw _usageError('founder takes grant or revoke, not "$verb"');
      }
      final email = positionals[2];
      if (!_email.hasMatch(email)) {
        throw _usageError('"$email" is not an email address');
      }
      return ModerationAction(
        name: 'founder $verb',
        subject: email,
        function: 'admin_set_founder',
        params: {'p_email': email, 'p_is_founder': verb == 'grant'},
        apply: apply,
      );
    case 'merge':
      allow({'--apply', '--note'});
      arity(3, 'merge <source-id> <target-id>');
      final source = uuid(positionals[1], 'source id');
      final target = uuid(positionals[2], 'target id');
      if (source.toLowerCase() == target.toLowerCase()) {
        throw _usageError('merge needs two different products');
      }
      return ModerationAction(
        name: 'merge',
        subject: '$source into $target',
        function: 'admin_merge_products',
        params: {'p_source_id': source, 'p_target_id': target, 'p_note': note},
        apply: apply,
      );
    case 'remove':
      allow({'--apply', '--note'});
      arity(2, 'remove <product-id>');
      return productAction('remove', 'admin_remove_product', const {});
    case 'restore':
      allow({'--apply', '--note', '--contains'});
      arity(2, 'restore <product-id> [--contains <allergen>[,...]]');
      return productAction('restore', 'admin_restore_product', {
        'p_add_contains': contains,
      });
    case 'discontinue' || 'undiscontinue':
      allow({'--apply', '--note'});
      arity(2, '$command <product-id>');
      return productAction(command, 'admin_set_discontinued', {
        'p_discontinued': command == 'discontinue',
      });
    case 'revert':
      allow({'--apply', '--note'});
      arity(2, 'revert <revision-id>');
      final id = uuid(positionals[1], 'revision id');
      return ModerationAction(
        name: 'revert',
        subject: id,
        function: 'admin_revert_revision',
        params: {'p_revision_id': id, 'p_note': note},
        apply: apply,
      );
    case 'open-work':
      allow({'--limit'});
      arity(1, 'open-work [--limit <n>]');
      if (limit == null) return const ListOpenWork();
      final n = int.tryParse(limit);
      if (n == null || n < 1 || n > 500) {
        throw _usageError('--limit must be a number from 1 to 500');
      }
      return ListOpenWork(limit: n);
    default:
      throw _usageError('unknown command "$command"');
  }
}
