#!/usr/bin/env bash
# Bundle `product` tests: the doctor check script lib/check-config.sh (product-config) per
# input, exit code and first output line. The inputs are JSON equivalent to what the doctor
# command templates from the config; tests/unit/test_product.py runs the real templated command
# against defaults.toml. Skill suites (skills/*/scripts/tests/run.sh, built on the stub kit in
# tests/stubs/) are run on their own by `harness test product`. Exit 1 on any failure.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bdir=$(cd "$here/.." && pwd); name=$(basename "$bdir")
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail=0; n=0
C="$bdir/lib/check-config.sh"
bash -n "$C" || { fail=1; echo "FAIL bash -n lib/check-config.sh"; }
# cc EXIT FIRST-LINE-ERE JSON [ANY-LINE-ERE]: run the check, compare rc, the first line and,
# when given, that some line matches
cc() {
  local out rc
  out=$(printf '%s\n' "$3" | bash "$C" 2>&1); rc=$?
  if [ "$rc" = "$1" ] && printf '%s\n' "$out" | head -1 | grep -qE -- "$2" \
     && { [ -z "${4:-}" ] || printf '%s\n' "$out" | grep -qE -- "$4"; }; then n=$((n + 1))
  else fail=1; echo "FAIL check-config $3: rc=$rc, want $1 /$2/ ${4:+/$4/}"; printf '%s\n' "$out" | sed 's/^/  /'; fi
}
# JSON equivalent to the defaults (defaults.toml) as the doctor command renders them
S='{"id":"problem","heading":"Problem","required":true}, {"id":"users","heading":"Users","required":true}, {"id":"goals","heading":"Goals","required":true}, {"id":"non_goals","heading":"Non-goals","required":true}, {"id":"success_metrics","heading":"Success metrics","required":true}, {"id":"open_questions","heading":"Open questions","required":false}'
CAT='{"label":"enhancement","heading":"Added"}, {"label":"bug","heading":"Fixed"}, {"label":"documentation","heading":"Documentation"}'
B='{"later":[],"next":[],"now":[]}'
mk() {  # SECTIONS CATEGORIES MODEL BUCKETS
  printf '{"prd_sections": [%s], "categories": [%s], "model": "%s", "buckets": %s}' "$1" "$2" "$3" "$4"
}
cc 0 '^product config valid: 6 PRD section\(s\), 3 release-note label\(s\), model rice, 0 roadmap' "$(mk "$S" "$CAT" rice "$B")"
cc 0 '^product config valid: 1 PRD section\(s\), 1 release-note label\(s\), model rice, 3 roadmap' \
  "$(mk '{"id":"problem","heading":"Problem"}' '{"label":"security","heading":"Security"}' rice '{"now":["1.4.0"],"next":["1.5.0","1.6.0"],"later":[]}')"
cc 0 '^product config valid: .*0 release-note label' "$(mk "$S" '' rice "$B")"
# unknown model (also a prefix of a known one: no substring match)
cc 1 '^product\.prioritisation\.model: "wsjf" is not a known model; set it to one of rice' "$(mk "$S" "$CAT" wsjf "$B")"
cc 1 '^product\.prioritisation\.model: "ric" is not a known model' "$(mk "$S" "$CAT" ric "$B")"
cc 1 '^product\.prioritisation\.model: "" is not a known model' "$(mk "$S" "$CAT" '' "$B")"
# bad bucket key, missing bucket, non-array bucket value, blank milestone name, not a table,
# the same version in two buckets (a repeat inside one bucket is harmless)
cc 1 '^product\.roadmap\.buckets: unknown bucket\(s\) soon; use only now, next and later' "$(mk "$S" "$CAT" rice '{"now":[],"next":[],"later":[],"soon":[]}')"
cc 1 '^product\.roadmap\.buckets: missing bucket\(s\) later; set each' "$(mk "$S" "$CAT" rice '{"now":[],"next":[]}')"
cc 1 '^product\.roadmap\.buckets\.next: is not a list of fixVersion' "$(mk "$S" "$CAT" rice '{"now":[],"next":"1.5.0","later":[]}')"
cc 1 '^product\.roadmap\.buckets\.now: is not a list' "$(mk "$S" "$CAT" rice '{"now":[""],"next":[],"later":[]}')"
cc 1 '^product\.roadmap\.buckets\.later: is not a list' "$(mk "$S" "$CAT" rice '{"now":[],"next":[],"later":["  "]}')"
cc 1 '^product\.roadmap\.buckets: is not a table' "$(mk "$S" "$CAT" rice '[]')"
cc 1 '^product\.roadmap\.buckets: version\(s\) 1\.5\.0 in more than one bucket' "$(mk "$S" "$CAT" rice '{"now":["1.4.0"],"next":["1.5.0"],"later":["1.5.0"]}')"
cc 0 '^product config valid' "$(mk "$S" "$CAT" rice '{"now":["1.4.0","1.4.0"],"next":[],"later":[]}')"
# categories: not a list (the old map shape), malformed entries, blank values, duplicates
cc 1 '^product\.release_notes\.categories: is not a list; write it as an array of \{ label, heading \}' \
  "$(printf '{"prd_sections": [%s], "categories": {"bug":"Fixed"}, "model": "rice", "buckets": %s}' "$S" "$B")"
