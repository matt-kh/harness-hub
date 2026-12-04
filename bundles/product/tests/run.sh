#!/usr/bin/env bash
# Bundle `product` tests: the doctor check script lib/check-config.sh (product-config) per
# input, exit code and first output line, including the default config rendered the way the
# doctor templates it. Skill suites (skills/*/scripts/tests/run.sh) are run on their own by
# `harness test product` once the skills land. Exit 1 on any failure.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bdir=$(cd "$here/.." && pwd); name=$(basename "$bdir")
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
# the defaults exactly as the product-config doctor check renders them (defaults.toml)
S='{"id":"problem","heading":"Problem","required":true}, {"id":"users","heading":"Users","required":true}, {"id":"goals","heading":"Goals","required":true}, {"id":"non_goals","heading":"Non-goals","required":true}, {"id":"success_metrics","heading":"Success metrics","required":true}, {"id":"open_questions","heading":"Open questions","required":false}'
CAT='{"bug":"Fixed","documentation":"Documentation","enhancement":"Added"}'
B='{"later":[],"next":[],"now":[]}'
mk() {  # SECTIONS CATEGORIES MODEL BUCKETS
  printf '{"prd_sections": [%s], "categories": %s, "model": "%s", "buckets": %s}' "$1" "$2" "$3" "$4"
}
cc 0 '^product config valid: 6 PRD section\(s\), 3 release-note label\(s\), model rice, 0 roadmap' "$(mk "$S" "$CAT" rice "$B")"
cc 0 '^product config valid: 1 PRD section\(s\), 1 release-note label\(s\), model rice, 3 roadmap' \
  "$(mk '{"id":"problem","heading":"Problem"}' '{"security":"Security"}' rice '{"now":["1.4.0"],"next":["1.5.0","1.6.0"],"later":[]}')"
cc 0 '^product config valid: .*0 release-note label' "$(mk "$S" '{}' rice "$B")"
# unknown model (also a prefix of a known one: no substring match)
cc 1 '^product.prioritisation.model: "wsjf" is not a known model; set it to one of rice' "$(mk "$S" "$CAT" wsjf "$B")"
cc 1 '^product.prioritisation.model: "ric" is not a known model' "$(mk "$S" "$CAT" ric "$B")"
cc 1 '^product.prioritisation.model: "" is not a known model' "$(mk "$S" "$CAT" '' "$B")"
# bad bucket key, missing bucket, non-array bucket value, empty milestone name, not a table
cc 1 '^product.roadmap.buckets: unknown bucket\(s\) soon; use only now, next and later' "$(mk "$S" "$CAT" rice '{"now":[],"next":[],"later":[],"soon":[]}')"
cc 1 '^product.roadmap.buckets: missing bucket\(s\) later; set each' "$(mk "$S" "$CAT" rice '{"now":[],"next":[]}')"
cc 1 '^product.roadmap.buckets.next: is not a list of fixVersion' "$(mk "$S" "$CAT" rice '{"now":[],"next":"1.5.0","later":[]}')"
cc 1 '^product.roadmap.buckets.now: is not a list' "$(mk "$S" "$CAT" rice '{"now":[""],"next":[],"later":[]}')"
cc 1 '^product.roadmap.buckets: is not a table' "$(mk "$S" "$CAT" rice '[]')"
# categories not a string -> string map
cc 1 '^product.release_notes.categories: is not a table of label -> heading' "$(mk "$S" '["Added","Fixed"]' rice "$B")"
cc 1 '^product.release_notes.categories.bug: heading is not a non-empty string' "$(mk "$S" '{"bug":""}' rice "$B")"
cc 1 '^product.release_notes.categories.bug: heading is not a non-empty string' "$(mk "$S" '{"bug":{"heading":"Fixed"}}' rice "$B")"
# PRD sections: empty, malformed entries, duplicates
cc 1 '^product.prd_sections: is empty; list at least one section' "$(mk '' "$CAT" rice "$B")"
cc 1 '^product.prd_sections\[0\]: id "Problem" is not lower-case snake_case' "$(mk '{"id":"Problem","heading":"Problem"}' "$CAT" rice "$B")"
cc 1 '^product.prd_sections\[0\]: heading is missing or empty' "$(mk '{"id":"problem"}' "$CAT" rice "$B")"
cc 1 '^product.prd_sections\[0\]: required is not true or false' "$(mk '{"id":"problem","heading":"P","required":"yes"}' "$CAT" rice "$B")"
cc 1 '^product.prd_sections\[0\]: unknown key\(s\) title' "$(mk '{"id":"problem","heading":"P","title":"x"}' "$CAT" rice "$B")"
cc 1 '^product.prd_sections\[1\]: is not a table' "$(mk '{"id":"problem","heading":"P"}, "users"' "$CAT" rice "$B")"
cc 1 '^product.prd_sections: duplicate id\(s\) goals' "$(mk '{"id":"goals","heading":"G"}, {"id":"goals","heading":"G2"}' "$CAT" rice "$B")"
# several problems: one line each, first key first
cc 1 '^product.prd_sections: is empty' "$(mk '' '[]' x '[]')" '^product.roadmap.buckets: is not a table'
# unreadable input (a stray quote in a templated value) and no input at all
cc 1 '^product config could not be read as one JSON object' 'not json'
cc 1 '^product config could not be read as one JSON object' ''
echo "check-config: $n case(s) passed"
[ $fail -eq 0 ] && echo "all $name tests passed" || echo "$name tests FAILED"
exit $fail
