# E2E and goldens in GitHub Actions (issue #440)

Part of epic #425. `.github/workflows/e2e.yml` runs the one-command runner ([e2e-runner.md](e2e-runner.md)) on `ubuntu-latest`.

**Non-blocking:** every E2E job (`goldens`, `e2e-web`, `e2e-android`) has `continue-on-error: true`. None is a required check, so the merge gate is still the three `CI` jobs (`Analyze, Test & Build (web)`, `Build debug APK`, `Build iOS (no codesign)`). A failed nightly files an issue instead ([below](#nightly-failure-issue-529)).

## When it runs

| Trigger | How |
|---|---|
| Nightly | 02:30 UTC on `master` (`schedule`). |
| Manual | Actions → E2E → Run workflow, or `gh workflow run e2e.yml --repo Maortz/allergy-detector --ref <branch>`. This works only once the workflow exists on `master`. |
| PR | Add the `run-e2e` label. Every later push re-runs it, and a newer push cancels the running run. Remove the label to stop. |

Other label changes never start or cancel a run. A `labeled` event for any other label gets its own concurrency group, and the `if` gate on every job skips it.

GitHub disables scheduled workflows on public repositories after 60 days without repository activity. Re-enable it from the Actions tab.

## Jobs

| Job | What it does | Timeout |
|---|---|---|
| `goldens` | `scripts/e2e/run.sh goldens` (`flutter test --tags golden`). No backend. | 20 min |
| `e2e-web` | Supabase CLI 2.121.0 → `supabase start -x …` → `scripts/e2e/run.sh web` on the preinstalled Chrome + chromedriver. | 45 min |
| `e2e-android` | KVM → Supabase → cached AVD snapshot (API 37.0 `google_apis` x86_64 `pixel_7`, 3 GB, matching the local `pixel` AVD) → `reactivecircus/android-emulator-runner` → `scripts/e2e/run.sh android` (reuses `emulator-5554` and adds the `adb reverse`). | 60 min |
| `report-nightly` | Nightly only, after the three jobs: files or updates the nightly-failure issue ([below](#nightly-failure-issue-529)). | 10 min |

The pins match `ci.yml`: Flutter 3.47.7, the same pub cache key, and Temurin 17 plus the Gradle cache in `e2e-android` (the only job that runs Gradle). `app/test/tool/e2e_workflow_test.dart` fails CI's blocking Test step if they drift.

## Supabase services

Both backend jobs pre-start the stack with only the services the app uses:

```
supabase start -x studio,mailpit,logflare,vector,imgproxy,edge-runtime,supavisor,postgres-meta,realtime
```

That keeps Postgres, Kong (the API gateway), GoTrue (anonymous sign-in), PostgREST (all queries) and Storage (product photos). The app uses no Realtime and no Edge Functions.

If a suite starts to use Realtime or Edge Functions, remove `realtime` / `edge-runtime` from the list in **both** jobs and from `excludedSupabaseServices` in the test.

The runner's own `supabase start` is then a no-op, and it resets and seeds this stack. The stack is ephemeral, so the runner's `WARNING: Supabase project '…' is already running; db reset will wipe its data …` line is expected.

## Artifacts

Each job uploads `build/e2e/` as `<job>-<run id>-<attempt>` (for example `e2e-web-123456789-1`), kept 14 days. The upload runs even after a failed step. If nothing was written, it warns instead of failing.

Contents (see [e2e-runner.md](e2e-runner.md#artifacts)): `backend.log`, `summary.txt`, `flutter_drive.log` per suite, screenshots, `logcat.txt`, `goldens/results.json` and the `goldens/failures/` diff images. Once #439 lands, the run directory also has `report.html`; no workflow change is needed.

Download:

```bash
gh run download <run id> --repo Maortz/allergy-detector
```

## Nightly failure issue (#529)

The last job, `report-nightly` (`Nightly E2E report`), runs only for the nightly `schedule` event, after `goldens`, `e2e-web` and `e2e-android`, also when they fail (`if: always() && github.event_name == 'schedule'`). Manual (`workflow_dispatch`) and `run-e2e` PR runs skip it, so they never create or comment on an issue.

**How it detects a failure.** Job-level `continue-on-error: true` makes the run conclude `success` when a job fails, and dependent jobs cannot rely on `needs.<job>.result` either. So `scripts/e2e/nightly-report.sh` reads each job's own `conclusion` from the Jobs API (`GET /repos/{owner}/{repo}/actions/runs/{run_id}/jobs`). Example: run 49657619599 (2026-12-15) concluded `success` while its `E2E web (non-blocking)` job concluded `failure`. Any conclusion other than `success` counts as failed: `failure`, `cancelled` (also when the whole run is cancelled), `timed_out`, or no result.

| Nightly | Open issue labelled `nightly-e2e-failure`? | Reporter |
|---|---|---|
| A job failed | No | Opens `[nightly-e2e] Nightly E2E run failed` with that label |
| A job failed | Yes | Comments on it; never opens a second one |
| Every job passed | Yes | Comments that the run passed; never closes it (a flake can pass by itself) |
| Every job passed | No | Nothing |

The issue or comment lists:

- the failed jobs and their failed steps;
- the failing suites (`FAIL` lines of each artifact's `summary.txt`) and failing golden tests (`goldens/results.json`), or a note that the artifacts list none;
- the run link and the commit;
- the last nightly older than this run where the same jobs passed (searched in the last 30 completed scheduled runs), a compare link and one line per commit since then.

The test lists, the history and the commit list are best effort: a truncated `results.json` (e.g. a goldens job killed by its timeout) gets a "Could not parse" line, and a failed history or compare API call gets a note in its section. The issue or comment is still filed. Commit subjects and golden test names are rendered as code spans, so an `@name` in one notifies nobody. Pull requests that carry the label are ignored when looking for the open issue.

It adds no label other than `nightly-e2e-failure`: the maintainer triages whether a failure is a flake or work for the pipeline, and labels it. Re-running a nightly reports again (one more comment).

**Permissions.** The workflow token stays `contents: read`. Only `report-nightly` gets `actions: read` (runs and jobs), `contents: read` (checkout, compare) and `issues: write` (issue, comment, and creating the label on first use). It has no `continue-on-error`, so a broken reporter turns the nightly run red.

`app/test/tool/e2e_workflow_test.dart` pins the trigger condition and permissions. `app/test/tool/e2e_nightly_report_test.dart` runs the script against a stub `gh`, so no test calls GitHub.

## Runtime and cost

The repository is public, so standard GitHub-hosted runner minutes are free (the run's `timing` endpoint reports 0 billable ms).

Cold-cache figures come from [run 48818952625](https://github.com/Maortz/allergy-detector/actions/runs/48818952625) (2026-12-11, all three jobs green). That run had no AVD snapshot yet, so `e2e-android` spent about 2m25s in `Create AVD snapshot`.

Warm-cache figures come from [run 48871921176](https://github.com/Maortz/allergy-detector/actions/runs/48871921176) (2026-12-11, all three jobs green). Every cache hit: Flutter SDK, pub, Gradle and the AVD snapshot (`avd-37.0-google_apis-x86_64-pixel_7-v1`, restored in about 40s). `Create AVD snapshot` was skipped.

| Job | Cold cache | Warm cache |
|---|---|---|
| `goldens` | 2m29s (3 min) | 2m07s (3 min) |
| `e2e-web` | 5m49s (6 min) | 4m43s (5 min) |
| `e2e-android` | 10m40s (11 min) | 9m27s (10 min) |
| Total (Linux runner minutes) | 18m58s (20 min) | 16m17s (18 min) |

Minutes in brackets are rounded up per job, the way GitHub meters runner minutes. The jobs run in parallel, so the run's wall-clock time is the slowest job: 10m43s cold, 9m31s warm. Nightly runs normally hit the warm cache, so a nightly run uses about 18 runner minutes, about 540 a month (about 600 if every run were cold).

Measure a run with:

```bash
gh run view <run id> --repo Maortz/allergy-detector --json jobs
gh api repos/Maortz/allergy-detector/actions/runs/<run id>/timing
```

## Promotion to blocking

This is a separate maintainer decision after at least two weeks of green nightlies. It would mean removing `continue-on-error` from the job, adding its check name to merge-verdict's required checks (`.claude/skills/merge-verdict/SKILL.md`), and possibly moving it into `ci.yml`. It is not part of #440.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Enable KVM` fails on `[ -r /dev/kvm ] && [ -w /dev/kvm ]` | The step's `ls -l /dev/kvm` line shows whether the device exists. Missing: no KVM on that runner. Re-run, and report it if it persists. Present but not `crw-rw-rw-`: the udev rule did not apply (the step waits with `udevadm settle`). |
| `Chrome … and chromedriver … have different major versions` | Runner image drift. Pin Chrome with `browser-actions/setup-chrome` and set `CHROME_EXECUTABLE` / `CHROMEDRIVER`. |
| `backend setup failed` | Read `backend.log` in the artifact. |
| An AVD snapshot that stops booting | Bump the `-v1` suffix of the AVD cache key. |
| `Nightly E2E report` fails | Read its log: a `gh api` call failed (token permissions or a GitHub outage). The nightly jobs' own results are unaffected; the next nightly reports again. |
