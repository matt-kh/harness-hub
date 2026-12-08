#!/usr/bin/env bash
# Golden tests for prioritise: prioritise-facts.sh against the fixture-routed jira and gh stubs of
# bundles/product/tests/stubs in throw-away git repositories (golden/pf-*.txt: `# exit / # stderr /
# # stdout / # calls:`), then score.py over those facts (golden/score-*/scores.md + scores.json):
# the order (score descending, ties in the facts' order), every input shown, assumptions marked,
# the commands for the human printed, and its rejections (unknown model, invalid factors, missing,
# unknown and repeated items, closing keywords under --check). The stub call log must hold read
# verbs only. UPDATE=1 rewrites golden files (review the diff); KEEP=1 keeps the sandbox.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
PF="$here/../prioritise-facts.sh"; SC="$here/../score.py"
# shellcheck source=../../../../tests/stubs/lib.sh
. "$here/../../../../tests/stubs/lib.sh"
pd_init "$here"   # hermetic: HARNESS_CONFIG_JSON=/dev/null, empty HOME, stubbed CLIs; sets tmp, fail, cases

jqok() { jq -e "$@" > /dev/null; }

# ------------------------------------------------------------------ prioritise-facts.sh
R="$tmp/repos"
pd_repo "$R/jira"    "git@github.com:owner/repo.git" "$FIXT/repos/jira"      # [repo] tracker jira, project PROJ
pd_repo "$R/github"  "git@github.com:owner/repo.git" "$FIXT/repos/github"    # [repo] tracker github-issues
pd_repo "$R/badproj" "git@github.com:owner/repo.git" "$FIXT/repos/badproj"   # [repo] project = "PROJ/../x"
pd_repo "$R/owns"    "git@github.com:owner/repo.git" "$FIXT/repos/owns"
pd_repo "$R/bare"    "git@github.com:owner/repo.git"

HARNESS_CONFIG_JSON="$FIXT/config-jira.json" \
  pd_run pf-jira-declared     0 -                  "$R/jira"    "$PF"
pd_run pf-jira-project        0 -                  "$R/bare"    "$PF" --project PROJ
pd_run pf-jira-jql            0 -                  "$R/bare"    "$PF" --jql 'labels = customer ORDER BY Rank'
pd_run pf-jira-limit          0 -                  "$R/bare"    "$PF" --jql 'project = PROJ ORDER BY Rank' --limit 3
pd_run pf-jira-no-rank        0 jira-no-rank       "$R/bare"    "$PF" --project PROJ
pd_run pf-jira-unauth         0 jira-unauth        "$R/bare"    "$PF" --project PROJ
pd_run pf-jira-search-failed  0 jira-search-failed "$R/bare"    "$PF" --project PROJ
pd_run pf-github-milestone    0 -                  "$R/bare"    "$PF" --repo owner/repo --milestone v1.4
pd_run pf-github-labels       0 -                  "$R/bare"    "$PF" --repo owner/repo --label customer --label ux
pd_run pf-github-declared     0 -                  "$R/github"  "$PF"
pd_run pf-github-empty        0 -                  "$R/bare"    "$PF" --repo owner/repo --milestone v9
pd_run pf-github-limit        0 -                  "$R/bare"    "$PF" --repo owner/repo --limit 3
pd_run pf-github-limit-exact  0 -                  "$R/bare"    "$PF" --repo owner/repo --milestone v1.4 --limit 3
pd_run pf-gh-unauth           0 gh-unauth          "$R/bare"    "$PF" --repo owner/repo --milestone v1.4
pd_run pf-gh-failed           0 gh-failed          "$R/bare"    "$PF" --repo owner/repo --milestone v1.4
PATH="$SYSBIN" \
  pd_run pf-cli-missing       0 -                  "$R/bare"    "$PF" --project PROJ
