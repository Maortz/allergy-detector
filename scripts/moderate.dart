// Admin moderation of the product database (#656): founders, merge, remove,
// restore, discontinue, revert and the open-work list.
//
// Usage: dart scripts/moderate.dart <command> [arguments] [--note <text>] [--apply]
//
// Run from the repo root. Every command is a dry run until --apply. See
// docs/admin/moderation-guide.md for the procedures (including the recall
// procedure) and scripts/README.md for the environment. The logic lives in
// app/tool/moderation.dart; this wrapper only forwards to it.

import '../app/tool/moderation.dart' as moderation;

Future<void> main(List<String> args) => moderation.main(args);
