# shellcheck shell=bash disable=SC2016,SC2319,SC2154,SC2034  # vars from run.sh (cases, fail are read there); literal backticks in patterns
# render-strategy.py cases, sourced by run.sh (helpers: ok; vars: here, tmp, S).
# The facts fixture fixtures/render/facts.json follows the strategy_facts 1 contract by hand (the
# renderer reads only config.max_options and next_skills); the maps are fixtures/render/*.json and
# refusal variants are made with jq into the sandbox. Goldens are golden/render-NAME/{strategy.json,
# strategy.md,strategy.html}. Invariants: every refusal exits 1 with `strategy:` lines and writes nothing, a path
# outside its confinement exits 2 and writes nothing, the output is byte-stable and a fixed point,
# no date without --date, the renderer runs no command (PATH is empty), the inlined core blocks are
# byte-identical to bundles/core/lib. strategy.html is checked as a safety sensor (section "strategy.html"):
# CSP first, no external reference, the JSON block escaped and equal to strategy.json, an injection
# fixture inert, viewer.js free of markup and network sinks, localStorage its only storage and always
# inside a try block, the four views registered, a refused viewer file, a size bound (also at 60 steps).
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

# sgold NAME DIR: compare DIR/{strategy.json,strategy.md,strategy.html} with golden/render-NAME/ (UPDATE=1 rewrites them)
sgold() {
  local name=$1 dir=$2 f
  for f in strategy.json strategy.md strategy.html; do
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
# smk [--arg K V] JQ NAME [FILE]: a variant of FILE (default the minimal map) in the sandbox; prints its path
smk() { if [ "$1" = --arg ]; then jq --arg "$2" "$3" "$4" "${6:-$SMIN}" > "$tmp/sv-$5.json"; printf '%s' "$tmp/sv-$5.json"
  else jq "$1" "${3:-$SMIN}" > "$tmp/sv-$2.json"; printf '%s' "$tmp/sv-$2.json"; fi; }
# sfx JQ NAME: a variant of the facts fixture; prints its path
sfx() { jq "$1" "$SFACTS" > "$tmp/sf-$2.json"; printf '%s' "$tmp/sf-$2.json"; }
# scfg DIR: a rendered config whose strategy.dir is DIR (the renderer reads --save's target from it); prints its path
scfg_n=0
scfg() { scfg_n=$((scfg_n + 1)); jq -n --arg d "$1" '{strategy: {dir: $d, max_options: 3}}' > "$tmp/cfg-$scfg_n.json"
  printf '%s' "$tmp/cfg-$scfg_n.json"; }
# ssave DIR ARGS...: the renderer with HARNESS_CONFIG_JSON naming strategy.dir DIR
ssave() { local d=$1; shift; HARNESS_CONFIG_JSON="$(scfg "$d")" srender "$@"; }

# ------------------------------------------------------------------ renders
srun minimal  "$SMIN"
srun full     "$SFULL"
srun revision "$SREV"
srun dated    "$SMIN" --date 2026-01-31
for n in linear diamond disconnected fanout tie; do srun "layout-$n" "$SF/layout-$n.json"; done
srun injection "$SF/injection.json"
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
cmp -s "$D/full/strategy.md" "$tmp/srender/full-2/strategy.md" && cmp -s "$D/full/strategy.json" "$tmp/srender/full-2/strategy.json" \
  && cmp -s "$D/full/strategy.html" "$tmp/srender/full-2/strategy.html"
ok $? "render: two runs give identical bytes"
for m in minimal full revision layout-linear layout-diamond layout-disconnected layout-fanout layout-tie injection; do
  srender --facts "$SFACTS" --model "$D/$m/strategy.json" --out-dir "$tmp/srender/$m-again" --check > /dev/null 2>&1 \
    && cmp -s "$D/$m/strategy.json" "$tmp/srender/$m-again/strategy.json" && cmp -s "$D/$m/strategy.md" "$tmp/srender/$m-again/strategy.md" \
    && cmp -s "$D/$m/strategy.html" "$tmp/srender/$m-again/strategy.html"
  ok $? "render: the normalised $m strategy.json is a valid map and renders to the same bytes"
done
! grep -qE '[0-9]{4}-[0-9]{2}-[0-9]{2}|Drafted|[0-9]{2}:[0-9]{2}' "$D/minimal/strategy.md" "$D/minimal/strategy.json" "$D/full/strategy.md" "$D/full/strategy.json" \
  "$D/minimal/strategy.html" "$D/full/strategy.html"
ok $? "render: no date or timestamp without --date"
grep -qxF 'Drafted 2026-01-31.' "$D/dated/strategy.md" && cmp -s "$D/dated/strategy.json" "$D/minimal/strategy.json" \
  && [ "$(diff "$D/minimal/strategy.md" "$D/dated/strategy.md" | grep -c '^[<>]')" = 1 ]
ok $? "render: --date adds only the Drafted line to strategy.md"
[ "$(diff "$D/minimal/strategy.html" "$D/dated/strategy.html" | grep '^[<>]')" = '> <p class="sm-drafted">Drafted 2026-01-31.</p>' ]
ok $? "render: --date adds only the Drafted line to strategy.html, as text"
srender --facts "$SFACTS" --model "$SFULL" --check > "$tmp/scheck.out" 2>&1
[ $? = 0 ] && grep -qF 'strategy: self-serve-onboarding passes the checks (nothing written)' "$tmp/scheck.out"
ok $? "render: --check alone validates and writes nothing"
srender --facts "$(sfx '.config.max_options = 4' mo4)" --model "$(smk '.options += [.options[1] | .id = "O3"] | .options += [.options[1] | .id = "O4"]' four)" --check > /dev/null 2>&1
ok $? "render: four options pass when strategy.max_options is 4"
srender --facts "$SFACTS" --model "$(smk '.assumptions = [{"id": "A1", "text": "Finance reads CSV", "confidence": "low", "test": null}]' unrelied)" --check > /dev/null 2>&1
ok $? "render: a low-confidence assumption no step relies on needs no test step"

# ------------------------------------------------------------------ path map: layout, critical path, Mermaid
# slay NAME CRITICAL-PATH: the layout of render NAME has integer coordinates, one node per cell inside
# width x height, every edge from a lower to a higher layer, the hand-computed critical path, its
# consecutive depends edges (and only those) critical, and the matching line in strategy.md
slay() {
  local j="$D/$1/strategy.json" want=$2
  jq -e --argjson want "$want" '.layout as $l | ($l.nodes | map({key: .id, value: .layer}) | from_entries) as $L
    | all($l.nodes[]; [.x, .y, .layer, .order] | all(type == "number" and . == floor and . >= 0))
    and ([$l.nodes[] | [.x, .y]] | unique | length) == ($l.nodes | length)
    and all($l.nodes[]; .x < $l.width and .y < $l.height and .x == .layer)
    and all($l.edges[]; $L[.from] < $L[.to])
    and $l.critical_path == $want
    and [$l.edges[] | select(.critical) | [.from, .to]] == [range(0; ($want | length) - 1) as $i | [$want[$i], $want[$i + 1]]]
    and all($l.edges[] | select(.critical); .kind == "depends")' "$j" > /dev/null \
    && grep -qxF "Critical path: $(jq -r '.layout.critical_path | join(" → ")' "$j")" "$D/$1/strategy.md"
  ok $? "render: $1 layout has integer unique cells, forward edges and the critical path $want"
}
slay full                '["S1","S2","S3","S4","S5"]'
slay layout-linear       '["S1","S2","S3","S4"]'
slay layout-diamond      '["S1","S2","S4"]'
slay layout-disconnected '["S3","S4","S5"]'
slay layout-fanout       '["S1","S2"]'
slay layout-tie          '["S9","S13","S14"]'
jq -e '[.layout.nodes[] | select(.id == "S2" or .id == "S3") | .layer] == [3, 3] and (.layout.nodes[] | select(.id == "S4") | .layer) == 4' "$D/layout-diamond/strategy.json" > /dev/null
ok $? "render: the diamond's two branches share a layer and the join comes after both"
jq -e '([.layout.nodes[] | select(.kind == "step" and .layer == 3)] | length) == 8 and .layout.height == 8' "$D/layout-fanout/strategy.json" > /dev/null
ok $? "render: the fan-out's eight dependents share one layer and set the height"
jq -e '[.layout.edges[] | select(.kind == "phase" and (.from == "P1" or .from == "P2")) | [.from, .to]] == [["P1","S1"],["P2","S3"]]' "$D/layout-disconnected/strategy.json" > /dev/null
ok $? "render: each phase's root steps hang off the phase"
jq -e '[.layout.nodes[] | select(.kind == "criterion") | .layer] | unique == [5]' "$D/layout-disconnected/strategy.json" > /dev/null
ok $? "render: the success criteria share the last layer"
grep -qxF '  n_S9 ==> n_S13' "$D/layout-tie/strategy.md" && grep -qxF '  n_S10 --> n_S11' "$D/layout-tie/strategy.md" && grep -qxF '  n_S14 -.-> n_SC2' "$D/layout-tie/strategy.md" \
  && grep -qxF '  class n_S9,n_S13,n_S14 critical' "$D/layout-tie/strategy.md" && grep -qxF '```mermaid' "$D/layout-tie/strategy.md"
ok $? "render: the Mermaid fallback marks the critical edges thick, covers dotted, critical nodes classed"
# determinism: shuffled keys and lists, two hash seeds
cat > "$tmp/shuffle.py" <<'PY'
import json, random, sys
mode, seed, src = sys.argv[1], int(sys.argv[2]), sys.argv[3]
rnd = random.Random(seed)
def keys(v):
    if isinstance(v, dict):
        ks = list(v); rnd.shuffle(ks)
        return {k: keys(v[k]) for k in ks}
    if isinstance(v, list):
        return [keys(x) for x in v]
    return v
m = json.load(open(src))
m.pop("layout", None)
for ph in m["phases"]:
    for st in ph["steps"]:
        for k in ("depends_on", "covers", "relies_on"):
            if st.get(k):
                rnd.shuffle(st[k])
if mode == "all":
    rnd.shuffle(m["phases"])
    for ph in m["phases"]:
        rnd.shuffle(ph["steps"])
    rnd.shuffle(m["end_state"]["success_criteria"])
json.dump(keys(m), sys.stdout, indent=1)
PY
for m in full layout-tie layout-fanout; do
  python3 "$tmp/shuffle.py" keys 7 "$SF/$m.json" > "$tmp/shk-$m.json"
  python3 "$tmp/shuffle.py" all 11 "$SF/$m.json" > "$tmp/sha-$m.json"
  srender --facts "$SFACTS" --model "$tmp/shk-$m.json" --out-dir "$tmp/srender/shk-$m" --check > /dev/null 2>&1 \
    && cmp -s "$D/$m/strategy.json" "$tmp/srender/shk-$m/strategy.json" && cmp -s "$D/$m/strategy.md" "$tmp/srender/shk-$m/strategy.md" \
    && cmp -s "$D/$m/strategy.html" "$tmp/srender/shk-$m/strategy.html"
  ok $? "render: $m with dict keys and reference lists shuffled gives byte-identical strategy.json, strategy.md and strategy.html"
  srender --facts "$SFACTS" --model "$tmp/sha-$m.json" --out-dir "$tmp/srender/sha-$m" --check > /dev/null 2>&1 \
    && ! cmp -s "$tmp/shk-$m.json" "$tmp/sha-$m.json" \
    && cmp -s <(jq .layout "$D/$m/strategy.json") <(jq .layout "$tmp/srender/sha-$m/strategy.json") \
    && cmp -s <(sed -n '/^## Path map/,/^Critical path:/p' "$D/$m/strategy.md") <(sed -n '/^## Path map/,/^Critical path:/p' "$tmp/srender/sha-$m/strategy.md")
  ok $? "render: $m with phases, steps and criteria shuffled too gives a byte-identical layout and path map"
  PYTHONHASHSEED=1 srender --facts "$SFACTS" --model "$SF/$m.json" --out-dir "$tmp/srender/seed1-$m" --check > /dev/null 2>&1 \
    && PYTHONHASHSEED=4242 srender --facts "$SFACTS" --model "$SF/$m.json" --out-dir "$tmp/srender/seed2-$m" --check > /dev/null 2>&1 \
    && cmp -s "$tmp/srender/seed1-$m/strategy.json" "$tmp/srender/seed2-$m/strategy.json" \
    && cmp -s "$tmp/srender/seed1-$m/strategy.md" "$tmp/srender/seed2-$m/strategy.md" && cmp -s "$D/$m/strategy.json" "$tmp/srender/seed1-$m/strategy.json"
  ok $? "render: $m renders to identical bytes under PYTHONHASHSEED 1 and 4242"
done
# Mermaid labels and ids: quotes, brackets, pipes, backticks and # stay inside one label; every id is
# prefixed n_ (never a bare keyword such as end, class or subgraph) and odd characters are escaped
SML=$(smk '.phases[0].steps[0].title = "Say \"hi\" [now] | a|b `code` #1 <b>&" | .phases[0].steps[0].id = "end" | .phases[0].steps[1].id = "S.2-x" | .phases[0].steps[1].depends_on = ["end"] | .phases[0].id = "subgraph" | .options[0].id = "class" | .options[1].id = "click" | .end_state.success_criteria[0].id = "style" | .phases[0].steps[1].covers = ["style"]' mlabel)
srender --facts "$SFACTS" --model "$SML" --out-dir "$tmp/srender/mlabel" --check > /dev/null 2>&1
ok $? "render: a map with Mermaid-hostile labels and ids renders"
ML="$tmp/srender/mlabel/strategy.md"
grep -qxF '  n_end["end Say #34;hi#34; [now] | a|b #96;code#96; #35;1 #60;b#62;#38;"]' "$ML" \
  && [ "$(sed -n '/^```mermaid$/,/^```$/p' "$ML" | grep -c 'Say')" = 1 ] \
  && [ "$(sed -n '/^```mermaid$/,/^```$/p' "$ML" | grep '^  [A-Za-z0-9_]*\[' | grep -vc '^  n_[A-Za-z0-9_]*\["[^"]*"\]$')" = 0 ] \
  && grep -qxF '  n_S_2E2_2Dx["S.2-x Build the button"]' "$ML" && grep -qxF '  n_end ==> n_S_2E2_2Dx' "$ML" \
  && grep -qxF '  n_subgraph["subgraph Ship the export (now)"]' "$ML" && grep -qxF '  n__5Fgoal --> n_subgraph' "$ML" \
  && grep -qxF '  n_S_2E2_2Dx -.-> n_style' "$ML" && grep -qxF '  class n_end,n_S_2E2_2Dx critical' "$ML" \
  && [ "$(sed -n '/^```mermaid$/,/^```$/p' "$ML" | grep -E '^  ' | grep -vE '^  (n_|classDef critical |class n_)' | wc -l | tr -d ' ')" = 0 ] \
  && grep -qxF 'Critical path: end → S.2-x' "$ML"
ok $? "render: a Mermaid label with quotes, brackets, a pipe, backticks and # stays one node; every id is n_-prefixed (end, subgraph, style are never bare), odd ids escaped"
# a 200-step synthetic map renders in about two seconds
cat > "$tmp/big.py" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
phases = []
for p in range(4):
    steps = []
    for k in range(50):
        n = p * 50 + k + 1
        deps = ["S%d" % (n - 1)] if n > 1 and n % 10 != 1 else []
        deps += ["S%d" % (n - 7)] if n > 7 and n % 3 == 0 else []
        steps.append({"id": "S%d" % n, "title": "Step %d" % n, "deliverable": "d", "exit_criteria": ["done"],
                      "depends_on": deps, "covers": ["SC1"] if n == 200 else [], "next_skill": "manual",
                      "rationale": "r"})
    phases.append({"id": "P%d" % (p + 1), "title": "Phase %d" % (p + 1), "horizon": "later", "steps": steps})
m["phases"] = phases
json.dump(m, sys.stdout)
PY
python3 "$tmp/big.py" "$SMIN" > "$tmp/big.json"
python3 - "$SPY" "$SR" "$SFACTS" "$tmp/big.json" "$tmp/srender/big" <<'PY'
import subprocess, sys, time
t = time.time()
r = subprocess.run([sys.argv[1], sys.argv[2], "--facts", sys.argv[3], "--model", sys.argv[4], "--out-dir", sys.argv[5],
                    "--check"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
sys.exit(0 if r.returncode == 0 and time.time() - t < 2.0 else 1)
PY
ok $? "render: a 200-step map renders in under 2 s"
jq -e '(.layout.nodes | length) == 206 and ([.layout.nodes[] | [.x, .y]] | unique | length) == 206' "$tmp/srender/big/strategy.json" > /dev/null
ok $? "render: the 200-step map places 206 nodes in distinct cells"
# a 1500-step chain listed last step first: the cycle search and the ancestors walk it without recursion,
# so the renderer exits cleanly (0, or a strategy: refusal), never with a RecursionError traceback;
# a low-confidence assumption tested by the first step makes the ancestors walk the whole chain
"$SPY" - "$SMIN" > "$tmp/sv-chain.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
n = 1500
steps = [{"id": "S%d" % k, "title": "Step %d" % k, "deliverable": "d", "exit_criteria": ["done"],
          "depends_on": ["S%d" % (k - 1)] if k > 1 else [], "covers": ["SC1"] if k == n else [],
          "relies_on": ["A1"] if k == n else [], "next_skill": "manual", "rationale": "r"} for k in range(n, 0, -1)]
m["phases"] = [{"id": "P1", "title": "The long chain", "horizon": "later", "steps": steps}]
m["assumptions"] = [{"id": "A1", "text": "x", "confidence": "low", "test": "S1"}]
json.dump(m, sys.stdout)
PY
srender --facts "$SFACTS" --model "$tmp/sv-chain.json" --check > "$tmp/chain.out" 2> "$tmp/chain.err"; rc=$?
{ [ "$rc" = 0 ] || { [ "$rc" = 1 ] && ! grep -qv '^strategy: ' "$tmp/chain.err"; }; } && ! grep -q 'Traceback' "$tmp/chain.err"
ok $? "render: a 1500-step reverse-ordered chain exits cleanly (exit $rc$( [ -s "$tmp/chain.err" ] && printf ', %s' "$(tail -1 "$tmp/chain.err")"))"
jq '.phases[0].steps[-1].depends_on = ["S1500"]' "$tmp/sv-chain.json" > "$tmp/sv-chain-cycle.json"
srender --facts "$SFACTS" --model "$tmp/sv-chain-cycle.json" --check > /dev/null 2> "$tmp/chain-cycle.err"; rc=$?
[ "$rc" = 1 ] && grep -q '^strategy: map\.phases: the dependencies form a cycle (S1500 -> S1499 -> ' "$tmp/chain-cycle.err" && ! grep -q 'Traceback' "$tmp/chain-cycle.err"
ok $? "render: a 1500-step cycle is reported as a cycle, never a traceback (exit $rc)"

# ------------------------------------------------------------------ refusals (exit 1, nothing written)
# version
snok schema-wrong     'map\.schema: "strategy" is not "strategy_model"' "$(smk '.schema = "strategy"' sch)"
snok schema-missing   'map\.schema: missing is not "strategy_model"' "$(smk 'del(.schema)' schm)"
snok version-2        'map\.version: 2 is not 1; write "schema": "strategy_model", "version": 1' "$(smk '.version = 2' v2)"
snok version-string   'map\.version: "1" is not 1' "$(smk '.version = "1"' vs)"
snok not-object       'map: expected an object, got list' "$(smk '[.]' arr)"
# renderer-owned keys
snok layout           'map\.layout: differs from the layout the renderer computes; the layout is renderer output, never planner input: drop the key' "$(smk '.layout = {"nodes": []}' lay)"
snok layout-moved     'map\.layout: differs from the layout the renderer computes' "$(smk '.layout.nodes[1].y = 7' laym "$D/full/strategy.json")"
snok layout-critical  'map\.layout: differs from the layout the renderer computes' "$(smk '.layout.critical_path = ["S1"]' layc "$D/full/strategy.json")"
snok layout-int       'map\.layout: differs from the layout the renderer computes' "$(smk '.layout.edges[0].critical = 0' layi "$D/full/strategy.json")"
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
snok date-year-month  'map\.goal: "2027-03" is a calendar date' "$(smk '.goal = "Export invoices from 2027-03 on"' dym)"
snok date-month-lower 'map\.goal: "march 2027" is a calendar date' "$(smk '.goal = "Export invoices before march 2027"' dml)"
snok date-may-upper   'map\.goal: "May 2027" is a calendar date' "$(smk '.goal = "Export invoices before May 2027"' dmu)"
snok date-year-q      'map\.goal: "2027-Q3" is a calendar date' "$(smk '.goal = "Export invoices in 2027-Q3"' dyq)"
snok date-fy-q        'map\.goal: "FY2027 Q3" is a calendar date' "$(smk '.goal = "Export invoices in FY2027 Q3"' dfq)"
snok date-q-fy-short  'map\.goal: "Q3 FY27" is a calendar date' "$(smk '.goal = "Export invoices in Q3 FY27"' dqf)"
snok date-half-year   'map\.goal: "H2 2027" is a calendar date' "$(smk '.goal = "Export invoices in H2 2027"' dhy)"
snok date-end-of-q    'map\.goal: "by end of Q3" is a calendar date' "$(smk '.goal = "Export invoices by end of Q3"' deq)"
snok date-before-q    'map\.goal: "before the end of Q4" is a calendar date' "$(smk '.goal = "Export invoices before the end of Q4"' dbq)"
# numbers that only look like dates pass: no plausible year, or a modal "may"
for fp in "Keep the port at 8000-80" "Latency stays at 1200-90 ms" "Follow RFC 2119-01 wording" "Buffers of 2048 H1 frames" \
    "Step 1 may fail twice" "Teams may 2x their output" "Read Q3 of the survey"; do
  srender --facts "$SFACTS" --model "$(smk --arg g "$fp" '.goal = $g' dfp)" --check > /dev/null 2> "$tmp/dfp.err"
  ok $? "render: \"$fp\" is no calendar date$( [ -s "$tmp/dfp.err" ] && printf ' (%s)' "$(head -1 "$tmp/dfp.err")")"
done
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
# ids that name an Object.prototype member: the viewer's index maps must never read a prototype
for pid in constructor toString valueOf hasOwnProperty isPrototypeOf toLocaleString; do
  snok "proto-$pid" "map\\.phases\\[0\\]\\.steps\\[0\\]\\.id: \"$pid\" is a reserved name \\(an Object\\.prototype member" \
    "$(smk ".phases[0].steps[0].id = \"$pid\" | .phases[0].steps[1].depends_on = [\"$pid\"]" "proto-$pid")"
done
snok proto-criterion  'map\.end_state\.success_criteria\[0\]\.id: "valueOf" is a reserved name' "$(smk '.end_state.success_criteria[0].id = "valueOf" | .phases[0].steps[1].covers = ["valueOf"]' protoc)"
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
snok low-test-self    'map\.assumptions\[0\]\.test: the test step S4 relies on A1, the assumption it tests; the test step must not rely on the assumption it tests' "$(smk '.assumptions[0].test = "S4"' tself "$SREV")"
! grep -q 'make S4 depend on S4' "$tmp/snok-low-test-self.err"; ok $? "render: a test step relying on its own assumption is never told to depend on itself"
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
ssave "$ST" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > "$tmp/save1.out" 2>&1
[ $? = 0 ] && cmp -s "$ST/invoice-export/strategy.json" "$D/minimal/strategy.json" && cmp -s "$ST/invoice-export/strategy.md" "$D/minimal/strategy.md" \
  && cmp -s "$ST/invoice-export/strategy.html" "$D/minimal/strategy.html" \
  && cmp -s "$ST/invoice-export/strategy.v1.json" "$D/minimal/strategy.json" && grep -qxF "$ST/invoice-export/strategy.v1.json" "$tmp/save1.out" \
  && grep -qxF "$ST/invoice-export/strategy.html" "$tmp/save1.out"
ok $? "render: --save writes strategy.json, strategy.md, strategy.html and strategy.v1.json under strategy.dir/SLUG"
cp "$ST/invoice-export/strategy.v1.json" "$tmp/v1.copy"
ssave "$ST" --facts "$SFACTS" --model "$SREV" --save --slug invoice-export > /dev/null 2>&1
[ $? = 0 ] && cmp -s "$ST/invoice-export/strategy.v2.json" "$D/revision/strategy.json" && cmp -s "$ST/invoice-export/strategy.v1.json" "$tmp/v1.copy" \
  && cmp -s "$ST/invoice-export/strategy.json" "$D/revision/strategy.json" && cmp -s "$ST/invoice-export/strategy.md" "$D/revision/strategy.md" \
  && cmp -s "$ST/invoice-export/strategy.html" "$D/revision/strategy.html"
ok $? "render: a second --save writes strategy.v2.json and leaves strategy.v1.json unchanged"
[ "$(cd "$ST/invoice-export" && find . -type f | sort | tr '\n' ' ')" = "./strategy.html ./strategy.json ./strategy.md ./strategy.v1.json ./strategy.v2.json " ]
ok $? "render: --save leaves no temporary file behind"
ssave "$tmp/store-out" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export --out-dir "$tmp/srender/both" --check > /dev/null 2>&1
[ $? = 0 ] && cmp -s "$tmp/store-out/invoice-export/strategy.md" "$tmp/srender/both/strategy.md" \
  && cmp -s "$tmp/store-out/invoice-export/strategy.html" "$tmp/srender/both/strategy.html"
ok $? "render: --save and --out-dir together write the same files"
HARNESS_CONFIG_JSON="$(scfg "$tmp/st1")" susage save-bad-slug   '--slug "Invoice_Export" is not a slug' "$tmp/st1" --facts "$SFACTS" --model "$SMIN" --save --slug Invoice_Export
HARNESS_CONFIG_JSON="$(scfg "$tmp/st1")" susage save-dotdot     '--slug "\.\./escape" is not a slug' "$tmp/escape" --facts "$SFACTS" --model "$SMIN" --save --slug ../escape
HARNESS_CONFIG_JSON="$(scfg "$tmp/st1")" susage save-mismatch   '--slug other-map is not map\.slug invoice-export' "$tmp/st1" --facts "$SFACTS" --model "$SMIN" --save --slug other-map
susage save-no-slug    '--save needs --slug SLUG' "" --facts "$SFACTS" --model "$SMIN" --save
mkdir -p "$tmp/st2" "$tmp/elsewhere"; ln -s "$tmp/elsewhere" "$tmp/st2/invoice-export"
HARNESS_CONFIG_JSON="$(scfg "$tmp/st2")" susage save-symlink-dir 'st2/invoice-export is a symlink; the map directory must be a real directory under strategy\.dir' "$tmp/elsewhere/strategy.json" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export
[ -z "$(ls -A "$tmp/elsewhere")" ]; ok $? "render: a refused symlinked slug directory receives nothing"
mkdir -p "$tmp/st3/invoice-export"; ln -s "$tmp/outside.json" "$tmp/st3/invoice-export/strategy.json"
HARNESS_CONFIG_JSON="$(scfg "$tmp/st3")" susage save-outside    'strategy\.json is a symlink, so the write would leave strategy\.dir' "$tmp/outside.json" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export
[ "$(ls -A "$tmp/st3/invoice-export")" = strategy.json ]; ok $? "render: a refused save outside the store writes nothing in the map directory"
mkdir -p "$tmp/st4"; ln -s "$tmp/st4" "$tmp/st4-link"
ssave "$tmp/st4-link" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > "$tmp/save4.out" 2>&1
[ $? = 0 ] && [ -f "$tmp/st4/invoice-export/strategy.v1.json" ] && grep -qxF "$tmp/st4/invoice-export/strategy.md" "$tmp/save4.out"
ok $? "render: --save resolves a symlinked store to its real path"
cp -p "$tmp/st4/invoice-export/strategy.v1.json" "$tmp/st4-v1.copy"; : > "$tmp/st4/invoice-export/strategy.v7.json"
ssave "$tmp/st4" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > /dev/null 2>&1
[ -s "$tmp/st4/invoice-export/strategy.v8.json" ] && [ ! -s "$tmp/st4/invoice-export/strategy.v7.json" ] && cmp -s "$tmp/st4/invoice-export/strategy.v1.json" "$tmp/st4-v1.copy"
ok $? "render: the next version is one above the highest kept, earlier versions untouched"
# version files: N without leading zeros and at most six digits, as strategy-facts.sh reads them
mkdir -p "$tmp/st6/invoice-export"
: > "$tmp/st6/invoice-export/strategy.v2.json"; : > "$tmp/st6/invoice-export/strategy.v010.json"; : > "$tmp/st6/invoice-export/strategy.v1234567.json"
ssave "$tmp/st6" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > /dev/null 2>&1
[ $? = 0 ] && [ -s "$tmp/st6/invoice-export/strategy.v3.json" ] && [ ! -e "$tmp/st6/invoice-export/strategy.v11.json" ] \
  && [ ! -e "$tmp/st6/invoice-export/strategy.v1234568.json" ]
ok $? "render: strategy.v010.json and a seven-digit version are not versions; the next after v2 is v3"
# a version file created by a concurrent save between the listing and the create: the next N, no traceback
cat > "$tmp/race.py" <<'PY'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("render_strategy", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
target = os.path.join(sys.argv[2], "invoice-export")
os.makedirs(target)
for n in (1, 2):   # created "meanwhile": the listing below does not see them
    with open(os.path.join(target, "strategy.v%d.json" % n), "w") as fh:
        fh.write("kept %d\n" % n)
real = os.listdir
mod.os.listdir = lambda d: [f for f in real(d) if not f.startswith("strategy.v")]
vpath = mod.save(target, {"strategy.json": "{}\n", "strategy.md": "m\n"})
assert vpath == os.path.join(target, "strategy.v3.json"), vpath
with open(os.path.join(target, "strategy.v1.json")) as fh:
    assert fh.read() == "kept 1\n"
with open(vpath) as fh:
    assert fh.read() == "{}\n"
PY
PYTHONDONTWRITEBYTECODE=1 "$SPY" "$tmp/race.py" "$SR" "$tmp/st7" > "$tmp/race.out" 2>&1
ok $? "render: a version file taken by a concurrent save moves N up (v1, v2 taken -> v3), never a traceback$( [ -s "$tmp/race.out" ] && printf ' (%s)' "$(tail -1 "$tmp/race.out")")"
# file modes: every file the renderer writes is owner-only (0600), like the lessons records, whatever the umask
(umask 000; ssave "$tmp/st8" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export --out-dir "$tmp/srender/modes" > /dev/null 2>&1)
"$SPY" -c 'import os, sys; m = {oct(os.stat(p).st_mode & 0o777) for p in sys.argv[1:]}; sys.exit(0 if m == {"0o600"} else 1)' \
  "$tmp/st8/invoice-export/strategy.json" "$tmp/st8/invoice-export/strategy.md" "$tmp/st8/invoice-export/strategy.html" \
  "$tmp/st8/invoice-export/strategy.v1.json" "$tmp/srender/modes/strategy.json" "$tmp/srender/modes/strategy.html"
ok $? "render: even with umask 000 every saved and scratch file is 0600 (strategy.json, .md, .html, .v1.json)"
"$SPY" -c 'import os, sys; m = {oct(os.stat(p).st_mode & 0o777) for p in sys.argv[1:]}; sys.exit(0 if m == {"0o700"} else 1)' \
  "$tmp/st8" "$tmp/st8/invoice-export" "$tmp/srender/modes"
ok $? "render: even with umask 000 the directories it creates are 0700 (strategy.dir, the slug dir, the out-dir)"
# a half-written version file is removed, never left behind as a version
cat > "$tmp/partial.py" <<'PY'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("render_strategy", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
target = os.path.join(sys.argv[2], "invoice-export")
real = mod.os.fdopen
class Boom:
    def __init__(self, fd): self.fh = real(fd, "w")
    def __enter__(self): return self
    def __exit__(self, *a): self.fh.close()
    def write(self, text): self.fh.write(text[:1]); raise OSError("disk full")
mod.os.fdopen = lambda fd, *a, **k: Boom(fd)
try:
    mod.save(target, {"strategy.json": "{}\n", "strategy.md": "m\n"})
except OSError:
    pass
else:
    sys.exit("save did not fail")
left = sorted(f for f in os.listdir(target) if f.startswith("strategy.v"))
assert left == [], left
PY
PYTHONDONTWRITEBYTECODE=1 "$SPY" "$tmp/partial.py" "$SR" "$tmp/st-partial" > "$tmp/partial.out" 2>&1
ok $? "render: a version file whose write fails is removed, never left half-written$( [ -s "$tmp/partial.out" ] && printf ' (%s)' "$(tail -1 "$tmp/partial.out")")"
# an --out-dir below a directory others may write to is refused (they could swap a component for a symlink)
mkdir -p "$tmp/ww"; chmod 0777 "$tmp/ww"
srender --facts "$SFACTS" --model "$SMIN" --out-dir "$tmp/ww/out" > /dev/null 2> "$tmp/ww.err"; rc=$?
[ "$rc" = 2 ] && grep -q "writable by others" "$tmp/ww.err" && [ ! -e "$tmp/ww/out" ]
ok $? "render: an --out-dir below a world-writable directory exits 2 and writes nothing (exit $rc)"
chmod 0700 "$tmp/ww"
# a map over MAX_STEPS steps is refused before the graph work (ancestor sets grow with the square)
"$SPY" - "$SMIN" > "$tmp/sv-huge.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
steps = [{"id": "S%d" % k, "title": "Step %d" % k, "deliverable": "d", "exit_criteria": ["done"],
          "depends_on": [], "covers": ["SC1"], "next_skill": "manual", "rationale": "r"} for k in range(1, 2002)]
m["phases"] = [{"id": "P1", "title": "Too many", "horizon": "later", "steps": steps}]
json.dump(m, sys.stdout)
PY
srender --facts "$SFACTS" --model "$tmp/sv-huge.json" --check > /dev/null 2> "$tmp/huge.err"; rc=$?
[ "$rc" = 1 ] && grep -q '^strategy: map\.phases: 2001 steps; a map holds at most 2000' "$tmp/huge.err"
ok $? "render: a 2001-step map is refused with the step limit (exit $rc)"

# strategy.dir comes from the rendered config, never from the command line
mkdir -p "$tmp/fakerepo/.git"; fr_before=$(tree_sum "$tmp/fakerepo")
HARNESS_CONFIG_JSON="$(scfg "$tmp/st9")" susage save-store-outside \
  "--store $tmp/fakerepo/docs/strategy is not strategy\.dir $tmp/st9 \(from .*\); --save writes only into strategy\.dir" "$tmp/st9" \
  --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/fakerepo/docs/strategy" --slug invoice-export
[ "$(tree_sum "$tmp/fakerepo")" = "$fr_before" ]; ok $? "render: a --store inside a checkout writes nothing there"
ln -s "$tmp/st9" "$tmp/st9-link"
ssave "$tmp/st9" --facts "$SFACTS" --model "$SMIN" --save --store "$tmp/st9-link" --slug invoice-export > /dev/null 2>&1
[ $? = 0 ] && [ -f "$tmp/st9/invoice-export/strategy.v1.json" ]
ok $? "render: a --store that resolves to strategy.dir is accepted"
HARNESS_CONFIG_JSON="$tmp/no-such-config.json" srender --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > "$tmp/save-default.out" 2>&1
[ $? = 0 ] && grep -qxF "$HOME/.local/state/harness/strategy/invoice-export/strategy.md" "$tmp/save-default.out"
ok $? "render: without a rendered config --save uses the default strategy.dir, as strategy-facts.sh does"
# shellcheck disable=SC2088  # a literal ~ in strategy.dir is what the renderer expands
ssave "~/maps" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > "$tmp/save-tilde.out" 2>&1
[ $? = 0 ] && grep -qxF "$HOME/maps/invoice-export/strategy.md" "$tmp/save-tilde.out"
ok $? "render: strategy.dir ~/maps expands from HOME"
mkdir -p "$tmp/hub/build"; jq -n --arg d "$tmp/st10" '{strategy: {dir: $d}}' > "$tmp/hub/build/config.json"
(unset HARNESS_CONFIG_JSON; HARNESS_HOME="$tmp/hub" srender --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > /dev/null 2>&1)
[ $? = 0 ] && [ -f "$tmp/st10/invoice-export/strategy.v1.json" ]
ok $? "render: without HARNESS_CONFIG_JSON the config is <HARNESS_HOME>/build/config.json"
mkdir -p "$tmp/rel"
_pwd=$PWD; cd "$tmp/rel" || exit 1
HARNESS_CONFIG_JSON="$(scfg maps)" susage save-dir-relative 'strategy\.dir in .* is "maps", a relative path' "$tmp/rel/maps" \
  --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export
cd "$_pwd" || exit 1
jq -n '{strategy: {dir: 7}}' > "$tmp/cfg-num.json"
HARNESS_CONFIG_JSON="$tmp/cfg-num.json" susage save-dir-number 'strategy\.dir in .* is 7, not a directory path' "" \
  --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export
HARNESS_CONFIG_JSON="$(scfg "   ")" susage save-dir-blank 'strategy\.dir in .* is "   ", not a directory path' "" \
  --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export

# --out-dir: a planted symlink is refused, never followed; a directory of another user is refused
mkdir -p "$tmp/srender/planted"; ln -s "$tmp/victim.md" "$tmp/srender/planted/strategy.md"
susage out-dir-symlink 'planted/strategy\.md is a symlink; the renderer never writes through one' "$tmp/victim.md" \
  --facts "$SFACTS" --model "$SMIN" --out-dir "$tmp/srender/planted"
[ "$(ls -A "$tmp/srender/planted")" = strategy.md ]; ok $? "render: a refused --out-dir with a planted symlink gets no file"
sys_tmp=$("$SPY" -c 'import tempfile; print(tempfile.gettempdir())')
foreign=""
for d in "$sys_tmp/.X11-unix" "$sys_tmp/.ICE-unix"; do
  if [ -d "$d" ] && [ ! -O "$d" ]; then foreign=$d; break; fi
done
if [ -n "$foreign" ]; then   # only where the system temp directory holds a directory of another user
  susage out-dir-foreign "is another user's or writable by others" "" --facts "$SFACTS" --model "$SMIN" --out-dir "$foreign"
fi

# ------------------------------------------------------------------ strategy.html (safety sensor)
# The page is opened from disk in a browser, so it must load nothing and run nothing but its own
# viewer: the CSP is pinned, every external reference is absent, the map's text can never leave
# the JSON block, and viewer.js uses no markup or network sink. No test runs JavaScript.
# the pinned policy; %s is the base64 sha256 of the page's inline viewer script, recomputed per page below
SCSP="default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-%s'; base-uri 'none'; form-action 'none'"
SV="$S/viewer"
SHTMLS="minimal full revision dated layout-linear layout-diamond layout-disconnected layout-fanout layout-tie injection rewrite"
cat > "$tmp/html-check.py" <<'PY'
import base64, hashlib, json, re, sys
mode, csp = sys.argv[1], sys.argv[2]
OPEN = '<script type="application/json" id="strategy-data">\n'
def parts(path):
    page = open(path, encoding="utf-8").read()
    start = page.index(OPEN) + len(OPEN)
    end = page.index("\n</script>", start)
    return page, page[start:end], page[:start] + page[end:]
def unescape(block):
    for raw, esc in (("&", "\\u0026"), ("<", "\\u003c"), (">", "\\u003e"), (" ", "\\u2028"), (" ", "\\u2029")):
        block = block.replace(esc, raw)
    return block
bad = []
for d in sys.argv[3:]:
    page, block, outside = parts(d + "/strategy.html")
    data = open(d + "/strategy.json", encoding="utf-8").read()
    if mode == "csp":
        # the CSP meta is the first element of <head>, verbatim, and the only one
        m = re.match(r'<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta http-equiv="Content-Security-Policy" content="([^"]*)">\n', page)
        # the hash the browser computes: the exact text between the viewer's <script> and </script>
        scripts = re.findall(r"<script>(.*?)</script>", page, flags=re.S)
        want = csp % base64.b64encode(hashlib.sha256(scripts[-1].encode("utf-8")).digest()).decode() if scripts else None
        if not m or m.group(1) != want or page.lower().count("content-security-policy") != 1 or page.count("<head>") != 1:
            bad.append(d + ": the CSP meta is not the first element of <head> with the pinned policy and the viewer's hash")
        if len(scripts) != 1 or (m and "'unsafe-inline'" in m.group(1).split("script-src")[1].split(";")[0]):
            bad.append(d + ": the page must run exactly one inline script, allowed by its hash, never by 'unsafe-inline'")
    elif mode == "external":
        low = page.lower()
        for pat in (r'''\b(?:src|href|action|formaction|xlink:href|poster|data)\s*=\s*["']?\s*(?:[a-z][a-z0-9+.-]*:|//)''',
                    r"url\s*\(", r"@import", r"<\s*(?:link|iframe|object|embed|base|form|img|frame|meta\s+http-equiv=.refresh)\b"):
            m = re.search(pat, low)
            if m:
                bad.append("%s: external reference %r" % (d, m.group(0)))
    elif mode == "structure":
        # exactly the page's own elements: two script, one style; no comment, no raw line separator
        low = page.lower()
        counts = {"<script": 2, "</script": 2, "<style": 1, "</style": 1, "<!--": 0, "-->": 0, " ": 0, " ": 0}
        for k, want in counts.items():
            if low.count(k) != want:
                bad.append("%s: %r occurs %d times, want %d" % (d, k, low.count(k), want))
        if re.search(r"[<>&  ]", block):
            bad.append(d + ": the JSON block carries a raw < > & U+2028 or U+2029")
        if json.loads(block) != json.loads(data) or unescape(block) + "\n" != data:
            bad.append(d + ": the JSON block is not strategy.json (escaped)")
    elif mode == "injection":
        model = json.loads(data)
        text = json.dumps(model, ensure_ascii=False)
        needles = ["</script>", "<img src=x onerror=alert(1)>", "javascript:alert(1)", "-->", "<!--", " ", " ",
                   "</style>", "</SCRIPT >", "onerror", "alert(1)"]
        for n in needles:
            if n not in text:
                bad.append("%s: the fixture lost %r (the row would prove nothing)" % (d, n))
            # the page's own closing tags are pinned by count in the structure check (and below)
            if n.lower() in outside.lower() and n.lower() not in ("</script>", "</style>"):
                bad.append("%s: %r appears outside the JSON block" % (d, n))
            if any(c in n for c in "<>&  ") and n in block:
                bad.append("%s: %r appears unescaped in the JSON block" % (d, n))
        # the page's own closing script tags are the only ones outside the block
        if outside.lower().count("</script") != 2 or outside.lower().count("</style") != 1:
            bad.append(d + ": an extra closing script or style tag outside the JSON block")
        if json.loads(block) != model:
            bad.append(d + ": the JSON block does not parse back to strategy.json")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
shtml() { local mode=$1 desc=$2 dirs="" n; for n in $SHTMLS; do dirs="$dirs $D/$n"; done
  # shellcheck disable=SC2086  # one argument per render directory
  python3 "$tmp/html-check.py" "$mode" "$SCSP" $dirs > "$tmp/shtml-$mode.out" 2>&1; ok $? "render: $desc"
  [ -s "$tmp/shtml-$mode.out" ] && sed 's/^/  /' "$tmp/shtml-$mode.out"; }
shtml csp       "every strategy.html starts its <head> with the pinned CSP meta (script-src the viewer's sha256, base-uri and form-action 'none')"
shtml external  "no strategy.html carries an external reference (src/href with a scheme or //, url(, @import, link, iframe, object, embed, base, form, img)"
shtml structure "every strategy.html has only its own script and style elements and a JSON block that is strategy.json, escaped"
python3 "$tmp/html-check.py" injection "$SCSP" "$D/injection" > "$tmp/shtml-inj.out" 2>&1
ok $? "render: an injected </script>, <img onerror>, javascript:, <!--, --> and U+2028 stay escaped inside the JSON block and parse back to strategy.json"
[ -s "$tmp/shtml-inj.out" ] && sed 's/^/  /' "$tmp/shtml-inj.out"
PYTHONDONTWRITEBYTECODE=1 "$SPY" -c 'import importlib.util, sys
spec = importlib.util.spec_from_file_location("r", sys.argv[1]); mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
sys.exit(0 if mod.CSP_TEMPLATE == sys.argv[2] else 1)' "$SR" "$SCSP"
ok $? "render: the renderer's CSP_TEMPLATE is the pinned policy"
# the planted-script probe: a page whose viewer script changed after rendering no longer matches its hash
mkdir -p "$tmp/csp-probe"; sed 's/"use strict";/"use strict"; var injected = 1;/' "$D/minimal/strategy.html" > "$tmp/csp-probe/strategy.html"
cp "$D/minimal/strategy.json" "$tmp/csp-probe/strategy.json"
! python3 "$tmp/html-check.py" csp "$SCSP" "$tmp/csp-probe" > /dev/null 2>&1
ok $? "render: the CSP check fails on a page whose inline script differs from its hash"
size=$(wc -c < "$D/full/strategy.html" | tr -d ' ')
[ "$size" -lt 300000 ]; ok $? "render: the full fixture's strategy.html stays under 300 kB ($size bytes)"

# viewer.js and viewer.css: a static scan for markup and network sinks (no JavaScript is run)
cat > "$tmp/viewer-scan.py" <<'PY'
import re, sys
JS = [r"innerHTML", r"outerHTML", r"insertAdjacentHTML", r"document\s*\.\s*write", r"\beval\s*\(", r"\bnew\s+Function\b",
      r"\bFunction\s*\(", r"\bset(?:Timeout|Interval)\s*\(\s*[\"'`]", r"\bfetch\s*\(", r"XMLHttpRequest", r"WebSocket",
      r"EventSource", r"sendBeacon", r"\bimport\s*\(", r"importScripts", r"\blocation\s*(?:\.\s*\w+\s*)?=(?!=)",
      r"\blocation\s*\.\s*(?:assign|replace|reload)\s*\(", r"\bwindow\s*\.\s*open\s*\(", r"\bopen\s*\(", r"javascript:",
      r"DOMParser", r"createContextualFragment", r"srcdoc", r"setAttribute\s*\(\s*[\"'](?:on|href|src|xlink)",
      r"\.on[a-z]+\s*=(?!=)", r"\bWorker\s*\(", r"postMessage",
      r"\.\s*(?:src|href|action|formAction)\s*=(?!=)", r"\[\s*[\"'][^\"']*[\"']\s*\+", r"\bwindow\s*\[",
      r"sessionStorage|indexedDB|document\s*\.\s*cookie|\bcaches\s*\.|openDatabase"]
CSS = [r"url\s*\(", r"@import", r"expression\s*\(", r"javascript:", r"@font-face"]
bad = []
for path in sys.argv[1:]:
    text = open(path, encoding="utf-8").read()
    for pat in (CSS if path.endswith(".css") else JS):
        for m in re.finditer(pat, text):
            bad.append("%s:%d: %r" % (path, text.count("\n", 0, m.start()) + 1, m.group(0)))
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
python3 "$tmp/viewer-scan.py" "$SV/viewer.js" "$SV/viewer.css" > "$tmp/vscan.out" 2>&1
ok $? "render: viewer.js uses no markup, eval, timer-string, network, navigation or storage sink but localStorage (no cookie, sessionStorage, indexedDB, caches); viewer.css no url( or @import"
[ -s "$tmp/vscan.out" ] && sed 's/^/  /' "$tmp/vscan.out"
# the scan itself fires on each sink (a sensor that never fires proves nothing)
: > "$tmp/vscan-probe.out"
for probe in 'n.innerHTML = s;' 'document.write(s);' 'eval(s);' 'setTimeout("go()", 1);' 'fetch(u);' 'new XMLHttpRequest();' \
    'navigator.sendBeacon(u, s);' 'import(u);' 'location = u;' 'location.href = u;' 'window.open(u);' 'new Function(s);' \
    'n.onclick = f;' 'document.cookie = s;' 'window.sessionStorage.setItem(k, v);' 'indexedDB.open(n);' \
    'a.href = u;' 'img.src = u;' 'f.action = u;' 'b.formAction = u;' 'n["on" + "click"] = f;' "n['inner' + 'HTML'] = s;" \
    'window["ev" + "al"](s);' 'window[k](s);'; do
  printf '%s\n' "$probe" > "$tmp/probe.js"
  python3 "$tmp/viewer-scan.py" "$tmp/probe.js" > /dev/null 2>&1 || continue
  echo "$probe" >> "$tmp/vscan-probe.out"
done
printf 'a { background: url(x.png); }\n' > "$tmp/probe.css"; python3 "$tmp/viewer-scan.py" "$tmp/probe.css" > /dev/null 2>&1 && echo url >> "$tmp/vscan-probe.out"
printf '@import "x.css";\n' > "$tmp/probe.css"; python3 "$tmp/viewer-scan.py" "$tmp/probe.css" > /dev/null 2>&1 && echo import >> "$tmp/vscan-probe.out"
[ ! -s "$tmp/vscan-probe.out" ]; ok $? "render: the viewer scan flags every planted sink"
[ -s "$tmp/vscan-probe.out" ] && sed 's/^/  missed: /' "$tmp/vscan-probe.out"
grep -qF '"use strict";' "$SV/viewer.js" && grep -qF 'createElementNS' "$SV/viewer.js" && grep -qF 'textContent' "$SV/viewer.js" \
  && grep -qF 'getElementById("strategy-data")' "$SV/viewer.js" && grep -qF 'registerView("path", "Path map", renderPathMap);' "$SV/viewer.js" \
  && [ "$(head -c 2 "$SV/viewer.js")" = '/*' ] && tail -1 "$SV/viewer.js" | grep -qxF '}());'
ok $? "render: viewer.js is one strict IIFE that reads #strategy-data, draws with createElementNS and textContent, and registers the path map"
# svg() sets only the attribute names of SVG_ATTRS, a list with no event handler, href, src or xlink:href,
# and el() sets no attribute at all (class and text only)
"$SPY" - "$SV/viewer.js" > "$tmp/svgattrs.out" 2>&1 <<'PY'
import re, sys
js = open(sys.argv[1], encoding="utf-8").read()
bad = []
m = re.search(r"var SVG_ATTRS = \[([^\]]*)\];", js)
names = re.findall(r'"([^"]+)"', m.group(1)) if m else []
if not names:
    bad.append("no SVG_ATTRS list")
for n in names:
    if n.lower().startswith("on") or n.lower() in ("href", "src", "xlink:href", "style", "action", "formaction"):
        bad.append("SVG_ATTRS allows %s" % n)
f = re.search(r"\n  function svg\(tag, attrs\) \{\n(.*?)\n  \}\n", js, flags=re.S)
if not f or "SVG_ATTRS.indexOf(k) < 0" not in f.group(1) or "throw new Error" not in f.group(1):
    bad.append("svg() does not refuse an attribute outside SVG_ATTRS")
e = re.search(r"\n  function el\(tag, cls, text\) \{\n(.*?)\n  \}\n", js, flags=re.S)
if not e or "setAttribute" in e.group(1) or re.search(r"\.\s*(?!className|textContent)[A-Za-z]+\s*=(?!=)", e.group(1)):
    bad.append("el() sets something other than className and textContent")
used = set(re.findall(r'svg\("[a-z]+", \{([^}]*)\}', js, flags=re.S))
keys = set()
for u in used:
    keys |= set(re.findall(r'"([a-z-]+)"\s*:', u))                       # quoted keys
    keys |= set(re.findall(r'\b([a-z]+)\s*:', re.sub(r'"[^"]*"', '""', u)))   # bare keys, strings removed
missing = sorted(keys - set(names))
if missing:
    bad.append("svg() is called with %s, not in SVG_ATTRS" % ", ".join(missing))
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
ok $? "render: viewer.js svg() sets only the SVG_ATTRS names (no on*, href, src, xlink:href) and el() no attribute$( [ -s "$tmp/svgattrs.out" ] && printf ' (%s)' "$(head -1 "$tmp/svgattrs.out")")"
# every map keyed by an id is made with Object.create(null): an id such as constructor never reads a prototype
idx_bad=""
for v in byId coveredBy reliedBy dependents risksByStep assumptions critical statuses memory printRenderers; do
  grep -qE "(var )?$v = Object\.create\(null\);" "$SV/viewer.js" || idx_bad="$idx_bad $v(not Object.create(null))"
  grep -qE "\b$v = \{" "$SV/viewer.js" && idx_bad="$idx_bad $v(= {)"
done
[ -z "$idx_bad" ]; ok $? "render: viewer.js creates every id-keyed index map with Object.create(null)${idx_bad:+ —$idx_bad}"

# localStorage is the viewer's only storage (step status, theme), and storage may be disabled for a
# page opened from disk: a static heuristic, documented in viewer.js, requires every line that
# names localStorage (block comments removed) to be a one-line `try { … } catch (` block
cat > "$tmp/storage-scan.py" <<'PY'
import re, sys
bad = []
for path in sys.argv[1:]:
    text = re.sub(r"/\*.*?\*/", lambda m: "\n" * m.group(0).count("\n"), open(path, encoding="utf-8").read(), flags=re.S)
    for n, line in enumerate(text.split("\n"), 1):
        if "localStorage" in line and not re.match(r"\s*try \{.*\blocalStorage\b.*\} catch \(", line):
            bad.append("%s:%d: localStorage outside a one-line try block: %s" % (path, n, line.strip()))
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
python3 "$tmp/storage-scan.py" "$SV/viewer.js" > "$tmp/sscan.out" 2>&1 && grep -qF 'try { value = window.localStorage.getItem(key); }' "$SV/viewer.js"
ok $? "render: every localStorage access in viewer.js sits in a one-line try block (storage disabled on file:// keeps working)"
[ -s "$tmp/sscan.out" ] && sed 's/^/  /' "$tmp/sscan.out"
printf 'var v = window.localStorage.getItem(k);\n' > "$tmp/probe.js"
printf 'try {\n  localStorage.setItem(k, v);\n} catch (e) {}\n' > "$tmp/probe2.js"
! python3 "$tmp/storage-scan.py" "$tmp/probe.js" > /dev/null 2>&1 && ! python3 "$tmp/storage-scan.py" "$tmp/probe2.js" > /dev/null 2>&1
ok $? "render: the storage scan flags an unguarded and a multi-line localStorage access"
grep -qF 'var STORE_PREFIX = "strategy-map:";' "$SV/viewer.js" && grep -qF 'return STORE_PREFIX + ctx.model.slug + ":" + name;' "$SV/viewer.js" \
  && [ "$(grep -oE 'store(Get|Set)\("[a-z]+"' "$SV/viewer.js" | sed -E 's/.*"([a-z]+)"/\1/' | sort -u | tr '\n' ' ')" = "status theme " ]
ok $? "render: viewer.js keeps only the status and theme, under strategy-map:<slug>: keys"
# the views: four, registered in print order, each with its empty state where the map may have none
grep -E '^  registerView\(' "$SV/viewer.js" | sed -E 's/^  registerView\("([a-z]+)", "([^"]+)".*/\1=\2/' | tr '\n' ' ' > "$tmp/views.out"
[ "$(cat "$tmp/views.out")" = "path=Path map options=Options risks=Risks assumptions=Assumptions " ]
ok $? "render: viewer.js registers Path map, Options, Risks and Assumptions in that order ($(cat "$tmp/views.out"))"
grep -qF '"No risks recorded in this map."' "$SV/viewer.js" && grep -qF '"No assumptions recorded in this map."' "$SV/viewer.js" \
  && jq -e '(.risks | length) == 0 and (.assumptions | length) == 0 and (.options | length) == 2' "$D/minimal/strategy.json" > /dev/null \
  && grep -qF '"risks": []' "$D/minimal/strategy.html" && grep -qF '"assumptions": []' "$D/minimal/strategy.html"
ok $? "render: a map with no risks, no assumptions and two options renders (minimal), and the viewer has their empty states"
grep -qF 'addEventListener("beforeprint", buildPrint)' "$SV/viewer.js" && grep -qF '@media print' "$SV/viewer.css" \
  && grep -qF 'body.is-printing .sm-print { display: block; }' "$SV/viewer.css" && grep -qF '.sm-print { display: none; }' "$SV/viewer.css"
ok $? "render: print lays every view out in sequence (built on beforeprint, shown only by @media print)"
# a large map: 60 steps in 6 phases, a chain with skip edges, stays under the size bound
python3 - "$SMIN" > "$tmp/sv-sixty.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
phases, n = [], 0
for p in range(1, 7):
    steps = []
    for _ in range(10):
        n += 1
        st = {"id": "S%d" % n, "title": "Step %d of the large map with a longer title" % n,
              "deliverable": "deliverable %d" % n, "exit_criteria": ["exit %d" % n], "next_skill": "manual",
              "rationale": "Rationale for step %d." % n}
        if n > 1:
            st["depends_on"] = ["S%d" % (n - 1)] + (["S%d" % (n - 3)] if n > 3 and n % 4 == 0 else [])
        if n == 60:
            st["covers"] = ["SC1"]
        steps.append(st)
    phases.append({"id": "P%d" % p, "title": "Phase %d" % p, "horizon": ["now", "next", "later"][min(p - 1, 2)],
                   "steps": steps})
m["phases"] = phases
json.dump(m, sys.stdout, indent=1)
PY
srender --facts "$SFACTS" --model "$tmp/sv-sixty.json" --out-dir "$tmp/srender/sixty" > "$tmp/sixty.err" 2>&1
size=$(wc -c < "$tmp/srender/sixty/strategy.html" 2>/dev/null | tr -d ' ')
[ "$(jq '[.phases[].steps[]] | length' "$tmp/srender/sixty/strategy.json" 2>/dev/null)" = 60 ] && [ "${size:-300000}" -lt 300000 ]
ok $? "render: a 60-step map renders and its strategy.html stays under 300 kB (${size:-no page} bytes)"
[ -s "$tmp/srender/sixty/strategy.html" ] || sed 's/^/  /' "$tmp/sixty.err"

# a viewer file that could end its inline element is refused (exit 2, nothing written): a copy of the
# renderer beside a copy of the viewer, so the real files stay untouched
svbad() {
  local name=$1 file=$2 text=$3 want=$4 vr="$tmp/vr-$1" rc
  cases=$((cases + 1))
  mkdir -p "$vr"; cp "$SR" "$vr/render-strategy.py"; cp -R "$SV" "$vr/viewer"
  if [ "$text" = DELETE ]; then rm -f "$vr/viewer/$file"; else printf '%s\n' "$text" >> "$vr/viewer/$file"; fi
  PATH="$tmp/nopath" "$SPY" "$vr/render-strategy.py" --facts "$SFACTS" --model "$SMIN" --out-dir "$tmp/srender/vbad-$name" --check \
    > /dev/null 2> "$tmp/svbad-$name.err"; rc=$?
  if [ "$rc" = 2 ] && grep -qE -- "$want" "$tmp/svbad-$name.err" && [ ! -e "$tmp/srender/vbad-$name" ]; then
    echo "PASS render refuses a viewer file with $name (exit 2)"
  else echo "FAIL render refuses a viewer file with $name (exit $rc)"; sed 's/^/  /' "$tmp/svbad-$name.err"; fail=1; fi
}
svbad close-script viewer.js  'var s = "</SCRIPT>";' 'strategy: the viewer file .*/viewer/viewer\.js contains "</SCRIPT", which would end its inline element'
svbad close-style  viewer.css '/* </style> */'      'the viewer file .*/viewer/viewer\.css contains "</style"'
svbad comment-js   viewer.js  'var c = "<!--";'     'the viewer file .*/viewer/viewer\.js contains "<!--"'
svbad missing-css  viewer.css DELETE                'strategy: cannot read the viewer file .*/viewer/viewer\.css'
mkdir -p "$tmp/vr-store"
HARNESS_CONFIG_JSON="$(scfg "$tmp/vr-store")" PATH="$tmp/nopath" "$SPY" "$tmp/vr-close-script/render-strategy.py" --facts "$SFACTS" --model "$SMIN" --save --slug invoice-export > /dev/null 2>&1
[ $? = 2 ] && [ -z "$(ls -A "$tmp/vr-store")" ]; ok $? "render: --save with a refused viewer file writes nothing in the store"
PATH="$tmp/nopath" "$SPY" "$tmp/vr-close-script/render-strategy.py" --facts "$SFACTS" --model "$SMIN" --check > /dev/null 2>&1
ok $? "render: --check alone writes no page, so it does not read the viewer"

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