pd_run pf-no-target           0 -                  "$R/bare"    "$PF"
pd_run pf-mismatch            0 -                  "$R/github"  "$PF" --project PROJ
pd_run pf-mismatch-github     0 -                  "$R/jira"    "$PF" --milestone v1.4
pd_run pf-bad-project         0 -                  "$R/badproj" "$PF"
pd_run pf-repo-owns           0 -                  "$R/owns"    "$PF" --project PROJ
pd_run pf-repo-dotdot         1 -                  "$R/bare"    "$PF" --repo owner/..
pd_run pf-bad-key             1 -                  "$R/bare"    "$PF" --project proj
pd_run pf-both                1 -                  "$R/bare"    "$PF" --jql 'project = PROJ' --project PROJ
pd_run pf-mixed               1 -                  "$R/bare"    "$PF" --project PROJ --label customer
pd_run pf-jql-newline         1 -                  "$R/bare"    "$PF" --jql "$(printf 'project = PROJ\nnot-a-token')"
pd_run pf-jql-quote           1 -                  "$R/bare"    "$PF" --jql "summary ~ 'csv'"
pd_run pf-project-newline     1 -                  "$R/bare"    "$PF" --project "$(printf 'PROJ\nOR reporter = currentUser()')"
pd_run pf-repo-newline        1 -                  "$R/bare"    "$PF" --repo "$(printf 'owner/repo\n--help')"
pd_run pf-limit-bad           1 -                  "$R/bare"    "$PF" --project PROJ --limit 500
pd_run pf-usage               1 -                  "$R/bare"    "$PF" --jql
pd_run pf-bad-option          1 -                  "$R/bare"    "$PF" --jql=not-a-token
pd_run pf-positional          1 -                  "$R/bare"    "$PF" 'https://example.com/backlog?token=not-a-token'

A="$tmp/calls.all"
bad=$(grep '^jira ' "$A" | grep -vE '^jira (whoami|api /rest/api/2/field|api /rest/api/2/search\?jql=[^ ]+&fields=[a-z_0-9,]+&maxResults=[0-9]+)$' | head -3)
ck "prioritise-facts: jira calls are whoami and api GETs (field list, search)${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep '^gh ' "$A" | grep -vE '^gh (auth status --hostname [^ ]+|api user|repo view --json nameWithOwner|issue list -R [^ ]+ --state open( --milestone [^ ]+)?( --label [^ ]+)* --json number,title,url,labels,milestone --limit [0-9]+)$' | head -3)
ck "prioritise-facts: gh calls are reads (auth status, api user, repo view, issue list)${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep -E -- ' (create|edit|set|rank|transition|label add|add-label|link|comment|upload|close|delete|import|-f|--field|--raw-field|--input|-X|--method)( |=|$)' "$A" | head -3)
ck "prioritise-facts: no write verbs or flags in any call${bad:+ — $bad}" [ -z "$bad" ]
ck "prioritise-facts: no glab or gdoc call" sh -c "! grep -qE '^(glab|gdoc) ' '$A'"
ck "prioritise-facts: an option value or positional argument is never echoed on a usage error" \
  sh -c "! grep -rq 'not-a-token' '$tmp/run'"
ck "prioritise-facts: an owned repository reads nothing" [ ! -s "$tmp/run/pf-repo-owns/calls" ]
ck "prioritise-facts: the declared project gives the default backlog query, URL-encoded as one parameter" \
  sh -c "jq -e '.provider_source == \"repo\" and .query.jql == \"project = PROJ AND statusCategory != Done ORDER BY Rank ASC\"' '$tmp/pf-jira-declared.out' >/dev/null && grep -q 'jql=project%20%3D%20PROJ%20AND%20statusCategory%20%21%3D%20Done%20ORDER%20BY%20Rank%20ASC&' '$tmp/run/pf-jira-declared/calls'"
ck "prioritise-facts: items keep the query's order with priority, rank, labels and the jira.url link" \
  jqok '[.items[] | .ref] == ["PROJ-10","PROJ-11","PROJ-12","PROJ-13","PROJ-14"] and .items[1].priority == "High" and .items[0].rank == "0|i0000f:" and .items[0].url == "https://jira.example.com/browse/PROJ-10" and .items[2].labels == ["compliance"]' "$tmp/pf-jira-declared.out"
ck "prioritise-facts: without jira.url an item has no link" jqok '.items[0].url == null' "$tmp/pf-jira-project.out"
ck "prioritise-facts: no Rank field is a warning and rank null, the field never requested" \
  sh -c "jq -e '(.items | map(.rank) | unique) == [null] and (.warnings[0] | test(\"Rank field\")) and .items[0].priority == null' '$tmp/pf-jira-no-rank.out' >/dev/null && ! grep -q customfield '$tmp/run/pf-jira-no-rank/calls'"
