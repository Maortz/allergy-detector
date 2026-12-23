# Parses one suite's flutter_drive.log (issue #586). Run with
#   jq -R -s -c --arg platform P --arg suite S --arg artifact A -f nightly-e2e-parse.jq LOG
# Input: the whole log as one string. Output: one failure object per
# "Failure in method:" block. integrationDriver (app/test_driver/
# integration_test.dart) prints these blocks on web AND Android:
#   Failure Details:
#   Failure in method: <test description>
#   <details: exception, stack, test description>
#   end of failure <n>
# Device-side lines (Android logcat `I/flutter ( pid): ...`) never start with
# "Failure in method: ", so the device copy of an exception is ignored.

# Test id at the start of the description: ADM-03, AUDIT-01, POC-01.
def test_id:
  [capture("^(?<id>[A-Z][A-Z0-9]{1,7}-[0-9]{1,3})(?![A-Za-z0-9])") | .id][0];

# A short, stable hash of a string (djb2 modulo 2^31-1, in base 36). jq has
# no hash builtin; floor keeps every step an exact integer below 2^53.
def short_hash:
  reduce explode[] as $c (5381; (. * 33 + $c) | . - ((. / 2147483647) | floor) * 2147483647)
  | [recurse(if . >= 36 then (. / 36) | floor else empty end) | . % 36] | reverse
  | map("0123456789abcdefghijklmnopqrstuvwxyz"[.:(. + 1)]) | join("");

# The key of a test without an id. A plain ASCII description keeps its slug
# ([a-z0-9-], at most 60 characters). A description the slug would lose part
# of (Hebrew or other non-ASCII text, or one over 60 characters) gets a hash
# of the whole description appended, so two such tests never share a key.
def slug:
  (ascii_downcase | gsub("[^a-z0-9]+"; "-") | sub("^-+"; "") | sub("-+$"; "")) as $s
  | if $s != "" and ($s | length) <= 60 and (explode | all(. < 128)) then $s
    else [($s | .[0:50] | sub("-+$"; "")), short_hash] | map(select(. != "")) | join("-") end;

# A stack frame inside app/integration_test, as integration_test/<path>:<line>:<col>.
# Android (Dart VM): "#1  main.<fn> (file:///.../app/integration_test/suite_c_test.dart:508:7)"
# Web (DDC):         "suite_c_test.dart 248:14   <fn>" (paths relative to integration_test/)
def test_frame:
  ([capture("\\(file://[^)]*/integration_test/(?<f>[^):]+\\.dart):(?<l>[0-9]+):(?<c>[0-9]+)\\)")]
   + [capture("^(?<f>[^ ]+\\.dart) (?<l>[0-9]+):(?<c>[0-9]+)(\\s|$)")
      | select(.f | test("^(dart-sdk/|package:|dart:|org-dartlang)") | not)])
  | first(.[] | "integration_test/\(.f):\(.l):\(.c)") // empty;

# The exception text: the lines after the "EXCEPTION CAUGHT BY" banner up to
# the first blank line or the stack, at most 8 lines.
def exception_lines:
  [foreach .[] as $l ({stop: false, n: 0, out: null};
     if .stop then .out = null
     elif ($l | test("EXCEPTION CAUGHT BY")) then .out = null
     elif ($l | startswith("When the exception was thrown")) then .stop = true | .out = null
     elif $l == "" then (if .n > 0 then .stop = true else . end) | .out = null
     else .n += 1 | .out = $l end;
     .out // empty)]
  | .[0:8];

def blocks:
  split("\n") | map(sub("\r$"; ""))
  | reduce .[] as $l ({done: [], cur: null};
      if ($l | startswith("Failure in method: ")) then
        (if .cur != null then .done += [.cur] else . end)
        | .cur = {method: ($l | ltrimstr("Failure in method: ")), lines: []}
      elif .cur == null then .
      elif ($l | test("^end of failure [0-9]+$")) then .done += [.cur] | .cur = null
      else .cur.lines += [$l] end)
  | .done + (if .cur != null then [.cur] else [] end);

blocks[]
| (.method | test_id) as $id
| [.lines[] | test_frame] as $frames
| {
    kind: "test",
    key: ($id // "\($suite)/\(.method | slug)"),
    id: $id,
    method: .method,
    platform: $platform,
    suite: $suite,
    artifact: $artifact,
    exception: (.lines | exception_lines),
    source: $frames[0],
    suite_line: ([$frames[] | select(startswith("integration_test/\($suite).dart:"))][0]),
    details: (.lines | .[0:40] | join("\n"))
  }