cc 1 '^product\.release_notes\.categories\[0\]: is not a table' "$(mk "$S" '"bug"' rice "$B")"
cc 1 '^product\.release_notes\.categories\[0\]: label is missing' "$(mk "$S" '{"heading":"Fixed"}' rice "$B")"
cc 1 '^product\.release_notes\.categories\[0\]: heading is empty or blank' "$(mk "$S" '{"label":"bug","heading":" "}' rice "$B")"
cc 1 '^product\.release_notes\.categories\[0\]: heading is not a string \(object\)' "$(mk "$S" '{"label":"bug","heading":{"x":1}}' rice "$B")"
cc 1 '^product\.release_notes\.categories\[0\]: unknown key\(s\) order' "$(mk "$S" '{"label":"bug","heading":"Fixed","order":1}' rice "$B")"
cc 1 '^product\.release_notes\.categories: duplicate label\(s\) bug' "$(mk "$S" '{"label":"bug","heading":"Fixed"}, {"label":"bug","heading":"Bugs"}' rice "$B")"
# PRD sections: empty, malformed entries, blank heading, duplicates
cc 1 '^product\.prd_sections: is empty; list at least one section' "$(mk '' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: id "Problem" is not lower-case snake_case' "$(mk '{"id":"Problem","heading":"Problem"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[1\]: id "sources" is reserved' "$(mk '{"id":"problem","heading":"P"}, {"id":"sources","heading":"Sources"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: id "requirements" is reserved' "$(mk '{"id":"requirements","heading":"R"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: id is missing' "$(mk '{"heading":"Problem"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: id is not a string \(number\)' "$(mk '{"id":7,"heading":"Problem"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: heading is missing' "$(mk '{"id":"problem"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: heading is empty or blank' "$(mk '{"id":"problem","heading":"\t "}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: required is not true or false' "$(mk '{"id":"problem","heading":"P","required":"yes"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[0\]: unknown key\(s\) title' "$(mk '{"id":"problem","heading":"P","title":"x"}' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections\[1\]: is not a table' "$(mk '{"id":"problem","heading":"P"}, "users"' "$CAT" rice "$B")"
cc 1 '^product\.prd_sections: duplicate id\(s\) goals' "$(mk '{"id":"goals","heading":"G"}, {"id":"goals","heading":"G2"}' "$CAT" rice "$B")"
# several problems: one line each, first key first
cc 1 '^product\.prd_sections: is empty' "$(mk '' '"x"' x '[]')" '^product\.roadmap\.buckets: is not a table'
# unreadable input (a stray quote in a templated value)
cc 1 '^product config could not be read as one JSON object' 'not json'
# direct script tests (the doctor always sends a whole object with a model string): no input
# at all, and a missing or non-string model
cc 1 '^product config could not be read as one JSON object' ''
cc 1 '^product\.prioritisation\.model: is not set' "{\"prd_sections\": [$S], \"categories\": [$CAT], \"buckets\": $B}"
cc 1 '^product\.prioritisation\.model: is not a string \(number\)' "{\"prd_sections\": [$S], \"categories\": [$CAT], \"model\": 3, \"buckets\": $B}"
# a jq failure in the validation program: one line with jq's own error, never mixed into the
# problem lines (the jq stub fails only on the validation program)
real_jq=$(command -v jq)
mkdir -p "$tmp/bin"
cat > "$tmp/bin/jq" <<STUB
#!/usr/bin/env bash
case "\$*" in *known_models*) echo "jq: error: stub failure" >&2; exit 5 ;; esac
exec "$real_jq" "\$@"
STUB
chmod +x "$tmp/bin/jq"
out=$(printf '%s\n' "$(mk "$S" "$CAT" rice "$B")" | PATH="$tmp/bin:$PATH" bash "$C" 2>&1); rc=$?
if [ "$rc" = 1 ] && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] \
   && printf '%s\n' "$out" | grep -qE '^product config check failed in jq \(exit 5\); .*jq: error: stub failure$'; then n=$((n + 1))
else fail=1; echo "FAIL check-config jq failure: rc=$rc"; printf '%s\n' "$out" | sed 's/^/  /'; fi
echo "check-config: $n case(s) passed"
[ $fail -eq 0 ] && echo "all $name tests passed" || echo "$name tests FAILED"
exit $fail