ck "prioritise-facts: --limit bounds the read and more is truncated (a warning)" \
  jqok '.truncated == true and (.items | length) == 3 and (.warnings[0] | test("more than 3 items"))' "$tmp/pf-jira-limit.out"
ck "prioritise-facts: GitHub items carry labels and milestone, never a priority or rank" \
  jqok '[.items[] | .ref] == ["#21","#18","#15"] and .items[1].labels == ["ux","customer"] and .items[0].milestone == "v1.4" and ([.items[] | .priority, .rank] | unique) == [null] and .query == {"milestone":"v1.4","labels":[]}' "$tmp/pf-github-milestone.out"
ck "prioritise-facts: every --label is passed (all of them must match)" \
  sh -c "grep -q -- '--label customer --label ux' '$tmp/run/pf-github-labels/calls' && jq -e '.query.labels == [\"customer\",\"ux\"]' '$tmp/pf-github-labels.out' >/dev/null"
ck "prioritise-facts: github-issues names the repository with gh repo view" \
  sh -c "grep -q '^gh repo view --json nameWithOwner' '$tmp/run/pf-github-declared/calls' && [ \"\$(jq -r .project '$tmp/pf-github-declared.out')\" = owner/repo ]"
ck "prioritise-facts: an empty backlog is a warning" jqok '.items == [] and (.warnings[0] | test("backlog is empty"))' "$tmp/pf-github-empty.out"
ck "prioritise-facts: a missing CLI is an error naming its bundle" \
  jqok '.errors[0].code == "not-installed" and (.errors[0].message | test("jira bundle"))' "$tmp/pf-cli-missing.out"
ck "prioritise-facts: unauthenticated names the login" \
  sh -c "jq -e '.errors[0].code == \"unauthenticated\" and (.errors[0].message | test(\"jira whoami\"))' '$tmp/pf-jira-unauth.out' >/dev/null && jq -e '.errors[0].message | test(\"gh auth login\")' '$tmp/pf-gh-unauth.out' >/dev/null"
ck "prioritise-facts: a failed read is read-failed and quotes the CLI" \
  sh -c "jq -e '.errors[0].code == \"read-failed\" and (.errors[0].message | test(\"Error in the JQL\"))' '$tmp/pf-jira-search-failed.out' >/dev/null && jq -e '.errors[0].code == \"read-failed\"' '$tmp/pf-gh-failed.out' >/dev/null"
ck "prioritise-facts: a flag against the declared tracker is a mismatch (both ways)" \
  sh -c "[ \"\$(jq -r '.errors[0].code' '$tmp/pf-mismatch.out')\" = tracker-mismatch ] && [ \"\$(jq -r '.errors[0].code' '$tmp/pf-mismatch-github.out')\" = tracker-mismatch ]"
ck "prioritise-facts: a single quote in --jql names double-quoted string literals" \
  jqok '.errors[0].message | test("double quotes")' "$tmp/pf-jql-quote.out"
ck "prioritise-facts: a mismatch reads nothing from the tracker" \
  sh -c "[ ! -s '$tmp/run/pf-mismatch/calls' ] && [ ! -s '$tmp/run/pf-mismatch-github/calls' ]"
ck "prioritise-facts: GitHub reads one more than --limit; more is truncated, exactly the limit is not" \
  sh -c "grep -q -- '--limit 4\$' '$tmp/run/pf-github-limit/calls' && jq -e '.truncated == true and (.items | length) == 3' '$tmp/pf-github-limit.out' >/dev/null && jq -e '.truncated == false and (.items | length) == 3 and .warnings == []' '$tmp/pf-github-limit-exact.out' >/dev/null"
ck "prioritise-facts: no flag and no declaration is no-target" [ "$(jq -r '.errors[0].code' "$tmp/pf-no-target.out")" = no-target ]
ck "prioritise-facts: a declared [repo] project that is not a key is bad-project, and nothing reads with it" \
  sh -c "jq -e '[.errors[].code] == [\"bad-project\"] and .query.jql == null' '$tmp/pf-bad-project.out' >/dev/null && ! grep -q search '$tmp/run/pf-bad-project/calls'"
