# E2E and goldens in GitHub Actions (issue #440)

Part of epic #425. `.github/workflows/e2e.yml` runs the one-command runner ([e2e-runner.md](e2e-runner.md)) on `ubuntu-latest`.

**Non-blocking:** every E2E job (`goldens`, `e2e-web`, `e2e-android`) has `continue-on-error: true`. None is a required check, so the merge gate is still the three `CI` jobs (`Analyze, Test & Build (web)`, `Build debug APK`, `Build iOS (no codesign)`). A failed nightly files issues instead: one per failing test ([below](#per-test-issues-586)) and the nightly tracker ([below](#nightly-failure-issue-529)).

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
| `report-nightly` | Nightly only, after the three jobs: files or updates one issue per failing test ([below](#per-test-issues-586)) and the nightly tracker issue ([below](#nightly-failure-issue-529)). | 10 min |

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

The tracker is the open issue labelled `nightly-e2e-failure` titled `[nightly-e2e] Nightly E2E run failed` (a new one also carries `<!-- nightly-e2e-tracker -->`). The per-test issues ([below](#per-test-issues-586)) carry the same label but are titled `[e2e] …` and start with a test marker, so they are never taken for the tracker, nor are pull requests. Only the tracker keeps the `[nightly-e2e]` prefix.

| Nightly | Open tracker? | Reporter |
|---|---|---|
| A job failed | No | Opens `[nightly-e2e] Nightly E2E run failed` with that label |
| A job failed | Yes | Comments on it; never opens a second one |
| Every job passed | Yes | Comments that the run passed, plus the per-test "passed" lines; never closes it (a flake can pass by itself) |
| Every job passed | No | Nothing on the tracker (per-test "passed" comments still go out) |

The issue or comment lists:

- the failed jobs and their failed steps;
- the failing suites (`FAIL` lines of each artifact's `summary.txt`) and failing golden tests (`goldens/results.json`), or a note that the artifacts list none;
- the run link and the commit;
- one line per per-test issue: new, commented, reopened or passed;
- the last nightly older than this run where the same jobs passed (searched in the last 30 completed scheduled runs) and a compare link. The commit list goes in the new per-test issues, not on the tracker.

The test lists, the history and the commit list are best effort: a truncated `results.json` (e.g. a goldens job killed by its timeout) gets a "Could not parse" line, and a failed history or compare API call gets a note in its section. The issue or comment is still filed. Commit subjects and golden test names are rendered as code spans, so an `@name` in one notifies nobody.

The tracker gets no label other than `nightly-e2e-failure`. The per-test issues are `agent-ready` (maintainer decision, 2026-12-22), so the pipeline picks them up; failing goldens get them too ([below](#goldens-593)). Re-running the report job of a nightly posts one more comment on the tracker; the per-test issues skip what that run already reported (see "Re-runs" below).

**Permissions.** The workflow token stays `contents: read`. Only `report-nightly` gets `actions: read` (runs and jobs), `contents: read` (checkout, compare) and `issues: write` (issue, comment, and creating the label on first use). It has no `continue-on-error`, so a broken reporter turns the nightly run red.

`app/test/tool/e2e_workflow_test.dart` pins the trigger condition and permissions. `app/test/tool/e2e_nightly_report_test.dart` runs the script against a stub `gh`, so no test calls GitHub.

## Per-test issues (#586)

`scripts/ci/nightly-e2e-tests.sh file` runs from `nightly-report.sh` on every nightly, also when every job passed.

**Source.** Each suite's `flutter_drive.log` in the downloaded artifacts (`<artifact>/<timestamp>/<platform>/<suite>/flutter_drive.log`, found through the `FAIL` and `PASS` lines of `summary.txt`). `integrationDriver` (`app/test_driver/integration_test.dart`) prints the same block on web and Android:

```
Failure Details:
Failure in method: ADM-03 admin brands: search filters, add brand, toggle verified
══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞═════════════════
The following TestFailure was thrown running a test:
…
end of failure 1
```

The artifact log holds the job log's lines without their timestamp prefix (checked byte for byte on run 51021071917), already split per platform and suite, and the report job has downloaded it. Web also prints a `result {…}` JSON line with `failureDetails`, Android does not, so the block is the one format both platforms share. Android's device-side copy of the exception (`I/flutter ( pid): …`) is ignored.

Per failure, `scripts/ci/nightly-e2e-parse.jq` keeps the test id (the leading `ABC-01` of the description; a test without one is keyed `<suite>/<description slug>`), the description, platform, suite, artifact name, up to 8 exception lines, the first stack frame under `integration_test/` (the failing line) and the first frame in the suite file itself.

**One issue per key.** Each body starts with a header of marker lines: `<!-- nightly-e2e-test:<key> -->` on the **first line**, then `<!-- nightly-e2e-suite:<suite> -->` and the run marker (below). A marker anywhere else in a body (an issue that quotes it, like the spec issue #586, or a log excerpt) does not count. The filer lists every issue labelled `nightly-e2e-failure`, open and closed (pull requests ignored), and then:

| Issue for the key | Action |
|---|---|
| Open | Comments: run, commit, platforms, failing line, exception, artifacts, last green nightly |
| Closed only | Reopens it, comments, re-adds `agent-ready` |
| None, but an open issue without a first-line test marker whose title names the test id (filed by hand before #586) | Comments on that one |
| None | Opens `[e2e] <test description>` with the labels `agent-ready`, `nightly-e2e-failure`, `area:infra` |

**Titles.** Every per-test issue title starts with `[e2e] `: `[e2e] <test description>` (web, Android), `[e2e] golden <test file>: …` (goldens, [below](#goldens-593)), `[e2e] <suite> failed without a per-test result` (`suite:` keys), `[e2e] E2E <platform> job failed before any suite result` and `[e2e] Goldens job failed without a per-test result` (`job:` keys). With the `nightly-e2e-failure` label that is claim-issue's tier 2 (failing E2E tests, `.claude/skills/claim-issue/SKILL.md`), so the pipeline picks them before feature work. A newline or `@` in a test name never reaches a title.

A test id that fails on web and Android, or in two tests with the same id, is one issue. A flaky test therefore gets comments, never a second issue. A test without an id is keyed `<suite>/<slug>`: a plain ASCII description keeps its slug (`[a-z0-9-]`, at most 60 characters), and a description the slug would lose part of (Hebrew or other non-ASCII text, or over 60 characters) gets a short hash of the whole description appended, so two such tests never share a key. `needs-human-decision` is never added: a failure text does not state a product decision, so the implementing agent or the maintainer adds it when one is needed.

**Caps and order.** The web, Android, `suite:` and `job:` keys are filed first, at most 10 new issues per run (`E2E_MAX_NEW_ISSUES`). The `golden:<file>` keys come after them with their own cap of 3 new issues per run (`E2E_MAX_NEW_GOLDEN_ISSUES`), so a golden flood can never use up the cap of, or be filed before, a web, Android or job failure. Keys over a cap are listed on the tracker as "not filed, over the limit" and are filed on a later nightly if they still fail. Comments on existing issues are never capped.

A new issue has the run link, the commit, the platforms, the artifact names with the `gh run download` command, per platform the failing line, the exception and the first 40 lines of the failure, the last green nightly with the compare link and the commits since then, and the local repro on a throwaway stack (`SUPABASE_WORKDIR=/tmp/e2e-stack … scripts/e2e/run.sh <platform> integration_test/<suite>.dart` from the repository root, see [local-supabase-e2e.md](local-supabase-e2e.md#isolated-stack-leave-a-shared-stack-alone)), never the shared stack on port 54321.

To hand a test to an issue filed by hand, put `<!-- nightly-e2e-test:<key> -->` (and `<!-- nightly-e2e-suite:<suite> -->` on the second line, so it also gets "passed" comments) at the top of its body and add the `nightly-e2e-failure` label. #587 (ADM-03) and #588 (ADD-05) carry them.

**Size.** GitHub rejects a body over 65536 characters, and the same failure would then be rejected every night. Every log line, test description and commit line is cut at 300 characters, the failure details at 6000, the commit list at 15000, and a whole issue or comment body at 60000 characters, with a note pointing to the run's artifacts (an open code fence or `<details>` is closed first).

**Re-runs.** Every comment starts with `<!-- nightly-e2e-run:<run id>:<key> -->`, and a new issue carries the same line in its header. Before commenting, the filer reads the issue's comments: if this run already reported that key there (the report job was re-run for the same nightly), it lists the issue as "already reported for this run" and posts nothing. If the comments cannot be read, it comments anyway and says so in the job log: a duplicate is better than a lost report.

**Fallbacks.** A `FAIL` suite whose log is missing or has no `Failure in method:` block (a crash, a timeout, a build error) files one `suite:<suite>` issue with the last 20 lines of the log. A failed web or Android job without any `summary.txt` line (backend setup, emulator boot) files one `job:<platform>` issue. Goldens have their own fallbacks ([below](#goldens-593)).

**Passed.** An open per-test issue whose key did not fail, while its suite produced a parsed result on some platform (for a `job:` key: that platform has a `summary.txt`), gets "`<key>` passed in nightly run …". It is never closed: the fix PR closes it. Hand-filed issues without the first-line test marker and the suite marker get no "passed" comment.

**Tracker lines and errors.** The filer prints one line per issue (``- #587 `ADM-03` (android, web): failed again, commented``); `nightly-report.sh` posts them under `### Per-test issues` on the tracker. A failed `gh` write is listed there, the rest is still filed, and the report job exits 1 after posting the tracker. If the issue list cannot be read, nothing is filed (no duplicates) and the job exits 1.

### Goldens (#593)

When the `Goldens (non-blocking)` job fails, `nightly-report.sh` passes `goldens` to the filer next to `web` and `android`. The source is `<artifact>/<timestamp>/goldens/results.json` of the `goldens-<run>-<attempt>` artifact (the `flutter test --file-reporter json:` output of `run.sh goldens`), read by `scripts/ci/nightly-goldens-parse.jq`. Each failing test (not hidden, result other than `success`) becomes one failure with platform `goldens`, and goes through the same markers, dedupe, labels, size caps and re-run check as a web or Android test.

**One issue per golden test file.** A theme or token change fails dozens of the baselines at once, and one issue per golden would hand the pipeline dozens of near-identical issues that all need the same fix. So every failing test of one test file shares one key and one issue, and the golden issues have their own small cap, filed after every other key ([Caps and order](#per-test-issues-586)): with 32 failing goldens in 8 files next to a web and a job failure, one nightly files the web and job issues, then 3 golden file issues (4 goldens each); the other 5 files are listed on the tracker and filed on the next nightlies while they still fail.

- **Key:** `golden:<test file>`, for example `golden:contact_golden_test`; the suite marker is the test file (`contact_golden_test`). The file name goes into the markers restricted to `[a-z0-9_]`: a name with any other character (a space, Hebrew) keeps its `[a-z0-9_]` part plus a short hash of the name, so it still matches its own marker on the next nightly, and two such files never share a key. Golden test names carry no test id, so there is no title match with hand-filed issues.
- **Text:** the failure text of a golden is the `print` event before its `error` event (the `error` only says "Test failed. See exception logs above."). The issue lists up to 30 failing tests of the file (then "… and N more"), each with the line that declares it (`test/goldens/<file>.dart:<line>:<col>`), its `Golden "images/<name>.png": Pixel test failed, <percent>, <n>px diff detected.` line (the diff percentage) and its diff image names; then the first failure in full: the exception lines, the baseline (`app/test/goldens/images/<name>.png`), the diff images and the first 40 lines of the dump. A golden's diff images are exactly `<name>_isolatedDiff.png`, `_maskedDiff`, `_masterImage` and `_testImage` in `<timestamp>/goldens/failures/`, so `home__populated` never lists the images of `home__populated__dark`. A later nightly's comment lists the failing tests again.
- **Title and repro:** `[e2e] golden <test file>: <test name>` for one failing test, `[e2e] golden <test file>: <n> failing tests` for more. The repro is `flutter test --tags golden test/goldens/<file>.dart` from `app/` (Linux, Flutter 3.47.7, no backend), with `--plain-name '<test name>'` when one test fails, and the targeted `--update-goldens` command for an intended change ([goldens.md](goldens.md)).
- **Fallbacks:** a test file that does not compile (its `loading` test fails) files `suite:<file>`. A failed goldens job whose `results.json` is missing or lists no failing test files `job:goldens` with the last 20 lines of `goldens/flutter_test.log`. Both are filed with the web and Android keys, under their cap, not the golden one.
- **Passed:** a test file counts as run only when its `results.json` is complete (it ends with the `done` event) and the file loaded. A `results.json` cut off by the job timeout still files the failures it holds, but never posts "passed".

`app/test/tool/nightly_e2e_tests_test.dart` runs the parser on trimmed real logs of run 51021071917 (`app/test/tool/fixtures/nightly_e2e/`) and the filer against a stub `gh`. No nightly has failed a golden yet, so `goldens_results.json` and `goldens_flutter_test.txt` there are the real output of a local Linux / Flutter 3.47.7 goldens run with one baseline swapped to fail, the checkout path rewritten to the runner's.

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
| `Nightly E2E report` fails after commenting on the tracker | The per-test filer failed (`nightly-e2e-tests: gh … failed` in the log); the tracker comment lists what was not filed. The next nightly retries. |
