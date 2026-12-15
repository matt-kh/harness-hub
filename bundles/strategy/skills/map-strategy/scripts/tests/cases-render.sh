# shellcheck shell=bash disable=SC2016,SC2319,SC2154,SC2034  # vars from run.sh (cases, fail are read there); literal backticks in patterns
# render-strategy.py cases, sourced by run.sh (helpers: ok; vars: here, tmp, S).
# The facts fixture fixtures/render/facts.json follows the strategy_facts 1 contract by hand (the
# renderer reads only config.max_options and next_skills); the maps are fixtures/render/*.json and
# refusal variants are made with jq into the sandbox. Goldens are golden/render-NAME/{strategy.json,
# strategy.md}. Invariants: every refusal exits 1 with `strategy:` lines and writes nothing, a path
# outside its confinement exits 2 and writes nothing, the output is byte-stable and a fixed point,
# no date without --date, the renderer runs no command (PATH is empty), the inlined core blocks are
# byte-identical to bundles/core/lib.
SR="$S/render-strategy.py"
SF="$here/fixtures/render"
SFACTS="$SF/facts.json"
SMIN="$SF/minimal.json"
SFULL="$SF/full.json"
SREV="$SF/revision.json"
SPY=$(command -v python3)
mkdir -p "$tmp/nopath"
# srender ARGS...: the renderer with an empty PATH, so any command it tried to run would fail
srender() { PATH="$tmp/nopath" "$SPY" "$SR" "$@"; }