for c in repo-dotdot bad-key both mixed jql-newline jql-quote project-newline repo-newline limit-bad usage bad-option positional; do
  ck "prioritise-facts: pf-$c is a usage error and reads nothing" \
    sh -c "jq -e '.errors[0].code == \"usage\"' '$tmp/pf-$c.out' >/dev/null && [ ! -s '$tmp/run/pf-$c/calls' ]"
done

# ------------------------------------------------------------------ score.py
# gold FILE GOLDEN: compare FILE with golden/GOLDEN (UPDATE=1 rewrites it)
gold() {
  cases=$((cases + 1))
  if [ "${UPDATE:-0}" = 1 ]; then mkdir -p "$(dirname "$GOLD/$2")"; cp "$1" "$GOLD/$2"; echo "UPDATED $2"; return; fi
  if [ ! -f "$GOLD/$2" ]; then echo "FAIL $2 (no golden; run UPDATE=1 and review the diff)"; fail=1; return; fi
  if diff -u "$GOLD/$2" "$1" > "$tmp/gold.diff"; then echo "PASS $2"; else echo "FAIL $2"; head -40 "$tmp/gold.diff"; fail=1; fi
}
# srun NAME FACTS JUDGEMENT [--check]: render, compare with golden/score-NAME/{scores.md,scores.json}
srun() {
  local name=$1 facts=$2 j=$3 o="$tmp/score/$1" f; shift 3
  STUB_LOG="$tmp/score-calls" python3 "$SC" --facts "$facts" --judgement "$j" --out-dir "$o" "$@" > "$tmp/$name.stdout" 2> "$tmp/$name.err"
  chk $? "score: $name renders"
  for f in scores.md scores.json; do
    [ -f "$o/$f" ] || { echo "FAIL score: $name wrote no $f"; cat "$tmp/$name.err"; fail=1; continue; }
    pd_norm "$o/$f"
    gold "$o/$f" "score-$name/$f"
  done
}
FJ="$tmp/pf-jira-declared.out"; FG="$tmp/pf-github-milestone.out"
srun jira   "$FJ" "$FIXT/rice-jira.json"   --check
srun github "$FG" "$FIXT/rice-github.json" --check
SJ="$tmp/score/jira/scores.json"; SG="$tmp/score/github/scores.json"
ck "score: score descending, an equal score keeps the facts' order (PROJ-10 before PROJ-13, though the judgement lists PROJ-13 first)" \
  jqok '[.ranked[] | .ref] == ["PROJ-11","PROJ-10","PROJ-13","PROJ-12"] and [.ranked[] | .score] == [500,160,160,12.5] and [.ranked[] | .rank] == [1,2,3,4]' "$SJ"
ck "score: GitHub tie (#21 and #18 at 240) keeps the facts' order; reach 0 scores 0" \
  jqok '[.ranked[] | .ref] == ["#21","#18","#15"] and [.ranked[] | .score] == [240,240,0]' "$SG"
ck "score: a skipped item is listed with its reason, never ranked" \
  jqok '.skipped == [{"ref":"PROJ-14","reason":"Waiting on the design review; no reach estimate yet."}]' "$SJ"
M="$tmp/score/jira/scores.md"
ck "score: every input is shown and an assumption is marked" grep -qF '| 4 | [PROJ-12](https://jira.example.com/browse/PROJ-12) | Audit log for exports | 50* | 3 | 50% | 6 | 12.50 | Medium |' "$M"
ck "score: a pipe in a title is escaped" grep -qF 'Share \| link to a report' "$M"
ck "score: a closing keyword in a fact title is rewritten (data, not refused under --check)" \
  sh -c "grep -qF '| PROJ-9 rounding in totals |' '$M' && grep -qF -- '- facts PROJ-11 title: \`Fix PROJ-9\` -> \`PROJ-9\`' '$M'"
ck "score: Jira commands are printed for the human (priority per item, rank order as a read)" \
  sh -c "grep -qxF \"jira set PROJ-11 priority '{\\\"name\\\":\\\"<Priority>\\\"}'\" '$M' && grep -qxF \"jira search 'key in (PROJ-11, PROJ-10, PROJ-13, PROJ-12) ORDER BY Rank ASC' 4\" '$M'"
