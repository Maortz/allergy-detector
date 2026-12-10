// Seeds deterministic E2E fixtures into the LOCAL Supabase stack (#428).
//
// Usage: dart scripts/seed-e2e.dart [--dry-run | --make-admin <uid> | --revoke-admin <uid>]
//
// Run from the repo root (after `just e2e-up`). See scripts/README.md for the
// safety guard, the fixture tables and the persona presets. The logic lives
// in app/tool/seed_e2e.dart; this wrapper only forwards to it.

import '../app/tool/seed_e2e.dart' as seed;

Future<void> main(List<String> args) => seed.main(args);
