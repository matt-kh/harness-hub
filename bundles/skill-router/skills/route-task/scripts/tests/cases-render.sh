# shellcheck shell=bash disable=SC2016,SC2319,SC2154,SC2034  # vars from run.sh (cases, fail are read there); literal backticks in patterns
# render-route.py cases, sourced by run.sh (helpers: ok; vars: here, tmp, S, SYSPATH).
# Facts fixtures are route-facts.sh output copied from the facts-* goldens (fixtures/facts-*.json);
# routes are fixtures/routes/*.json, refusal variants are made with jq into the sandbox. Goldens are
# golden/render-NAME/{route.md,route.json}. Invariants: every refusal exits 1 with a `route:` line
# and writes nothing, output is byte-stable, the renderer never calls a CLI (the stub log stays
# empty), the inlined core blocks are byte-identical to bundles/core/lib.
R="$S/render-route.py"
RF="$here/fixtures"
RR="$here/fixtures/routes"
RCALLS="$tmp/render-calls"
: > "$RCALLS"
# render ARGS...: the renderer with the stub harness first on PATH, logging to RCALLS
render() { STUB_LOG="$RCALLS" PATH="$here/stub-hub/bin:$SYSPATH" python3 "$R" "$@"; }

# rgold NAME DIR: compare DIR/{route.md,route.json} with golden/render-NAME/ (UPDATE=1 rewrites them)
rgold() {
  local name=$1 dir=$2 f
  for f in route.md route.json; do
    cases=$((cases + 1))
    if [ ! -f "$dir/$f" ]; then echo "FAIL render-$name/$f (not written)"; fail=1; continue; fi
    if [ "${UPDATE:-0}" = 1 ]; then mkdir -p "$here/golden/render-$name"; cp "$dir/$f" "$here/golden/render-$name/$f"
      echo "UPDATED render-$name/$f"; continue; fi
    if diff -u "$here/golden/render-$name/$f" "$dir/$f" > "$tmp/rgold.diff"; then echo "PASS render-$name/$f"
    else echo "FAIL render-$name/$f"; head -40 "$tmp/rgold.diff"; fail=1; fi
  done
}
# rrun NAME FACTS ROUTE [ARGS...]: render with --check into the sandbox and compare with the goldens
rrun() {
  local name=$1 facts=$2 route=$3 o="$tmp/render/$1"; shift 3
  render --facts "$facts" --route "$route" --out-dir "$o" --check "$@" > "$tmp/render-$name.out" 2> "$tmp/render-$name.err"
  ok $? "render: $name renders"
  rgold "$name" "$o"
}
# rnok NAME WANT-ERE ROUTE [FACTS] [ARGS...]: the renderer exits 1, stderr matches WANT-ERE, nothing is written
rnok() {
  local name=$1 want=$2 route=$3 facts=${4:-$RF/facts-plain.json} o="$tmp/rnok/$1" rc; shift 3; [ $# -gt 0 ] && shift
  cases=$((cases + 1))
  render --facts "$facts" --route "$route" --out-dir "$o" "$@" > /dev/null 2> "$tmp/rnok-$name.err"; rc=$?
  if [ "$rc" != 1 ]; then echo "FAIL render refuses $name (exit $rc)"; sed 's/^/  /' "$tmp/rnok-$name.err"; fail=1
  elif ! grep -qE -- "$want" "$tmp/rnok-$name.err"; then
    echo "FAIL render refuses $name (stderr should match /$want/)"; sed 's/^/  /' "$tmp/rnok-$name.err"; fail=1
  elif grep -qv '^route: ' "$tmp/rnok-$name.err"; then echo "FAIL render refuses $name (a line without route:)"; fail=1
  elif [ -e "$o" ]; then echo "FAIL render refuses $name (wrote $o)"; fail=1
  else echo "PASS render refuses $name"; fi
}
K="$RR/known-path.json"
# rmk JQ NAME [FILE]: a variant of FILE (default the known-path route) in the sandbox; prints its path
rmk() { jq "$1" "${3:-$K}" > "$tmp/rv-$2.json"; printf '%s' "$tmp/rv-$2.json"; }

# ------------------------------------------------------------------ renders
rrun known-path        "$RF/facts-plain.json"     "$K"
rrun vague-strategy    "$RF/facts-strategy.json"  "$RR/vague.json"
rrun vague-no-strategy "$RF/facts-plain.json"     "$RR/vague.json"
rrun session           "$RF/facts-plain.json"     "$RR/session.json"
rrun duplicate         "$RF/facts-plain.json"     "$RR/duplicate.json"
rrun gaps-questions    "$RF/facts-plain.json"     "$RR/gaps-questions.json"
rrun collision         "$RF/facts-collision.json" "$RR/collision.json"
rrun unknown-active    "$RF/facts-no-config.json" "$RR/unknown-active.json"
D="$tmp/render"
grep -qF 'Recommended: run `/map-strategy` first' "$D/vague-strategy/route.md"
ok $? "render: strategy enabled names /map-strategy to run"
grep -qF '`/map-strategy` ships in the `strategy` bundle, which is not enabled' "$D/vague-no-strategy/route.md"
ok $? "render: strategy not enabled names the strategy bundle"
grep -qF '| `/example-plugin:status-note` (session, unverified) |' "$D/session/route.md" && grep -qF 'is a session skill, unverified' "$D/session/route.md"
ok $? "render: a session skill is shown as unverified, with a note"
grep -qF 'again: a second ticket, worked after the first is in review' "$D/duplicate/route.md"
ok $? "render: a repeated skill carries its repeat_reason"
grep -qF -- '- `work-ticket` collides with the repository'"'"'s .claude/skills/work-ticket: the hub'"'"'s personal skill shadows' "$D/collision/route.md"
ok $? "render: a user-wins collision is a Notes line, not a refusal"
grep -qF 'Whether the `ticket-workflow` bundle is enabled is unknown' "$D/unknown-active/route.md"
ok $? "render: unknown activity (null) is a Notes line, not a refusal"
jq -e '[.chain[] | .input_from] == ["route","route","previous step","previous step"] and .chain[2].input == .chain[1].hands_off and .chain[3].input == .chain[2].hands_off and .chain[2].id == "core/agents/Plan"' "$D/known-path/route.json" > /dev/null
ok $? "render: a missing input is the previous step's output; ids are resolved from the facts"
jq -e '.chain[0].input == "the goal" and .chain[0].input_from == "goal"' "$D/gaps-questions/route.json" > /dev/null
ok $? "render: a first step without input takes the goal"
render --facts "$RF/facts-plain.json" --route "$K" --out-dir "$tmp/render/known-path-2" --check > /dev/null 2>&1
cmp -s "$D/known-path/route.md" "$tmp/render/known-path-2/route.md" && cmp -s "$D/known-path/route.json" "$tmp/render/known-path-2/route.json"
ok $? "render: the output is byte-stable across two runs"

# ------------------------------------------------------------------ refusals (exit 1, nothing written)
# 1 route_model
rnok model-2          'route\.route_model: 2 is not one of 1' "$(rmk '.route_model = 2' m2)"
rnok model-string     'route\.route_model: "1" is not one of 1' "$(rmk '.route_model = "1"' ms)"
rnok model-missing    'route\.route_model: missing is not one of 1' "$(rmk 'del(.route_model)' mm)"
# 2 shape
rnok shape-not-object 'route: expected an object, got list' "$(rmk '[.]' arr)"
rnok shape-unknown    'route\.chain\[0\]: unknown key\(s\) owner' "$(rmk '.chain[0].owner = "me"' uk)"
rnok shape-clarity    'route\.clarity\.path: "clear" is not one of "known", "vague", "unknown"' "$(rmk '.clarity.path = "clear"' cl)"
rnok shape-confidence 'route\.chain\[1\]\.confidence: "certain" is not one of "high", "medium", "low"' "$(rmk '.chain[1].confidence = "certain"' cf)"
rnok shape-multiline  'route\.chain\[0\]\.why: has a line break; write one line' "$(rmk '.chain[0].why = "one\ntwo"' ml)"
rnok shape-questions  'route\.questions: 4 questions; ask at most 3' "$(rmk '.questions = ["a?","b?","c?","d?"]' q4)"
rnok shape-empty      'route\.chain: empty, with no gaps and no strategy recommendation' "$(rmk '.chain = []' empty)"
rnok shape-source     'route\.chain\[0\]\.source: "plugin" is not one of "hub", "repo", "provider", "session"' "$(rmk '.chain[0].source = "plugin"' src)"
rnok shape-slash      'route\.chain\[0\]\.skill: "/create-ticket" is not a skill name' "$(rmk '.chain[0].skill = "/create-ticket"' slash)"
rnok shape-why        'route\.strategy: why is missing' "$(rmk '.strategy = {"recommend": true}' sw)"
# 3 unknown skill
rnok unknown-hub      'route\.chain\[0\] \(deploy-app\): deploy-app is not a hub skill or agent in the facts; .*cite it with source session only if this session lists it' "$(rmk '.chain[0].skill = "deploy-app"' uh)"
rnok unknown-repo     'route\.chain\[0\] \(deploy-app\): deploy-app is not a skill of the repository .*cite it with source session only if this session lists it' "$(rmk '.chain[0] += {"skill": "deploy-app", "source": "repo"}' ur)"
rnok unknown-provider 'route\.chain\[0\] \(summarise\): summarise is not in the provider skills directory .*cite it with source session only if this session lists it' "$(rmk '.chain[0] += {"skill": "summarise", "source": "provider"}' up)"
jq '.agents += [.agents[0] | .id = "lessons/agents/retro" | .name = "retro" | .bundle = "lessons"]' "$RF/facts-plain.json" > "$tmp/facts-ambiguous.json"
rnok ambiguous-hub    'route\.chain\[0\] \(retro\): retro names 2 hub entries \(lessons/skills/retro, lessons/agents/retro\); cite the catalog id' "$(rmk '.chain[0].skill = "retro"' amb)" "$tmp/facts-ambiguous.json"
# 4 inactive bundle
rnok inactive-skill   'route\.chain\[0\] \(jira\): the jira bundle is not enabled, so jira is not installed; enable the jira bundle .* or move the step to gaps' "$(rmk '.chain[0].skill = "jira"' ij)"
rnok inactive-agent   'route\.chain\[2\] \(k8s/agents/k8s-triage\): the k8s bundle is not enabled' "$(rmk '.chain[2].skill = "k8s/agents/k8s-triage"' ik)"
# 5 source session for a known name
rnok session-hub      'route\.chain\[0\] \(work-ticket\): the facts know work-ticket \(hub\); drop source session and cite it with source hub' "$(rmk '.chain[0] += {"skill": "work-ticket", "source": "session"}' sh)"
rnok session-provider 'the facts know prioritise \(hub, provider\); drop source session' "$(rmk '.chain[0] += {"skill": "prioritise", "source": "session"}' sp)"
# 6 the same skill twice without repeat_reason
rnok duplicate        'route\.chain\[0\] and route\.chain\[2\]: steps 1 and 3 are both work-ticket; give the later step a repeat_reason' "$(rmk 'del(.chain[2].repeat_reason)' dup "$RR/duplicate.json")"
rnok duplicate-id     'route\.chain\[1\] and route\.chain\[3\]: steps 2 and 4 are both work-ticket' "$(rmk '.chain[3].skill = "work-ticket"' dupid)"
# 7 the repository owns or replaces the hub skill
jq '(.skills[] | select(.name == "work-ticket")).repo_owned = true' "$RF/facts-plain.json" > "$tmp/facts-repo-owned.json"
rnok repo-owned       'route\.chain\[1\] .*the repository owns ticket-workflow/skills/work-ticket \(it yields\); route to the repository.s own skill \(source repo\) or list a gap' "$K" "$tmp/facts-repo-owned.json"
jq '(.agents[] | select(.name == "Plan")).repo_owned = true' "$RF/facts-plain.json" > "$tmp/facts-agent-owned.json"
rnok repo-owned-agent 'route\.chain\[2\] .*the repository owns core/agents/Plan \(it yields\)' "$K" "$tmp/facts-agent-owned.json"
jq '.repo.collisions += [{"kind": "skill", "name": "work-ticket", "hub": "ticket-workflow/skills/work-ticket", "repo": ".claude/skills/work-ticket", "effect": "the repository'"'"'s skill replaces the hub'"'"'s (claude resolves by name, project wins)"}]' "$RF/facts-collision.json" > "$tmp/facts-project-wins.json"
rnok project-wins     'route\.chain\[0\] \(work-ticket\): the repository.s \.claude/skills/work-ticket replaces the hub.s ticket-workflow/skills/work-ticket \(project wins\); route to the repository.s own skill \(source repo\) or list a gap' "$RR/collision.json" "$tmp/facts-project-wins.json"
# 8 the repository owns route-task
rnok repo-owns        'the repository owns skill-router/skills/route-task \(facts\.repo_owns\): the skill yields' "$K" "$RF/facts-owns-id.json"
# 9 a closing keyword in the model's text under --check
rnok closing-why      'route: chain\[0\]\.why: closing keyword .Fixes PROJ-123.; write the bare PROJ-123' "$(rmk '.chain[0].why = "Fixes PROJ-123 in the totals"' cw)" "$RF/facts-plain.json" --check
rnok closing-gap      'route: gaps\[0\]\.suggestion: closing keyword .closes #12.; write the bare #12' "$(rmk '.gaps[0].suggestion = "closes #12 once done"' cg "$RR/vague.json")" "$RF/facts-plain.json" --check
# 10 a vague or unknown path without a strategy recommendation
rnok path-vague       'route\.strategy\.recommend: clarity\.path is vague; recommend /map-strategy' "$(rmk '.clarity.path = "vague"' pv)"
rnok path-unknown     'route\.strategy\.recommend: clarity\.path is unknown; recommend /map-strategy' "$(rmk '.clarity.path = "unknown" | del(.strategy)' pu)"
# 11 facts that are not route_facts 1, carry an error, or hold NaN / Infinity
jq '.route_facts = 2' "$RF/facts-plain.json" > "$tmp/facts-rf2.json"
rnok facts-version    'the facts .*facts-rf2\.json: route_facts 2 is not one of 1; re-run route-facts\.sh' "$K" "$tmp/facts-rf2.json"
rnok facts-not-facts  'the facts .*routes/known-path\.json: route_facts null is not one of 1' "$K" "$K"
rnok facts-errors     'the facts .*facts-catalog-fail\.json carry an error \(catalog-skill, rc-3\)' "$K" "$RF/facts-catalog-fail.json"
jq '.skills = null' "$RF/facts-plain.json" > "$tmp/facts-null-skills.json"
rnok facts-null       'facts\.skills is null without an error; re-run route-facts\.sh' "$K" "$tmp/facts-null-skills.json"
jq '.skills[0].active = "yes"' "$RF/facts-plain.json" > "$tmp/facts-active-str.json"
rnok facts-active     'facts\.skills\[0\]\.active is neither true, false nor null' "$K" "$tmp/facts-active-str.json"
sed 's/"route_facts": 1,/"route_facts": NaN,/' "$RF/facts-plain.json" > "$tmp/facts-nan.json"
rnok facts-nan        'the facts .*facts-nan\.json is not JSON: NaN is not a JSON number' "$K" "$tmp/facts-nan.json"
sed 's/"route_facts": 1,/"route_facts": -Infinity,/' "$RF/facts-plain.json" > "$tmp/facts-inf.json"
rnok facts-inf        'the facts .*facts-inf\.json is not JSON: -Infinity is not a JSON number' "$K" "$tmp/facts-inf.json"
sed 's/"route_model": 1,/"route_model": NaN,/' "$K" > "$tmp/route-nan.json"
rnok route-nan        'the route .*route-nan\.json is not JSON: NaN is not a JSON number' "$tmp/route-nan.json"
sed 's/"route_model": 1,/"route_model": Infinity,/' "$K" > "$tmp/route-inf.json"
rnok route-inf        'the route .*route-inf\.json is not JSON: Infinity is not a JSON number' "$tmp/route-inf.json"
rnok route-missing    'cannot read the route .*nowhere\.json' "$tmp/nowhere.json"

# ------------------------------------------------------------------ closing keywords
# without --check a closing keyword in the model's text is rewritten (never emitted) and reported
RW=$(rmk '.goal = "Fix the totals; resolves #9" | .chain[0].why = "Fixes PROJ-123 in the totals, thanks @alice" | .chain[1].input = "Closes owner/repo#7"' rw)
render --facts "$RF/facts-plain.json" --route "$RW" --out-dir "$tmp/render/rw" > /dev/null 2> "$tmp/render-rw.err"
ok $? "render: without --check a closing keyword in the route is rewritten, not fatal"
rgold rewrite "$tmp/render/rw"
grep -qF '| PROJ-123 in the totals, thanks `@alice` |' "$tmp/render/rw/route.md" && grep -qF '# Route: Fix the totals; #9' "$tmp/render/rw/route.md"
ok $? "render: the route text carries bare mentions and @login as code"
[ "$(grep -c '^route: rewritten: ' "$tmp/render-rw.err")" = 3 ] && grep -qF "route: rewritten: chain[1].input: closing keyword 'Closes owner/repo#7' -> owner/repo#7" "$tmp/render-rw.err"
ok $? "render: each rewrite is reported on stderr"
jq -e '.chain[0].why == "PROJ-123 in the totals, thanks `@alice`" and .chain[1].input == "owner/repo#7" and .goal == "Fix the totals; #9"' "$tmp/render/rw/route.json" > /dev/null
ok $? "render: route.json carries the rewritten texts"
# facts text (warnings, collision effects) is rewritten under --check too, never refused
jq '.warnings = ["lessons list failed; closes #12 was skipped"] | .repo.collisions[0].effect = "fixes PROJ-123: user level wins"' "$RF/facts-collision.json" > "$tmp/facts-closing.json"
render --facts "$tmp/facts-closing.json" --route "$RR/collision.json" --out-dir "$tmp/render/facts-text" --check > /dev/null 2> "$tmp/render-facts-text.err"
ok $? "render: a closing keyword in facts text is rewritten under --check, never refused"
rgold facts-text "$tmp/render/facts-text"
grep -qxF -- '- From the facts: lessons list failed; #12 was skipped' "$tmp/render/facts-text/route.md" && grep -qF 'work-ticket: PROJ-123: user level wins.' "$tmp/render/facts-text/route.md"
ok $? "render: the facts' warning and collision effect carry the bare mention"
for f in "$tmp/render/rw/route.md" "$tmp/render/facts-text/route.md"; do
  ! grep -v '^- Closing keyword rewritten in ' "$f" | grep -qiE '(close|fix|resolve)[a-z]*:? +(#|owner/|PROJ-)'
  ok $? "render: no closing keyword + reference reaches $(basename "$(dirname "$f")")/route.md"
done

# ------------------------------------------------------------------ table cells and the out dir
# a backslash before a pipe must not end the cell: every chain row keeps the header's column count
rrun_bs="$tmp/render/backslash-pipe"
render --facts "$RF/facts-plain.json" --route "$(rmk '.chain[0].why = "x \\| y" | .chain[0].hands_off = "a \\\\| b"' bs)" --out-dir "$rrun_bs" --check > /dev/null 2>&1
ok $? "render: a route with backslash-pipe text renders"
python3 - "$rrun_bs/route.md" <<'PY'
import re, sys
rows = [l for l in open(sys.argv[1]) if l.startswith("|")]
cols = lambda l: len(re.findall(r"(?<!\\)(?:\\\\)*\|", l))
sys.exit(0 if rows and len({cols(r) for r in rows}) == 1 else 1)
PY
ok $? "render: backslash-pipe text cannot add a table column"
cases=$((cases + 1))
nt="/nonexistent-route-task-probe/out"   # never under the temp directory, wherever the checkout sits
render --facts "$RF/facts-plain.json" --route "$K" --out-dir "$nt" > /dev/null 2> "$tmp/outdir.err"; rc=$?
if [ "$rc" = 2 ] && [ ! -e "$nt" ] && grep -q '^route: --out-dir .* is not under the system temp directory' "$tmp/outdir.err"; then
  echo "PASS render refuses an --out-dir outside the system temp directory"
else echo "FAIL render refuses an --out-dir outside the system temp directory (exit $rc)"; fail=1; fi

# the facts fixtures are the JSON of the facts goldens: a change to route-facts.sh output must reach them
for fx in "$RF"/facts-*.json; do
  g="$here/golden/$(basename "$fx" .json).txt"
  [ -f "$g" ] && cmp -s <(jq -S . "$fx") <(sed -n '/^{/,/^}/p' "$g" | jq -S .)
  ok $? "render: fixture $(basename "$fx") matches golden/$(basename "$g") (copy the golden's JSON after UPDATE=1)"
done

# ------------------------------------------------------------------ invariants
[ ! -s "$RCALLS" ]; ok $? "render: never calls the harness CLI (the stub log is empty)"
core="$here/../../../../../core/lib"
for b in shape_check closing_rewrite; do
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  [ -n "$(blk "$R")" ] && cmp -s <(blk "$R") <(blk "$core/$b.py")
  ok $? "render: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done
PYTHONDONTWRITEBYTECODE=1 python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "$R"
ok $? "render: render-route.py parses"
[ -x "$R" ]; ok $? "render: render-route.py is executable"