ck "score: GitHub label and milestone commands are printed for the human" \
  sh -c "grep -qxF \"gh issue edit 21 -R owner/repo --add-label '<priority label>'\" '$tmp/score/github/scores.md' && grep -qxF \"gh issue edit 15 -R owner/repo --milestone '<milestone>'\" '$tmp/score/github/scores.md'"
ck "score: never calls a CLI (the commands are printed, not run)" [ ! -s "$tmp/score-calls" ]

# nok NAME WANT-ERE JUDGEMENT [FACTS] [ARGS...]: score.py must fail with stderr matching WANT-ERE and write nothing
nok() {
  local name=$1 want=$2 j=$3 f=${4:-$FJ} o="$tmp/nok/$1"; shift 3; [ $# -gt 0 ] && shift
  cases=$((cases + 1))
  if python3 "$SC" --facts "$f" --judgement "$j" --out-dir "$o" "$@" > /dev/null 2> "$tmp/nok-$name.err"; then
    echo "FAIL score refuses $name (exit 0)"; fail=1
  elif ! grep -qE -- "$want" "$tmp/nok-$name.err"; then
    echo "FAIL score refuses $name (stderr should match /$want/)"; sed 's/^/  /' "$tmp/nok-$name.err"; fail=1
  elif [ -e "$o" ]; then echo "FAIL score refuses $name (wrote $o)"; fail=1
  else echo "PASS score refuses $name"; fi
}
J="$FIXT/rice-jira.json"
mk() { jq "$1" "$J" > "$tmp/j-$2.json"; printf '%s' "$tmp/j-$2.json"; }
nok model-wsjf       'judgement\.model: "wsjf" is not the configured product\.prioritisation\.model "rice"; score with rice' "$(mk '.model = "wsjf"' wsjf)"
printf '{"product":{"prioritisation":{"model":"wsjf"}}}\n' > "$tmp/cfg-wsjf.json"
HARNESS_CONFIG_JSON="$tmp/cfg-wsjf.json" \
  nok config-wsjf    'product\.prioritisation\.model is "wsjf", not a known model \(rice\).*product-config' "$J"
nok rice-model-2     'judgement\.rice_model: 2 is not one of 1' "$(mk '.rice_model = 2' rm2)"
nok missing-item     'judgement: PROJ-10 neither scored nor skipped' "$(mk 'del(.items[3])' missing)"
nok unknown-ref      'judgement\.items\[4\]\.ref: PROJ-99 is not a backlog item in the facts' "$(mk '.items += [.items[0] | .ref = "PROJ-99"]' unknown)"
nok scored-twice     'judgement\.skipped\[1\]\.ref: PROJ-10 is listed twice \(also in items\)' "$(mk '.skipped += [{"ref":"PROJ-10","reason":"dup"}]' twice)"
nok impact-1.5       'items\[0\] \(PROJ-13\)\.impact: 1\.5 is not on the scale 0\.25, 0\.5, 1, 2, 3' "$(mk '.items[0].impact = 1.5' imp)"
nok impact-string    'items\[0\] \(PROJ-13\)\.impact: "2" is not on the scale' "$(mk '.items[0].impact = "2"' imps)"
nok confidence-0.7   'items\[1\] \(PROJ-11\)\.confidence: 0\.7 is not on the scale 0\.5, 0\.8, 1' "$(mk '.items[1].confidence = 0.7' conf)"
nok confidence-80    'items\[1\] \(PROJ-11\)\.confidence: 80 is not on the scale' "$(mk '.items[1].confidence = 80' conf80)"
nok confidence-bool  'items\[1\] \(PROJ-11\)\.confidence: true is not on the scale' "$(mk '.items[1].confidence = true' confb)"
nok effort-0         'items\[2\] \(PROJ-12\)\.effort: 0 is not a number greater than 0' "$(mk '.items[2].effort = 0' eff0)"
nok effort-negative  'items\[2\] \(PROJ-12\)\.effort: -1 is not a number greater than 0' "$(mk '.items[2].effort = -1' effn)"
nok reach-negative   'items\[3\] \(PROJ-10\)\.reach: -5 is negative' "$(mk '.items[3].reach = -5' rn)"
nok reach-fraction   'judgement\.items\[3\]\.reach: expected an integer, got number' "$(mk '.items[3].reach = 2.5' rf)"
nok reach-bool       'judgement\.items\[3\]\.reach: expected an integer, got boolean' "$(mk '.items[3].reach = true' rb)"
nok rationale-lines  'judgement\.items\[0\]\.rationale: has a line break; write one line' "$(mk '.items[0].rationale = "one\ntwo"' rl)"
nok rationale-long   'items\[0\] \(PROJ-13\)\.rationale: 161 characters; write one line of at most 160' "$(mk '.items[0].rationale = ("x" * 161)' rlong)"
nok rationale-blank  'judgement\.items\[0\]\.rationale: is empty or blank' "$(mk '.items[0].rationale = " "' rblank)"
nok assumed-unknown  'judgement\.items\[2\]\.assumed\[0\]: "users" is not one of "reach", "impact", "confidence", "effort"' "$(mk '.items[2].assumed = ["users"]' au)"
nok priority-key     'judgement\.items\[0\]: unknown key\(s\) priority' "$(mk '.items[0].priority = "High"' prio)"
nok no-period        'judgement: period is missing' "$(mk 'del(.period)' period)"
nok closing-check    'items\[1\]\.rationale: closing keyword .Fixes PROJ-9.; write the bare PROJ-9' "$(mk '.items[1].rationale = "Fixes PROJ-9 for everyone"' close)" "$FJ" --check
printf '{"errors":[{"source":"jira","code":"unauthenticated","message":"jira is not authenticated"}],"items":[]}\n' > "$tmp/err-facts.json"
nok facts-error      'the facts carry an error \(unauthenticated\)' "$J" "$tmp/err-facts.json"
printf '{"repo_owns":true,"items":[],"errors":[]}\n' > "$tmp/owns-facts.json"
nok facts-owned      'owns product/skills/prioritise' "$J" "$tmp/owns-facts.json"
nok facts-not-facts  'facts: items is missing' "$J" "$FIXT/config-jira.json"
jq '.items[0] |= del(.ref)' "$FJ" > "$tmp/f-noref.json"
nok facts-shape      'facts\.items\[0\]: ref is missing' "$J" "$tmp/f-noref.json"
jq '.items[0].ref = "PROJ-10'"'"'; touch /tmp/pwn; echo '"'"'"' "$FJ" > "$tmp/f-badref.json"
nok facts-bad-ref    'facts\.items\[0\]\.ref: .* is not a jira ref \(PROJ-123\)' "$J" "$tmp/f-badref.json"
jq '.items[0].ref = "#21 x"' "$FG" > "$tmp/f-badref-gh.json"
nok facts-bad-ref-gh 'facts\.items\[0\]\.ref: "#21 x" is not a github ref' "$FIXT/rice-github.json" "$tmp/f-badref-gh.json"
jq '.project = "owner/repo; rm x"' "$FG" > "$tmp/f-badrepo.json"
nok facts-bad-repo   'facts\.project: "owner/repo; rm x" is not owner/repo' "$FIXT/rice-github.json" "$tmp/f-badrepo.json"
nok reach-huge       'items\[3\] \(PROJ-10\)\.reach: more than 1000000000000' "$(mk '.items[3].reach = 10000000000000' rh)"
nok effort-tiny      'items\[2\] \(PROJ-12\)\.effort: 0\.001 is below 0\.01' "$(mk '.items[2].effort = 0.001' et)"
sed 's/"effort": 2,/"effort": NaN,/' "$J" > "$tmp/j-nan.json"
nok judgement-nan    'is not JSON: NaN is not a JSON number' "$tmp/j-nan.json"
sed 's/"reach": 1000,/"reach": Infinity,/' "$J" > "$tmp/j-inf.json"
nok judgement-inf    'is not JSON: Infinity is not a JSON number' "$tmp/j-inf.json"
sed 's/"priority": "Medium"/"priority": -Infinity/' "$FJ" > "$tmp/f-inf.json"
nok facts-inf        'facts .* is not JSON: -Infinity is not a JSON number' "$J" "$tmp/f-inf.json"

# without --check a closing keyword in a rationale or skip reason is rewritten (never emitted) and reported
jq '.items[1].rationale = "Fixes PROJ-9 and closes #4; thanks @alice" | .skipped[0].reason = "Resolves owner/repo#7 first" | .period = "quarter, fixes #5"' "$J" > "$tmp/j-rw.json"
python3 "$SC" --facts "$FJ" --judgement "$tmp/j-rw.json" --out-dir "$tmp/rw" > /dev/null 2> "$tmp/rw.err"
chk $? "score: without --check a closing keyword is rewritten, not fatal"
ck "score: the rationale carries bare mentions and @login as code" grep -qF '| PROJ-9 and #4; thanks `@alice` |' "$tmp/rw/scores.md"
ck "score: the skip reason carries the bare mention" grep -qxF -- '- PROJ-14: owner/repo#7 first' "$tmp/rw/scores.md"
ck "score: scores.json carries the rewritten texts (rationale, skip reason, period)" jqok '.ranked[0].rationale == "PROJ-9 and #4; thanks `@alice`" and .skipped[0].reason == "owner/repo#7 first" and .period == "quarter, #5"' "$tmp/rw/scores.json"
ck "score: the period is rewritten in scores.md too" grep -qF 'Reach per quarter, #5;' "$tmp/rw/scores.md"
nok period-check     'period: closing keyword .fixes #5.' "$(mk '.period = "quarter, fixes #5"' pc)" "$FJ" --check

# tracker text (query, priority and milestone names, warnings) is rewritten and reported, never refused
jq '.query.jql = "text ~ \"fixes PROJ-1\" ORDER BY `Rank`" | .items[1].priority = "Fix #9 urgent" | .warnings = ["closes #3 was skipped"]' "$FJ" > "$tmp/f-text.json"
srun tracker-text "$tmp/f-text.json" "$J" --check
ck "score: the query loses its closing keyword and backticks, the priority and warning their keywords" \
  sh -c "grep -qF 'Source: Jira (\`text ~ \"PROJ-1\" ORDER BY Rank\`)' '$tmp/score/tracker-text/scores.md' && grep -qF '| 500.00 | #9 urgent |' '$tmp/score/tracker-text/scores.md' && grep -qxF -- '- #3 was skipped' '$tmp/score/tracker-text/scores.md'"
jq '.query.milestone = "Fix #9 sprint" | .items[0].milestone = "Fix #9 sprint"' "$FG" > "$tmp/f-ms.json"
python3 "$SC" --facts "$tmp/f-ms.json" --judgement "$FIXT/rice-github.json" --out-dir "$tmp/ms" --check > /dev/null 2> "$tmp/ms.err"
chk $? "score: a milestone named with a closing keyword is rewritten under --check, never refused"
ck "score: the milestone cell and the source carry the bare mention" \
  sh -c "grep -qF '(milestone #9 sprint)' '$tmp/ms/scores.md' && grep -qF '| 240.00 | #9 sprint |' '$tmp/ms/scores.md'"
ck "score: each rewrite is listed and reported on stderr" \
  sh -c "[ \"\$(grep -c '^- items\[1\]\.rationale: \`' '$tmp/rw/scores.md')\" = 2 ] && grep -q 'rewritten: skipped\[0\]\.reason' '$tmp/rw.err'"
ck "score: no closing keyword + reference reaches the output" \
  sh -c "! grep -v '^- ' '$tmp/rw/scores.md' | grep -qiE '(close|fix|resolve)[a-z]*:? +(#|owner/|PROJ-)'"

# the inlined blocks match core (sync_inline.py --check runs in the core suite; this is a fast local copy check)
core="$here/../../../../../core/lib"
for b in harness_config shape_check closing_rewrite; do
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  [ -n "$(blk "$SC")" ] && cmp -s <(blk "$SC") <(blk "$core/$b.py")
  chk $? "score: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done
for b in hn_timeout hcfg hrepo; do
  case $b in hn_timeout) src="$core/compat.sh" ;; hcfg) src="$core/harness_config.sh" ;; hrepo) src="$core/harness_repo.sh" ;; esac
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  [ -n "$(blk "$PF")" ] && cmp -s <(blk "$PF") <(blk "$src")
  chk $? "prioritise-facts: the inlined $b block matches bundles/core/lib"
done

pd_finish prioritise