# sgold NAME DIR: compare DIR/{strategy.json,strategy.md} with golden/render-NAME/ (UPDATE=1 rewrites them)
sgold() {
  local name=$1 dir=$2 f
  for f in strategy.json strategy.md; do
    cases=$((cases + 1))
    if [ ! -f "$dir/$f" ]; then echo "FAIL render-$name/$f (not written)"; fail=1; continue; fi
    if [ "${UPDATE:-0}" = 1 ]; then mkdir -p "$here/golden/render-$name"; cp "$dir/$f" "$here/golden/render-$name/$f"
      echo "UPDATED render-$name/$f"; continue; fi
    if diff -u "$here/golden/render-$name/$f" "$dir/$f" > "$tmp/sgold.diff"; then echo "PASS render-$name/$f"
    else echo "FAIL render-$name/$f"; head -40 "$tmp/sgold.diff"; fail=1; fi
  done
}
# srun NAME MODEL [ARGS...]: render with --check into the sandbox and compare with the goldens
srun() {
  local name=$1 model=$2 o="$tmp/srender/$1"; shift 2
  srender --facts "$SFACTS" --model "$model" --out-dir "$o" --check "$@" > "$tmp/srender-$name.out" 2> "$tmp/srender-$name.err"
  ok $? "render: $name renders"
  sgold "$name" "$o"
}
# snok NAME WANT-ERE MODEL [FACTS] [ARGS...]: exit 1, stderr matches WANT-ERE, every line is `strategy:`, nothing written
snok() {
  local name=$1 want=$2 model=$3 facts=${4:-$SFACTS} o="$tmp/snok/$1" rc; shift 3; [ $# -gt 0 ] && shift
  cases=$((cases + 1))
  srender --facts "$facts" --model "$model" --out-dir "$o" "$@" > /dev/null 2> "$tmp/snok-$name.err"; rc=$?
  if [ "$rc" != 1 ]; then echo "FAIL render refuses $name (exit $rc)"; sed 's/^/  /' "$tmp/snok-$name.err"; fail=1
  elif ! grep -qE -- "$want" "$tmp/snok-$name.err"; then
    echo "FAIL render refuses $name (stderr should match /$want/)"; sed 's/^/  /' "$tmp/snok-$name.err"; fail=1
  elif grep -qv '^strategy: ' "$tmp/snok-$name.err"; then echo "FAIL render refuses $name (a line without strategy:)"; fail=1
  elif [ -e "$o" ]; then echo "FAIL render refuses $name (wrote $o)"; fail=1
  else echo "PASS render refuses $name"; fi
}
# susage NAME WANT-ERE NOT-WRITTEN ARGS...: exit 2, stderr matches WANT-ERE, NOT-WRITTEN does not exist afterwards
susage() {
  local name=$1 want=$2 nw=$3 rc; shift 3
  cases=$((cases + 1))
  srender "$@" > /dev/null 2> "$tmp/susage-$name.err"; rc=$?
  if [ "$rc" = 2 ] && grep -qE -- "$want" "$tmp/susage-$name.err" && { [ -z "$nw" ] || [ ! -e "$nw" ]; }; then
    echo "PASS render refuses $name (exit 2)"
  else echo "FAIL render refuses $name (exit $rc)"; sed 's/^/  /' "$tmp/susage-$name.err"; fail=1; fi
}
# smk JQ NAME [FILE]: a variant of FILE (default the minimal map) in the sandbox; prints its path
smk() { jq "$1" "${3:-$SMIN}" > "$tmp/sv-$2.json"; printf '%s' "$tmp/sv-$2.json"; }
# sfx JQ NAME: a variant of the facts fixture; prints its path
sfx() { jq "$1" "$SFACTS" > "$tmp/sf-$2.json"; printf '%s' "$tmp/sf-$2.json"; }

# ------------------------------------------------------------------ renders
srun minimal  "$SMIN"
srun full     "$SFULL"
srun revision "$SREV"
srun dated    "$SMIN" --date 2026-01-31
D="$tmp/srender"
grep -qF '| **O1 Template plus bootstrap (recommended)** |' "$D/full/strategy.md" && grep -qF 'Recommended: O1 Template plus bootstrap.' "$D/full/strategy.md"
ok $? "render: the recommended option is marked"
grep -qF '| S1 Spike: interview two new teams | notes on what a first service needs | manual |' "$D/full/strategy.md" \
  && grep -qF '| S2 Write the PRD | a PRD for the template and the opt-in file | `/write-prd` |' "$D/full/strategy.md" \
  && ! sed -n '/^## Hand-off/,$p' "$D/full/strategy.md" | grep -qF '/plan-epic' \
  && grep -qF 'These commands are printed, not run' "$D/full/strategy.md"
ok $? "render: the Hand-off table lists the now-horizon steps only, as /name or manual, printed not run"
jq -e '.phases[1].steps[2].horizon == "later" and .phases[1].steps[0].horizon == "next" and .phases[0].steps[0].depends_on == [] and .phases[1].steps[1].covers == ["SC1","SC3"] and .assumptions[2].test == null and .risks == [] | not' "$D/full/strategy.json" > /dev/null \
  && jq -e '.phases[0].steps[0].covers == [] and .assumptions == [] and .questions == []' "$D/minimal/strategy.json" > /dev/null
ok $? "render: defaults are filled (horizon from the phase, missing lists []), id lists sorted"
grep -qF '| SC1 | A team deploys its first service without a ticket |' "$D/full/strategy.md" && grep -qE '^\| SC1 \|.*\| S4, S5 \|$' "$D/full/strategy.md"
ok $? "render: each success criterion lists the steps that cover it"
grep -qF '## Decisions for the human' "$D/full/strategy.md" && grep -qF '| D2 | Who owns the template after the pilot? | - | human |' "$D/full/strategy.md"
ok $? "render: decisions are owned by the human"
grep -qF 'Thanks to `@alice`' "$D/full/strategy.md"
ok $? "render: an @mention is written as code"
srender --facts "$SFACTS" --model "$SFULL" --out-dir "$tmp/srender/full-2" --check > /dev/null 2>&1
cmp -s "$D/full/strategy.md" "$tmp/srender/full-2/strategy.md" && cmp -s "$D/full/strategy.json" "$tmp/srender/full-2/strategy.json"
ok $? "render: two runs give identical bytes"
for m in minimal full revision; do
  srender --facts "$SFACTS" --model "$D/$m/strategy.json" --out-dir "$tmp/srender/$m-again" --check > /dev/null 2>&1 \
    && cmp -s "$D/$m/strategy.json" "$tmp/srender/$m-again/strategy.json" && cmp -s "$D/$m/strategy.md" "$tmp/srender/$m-again/strategy.md"
  ok $? "render: the normalised $m strategy.json is a valid map and renders to the same bytes"
done
! grep -qE '[0-9]{4}-[0-9]{2}-[0-9]{2}|Drafted|[0-9]{2}:[0-9]{2}' "$D/minimal/strategy.md" "$D/minimal/strategy.json" "$D/full/strategy.md" "$D/full/strategy.json"
ok $? "render: no date or timestamp without --date"
grep -qxF 'Drafted 2026-01-31.' "$D/dated/strategy.md" && cmp -s "$D/dated/strategy.json" "$D/minimal/strategy.json" \
  && [ "$(diff "$D/minimal/strategy.md" "$D/dated/strategy.md" | grep -c '^[<>]')" = 1 ]
ok $? "render: --date adds only the Drafted line to strategy.md"
srender --facts "$SFACTS" --model "$SFULL" --check > "$tmp/scheck.out" 2>&1
[ $? = 0 ] && grep -qF 'strategy: self-serve-onboarding passes the checks (nothing written)' "$tmp/scheck.out"
ok $? "render: --check alone validates and writes nothing"
srender --facts "$(sfx '.config.max_options = 4' mo4)" --model "$(smk '.options += [.options[1] | .id = "O3"] | .options += [.options[1] | .id = "O4"]' four)" --check > /dev/null 2>&1
ok $? "render: four options pass when strategy.max_options is 4"
srender --facts "$SFACTS" --model "$(smk '.assumptions = [{"id": "A1", "text": "Finance reads CSV", "confidence": "low", "test": null}]' unrelied)" --check > /dev/null 2>&1
ok $? "render: a low-confidence assumption no step relies on needs no test step"

# ------------------------------------------------------------------ refusals (exit 1, nothing written)
# version
snok schema-wrong     'map\.schema: "strategy" is not "strategy_model"' "$(smk '.schema = "strategy"' sch)"
snok schema-missing   'map\.schema: missing is not "strategy_model"' "$(smk 'del(.schema)' schm)"
snok version-2        'map\.version: 2 is not 1; write "schema": "strategy_model", "version": 1' "$(smk '.version = 2' v2)"
snok version-string   'map\.version: "1" is not 1' "$(smk '.version = "1"' vs)"
snok not-object       'map: expected an object, got list' "$(smk '[.]' arr)"
# renderer-owned keys
snok layout           'map\.layout: is written by the renderer, never by the planner; drop the key' "$(smk '.layout = {"nodes": []}' lay)"
# rule 78: Priority / Rank / due keys at any depth, dates in text
snok priority-deep    'map\.phases\[0\]\.steps\[1\]\.priority: a priority key is a human decision \(rule 78-strategy' "$(smk '.phases[0].steps[1].priority = "high"' pri)"
snok rank-top         'map\.Rank: a Rank key is a human decision' "$(smk '.Rank = 1' rank)"
snok due-date         'map\.options\[0\]\.due_date: a due_date key is a human decision' "$(smk '.options[0].due_date = "soon"' due)"
snok deadline         'map\.end_state\.Deadline: a Deadline key is a human decision' "$(smk '.end_state.Deadline = "soon"' dl)"
snok date-iso         'map\.goal: "2027-03-31" is a calendar date \(rule 78-strategy.*write a horizon' "$(smk '.goal = "Export invoices by 2027-03-31"' diso)"
snok date-quarter     'map\.phases\[0\]\.steps\[0\]\.title: "Q3 2027" is a calendar date' "$(smk '.phases[0].steps[0].title = "Ticket it in Q3 2027"' dq)"
snok date-month       'map\.constraints\[0\]: "March 2027" is a calendar date' "$(smk '.constraints = ["Live before March 2027"]' dm)"
snok date-numeric     'map\.current_state: "15/01/2027" is a calendar date' "$(smk '.current_state = "Manual since 15/01/2027."' dn)"
snok date-day-month   'map\.questions\[0\]: "1st June" is a calendar date' "$(smk '.questions = ["Ready by the 1st June?"]' ddm)"
# shape
snok shape-unknown    'map\.phases\[0\]\.steps\[0\]: unknown key\(s\) owner' "$(smk '.phases[0].steps[0].owner = "me"' uk)"
snok shape-horizon    'map\.phases\[0\]\.horizon: "soon" is not one of "now", "next", "later"' "$(smk '.phases[0].horizon = "soon"' hz)"
snok shape-effort     'map\.options\[0\]\.effort: "XXL" is not one of "S", "M", "L", "XL"' "$(smk '.options[0].effort = "XXL"' eff)"
snok shape-confidence 'map\.assumptions\[0\]\.confidence: "unsure" is not one of "low", "medium", "high"' "$(smk '.assumptions = [{"id": "A1", "text": "x", "confidence": "unsure"}]' conf)"
snok shape-owner      'map\.decisions\[0\]\.owner: "agent" is not one of "human"' "$(smk '.decisions = [{"id": "D1", "question": "Which?", "owner": "agent", "options": []}]' own)"
snok shape-missing    'map\.phases\[0\]\.steps\[0\]: rationale is missing' "$(smk 'del(.phases[0].steps[0].rationale)' mis)"
snok shape-multiline  'map\.goal: has a line break; write one line' "$(smk '.goal = "one\ntwo"' ml)"
snok shape-questions  'map\.questions: 6 questions; ask at most 5' "$(smk '.questions = ["a?","b?","c?","d?","e?","f?"]' q6)"
snok shape-slug       'map\.slug: "Invoice_Export" is not a slug' "$(smk '.slug = "Invoice_Export"' slug)"
snok shape-criteria   'map\.end_state\.success_criteria: empty; write at least one measurable criterion' "$(smk '.end_state.success_criteria = [] | .phases[0].steps[1].covers = []' nocrit)"
snok shape-exit       'map\.phases\[0\]\.steps\[0\]\.exit_criteria: empty' "$(smk '.phases[0].steps[0].exit_criteria = []' noexit)"
snok shape-test       'map\.assumptions\[0\]\.test: expected a step id or null, got number' "$(smk '.assumptions = [{"id": "A1", "text": "x", "confidence": "high", "test": 1}]' tnum)"
# duplicate ids
snok dup-id           'map\.phases\[0\]\.steps\[1\]\.id: duplicate id "SC1" \(also map\.end_state\.success_criteria\[0\]\.id\)' "$(smk '.phases[0].steps[1].id = "SC1"' dup)"
snok dup-in-list      'map\.phases\[0\]\.steps\[1\]\.depends_on\[1\]: duplicate id "S1" in the list' "$(smk '.phases[0].steps[1].depends_on = ["S1","S1"]' dupl)"
snok bad-id           'map\.options\[1\]\.id: "2 nd" is not an id' "$(smk '.options[1].id = "2 nd"' badid)"
# dependencies
snok dep-unknown      'map\.phases\[0\]\.steps\[1\]\.depends_on\[0\]: "S9" is not a step id; depend on one of S1, S2' "$(smk '.phases[0].steps[1].depends_on = ["S9"]' depu)"
snok dep-self         'map\.phases\[0\]\.steps\[1\]\.depends_on\[0\]: step S2 depends on itself' "$(smk '.phases[0].steps[1].depends_on = ["S2"]' self)"
snok dep-cycle        'map\.phases: the dependencies form a cycle \(S1 -> S2 -> S1\); break it' "$(smk '.phases[0].steps[0].depends_on = ["S2"]' cyc)"
snok dep-cycle-long   'the dependencies form a cycle \(S1 -> S4 -> S3 -> S2 -> S1\)' "$(smk '.phases[0].steps[0].depends_on = ["S4"]' cyc3 "$SREV")"
# references
snok covers-unknown   'map\.phases\[0\]\.steps\[1\]\.covers\[1\]: "SC7" is not a success criterion id' "$(smk '.phases[0].steps[1].covers = ["SC1","SC7"]' covu)"
snok relies-unknown   'map\.phases\[0\]\.steps\[1\]\.relies_on\[0\]: "A9" is not an assumption id' "$(smk '.phases[0].steps[1].relies_on = ["A9"]' relu)"
snok test-unknown     'map\.assumptions\[0\]\.test: "S9" is not a step id' "$(smk '.assumptions[0].test = "S9"' testu "$SREV")"
snok risk-unknown     'map\.risks\[0\]\.step: "S9" is not a step id; link the risk' "$(smk '.risks[0].step = "S9"' risku "$SFULL")"
# coverage
snok uncovered        'map\.end_state\.success_criteria\[1\]: SC2 is covered by no step' "$(smk '.phases[1].steps[1].covers = []' unc "$SREV")"
# low-confidence assumptions
snok low-no-test      'map\.assumptions\[0\]\.test: A1 has low confidence and steps S2, S4 rely on it, but no step tests it' "$(smk '.assumptions[0].test = null' lnt "$SFULL")"
snok low-test-late    'map\.assumptions\[0\]\.test: the test step S3 does not come before S4, which relies on the low-confidence A1; make S4 depend on S3' "$(smk '.phases[1].steps[1].depends_on = ["S2"]' late "$SREV")"
snok low-test-after   'the test step S3 does not come before S2, which relies on the low-confidence A1' "$(smk '.phases[0].steps[1].relies_on = ["A1"]' after "$SREV")"
snok low-test-self    'the test step S4 does not come before S4' "$(smk '.assumptions[0].test = "S4"' tself "$SREV")"
# next skill
snok next-skill       'map\.phases\[0\]\.steps\[0\]\.next_skill: "deploy-app" is not in facts\.next_skills; use one of create-ticket, plan-epic, work-ticket, write-prd, manual' "$(smk '.phases[0].steps[0].next_skill = "deploy-app"' ns)"
snok next-skill-slash 'next_skill: "/create-ticket" is not in facts\.next_skills' "$(smk '.phases[0].steps[0].next_skill = "/create-ticket"' nss)"
# options
snok rec-none         'map\.options: 0 recommended \(none\); mark exactly one option recommended: true' "$(smk '.options[0].recommended = false' rn)"
snok rec-two          'map\.options: 2 recommended \(O1, O2\)' "$(smk '.options[1].recommended = true' r2)"
snok options-one      'map\.options: 1 option; compare from 2 to 3 paths \(strategy\.max_options is 3\)' "$(smk '.options = [.options[0]]' o1)"
snok options-four     'map\.options: 4 options; compare from 2 to 3 paths' "$(smk '.options += [.options[1] | .id = "O3"] | .options += [.options[1] | .id = "O4"]' o4)"
snok options-max-2    'map\.options: 3 options; compare from 2 to 2 paths \(strategy\.max_options is 2\)' "$SREV" "$(sfx '.config.max_options = 2' mo2)"
# closing keywords under --check
snok closing-check    'strategy: phases\[0\]\.steps\[0\]\.rationale: closing keyword .Fixes #12.; write the bare #12' "$(smk '.phases[0].steps[0].rationale = "Fixes #12 for finance"' cw)" "$SFACTS" --check
snok closing-source   'strategy: sources\[0\]: closing keyword .closes PROJ-123.; write the bare PROJ-123' "$(smk '.sources = ["closes PROJ-123"]' cs)" "$SFACTS" --check
# facts
snok facts-schema     'the facts .*: facts\.schema "route_facts" is not "strategy_facts"; re-run strategy-facts\.sh' "$SMIN" "$(sfx '.schema = "route_facts"' fs)"
snok facts-version    'the facts .*: facts\.version 2 is not 1' "$SMIN" "$(sfx '.version = 2' fv)"
snok facts-max-5      'facts\.config\.max_options 5 is not a whole number from 2 to 4' "$SMIN" "$(sfx '.config.max_options = 5' fm5)"
snok facts-max-string 'facts\.config\.max_options "3" is not a whole number' "$SMIN" "$(sfx '.config.max_options = "3"' fms)"
snok facts-no-config  'facts\.config\.max_options null is not a whole number' "$SMIN" "$(sfx 'del(.config)' fnc)"
snok facts-skills     'facts\.next_skills is not a non-empty list of skill names' "$SMIN" "$(sfx '.next_skills = []' fns)"
snok facts-not-facts  'the facts .*minimal\.json: facts\.schema "strategy_model" is not "strategy_facts"' "$SMIN" "$SMIN"
snok facts-list       'the facts .* are not a strategy-facts\.sh object' "$SMIN" "$(sfx '[.]' fl)"
sed 's/"version": 1,/"version": NaN,/' "$SMIN" > "$tmp/sv-nan.json"
snok model-nan        'the map .*sv-nan\.json is not JSON: NaN is not a JSON number' "$tmp/sv-nan.json"
snok model-missing    'cannot read the map .*nowhere\.json' "$tmp/nowhere.json"

# ------------------------------------------------------------------ closing keywords
# without --check a closing keyword in the map's text is rewritten (never emitted) and reported
SRW=$(smk '.goal = "Let finance export invoices; resolves #9" | .phases[0].steps[0].rationale = "Fixes PROJ-123, thanks @alice" | .sources = ["Closes owner/repo#7"]' rw)
srender --facts "$SFACTS" --model "$SRW" --out-dir "$tmp/srender/rewrite" > /dev/null 2> "$tmp/srender-rw.err"
ok $? "render: without --check a closing keyword is rewritten, not fatal"
sgold rewrite "$tmp/srender/rewrite"
[ "$(grep -c '^strategy: rewritten: ' "$tmp/srender-rw.err")" = 3 ] && grep -qF "strategy: rewritten: sources[0]: closing keyword 'Closes owner/repo#7' -> owner/repo#7" "$tmp/srender-rw.err"
ok $? "render: each rewrite is reported on stderr"
jq -e '.goal == "Let finance export invoices; #9" and .phases[0].steps[0].rationale == "PROJ-123, thanks `@alice`" and .sources == ["owner/repo#7"]' "$tmp/srender/rewrite/strategy.json" > /dev/null
ok $? "render: strategy.json carries the rewritten texts"
! grep -v '^- Closing keyword rewritten in ' "$tmp/srender/rewrite/strategy.md" | grep -qiE '(close|fix|resolve)[a-z]*:? +(#|owner/|PROJ-)' \
  && ! grep -qiE '(close|fix|resolve)[a-z]*:? +(#|owner/|PROJ-)' "$tmp/srender/rewrite/strategy.json"
ok $? "render: no closing keyword + reference reaches strategy.md or strategy.json"

# ------------------------------------------------------------------ out dir, CLI usage
nt="/nonexistent-map-strategy-probe/out"   # never under the temp directory, wherever the checkout sits
susage out-dir-outside 'strategy: --out-dir .* is not under the system temp directory' "$nt" --facts "$SFACTS" --model "$SMIN" --out-dir "$nt"
susage out-dir-tmp-root 'is not under the system temp directory' "" --facts "$SFACTS" --model "$SMIN" --out-dir "$("$SPY" -c 'import tempfile; print(tempfile.gettempdir())')"
susage nothing-to-do   'nothing to do; pass --check, --out-dir DIR or --save' "" --facts "$SFACTS" --model "$SMIN"
susage date-bad        '--date "2026-13-01" is not a calendar date' "$tmp/srender/bad-date" --facts "$SFACTS" --model "$SMIN" --out-dir "$tmp/srender/bad-date" --date 2026-13-01
susage date-form       '--date "31/01/2026" is not a calendar date' "" --facts "$SFACTS" --model "$SMIN" --check --date 31/01/2026
susage store-alone     '--store and --slug go with --save' "" --facts "$SFACTS" --model "$SMIN" --check --store "$tmp/st0"

# ------------------------------------------------------------------ --save
ST="$tmp/store"
srender --facts "$SFACTS" --model "$SMIN" --save --store "$ST" --slug invoice-export > "$tmp/save1.out" 2>&1
[ $? = 0 ] && cmp -s "$ST/invoice-export/strategy.json" "$D/minimal/strategy.json" && cmp -s "$ST/invoice-export/strategy.md" "$D/minimal/strategy.md" \
  && cmp -s "$ST/invoice-export/strategy.v1.json" "$D/minimal/strategy.json" && grep -qxF "$ST/invoice-export/strategy.v1.json" "$tmp/save1.out"
ok $? "render: --save writes strategy.json, strategy.md and strategy.v1.json under STORE/SLUG"
cp "$ST/invoice-export/strategy.v1.json" "$tmp/v1.copy"
srender --facts "$SFACTS" --model "$SREV" --save --store "$ST" --slug invoice-export > /dev/null 2>&1
[ $? = 0 ] && cmp -s "$ST/invoice-export/strategy.v2.json" "$D/revision/strategy.json" && cmp -s "$ST/invoice-export/strategy.v1.json" "$tmp/v1.copy" \
  && cmp -s "$ST/invoice-export/strategy.json" "$D/revision/strategy.json" && cmp -s "$ST/invoice-export/strategy.md" "$D/revision/strategy.md"
ok $? "render: a second --save writes strategy.v2.json and leaves strategy.v1.json unchanged"
[ "$(cd "$ST/invoice-export" && find . -type f | sort | tr '\n' ' ')" = "./strategy.json ./strategy.md ./strategy.v1.json ./strategy.v2.json " ]
ok $? "render: --save leaves no temporary file behind"
srender --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/store-out" --slug invoice-export --out-dir "$tmp/srender/both" --check > /dev/null 2>&1
[ $? = 0 ] && cmp -s "$tmp/store-out/invoice-export/strategy.md" "$tmp/srender/both/strategy.md"
ok $? "render: --save and --out-dir together write the same files"
susage save-bad-slug   '--slug "Invoice_Export" is not a slug' "$tmp/st1" --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st1" --slug Invoice_Export
susage save-dotdot     '--slug "\.\./escape" is not a slug' "$tmp/escape" --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st1" --slug ../escape
susage save-mismatch   '--slug other-map is not map\.slug invoice-export' "$tmp/st1" --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st1" --slug other-map
susage save-no-store   '--save needs --store STORE' "" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export
mkdir -p "$tmp/st2" "$tmp/elsewhere"; ln -s "$tmp/elsewhere" "$tmp/st2/invoice-export"
susage save-symlink-dir 'st2/invoice-export is a symlink; the map directory must be a real directory under the store' "$tmp/elsewhere/strategy.json" --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st2" --slug invoice-export
[ -z "$(ls -A "$tmp/elsewhere")" ]; ok $? "render: a refused symlinked slug directory receives nothing"
mkdir -p "$tmp/st3/invoice-export"; ln -s "$tmp/outside.json" "$tmp/st3/invoice-export/strategy.json"
susage save-outside    'strategy\.json is a symlink, so the write would leave the store' "$tmp/outside.json" --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st3" --slug invoice-export
[ "$(ls -A "$tmp/st3/invoice-export")" = strategy.json ]; ok $? "render: a refused save outside the store writes nothing in the map directory"
mkdir -p "$tmp/st4"; ln -s "$tmp/st4" "$tmp/st4-link"
srender --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st4-link" --slug invoice-export > "$tmp/save4.out" 2>&1
[ $? = 0 ] && [ -f "$tmp/st4/invoice-export/strategy.v1.json" ] && grep -qxF "$tmp/st4/invoice-export/strategy.md" "$tmp/save4.out"
ok $? "render: --save resolves a symlinked store to its real path"
cp -p "$tmp/st4/invoice-export/strategy.v1.json" "$tmp/st4-v1.copy"; : > "$tmp/st4/invoice-export/strategy.v7.json"
srender --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st4" --slug invoice-export > /dev/null 2>&1
[ -s "$tmp/st4/invoice-export/strategy.v8.json" ] && [ ! -s "$tmp/st4/invoice-export/strategy.v7.json" ] && cmp -s "$tmp/st4/invoice-export/strategy.v1.json" "$tmp/st4-v1.copy"
ok $? "render: the next version is one above the highest kept, earlier versions untouched"

# ------------------------------------------------------------------ invariants
core="$here/../../../../../core/lib"
for b in shape_check closing_rewrite; do
  sblk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  [ -n "$(sblk "$SR")" ] && cmp -s <(sblk "$SR") <(sblk "$core/$b.py")
  ok $? "render: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done
PYTHONDONTWRITEBYTECODE=1 python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "$SR"
ok $? "render: render-strategy.py parses"
[ -x "$SR" ]; ok $? "render: render-strategy.py is executable"
