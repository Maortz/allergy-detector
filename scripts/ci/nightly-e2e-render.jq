# Renders the markdown of the per-test nightly E2E issues (issues #586, #593).
# Input: one failure group from nightly-e2e-tests.sh:
#   {key, kind, id, suite, platforms, artifacts, records: [failure objects]}
# A goldens record (platform "goldens") may also carry path, images, results
# and diffs; a golden:<file> group holds every failing test of that file.
# Args: --arg mode new|comment|reopen|title, --arg repo, --arg run_id,
# --arg run_url, --arg commit_url, --arg head, --rawfile range, --rawfile commits.
# Pure: no network, so app/test/tool/nightly_e2e_tests_test.dart checks the
# text through the stub gh.
#
# Size: GitHub rejects an issue or comment body over 65536 characters, and a
# rejected body would fail the same way every night. Log lines, the failure
# details, the commit list and the whole body are capped below that.

# Text inside a ```text fence must not close it.
def fenced: gsub("```"; "'''");
# A code span; a backtick inside would end it.
def code: "`" + gsub("`"; "'") + "`";
def short: .[0:7];

# One line, at most $n characters.
def clip($n): if length > $n then .[0:$n] + " … (cut)" else . end;
# Every line at most $n characters.
def clip_lines($n): split("\n") | map(clip($n)) | join("\n");
# At most $n characters, cut at a line end, then $note on its own line.
def clip_text($n; $note):
  if length > $n then (.[0:$n] | sub("\n[^\n]*$"; "")) + "\n" + $note else . end;
# The whole body: at most $n characters. A cut inside a fence or a <details>
# closes it, then a note points to the artifacts.
def cap_body($n):
  if length <= $n then .
  else (.[0:$n] | sub("\n[^\n]*$"; "")) as $b
    | ($b | split("\n")) as $lines
    | $b
      + (if ([$lines[] | select(startswith("```"))] | length) % 2 == 1 then "\n```" else "" end)
      + (if ([$lines[] | select(startswith("<details>"))] | length)
            > ([$lines[] | select(. == "</details>")] | length) then "\n\n</details>" else "" end)
      + "\n\n_Truncated: this text is over the GitHub size limit. The full logs are in the artifacts of \($run_url)._\n"
  end;

def line_max: 300;
def details_max: 6000;
def commits_max: 15000;
def body_max: 60000;

# A group of the goldens job (#593): its keys never collide with web or
# Android ones (golden suites are test/goldens/*_golden_test.dart).
def golden: .records[0].platform == "goldens";
# The failing tests of one golden test file (key golden:<file>): one issue.
def golden_file: .key | startswith("golden:");

# One line: a newline or CR in a test name never reaches a title.
def one_line: gsub("[\r\n]+"; " ");
def title_text: one_line | gsub("@"; "") | .[0:100];

# Every per-test title starts with "[e2e] ": with the nightly-e2e-failure
# label, claim-issue (C2) ranks it in tier 2, before feature work. The tracker
# keeps "[nightly-e2e] Nightly E2E run failed" (nightly-report.sh finds it by
# that exact title), so no per-test title can equal it.
def title:
  if golden_file then
    ([.records[].method] | unique) as $m
    | "[e2e] golden \(.suite // "unknown"): "
      + (if ($m | length) == 1 then $m[0] | title_text else "\($m | length) failing tests" end)
  elif .kind == "test" then "[e2e] " + (.records[0].method | title_text)
  elif .kind == "suite" then "[e2e] \(.suite) failed without a per-test result"
  elif golden then "[e2e] Goldens job failed without a per-test result"
  else "[e2e] E2E \(.records[0].platform) job failed before any suite result" end;

# The test file relative to app/ (the goldens parser keeps the real file name;
# the suite is its [a-z0-9_] marker form).
def golden_file_path: .records[0].path // "test/goldens/\(.suite).dart";

def suite_path:
  if golden then "app/" + golden_file_path else "app/integration_test/\(.suite).dart" end;

