#!/usr/bin/env bash
# Doctor check strategy-config (offline, read-only): validates the strategy.* config, read as one
# JSON object on stdin (the doctor command templates the configured values into a here-document):
#   {"dir": "...", "max_options": "..."}
#   dir          strategy.dir: where /map-strategy keeps its maps; a string, not blank
#   max_options  strategy.max_options: how many options a map compares, an integer from 2 to 4;
#                a JSON integer or a string of digits (the doctor command quotes the templated
#                value so that a non-integer still reaches this check as valid JSON)
# The first output line is the doctor's detail: on failure it names the key and the fix.
# Exit 0 valid, 1 a problem. bash 3.2, jq.
set -uo pipefail
json=$(cat)
if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"$json"; then
  echo "strategy config could not be read as one JSON object; check strategy.dir in harness.toml for a double quote or a backslash, then harness apply"
  exit 1
fi
errf=$(mktemp "${TMPDIR:-/tmp}/strategy-check.XXXXXX") || { echo "strategy config check could not create a temporary file; set TMPDIR to a writable directory and run harness doctor again"; exit 1; }
trap 'rm -f "$errf"' EXIT
# One problem per line, each "<key>: <what is wrong>; <fix>". jq's own errors go to $errf.
problems=$(jq -r '
  def bad(k; msg): "\(k): \(msg)";
  (
    if has("dir") | not then bad("strategy.dir"; "is not set; set strategy.dir = \"~/.local/state/harness/strategy\"")
    elif (.dir | type) != "string" then bad("strategy.dir"; "is not a string (\(.dir | type)); set strategy.dir = \"~/.local/state/harness/strategy\"")
    elif (.dir | test("\\S") | not) then bad("strategy.dir"; "is empty or blank; set strategy.dir = \"~/.local/state/harness/strategy\" or another directory")
    else empty end
  ),
  (
    (.max_options) as $m
    | "set strategy.max_options to an integer from 2 to 4 (default 3)" as $fix
    | if has("max_options") | not then bad("strategy.max_options"; "is not set; \($fix)")
      elif ($m | type) == "number" then
        if ($m | floor) != $m then bad("strategy.max_options"; "\($m) is not an integer; \($fix)")
        elif $m < 2 or $m > 4 then bad("strategy.max_options"; "\($m) is out of range; \($fix)")
        else empty end
      elif ($m | type) == "string" then
        if ($m | test("^[0-9]+$") | not) then bad("strategy.max_options"; "\($m | @json) is not an integer; \($fix)")
        elif ($m | tonumber) < 2 or ($m | tonumber) > 4 then bad("strategy.max_options"; "\($m) is out of range; \($fix)")
        else empty end
      else bad("strategy.max_options"; "is not an integer (\($m | type)); \($fix)") end
  )
' <<<"$json" 2>"$errf")
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "strategy config check failed in jq (exit $rc); run harness doctor again and report this line: $(head -1 "$errf")"
  exit 1
fi
if [ -n "$problems" ]; then
  printf '%s\n' "$problems"
  exit 1
fi
echo "strategy config valid: maps in $(jq -r '.dir' <<<"$json"), up to $(jq -r '.max_options | tonumber' <<<"$json") options per map"
exit 0
