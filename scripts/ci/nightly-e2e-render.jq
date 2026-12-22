# Renders the markdown of the per-test nightly E2E issues (issue #586).
# Input: one failure group from nightly-e2e-tests.sh:
#   {key, kind, id, suite, platforms, artifacts, records: [failure objects]}
# Args: --arg mode new|comment|reopen|title, --arg repo, --arg run_id,
# --arg run_url, --arg commit_url, --arg head, --rawfile range, --rawfile commits.
# Pure: no network, so app/test/tool/nightly_e2e_tests_test.dart checks the
# text through the stub gh.

# Text inside a ```text fence must not close it.
def fenced: gsub("```"; "'''");
# A code span; a backtick inside would end it.
def code: "`" + gsub("`"; "'") + "`";
def short: .[0:7];

def title:
  if .kind == "test" then "[nightly-e2e] " + (.records[0].method | gsub("@"; "") | .[0:100])
  elif .kind == "suite" then "[nightly-e2e] \(.suite) failed without a per-test result"
  else "[nightly-e2e] E2E \(.records[0].platform) job failed before any suite result" end;

def artifacts_line:
  if (.artifacts | length) == 0 then "Artifacts: none uploaded for this run; see the job logs."
  else "Artifacts (screenshots and per-suite `flutter_drive.log`, kept 14 days): "
    + (.artifacts | map(code) | join(", "))
    + ". Download one with `gh run download \($run_id) --repo \($repo) --name <artifact>`."
  end;

def failure_section($details):
  "### \(.platform): \(.method | code)\n\n"
  + (if .source != null then
       "Failing line: \(.source | code)"
       + (if .suite_line != null and .suite_line != .source then " (in the suite: \(.suite_line | code))" else "" end)
       + "\n\n"
     else "" end)
  + "```text\n" + (if (.exception | length) > 0 then .exception | join("\n") else "(no exception text)" end | fenced) + "\n```\n"
  + (if $details and (.details // "") != "" then
       "\n<details><summary>Failure details (first 40 lines)</summary>\n\n```text\n"
       + (.details | fenced) + "\n```\n\n</details>\n"
     else "" end);

def repro:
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
  + "\n```\n";

def new_body:
  "<!-- nightly-e2e-test:\(.key) -->\n"
  + (if .suite != null then "<!-- nightly-e2e-suite:\(.suite) -->\n" else "" end)
  + "## Nightly E2E failure: \(.key | code)\n\n"
  + "Filed by the nightly E2E report (`scripts/ci/nightly-e2e-tests.sh`, #586). Later nightlies comment here, "
  + "and reopen this issue if it was closed, instead of opening another one. The fix PR closes it.\n\n"
  + ([.records[].method] | unique | map("- Test: " + code) | join("\n")) + "\n"
  + (if .suite != null then "- Suite: `app/integration_test/\(.suite).dart`\n" else "" end)
  + "- Platforms: \(.platforms | join(", "))\n"
  + "- Run: \($run_url)\n"
  + "- Commit: \($commit_url)\n"
  + "- " + artifacts_line + "\n\n"
  + ([.records[] | failure_section(true)] | join("\n")) + "\n"
  + "### Last green nightly\n\n"
  + (if ($commits | length) > 0 then $commits else "Not available for this run; see the nightly tracker issue." end)
  + "\n\n" + repro;

def comment_body($reopened):
  "<!-- nightly-e2e-run:\($run_id) -->\n"
  + (if $reopened then "Reopened: \(.key | code) failed again" else "\(.key | code) failed again" end)
  + " in nightly run \($run_url) (commit \($head | short | code)) on \(.platforms | join(", ")).\n\n"
  + ([.records[] | failure_section(false)] | join("\n")) + "\n"
  + artifacts_line + "\n\n"
  + (if ($range | length) > 0 then $range + "\n" else "" end);

if $mode == "title" then title
elif $mode == "new" then new_body
elif $mode == "reopen" then comment_body(true)
else comment_body(false) end
