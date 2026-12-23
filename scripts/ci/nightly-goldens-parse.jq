# Parses one goldens/results.json of the goldens job (issue #593). Run with
#   jq -n -R -c --arg artifact A --arg run_dir T --arg diffs D -f nightly-goldens-parse.jq RESULTS
# where T is the run directory inside the artifact (<timestamp>) and D the
# file names in goldens/failures/, one per line.
# Input: `flutter test --file-reporter json:` output, one event per line. A
# line that is not JSON (a results.json cut off by the job timeout) is
# skipped. Output: {failures: [...], ran: [...]}, the failures in the shape of
# nightly-e2e-parse.jq (platform "goldens"), plus:
#   path:    the test file, relative to app/ (test/goldens/<file>.dart)
#   images:  the baselines the test compared against (app/test/goldens/images/…)
#   results: the `Golden "images/<name>.png": …` lines (the pixel diff)
#   diffs:   the diff images of those baselines in the artifact
# Every failing test of one test file shares the key golden:<file>: one issue
# per failing golden test FILE, so a theme change that fails dozens of goldens
# files a handful of issues, not dozens.
# A golden's failure text is a "print" event (the FlutterError dump) before
# its "error" event, which only says "Test failed. See exception logs above."
# `ran` lists one entry per test file, and only when the file is complete
# (it has the final "done" event): a cut-off run never reports a pass. A file
# that failed to load is not "parsed": its golden:<file> issue gets no "passed".

# A short, stable hash of a string (djb2 modulo 2^31-1, in base 36). jq has
# no hash builtin; floor keeps every step an exact integer below 2^53.
def short_hash:
  reduce explode[] as $c (5381; (. * 33 + $c) | . - ((. / 2147483647) | floor) * 2147483647)
  | [recurse(if . >= 36 then (. / 36) | floor else empty end) | . % 36] | reverse
  | map("0123456789abcdefghijklmnopqrstuvwxyz"[.:(. + 1)]) | join("");

# The test file stem, restricted to [a-z0-9_] for the markers (the header
# regex stops at a space): contact_golden_test from
# /…/app/test/goldens/contact_golden_test.dart. A stem with any other
# character keeps its [a-z0-9_] part plus a hash of the whole stem, so two
# such files never share a key.
def stem: sub("^.*/"; "") | sub("\\.dart$"; "");
def safe_stem:
  if test("^[a-z0-9_]+$") then .
  else [(ascii_downcase | gsub("[^a-z0-9_]+"; "_") | sub("^_+"; "") | sub("_+$"; "") | .[0:60]), short_hash]
       | map(select(. != "")) | join("_") end;

# The test file relative to app/ (test/goldens/<file>.dart), else its name.
def app_path: [capture("/app/(?<f>test/.+\\.dart)$") | .f][0] // (sub("^.*/"; ""));

# One line: a newline or CR in a test name never reaches a title or a list.
def one_line: gsub("[\r\n]+"; " ");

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

# The files flutter_test writes to failures/ for a golden <name>.png.
def diff_suffixes: ["_isolatedDiff.png", "_maskedDiff.png", "_masterImage.png", "_testImage.png"];

[inputs | fromjson? | objects] as $ev
| ($diffs | split("\n") | map(select(. != ""))) as $diff_files
| ([$ev[] | select(.type == "suite" and (.suite | type) == "object")
    | (.suite.path // "") as $p
    | {key: (.suite.id | tostring),
       value: {suite: ($p | stem | if . == "" then "" else safe_stem end), path: ($p | app_path)}}]
   | from_entries) as $suites
| ([$ev[] | select(.type == "testStart" and (.test | type) == "object")
    | {key: (.test.id | tostring), value: .test}] | from_entries) as $tests
| any($ev[]; .type == "done") as $complete
| [$ev[] | select(.type == "testDone" and .result != "success" and (.hidden != true))
    | ($tests[.testID | tostring] // {}) as $t
    | ($t.name // "unknown test" | tostring) as $name
    | ($suites[$t.suiteID | tostring] // {suite: "", path: ""}) as $s
    | $s.suite as $suite
    | ($name | startswith("loading ")) as $load
    | (.testID) as $id
    | [$ev[] | select(.testID == $id)
        | if .type == "print" then .message // ""
          elif .type == "error" then ((.error // "") + (if (.stackTrace // "") != "" then "\n" + .stackTrace else "" end))
          else empty end]
    | join("\n") | split("\n") | map(sub("\r$"; "")) as $lines
    | ([$lines[] | select(startswith("Golden \""))] | unique) as $results
    | ([$results[] | capture("^Golden \"(?<p>[^\"]+)\"") | .p] | unique) as $goldens
    | ($lines | exception_lines) as $exception
    | {
        kind: (if $load then "suite" else "test" end),
        key: (if $load then "suite:" + $suite
              else "golden:" + (if $suite == "" then "unknown" else $suite end) end),
        id: null,
        method: (if $load then "\($suite) (goldens) failed to load" else $name | one_line end),
        platform: "goldens",
        suite: (if $suite == "" then null else $suite end),
        path: (if $s.path == "" then null else $s.path end),
        artifact: (if $artifact == "" then null else $artifact end),
        exception: (if ($exception | length) > 0 then $exception
                    else [$lines[] | select(. != "")] | .[0:8] end),
        source: (if $load then null else source($t) end),
        suite_line: null,
        details: ($lines | .[0:40] | join("\n")),
        images: [$goldens[] | "app/test/goldens/" + .],
        results: $results,
        diffs: [$goldens[] | (sub("^.*/"; "") | sub("\\.png$"; "")) as $g
                 | diff_suffixes[] | ($g + .) as $want
                 | $diff_files[] | select(. == $want)
                 | "\($run_dir)/goldens/failures/\(.)"]
      }] as $failures
| {
    failures: $failures,
    ran: (if $complete then
            [$suites | to_entries[] | .value.suite | select(. != "")] | unique
            | map(. as $s | {platform: "goldens", suite: $s,
                             status: (if any($failures[]; .suite == $s) then "FAIL" else "PASS" end),
                             parsed: (any($failures[]; .suite == $s and .kind == "suite") | not)})
          else [] end)
  }