def artifacts_line:
  if (.artifacts | length) == 0 then "Artifacts: none uploaded for this run; see the job logs."
  else (if golden then "Artifacts (`goldens/results.json`, `goldens/flutter_test.log` and the `goldens/failures/` diff images, kept 14 days): "
        else "Artifacts (screenshots and per-suite `flutter_drive.log`, kept 14 days): " end)
    + (.artifacts | map(code) | join(", "))
    + ". Download one with `gh run download \($run_id) --repo \($repo) --name <artifact>`."
  end;

def failure_section($details):
  "### \(.platform): \(.method | clip(line_max) | code)\n\n"
  + (if .source != null then
       "Failing line: \(.source | clip(line_max) | code)"
       + (if .suite_line != null and .suite_line != .source then " (in the suite: \(.suite_line | clip(line_max) | code))" else "" end)
       + "\n\n"
     else "" end)
  + (if (.images // [] | length) > 0 then
       "Golden: " + (.images | .[0:10] | map(clip(line_max) | code) | join(", ")) + "\n\n"
     else "" end)
  + (if (.diffs // [] | length) > 0 then
       "Diff images in the artifact: " + (.diffs | .[0:10] | map(clip(line_max) | code) | join(", ")) + "\n\n"
     else "" end)
  + "```text\n"
  + (if (.exception | length) > 0 then .exception | map(clip(line_max)) | join("\n") else "(no exception text)" end | fenced)
  + "\n```\n"
  + (if $details and (.details // "") != "" then
       "\n<details><summary>Failure details (first 40 lines)</summary>\n\n```text\n"
       + (.details | clip_lines(line_max) | clip_text(details_max; "… (cut; the full log is in the artifact)") | fenced)
       + "\n```\n\n</details>\n"
     else "" end);

# A shell word in single quotes.
def shell_quote: "'" + gsub("'"; "'\\''") + "'";
# A shell word: quoted only when it needs it.
def shell_word: if test("^[A-Za-z0-9_./:=-]+$") then . else shell_quote end;

# The failing goldens of one test file (key golden:<file>), one entry per
# test: its name, the line that declares it, the `Golden "…": Pixel test
# failed, <percent>, <n>px diff detected.` lines (else the first exception
# lines) and its diff image names. At most golden_list_max tests, each at
# most golden_item_max characters.
def golden_list_max: 30;
def golden_item_max: 1500;
def golden_item:
  ("- " + (.method | one_line | clip(line_max) | code)
   + (if .source != null then " at " + (.source | clip(line_max) | code) else "" end)
   + "\n"
   + ((if (.results // [] | length) > 0 then .results else .exception // [] | .[0:2] end)
      | .[0:3] | map("  - " + (clip(line_max) | code) + "\n") | join(""))
   + (if (.diffs // [] | length) > 0 then
        "  - Diff images: " + (.diffs | .[0:8] | map(sub("^.*/"; "") | clip(line_max) | code) | join(", ")) + "\n"
      else "" end))
  | clip_text(golden_item_max; "  - … (cut)\n");

def golden_list:
  (.records | length) as $n
  | ([.records[] | .diffs // [] | .[] | sub("/[^/]*$"; "")] | first // null) as $dir
  | "### Failing goldens (\($n))\n\n"
  + ([.records[0:golden_list_max][] | golden_item] | join(""))
  + (if $n > golden_list_max then
       "- … and \($n - golden_list_max) more: every failing test is in `goldens/results.json` of the artifact.\n"
     else "" end)
  + (if $dir != null then "\nThe diff images are in " + ($dir | clip(line_max) | code) + " of the artifact.\n" else "" end);

def golden_repro:
  . as $g
  | "### Reproduce locally\n\n"
  + "Goldens are Linux-only with Flutter 3.47.7 (see `docs/testing/goldens.md`). "
  + (if $g.suite != null then
       ($g | golden_file_path | shell_word) as $f
       | ([$g.records[].method] | unique) as $m
       | "From `app/`:\n\n```bash\n"
       + ("flutter test --tags golden \($f)"
          + (if $g.kind == "test" and ($m | length) == 1 then
               " --plain-name " + ($m[0] | one_line | clip(line_max) | shell_quote)
             else "" end)
          | fenced)
       + "\n```\n\n"
       + "If the new images are intended, regenerate only this file's baselines with "
       + ("flutter test --update-goldens \($f)" | code) + " and view each changed PNG before committing.\n"
     else
       "From the repository root:\n\n```bash\nscripts/e2e/run.sh goldens\n```\n"
     end);

def repro:
  if golden then golden_repro else
  . as $g
  | "### Reproduce locally\n\n"
  + "From the repository root, against a throwaway Supabase stack, never the shared local stack on port 54321 "
  + "(see `docs/testing/local-supabase-e2e.md`, \"Isolated stack\"):\n\n"
  + "```bash\n"
  + "mkdir -p /tmp/e2e-stack\n"
  + "cp -r supabase /tmp/e2e-stack/supabase\n"
  + "sed -i -E -e 's/^project_id = \"allergy-detector\"/project_id = \"allergy-detector-scratch\"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\\1 = 55\\2/' /tmp/e2e-stack/supabase/config.toml\n"
  + ([$g.platforms[] | "SUPABASE_WORKDIR=/tmp/e2e-stack E2E_ENV_FILE=/tmp/e2e-stack/e2e.env.json scripts/e2e/run.sh \(.)"
       + (if $g.suite != null then " integration_test/\($g.suite).dart" else "" end)] | join("\n"))
  + "\n```\n"
  end;

# Read back by nightly-e2e-tests.sh: a re-run of the report job skips a key
# this run already reported.
def run_marker: "<!-- nightly-e2e-run:\($run_id):\(.key) -->";

def new_body:
  "<!-- nightly-e2e-test:\(.key) -->\n"
  + (if .suite != null then "<!-- nightly-e2e-suite:\(.suite) -->\n" else "" end)
  + run_marker + "\n"
  + "## Nightly E2E failure: \(.key | code)\n\n"
  + "Filed by the nightly E2E report (`scripts/ci/nightly-e2e-tests.sh`, #586). Later nightlies comment here, "
  + "and reopen this issue if it was closed, instead of opening another one. The fix PR closes it.\n"
  + (if golden_file then
       "One issue per golden test file (#593): it lists every failing test of the file, and each later nightly's comment lists them again.\n"
     else "" end)
  + "\n"
  + (if golden_file then "- Test file: " + (suite_path | code) + "\n- Failing tests: \(.records | length)\n"
     else
       ([.records[].method] | unique | map("- Test: " + (clip(line_max) | code)) | join("\n")) + "\n"
       + (if .suite != null then "- Suite: " + (suite_path | code) + "\n" else "" end)
     end)
  + "- Platforms: \(.platforms | join(", "))\n"
  + "- Run: \($run_url)\n"
  + "- Commit: \($commit_url)\n"
  + "- " + artifacts_line + "\n\n"
  + (if golden_file then golden_list + "\n" + (.records[0] | failure_section(true))
     else [.records[] | failure_section(true)] | join("\n") end) + "\n"
  + "### Last green nightly\n\n"
  + (if ($commits | length) > 0
     then $commits | clip_lines(line_max) | clip_text(commits_max; "… (more commits; see the range link)")
     else "Not available for this run; see the nightly tracker issue." end)
  + "\n\n" + repro
  | cap_body(body_max);

def comment_body($reopened):
  run_marker + "\n"
  + (if $reopened then "Reopened: \(.key | code) failed again" else "\(.key | code) failed again" end)
  + " in nightly run \($run_url) (commit \($head | short | code)) on \(.platforms | join(", ")).\n\n"
  + (if golden_file then golden_list + "\n" + (.records[0] | failure_section(false))
     else [.records[] | failure_section(false)] | join("\n") end) + "\n"
  + artifacts_line + "\n\n"
  + (if ($range | length) > 0 then ($range | clip_lines(line_max) | clip_text(2000; "…")) + "\n" else "" end)
  | cap_body(body_max);

if $mode == "title" then title
elif $mode == "new" then new_body
elif $mode == "reopen" then comment_body(true)
else comment_body(false) end
