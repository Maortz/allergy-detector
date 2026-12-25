# Local Supabase stack for E2E (issue #427)

Part of epic #425. Runs the real app (web and Android emulator) against a local Supabase stack, with no production credentials.

## One command

```bash
just e2e-up            # or: scripts/e2e/supabase-up.sh, then scripts/e2e/check-schema-parity.sh
```

To bring the backend up **and** run the E2E suites (web, Android, or both) in one go, use the runner: [e2e-runner.md](e2e-runner.md) (`just e2e-web`, `just e2e-android`, `just e2e`).

`scripts/e2e/supabase-up.sh`:

1. `supabase start`: a no-op when the stack is already running.
2. `supabase db reset --local`: re-applies `supabase/migrations/` and `supabase/seed.sql`. **This wipes the stack's data.**
3. Writes `app/e2e.env.json` (git-ignored) from `supabase status -o env`. The file holds only `SUPABASE_URL` and the anon `SUPABASE_KEY`. It refuses a non-local URL and never contains the service-role key. Tools that need the service-role key (e.g. the seed script, #428) read it from `supabase status -o env` themselves.

Every step exits non-zero on failure.

`scripts/e2e/check-schema-parity.sh` then fails (exit 1) when any table, function, type, trigger, RLS flag or RLS policy declared in `supabase/schema.sql` is missing from the migrated DB. It lists every missing object, e.g. `table|pending_reviews` or `policy|brands|brands_admin_insert`. The fix is a new migration in `supabase/migrations/`. It reads the DB through `docker exec supabase_db_<project_id> psql`, so no host `psql` is needed. The parser is unit-tested in `app/test/tool/schema_parity_test.dart`.

Requirements: Docker, the Supabase CLI, Flutter (its `dart` on `PATH`), and `adb` for Android.

## Seed E2E fixtures (#428)

After `just e2e-up`, run `just e2e-seed` (or `dart scripts/seed-e2e.dart` from the repo root) to write the deterministic E2E brands, products, product allergens and pending reviews. It is idempotent and refuses any non-local API URL; see [`scripts/README.md`](../../scripts/README.md) for the fixture tables, personas and the admin helper.

## Run the app

From `app/`:

```bash
flutter run --dart-define-from-file=e2e.env.json -d chrome          # or: just e2e-run chrome
```

### Android emulator

Recommended: `adb reverse`, so the same `http://127.0.0.1:54321` URL works on web and Android. Use the existing `just adb-reverse` recipe, the one `just run-device` uses, and pass the emulator serial (with no serial it picks the first real, non-emulator device):

```bash
just adb-reverse emulator-5554                                       # or: adb -s emulator-5554 reverse tcp:54321 tcp:54321
flutter run --dart-define-from-file=e2e.env.json -d emulator-5554   # from app/
```

The port defaults to the Justfile's `api_port` (54321). For an [isolated stack](#isolated-stack-leave-a-shared-stack-alone), pass its port: `just adb-reverse emulator-5554 55321`.

`adb reverse` does not survive an emulator restart or a device reconnect, so re-run it after either. Remove it with `adb -s emulator-5554 reverse --remove tcp:54321`.

Alternative without `adb reverse`: the emulator reaches the host at `10.0.2.2`. Pass both defines explicitly instead of the file (this is what `just run-emulator` does):

```bash
flutter run --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_KEY=<anon key from app/e2e.env.json> -d emulator-5554
```

The local stack is plain HTTP, and Android blocks cleartext on API 28+. **Debug builds only** allow cleartext to `127.0.0.1`, `localhost` and `10.0.2.2` (`app/android/app/src/debug/res/xml/network_security_config.xml`). Release and profile builds are unchanged.

## Checking an anonymous session

The app signs in anonymously on start (`AuthService.ensureSession`). Each run should add a row:

```bash
docker exec supabase_db_allergy-detector psql -U postgres -d postgres -c "select id, is_anonymous, created_at from auth.users order by created_at desc limit 5;"
```

## Ports (`supabase/config.toml`)

| Port | Service | Notes |
|---|---|---|
| 54321 | API gateway (Kong): REST `/rest/v1`, Auth `/auth/v1`, Storage, Realtime, GraphQL | The only port the app uses |
| 54322 | Postgres | `postgresql://postgres:postgres@127.0.0.1:54322/postgres` |
| 54320 | Shadow DB | `supabase db diff` only |
| 54323 | Studio | Web UI |
| 54324 | Mailpit (`[inbucket]`) | Email testing UI |
| 54327 | Analytics (Logflare) | |
| 54329 | Connection pooler | Disabled (`[db.pooler] enabled = false`) |
| 8083 | Edge runtime inspector | Only when serving functions with `--inspect` |

## Teardown

```bash
supabase stop                 # from the repo root (or: just supabase-down); data volumes are kept
supabase stop --no-backup     # also deletes the data volumes
```

Never use `supabase stop --all`: it stops every Supabase project on the machine.

## Isolated stack (leave a shared stack alone)

`supabase-up.sh` and `check-schema-parity.sh` take the stack location from `SUPABASE_WORKDIR` (the directory that contains `supabase/`). To run a second, throwaway stack next to a shared one, copy `supabase/` and give it its own `project_id` and ports:

```bash
mkdir -p /tmp/e2e-stack
cp -r supabase /tmp/e2e-stack/supabase
sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-scratch"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 55\2/' /tmp/e2e-stack/supabase/config.toml
SUPABASE_WORKDIR=/tmp/e2e-stack E2E_ENV_FILE=/tmp/e2e-stack/e2e.env.json scripts/e2e/supabase-up.sh
SUPABASE_WORKDIR=/tmp/e2e-stack scripts/e2e/check-schema-parity.sh
supabase --workdir /tmp/e2e-stack stop --no-backup
```

The copy's API is then on `http://127.0.0.1:55321` (on Android: `just adb-reverse <serial> 55321`), and the parity check targets `supabase_db_allergy-detector-scratch`.

## Email sign-in against the mail catcher (#647)

`scripts/auth/check-email-otp.sh` sends the same auth requests as the app's `AuthService` and reads the codes from the stack's mail catcher (Mailpit; the Inbucket API as a fallback). It prints one line per check and never prints a token or a code:

- `OK 1` a guest's email change is not applied before the code (fails when `[auth.email] enable_confirmations = false`)
- `OK 2` a wrong code is refused
- `OK 3` a resent code upgrades the same guest in place (same user id)
- `OK 4` a second guest using that address signs in to the existing account
- `OK 5` the sign-in route never creates an account

It creates users, so run it on a scratch stack, never on a shared one: a `SUPABASE_WORKDIR`-style copy with its own `project_id` and ports (see "Isolated stack" above; raise `[auth.rate_limit] email_sent` in the copy, since the check sends several emails), stopped with `--no-backup` afterwards. It refuses any non-local URL.

```bash
supabase status -o env --workdir <scratch> | scripts/auth/check-email-otp.sh
```

`MAIL_URL` overrides the mail catcher URL. For manual tries, run the app with `flutter run --dart-define-from-file=e2e.env.json`, sign in from Settings → "התחברות", and read the code in the mail catcher UI at the stack's `[inbucket]` port (54324 by default).
