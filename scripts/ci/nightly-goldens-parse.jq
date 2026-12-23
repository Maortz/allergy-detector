# Parses one goldens/results.json of the goldens job (issue #593). Run with
#   jq -n -R -c --arg artifact A --arg run_dir T --arg diffs D -f nightly-goldens-parse.jq RESULTS
# where T is the run directory inside the artifact (<timestamp>) and D the
# file names in goldens/failures/, one per line.
# Input: `flutter test --file-reporter json:` output, one event per line. A
# line that is not JSON (a results.json cut off by the job timeout) is
# skipped. Output: {failures: [...], ran: [...]}, the failures in the shape of
# nightly-e2e-parse.jq (platform "goldens"), plus:
#   images: the baselines the test compared against (app/test/goldens/images/…)
#   diffs:  the diff images of those baselines in the artifact
# A golden's failure text is a "print" event (the FlutterError dump) before
# its "error" event, which only says "Test failed. See exception logs above."
# `ran` lists one entry per test file, and only when the file is complete
# (it has the final "done" event): a cut-off run never reports a pass.

def slug:
  ascii_downcase | gsub("[^a-z0-9]+"; "-") | sub("^-+"; "") | sub("-+$"; "") | .[0:60];

# contact_golden_test from /…/app/test/goldens/contact_golden_test.dart
def stem: sub("^.*/"; "") | sub("\\.dart$"; "");

# The exception text: the lines after the "EXCEPTION CAUGHT BY" banner up to
# the first blank line or the stack, at most 8 lines.
def exception_lines:
  [foreach .[] as $l ({stop: false, seen: false, n: 0, out: null};
     if .stop then .out = null
     elif ($l | test("EXCEPTION CAUGHT BY")) then .seen = true | .out = null
     elif (.seen | not) then .out = null
     elif ($l | startswith("When the exception was thrown")) then .stop = true | .out = null
     elif $l == "" then (if .n > 0 then .stop = true else . end) | .out = null
     else .n += 1 | .out = $l end;
     .out // empty)]
  | .[0:8];

# test/goldens/<file>.dart:<line>:<col>, relative to app/ like the
# integration_test/ frames of nightly-e2e-parse.jq.
def source($t):
  ($t.root_url // $t.url // "") as $u
  | ($t.root_line // $t.line) as $l
  | ($t.root_column // $t.column) as $c
  | [$u | capture("/app/(?<f>test/[^ ]+\\.dart)$") | .f][0] as $f
  | if $f == null or $l == null then null else "\($f):\($l):\($c // 1)" end;

[inputs | fromjson? | objects] as $ev
| ($diffs | split("\n") | map(select(. != ""))) as $diff_files
| ([$ev[] | select(.type == "suite" and (.suite | type) == "object")
    | {key: (.suite.id | tostring), value: (.suite.path // "" | stem)}] | from_entries) as $suites
| ([$ev[] | select(.type == "testStart" and (.test | type) == "object")
    | {key: (.test.id | tostring), value: .test}] | from_entries) as $tests
| any($ev[]; .type == "done") as $complete
| [$ev[] | select(.type == "testDone" and .result != "success" and (.hidden != true))
    | ($tests[.testID | tostring] // {}) as $t
    | ($t.name // "unknown test") as $name
    | ($suites[$t.suiteID | tostring] // "") as $suite
    | ($name | startswith("loading ")) as $load
    | (.testID) as $id
    | [$ev[] | select(.testID == $id)
        | if .type == "print" then .message // ""
          elif .type == "error" then ((.error // "") + (if (.stackTrace // "") != "" then "\n" + .stackTrace else "" end))
          else empty end]
    | join("\n") | split("\n") | map(sub("\r$"; "")) as $lines
    | ([$lines[] | capture("^Golden \"(?<p>[^\"]+)\"") | .p] | unique) as $goldens
    | ($lines | exception_lines) as $exception
    | {
        kind: (if $load then "suite" else "test" end),
        key: (if $load then "suite:" + $suite else "\($suite)/\($name | slug)" end),
        id: null,
        method: (if $load then "\($suite) (goldens) failed to load" else $name end),
        platform: "goldens",
        suite: (if $suite == "" then null else $suite end),
        artifact: (if $artifact == "" then null else $artifact end),
        exception: (if ($exception | length) > 0 then $exception
                    else [$lines[] | select(. != "")] | .[0:8] end),
        source: (if $load then null else source($t) end),
        suite_line: null,
        details: ($lines | .[0:40] | join("\n")),
        images: [$goldens[] | "app/test/goldens/" + .],
        diffs: [$goldens[] | (sub("^.*/"; "") | sub("\\.png$"; "")) as $g
                 | $diff_files[] | select(startswith($g + "_"))
                 | "\($run_dir)/goldens/failures/\(.)"]
      }] as $failures
| {
    failures: $failures,
    ran: (if $complete then
            [$suites | to_entries[] | .value | select(. != "")] | unique
            | map(. as $s | {platform: "goldens", suite: $s,
                             status: (if any($failures[]; .suite == $s) then "FAIL" else "PASS" end),
                             parsed: true})
          else [] end)
  }
