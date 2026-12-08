#!/usr/bin/env bash
# Golden tests for plan-epic: epic-facts.sh against the fixture-routed jira and gh stubs of
# bundles/product/tests/stubs in throw-away git repositories (golden/ef-*.txt: `# exit / # stderr /
# # stdout / # calls:`), render-epic.py (golden/render-*/: dry-run.md, plan.json, run.json, the
# per-item render-ticket models and the create.sh lines the REAL render-ticket writes from them),
# its rejections, --read-prd (the write-prd contract: fixtures/prd-model-v1.json is a copy of
# write-prd's canonical model and must stay identical), --roadmap (golden/roadmap-*.md), and a
# simulated creation run against the stubs with epic-progress.py: the epic first, a read-back
# between creates, the stop on the first failure with an exact report of what exists.
# The stub call log of the facts, dry-run and roadmap runs must hold read verbs only.
# UPDATE=1 rewrites golden files (review the diff); KEEP=1 keeps the sandbox.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
EF="$here/../epic-facts.sh"; RE="$here/../render-epic.py"; EP="$here/../epic-progress.py"
hub=$(cd "$here/../../../../../.." && pwd)
RT_SRC="$hub/bundles/ticket-workflow/skills/create-ticket/scripts/render-ticket.py"
WP="$hub/bundles/product/skills/write-prd/scripts"
# shellcheck source=../../../../tests/stubs/lib.sh
. "$here/../../../../tests/stubs/lib.sh"
pd_init "$here"   # hermetic: HARNESS_CONFIG_JSON=/dev/null, empty HOME, stubbed CLIs; sets tmp, fail, cases
# render-ticket on PATH as `harness apply` links it (ticket-workflow [provides] bin): the real renderer
mkdir -p "$tmp/rtbin"; python3 -c "import os, sys; os.symlink(sys.argv[1], sys.argv[2])" "$RT_SRC" "$tmp/rtbin/render-ticket"
PATH="$tmp/rtbin:$PATH"
M="$FIXT/prd-model-v1.json"; PLAN="$FIXT/plan-v1.json"

# ------------------------------------------------------------------ the PRD contract
ck "contract: fixtures/prd-model-v1.json is identical to write-prd's canonical model (change both skills together)" \
  cmp -s "$M" "$WP/tests/fixtures/prd-model-v1.json"

# ------------------------------------------------------------------ epic-facts.sh
R="$tmp/repos"
pd_repo "$R/jira"   "git@github.com:owner/repo.git" "$FIXT/repos/jira"     # [repo] tracker jira, project PROJ
pd_repo "$R/github" "git@github.com:owner/repo.git" "$FIXT/repos/github"   # [repo] tracker github-issues
pd_repo "$R/owns"   "git@github.com:owner/repo.git" "$FIXT/repos/owns"
pd_repo "$R/bare"   "git@github.com:owner/repo.git"
pd_run ef-jira-declared     0 -            "$R/jira"   "$EF"
pd_run ef-jira-project      0 -            "$R/bare"   "$EF" --project PROJ
pd_run ef-jira-roadmap      0 -            "$R/jira"   "$EF" --roadmap
pd_run ef-github-repo       0 -            "$R/bare"   "$EF" --repo owner/repo
pd_run ef-github-declared   0 -            "$R/github" "$EF" --roadmap
pd_run ef-no-target         0 -            "$R/bare"   "$EF"
pd_run ef-mismatch          0 -            "$R/github" "$EF" --project PROJ
pd_run ef-jira-unauth       0 jira-unauth  "$R/bare"   "$EF" --project PROJ
pd_run ef-not-creatable     0 -            "$R/bare"   "$EF" --project RO
pd_run ef-gh-no-label       0 gh-no-label  "$R/bare"   "$EF" --repo owner/repo
pd_run ef-gh-read-only      0 gh-read-only "$R/bare"   "$EF" --repo owner/repo
PATH="$tmp/rtbin:$SYSBIN" \
  pd_run ef-cli-missing     0 -            "$R/bare"   "$EF" --project PROJ
PATH="$pd_stubs/bin:$SYSBIN" \
  pd_run ef-render-ticket-missing 0 -      "$R/bare"   "$EF" --project PROJ
pd_run ef-repo-owns         0 -            "$R/owns"   "$EF" --project PROJ
pd_run ef-usage             1 -            "$R/bare"   "$EF" --project
pd_run ef-both              1 -            "$R/bare"   "$EF" --project PROJ --repo owner/repo
pd_run ef-bad-option        1 -            "$R/bare"   "$EF" --repo=not-a-token
pd_run ef-positional        1 -            "$R/bare"   "$EF" 'https://example.com/prd?token=not-a-token'

A="$tmp/calls.all"
bad=$(grep '^jira ' "$A" | grep -vE '^jira (whoami|api /rest/api/2/[^ ]+)$' | head -3)
ck "epic-facts: jira calls are whoami and api GETs${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep '^gh ' "$A" | grep -vE '^gh (auth status --hostname [^ ]+|api user|repo view( [^ ]+)? --json [a-zA-Z,]+|label list -R [^ ]+ --json name --limit 200|api repos/[^ ]+/milestones\?state=open&per_page=100|issue list -R [^ ]+ --state open --json number,title,milestone,url --limit 200)$' | head -3)
ck "epic-facts: gh calls are reads (auth status, api user, repo view, label list, milestones, issue list)${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep -E -- ' (create|edit|set|transition|label add|link|comment|upload|close|delete|import|-f|--field|--raw-field|--input|-X|--method)( |=|$)' "$A" | head -3)
ck "epic-facts: no write verbs or flags in any call${bad:+ — $bad}" [ -z "$bad" ]
ck "epic-facts: no glab or gdoc call" sh -c "! grep -qE '^(glab|gdoc) ' '$A'"
ck "epic-facts: an option value or positional argument is never echoed (a URL may carry a token)" \
  sh -c "! grep -rq 'not-a-token' '$tmp/run'"
ck "epic-facts: an owned repository reads nothing" [ ! -s "$tmp/run/ef-repo-owns/calls" ]
ck "epic-facts: the declared tracker and project are used (provider_source repo)" \
  [ "$(jq -c '[.provider, .provider_source, .project, .epic_type]' "$tmp/ef-jira-declared.out")" = '["jira","repo","PROJ","Epic"]' ]
ck "epic-facts: github-issues names the repository with gh repo view" \
  sh -c "grep -q '^gh repo view --json nameWithOwner' '$tmp/run/ef-github-declared/calls' && [ \"\$(jq -r .project '$tmp/ef-github-declared.out')\" = owner/repo ]"
ck "epic-facts: missing render-ticket is an error naming the ticket-workflow bundle" \
  [ "$(jq -r '[.errors[] | select(.source == "render-ticket")][0] | .code + " " + (.message | test("ticket-workflow bundle") | tostring)' "$tmp/ef-render-ticket-missing.out")" = "not-installed true" ]
ck "epic-facts: a missing tracker CLI is an error naming its bundle" \
  [ "$(jq -r '.errors[0].code + " " + (.errors[0].message | test("jira bundle") | tostring)' "$tmp/ef-cli-missing.out")" = "not-installed true" ]
ck "epic-facts: unauthenticated names the login" \
  [ "$(jq -r '.errors[0].code + " " + (.errors[0].message | test("jira whoami") | tostring)' "$tmp/ef-jira-unauth.out")" = "unauthenticated true" ]
ck "epic-facts: a flag against the declared tracker is a mismatch" [ "$(jq -r '.errors[0].code' "$tmp/ef-mismatch.out")" = tracker-mismatch ]
ck "epic-facts: no flag and no declaration is no-target" [ "$(jq -r '.errors[0].code' "$tmp/ef-no-target.out")" = no-target ]
ck "epic-facts: a project the token cannot create in is an error; no Epic type is a warning" \
  sh -c "[ \"\$(jq -r '.errors[0].code' '$tmp/ef-not-creatable.out')\" = not-creatable ] && jq -e '.warnings[0] | test(\"no Epic issue type\")' '$tmp/ef-not-creatable.out' >/dev/null"
ck "epic-facts: a missing agent-drafted label is a warning naming the label create" \
  sh -c "jq -e '.warnings[0] | test(\"gh label create agent-drafted -R owner/repo\")' '$tmp/ef-gh-no-label.out' >/dev/null"
ck "epic-facts: the roadmap holds the open epics with their fixVersions (Jira)" \
  [ "$(jq -c '[.roadmap.items[] | [.ref, .versions]]' "$tmp/ef-jira-roadmap.out")" = '[["PROJ-100",["1.4.0"]],["PROJ-101",["1.5.0"]],["PROJ-102",[]],["PROJ-103",["1.4.0","2.0.0"]]]' ]
ck "epic-facts: the roadmap holds the open issues with their milestone, by number (GitHub)" \
  [ "$(jq -c '[.roadmap.items[] | [.ref, .versions]]' "$tmp/ef-github-declared.out")" = '[["#3",["v1.4"]],["#5",[]],["#7",["v2.0"]]]' ]
ck "epic-facts: no roadmap read without --roadmap" sh -c "! grep -qE 'search|issue list' '$tmp/run/ef-jira-declared/calls' '$tmp/run/ef-github-repo/calls'"
ck "epic-facts: never priorities or components (render-ticket would then demand a priority)" \
  sh -c "! jq -e 'has(\"priorities\") or has(\"components\")' '$tmp/ef-jira-declared.out' >/dev/null"

# ------------------------------------------------------------------ render-epic.py --read-prd
python3 "$RE" --read-prd "$M" > "$tmp/prd-read.json"
ck "read-prd: the canonical model, normalised (keys sorted)" sh -c "jq -S . '$M' | cmp -s - '$tmp/prd-read.json'"
mkdir -p "$tmp/prdrepo/docs/prd"; cp "$M" "$tmp/prdrepo/docs/prd/csv-export.json"; printf '# CSV export for reports\n' > "$tmp/prdrepo/docs/prd/csv-export.md"
python3 "$RE" --read-prd "$tmp/prdrepo/docs/prd/csv-export.md" | cmp -s - "$tmp/prd-read.json"
chk $? "read-prd: a .md whose sibling .json exists is read through the .json"
GD="$WP/tests/golden/render-default-sections/prd-gdoc.md"   # write-prd's Google Doc body, appendix included
python3 "$RE" --read-prd "$GD" | cmp -s - "$tmp/prd-read.json"
chk $? "read-prd: a write-prd Google Doc export is read through its appendix (the prd_extract block)"
sed -e 's/_/\\_/g' -e 's/(/\\(/g' -e 's/)/\\)/g' "$GD" > "$tmp/escaped.md"
python3 "$RE" --read-prd "$tmp/escaped.md" | cmp -s - "$tmp/prd-read.json"
chk $? "read-prd: the Markdown escapes of a Docs export are undone"
# rprd NAME WANT-ERE FILE: --read-prd must fail with stderr matching WANT-ERE
rprd() {
  cases=$((cases + 1))
  if python3 "$RE" --read-prd "$3" > /dev/null 2> "$tmp/rprd-$1.err"; then echo "FAIL read-prd $1 (should fail)"; fail=1
  elif ! grep -qE -- "$2" "$tmp/rprd-$1.err"; then echo "FAIL read-prd $1 (stderr should match /$2/)"; cat "$tmp/rprd-$1.err"; fail=1
  else echo "PASS read-prd $1"; fi
}
jq '.prd_model = 2' "$M" > "$tmp/prd-v2.json"; jq 'del(.slug)' "$M" > "$tmp/prd-noslug.json"
rprd model-2      'is not a prd_model 1 document \(prd\.prd_model: 2 is not one of 1\); /plan-epic reads prd_model 1 only' "$tmp/prd-v2.json"
rprd no-slug      'is not a prd_model 1 document \(prd: slug is missing\)' "$tmp/prd-noslug.json"
cp "$WP/tests/golden/render-default-sections/prd.md" "$tmp/no-appendix.md"   # no sibling .json
rprd no-appendix  'no "Machine-readable model \(write-prd\)" appendix in .*is it docs/prd/<slug>\.json' "$tmp/no-appendix.md"

# ------------------------------------------------------------------ render-epic.py: dry run + models
# rp NAME PLAN FACTS-CASE CONFIG [ARGS...]: render --check into $tmp/render/NAME, then the real
# render-ticket --check on every item; golden/render-NAME/ holds dry-run.md, plan.json, run.json,
# items/*/model.json and create-lines.txt (the create.sh lines in creation order)
export STUB_LOG="$tmp/render.calls"; : > "$STUB_LOG"
rp() {
  local name=$1 plan=$2 fc=$3 conf=$4 out="$tmp/render/$1" d prov=(); shift 4
  cases=$((cases + 1))
  [ "$conf" = - ] && conf=/dev/null || conf="$FIXT/$conf"
  if ! HARNESS_CONFIG_JSON=$conf python3 "$RE" --plan "$plan" --prd "$M" --facts "$tmp/$fc.out" --out-dir "$out" \
       --check --date 2026-12-08 "$@" > /dev/null 2> "$tmp/rp-$name.err"; then
    echo "FAIL render-$name"; cat "$tmp/rp-$name.err"; fail=1; return
  fi
  [ "$(jq -r .provider "$tmp/$fc.out")" = github ] && prov=(--provider github)
  : > "$out/create-lines.txt"
  for d in "$out"/items/*/; do
    d=${d%/}; [ -f "$d/model.json" ] || continue
    if ! render-ticket --model "$d/model.json" --facts "$tmp/$fc.out" --out-dir "$d" --check ${prov[@]+"${prov[@]}"} > /dev/null 2> "$tmp/rt.err"; then
      echo "FAIL render-$name: render-ticket --check $d"; cat "$tmp/rt.err"; fail=1
    fi
    cat "$d/create.sh" >> "$out/create-lines.txt"
  done
  mkdir -p "$tmp/gold/render-$name"
  (cd "$out" && find . -name model.json -o -name dry-run.md -o -name plan.json -o -name run.json -o -name create-lines.txt) |
    while IFS= read -r f; do mkdir -p "$tmp/gold/render-$name/$(dirname "$f")"; cp "$out/$f" "$tmp/gold/render-$name/$f"; done
  for f in dry-run.md run.json create-lines.txt; do pd_norm "$tmp/gold/render-$name/$f"; done
  if [ "${UPDATE:-0}" = 1 ]; then rm -rf "$GOLD/render-$name"; cp -R "$tmp/gold/render-$name" "$GOLD/render-$name"; echo "UPDATED render-$name"; return; fi
  if diff -ru "$GOLD/render-$name" "$tmp/gold/render-$name" > "$tmp/render-$name.diff"; then echo "PASS render-$name"
  else echo "FAIL render-$name"; head -40 "$tmp/render-$name.diff"; fail=1; fi
}
rp jira        "$PLAN" ef-jira-declared config-buckets-jira.json
rp github      "$PLAN" ef-github-repo   config-buckets-github.json
rp jira-plain  "$PLAN" ef-jira-project  -
J="$tmp/render/jira"; G="$tmp/render/github"
ck "render: the epic comes first, children with dependencies before dependents (C1, C2, C3 from plan order C1, C3, C2)" \
  [ "$(jq -r '[.items[].id] | join(",")' "$J/run.json")" = "epic,C1,C2,C3" ]
ck "render: classes map to the project's types (epic Epic, enhancement Story, chore Task)" \
  [ "$(jq -r '[.items[].type] | join(",")' "$J/run.json")" = "Epic,Story,Story,Task" ]
# lines FILE ERE N: FILE has exactly N lines and N of them match ERE
lines() { [ "$(wc -l < "$1")" -eq "$3" ] && [ "$(grep -cE -- "$2" "$1")" -eq "$3" ]; }
LBL_J="--field 'labels=\\[\"agent-drafted\"\\]'"
ck "render: every create.sh (Jira) is one jira create carrying agent-drafted" lines "$J/create-lines.txt" "^jira create PROJ .* $LBL_J" 4
ck "render: every create.sh (GitHub) is one gh issue create -l agent-drafted" lines "$G/create-lines.txt" '^gh issue create -R owner/repo .* -l agent-drafted' 4
ck "render: the Jira epic carries its Epic Name field (render-ticket's requirement)" grep -q "customfield_21205=CSV export for reports" "$J/items/01-epic/create.sh"
ck "render: the GitHub epic lists the children as a checklist" \
  sh -c "grep -qx -- '- \[ \] C1 Add a CSV export action to every report' '$G/items/01-epic/body.md' && grep -qx -- '- \[ \] C3 Document the CSV export for report users' '$G/items/01-epic/body.md'"
ck "render: GitHub enhancement children get the repository's enhancement label, chores none" \
  sh -c "grep -q -- '-l agent-drafted,enhancement' '$G/items/02-C1/create.sh' && grep -q -- '-l agent-drafted\$' '$G/items/04-C3/create.sh'"
# no closing keyword in any create.sh or body (the core CLOSING_RE, read from the renderer)
python3 - "$RE" "$J" "$G" > "$tmp/closing.out" <<'PY'
import os, re, sys
src = open(sys.argv[1]).read()
kw = re.search(r'^CLOSING_KEYWORDS = r"(.*)"$', src, re.M).group(1)
rx = re.compile(r"\b(?i:" + kw + r")\b:?\s+(?i:issues?\s+)?(#\d+|[\w.-]+/[\w.-]+#\d+|[A-Z][A-Z0-9_]*-\d+)")
for root in sys.argv[2:]:
    for dp, _, fns in os.walk(root):
        for fn in fns:
            if fn in ("create.sh", "description.txt", "body.md"):
                m = rx.search(open(os.path.join(dp, fn)).read())
                if m:
                    print("%s: %s" % (os.path.join(dp, fn), m.group(0)))
PY
ck "render: no closing keyword in any create.sh, description or body$(head -1 "$tmp/closing.out" | sed 's/^/ — /')" [ ! -s "$tmp/closing.out" ]
ck "render: no Priority, Rank, due date or fixVersion/milestone in any create command" \
  sh -c "! grep -qiE 'priority|rank|duedate|fixVersions|--milestone| -m ' '$J/create-lines.txt' '$G/create-lines.txt'"
FV_C1="jira set <C1 key> fixVersions '[{\"name\":\"1.4.0\"}]'"
ck "render: the horizon is shown with its versions (an unknown one marked)" grep -qF '| next → 1.5.0, 1.6.0 (not open in PROJ) |' "$J/dry-run.md"
ck "render: the fixVersion command is printed for the human, never run" grep -qxF "$FV_C1" "$J/dry-run.md"
ck "render: GitHub horizons print gh issue edit --milestone for the human" grep -qF "gh issue edit <C2 number> -R owner/repo --milestone v1.5" "$G/dry-run.md"
ck "render: without buckets no version commands are printed" sh -c "! grep -q 'fixVersions' '$tmp/render/jira-plain/dry-run.md' && grep -q 'now (no version mapped)' '$tmp/render/jira-plain/dry-run.md'"
ck "render: before the epic exists, children say it is created first" grep -q "Part of the epic created first by this plan" "$J/items/02-C1/description.txt"
# --epic-ref: the children's models again, mentioning the created epic; the epic's directory untouched
cp -R "$J" "$tmp/epicref"
HARNESS_CONFIG_JSON="$FIXT/config-buckets-jira.json" python3 "$RE" --plan "$PLAN" --prd "$M" --facts "$tmp/ef-jira-declared.out" \
  --out-dir "$tmp/epicref" --check --date 2026-12-08 --epic-ref PROJ-200 > /dev/null 2> "$tmp/epicref.err"
chk $? "render: --epic-ref re-renders the children of a dry run"
ck "render: --epic-ref children mention the epic in the body and as related" \
  sh -c "for c in 02-C1 03-C2 04-C3; do jq -e '(.related == [\"PROJ-200\"]) and (.motivation | test(\"Part of the epic PROJ-200 for\"))' '$tmp/epicref/items/'\$c'/model.json' >/dev/null || exit 1; done"
ck "render: --epic-ref leaves the epic item as rendered" cmp -s "$J/items/01-epic/model.json" "$tmp/epicref/items/01-epic/model.json"
ck "render: --epic-ref changes nothing else in a child model" \
  sh -c "[ \"\$(jq -c 'del(.related, .motivation)' '$J/items/02-C1/model.json')\" = \"\$(jq -c 'del(.related, .motivation)' '$tmp/epicref/items/02-C1/model.json')\" ]"
jq '.children[0].summary = "Something else entirely"' "$PLAN" > "$tmp/plan-changed.json"
python3 "$RE" --plan "$tmp/plan-changed.json" --prd "$M" --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/epicref" --check \
  --epic-ref PROJ-200 > /dev/null 2> "$tmp/changed.err"; rc=$?
ok=1; [ "$rc" = 1 ] && grep -q 'the plan changed since the dry run' "$tmp/changed.err" && ok=0
chk "$ok" "render: --epic-ref refuses a plan that changed since the dry run"

# ------------------------------------------------------------------ render-epic.py: rejections
var() { jq "$2" "$PLAN" > "$tmp/var-$1.json" || { echo "FAIL setup: variant $1"; exit 1; }; }
var closing        '.children[0].description += " Fixes #12."'
var closing-epic   '.epic.goal = "Closes PROJ-9: export reports."'
var unknown-req    '.children[0].requirements = ["R9"]'
var unknown-dep    '.children[0].depends_on = ["C9"]'
var self-dep       '.children[0].depends_on = ["C1"]'
var cycle          '.children[0].depends_on = ["C3"]'
var priority       '.children[0].priority = "High"'
var rank           '.children[1].rank = 1'
var fixversion     '.epic.fixVersions = ["1.4.0"]'
var due            '.children[2].due_date = "2027-01-01"'
var milestone      '.children[0].Milestone = "v1.4"'
var dup-id         '.children[2].id = "C1"'
var bad-id         '.children[0].id = "story-1"'
var uncovered      '.children[2].requirements = ["R1"]'
var no-trace       '.children[0].requirements = []'
var bad-section    '.children[1].sections = ["risks"]'
var no-acceptance  '.children[0].acceptance = []'
var asked-accept   '.children[0].acceptance = [] | .open_questions += [{question: "Which columns does the export hold?", child: "C1"}]'
var long-summary   '.children[0].summary = ("x" * 81)'
var key-summary    '.children[0].summary = "Follow up PROJ-9 with an export"'
var prd-slug       '.prd.slug = "other"'
var no-children    '.children = []'
var extra-key      '.owner = "someone"'
var model-2        '.epic_model = 2'
var bad-size       '.children[0].size = "XL"'
var bad-question   '.open_questions[0].child = "C7"'
jq '.epic_type = null' "$tmp/ef-jira-declared.out" > "$tmp/facts-no-epic.json"
# nok NAME WANT-ERE PLAN [FACTS-FILE] [ARGS...]: --check must fail with stderr matching WANT-ERE, writing nothing
nok() {
  local name=$1 want=$2 plan=$3 fa=${4:-$tmp/ef-jira-declared.out}; shift 3; [ $# -gt 0 ] && shift
  cases=$((cases + 1))
  if python3 "$RE" --plan "$plan" --prd "$M" --facts "$fa" --out-dir "$tmp/bad-$name" --check --date 2026-12-08 "$@" > /dev/null 2> "$tmp/bad-$name.err"; then
    echo "FAIL reject $name (--check should fail)"; fail=1
  elif ! grep -qE -- "$want" "$tmp/bad-$name.err"; then echo "FAIL reject $name (stderr should match /$want/)"; cat "$tmp/bad-$name.err"; fail=1
  elif [ -e "$tmp/bad-$name" ]; then echo "FAIL reject $name (wrote output)"; fail=1
  else echo "PASS reject $name"; fi
}
nok closing        "children\[0\]\.description: closing keyword 'Fixes #12'; write the bare #12" "$tmp/var-closing.json"
nok closing-epic   "epic\.goal: closing keyword 'Closes PROJ-9'; write the bare PROJ-9" "$tmp/var-closing-epic.json"
nok unknown-req    'plan\.children\[0\] \(C1\)\.requirements: R9 is not a requirement of the PRD \(R1, R2\)' "$tmp/var-unknown-req.json"
nok unknown-dep    'plan\.children\[0\] \(C1\)\.depends_on: C9 is not a child of this plan \(C1, C3, C2\)' "$tmp/var-unknown-dep.json"
nok self-dep       'plan\.children\[0\] \(C1\)\.depends_on: C1 names the child itself' "$tmp/var-self-dep.json"
nok cycle          'plan\.children: depends_on forms a cycle between C1, C3, C2' "$tmp/var-cycle.json"
nok priority       'plan\.children\[0\]\.priority is a human decision \(rule 77-product' "$tmp/var-priority.json"
nok rank           'plan\.children\[1\]\.rank is a human decision' "$tmp/var-rank.json"
nok fixversion     'plan\.epic\.fixVersions is a human decision' "$tmp/var-fixversion.json"
nok due            'plan\.children\[2\]\.due_date is a human decision' "$tmp/var-due.json"
nok milestone      'plan\.children\[0\]\.Milestone is a human decision' "$tmp/var-milestone.json"
nok dup-id         'plan\.children\[2\]\.id: C1 is listed twice' "$tmp/var-dup-id.json"
nok bad-id         'plan\.children\[0\]\.id: "story-1" is not C<number>' "$tmp/var-bad-id.json"
nok uncovered      'prd\.requirements: R2 \(Numbers and dates .*\) is covered by no child and named by no open question' "$tmp/var-uncovered.json"
nok no-trace       'plan\.children\[0\] \(C1\): traces to no requirement and no PRD section' "$tmp/var-no-trace.json"
nok bad-section    'plan\.children\[1\] \(C3\)\.sections: risks is not a section of the PRD' "$tmp/var-bad-section.json"
nok no-acceptance  'plan\.children\[0\] \(C1\)\.acceptance: is empty; copy or derive it from the PRD' "$tmp/var-no-acceptance.json"
nok long-summary   'plan\.children\[0\] \(C1\)\.summary: 81 characters \(max 80\)' "$tmp/var-long-summary.json"
nok key-summary    'plan\.children\[0\] \(C1\)\.summary: holds a ticket key \(PROJ-9\)' "$tmp/var-key-summary.json"
nok prd-slug       'plan\.prd\.slug: "other" is not the PRD.s slug "csv-export"' "$tmp/var-prd-slug.json"
nok no-children    'plan\.children: is empty' "$tmp/var-no-children.json"
nok extra-key      'plan: unknown key\(s\) owner' "$tmp/var-extra-key.json"
nok model-2        'plan\.epic_model: 2 is not one of 1' "$tmp/var-model-2.json"
nok bad-size       'plan\.children\[0\]\.size: "XL" is not one of "S", "M", "L"' "$tmp/var-bad-size.json"
nok bad-question   'plan\.open_questions\[0\]\.child: C7 is neither epic nor a child' "$tmp/var-bad-question.json"
nok prd-model-2    'is not a prd_model 1 document' "$PLAN" "$tmp/ef-jira-declared.out" --prd "$tmp/prd-v2.json"
nok facts-error    'the facts carry an error \(not-installed\)' "$PLAN" "$tmp/ef-cli-missing.out"
nok facts-owned    'the repository owns plan-epic' "$PLAN" "$tmp/ef-repo-owns.out"
nok facts-no-epic  'PROJ has no Epic issue type \(types: Epic, Story, Task\)' "$PLAN" "$tmp/facts-no-epic.json"
nok epic-ref-kind  '--epic-ref #5 does not fit the provider jira' "$PLAN" "$tmp/ef-jira-declared.out" --epic-ref '#5'
nok epic-ref-none  'no readable .*run\.json; render the dry run first' "$PLAN" "$tmp/ef-jira-declared.out" --epic-ref PROJ-200
HARNESS_CONFIG_JSON="$FIXT/config-buckets-jira.json" python3 "$RE" --plan "$tmp/var-asked-accept.json" --prd "$M" \
  --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/asked" --check --date 2026-12-08 > /dev/null 2>&1
chk $? "render: empty acceptance carried as an open question naming the child passes --check"
# without --check: rule-77 keys and cycles stay fatal; closing keywords are rewritten and listed;
# an uncovered requirement is a warning, shown as NOT COVERED
for v in priority cycle; do
  python3 "$RE" --plan "$tmp/var-$v.json" --prd "$M" --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/nocheck-$v" > /dev/null 2>&1
  rc=$?; ok=1; [ "$rc" = 1 ] && [ ! -e "$tmp/nocheck-$v" ] && ok=0
  chk "$ok" "render: $v is refused even without --check"
done
python3 "$RE" --plan "$tmp/var-closing.json" --prd "$M" --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/rewrite" --date 2026-12-08 > /dev/null 2> "$tmp/rewrite.err"
chk $? "render: without --check a closing keyword is rewritten, not fatal"
ck "render: the rewritten model carries the bare mention, the dry run lists the rewrite" \
  sh -c "jq -e '.problem | endswith(\"downloads the rows and columns the report shows. #12.\")' '$tmp/rewrite/items/02-C1/model.json' >/dev/null && grep -qF -- '- children[0].description: \`Fixes #12\` -> \`#12\`' '$tmp/rewrite/dry-run.md'"
python3 "$RE" --plan "$tmp/var-uncovered.json" --prd "$M" --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/uncovered" --date 2026-12-08 > /dev/null 2> "$tmp/uncovered.err"
chk $? "render: without --check an uncovered requirement is a warning"
ck "render: the uncovered requirement is flagged in the coverage table and the warnings" \
  sh -c "grep -q '^| R2 Numbers and dates .* | NOT COVERED |\$' '$tmp/uncovered/dry-run.md' && grep -q '^render-epic: warning: prd.requirements: R2' '$tmp/uncovered.err'"
jq '.children[0].description += " Ask @data-team."' "$PLAN" > "$tmp/var-mention.json"
python3 "$RE" --plan "$tmp/var-mention.json" --prd "$M" --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/mention" --check --date 2026-12-08 > /dev/null 2>&1
mention_as_code() { jq -e '.problem | endswith("Ask `@data-team`.")' "$1" > /dev/null; }
ck "render: @mentions are written as code" mention_as_code "$tmp/mention/items/02-C1/model.json"

# ------------------------------------------------------------------ render-epic.py --roadmap
# rmap NAME FACTS-CASE CONFIG: golden/roadmap-NAME.txt (roadmap.md)
rmap() {
  local conf=$3; [ "$conf" = - ] && conf=/dev/null || conf="$FIXT/$conf"
  if HARNESS_CONFIG_JSON=$conf python3 "$RE" --roadmap --facts "$tmp/$2.out" --out-dir "$tmp/roadmap-$1" > /dev/null 2> "$tmp/roadmap-$1.err"; then
    record "roadmap-$1" "$tmp/roadmap-$1/roadmap.md"
  else cases=$((cases + 1)); echo "FAIL roadmap-$1"; cat "$tmp/roadmap-$1.err"; fail=1; fi
}
rmap jira-buckets     ef-jira-roadmap    config-buckets-jira.json
rmap jira-plain       ef-jira-roadmap    -
rmap github-buckets   ef-github-declared config-buckets-github.json
rmap github-plain     ef-github-declared -
python3 "$RE" --roadmap --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/roadmap-none" > /dev/null 2> "$tmp/roadmap-none.err"; rc=$?
ok=1; [ "$rc" = 1 ] && grep -q 'the facts carry no roadmap: run epic-facts.sh with --roadmap' "$tmp/roadmap-none.err" && ok=0
chk "$ok" "roadmap: facts gathered without --roadmap are refused"
ck "roadmap: an item in two buckets goes under the earliest, with a note" \
  grep -q '^- PROJ-103 is in now and later: listed under now$' "$tmp/roadmap-jira-buckets/roadmap.md"
ck "render and roadmap runs make no CLI call" [ ! -s "$tmp/render.calls" ]
unset STUB_LOG

# ------------------------------------------------------------------ simulated creation run
# simrun NAME SCENARIO FACTS-CASE CONFIG: a dry run into $tmp/seq-NAME, render-ticket per item, then
# epic-progress.py next / run / record / read-back / verify until done or stopped. The stubs log
# every call to $tmp/seq-NAME.calls; the driver's own transcript is $tmp/seq-NAME.log.
simrun() {
  local name=$1 scen="$FIXT/scenarios/$2.json" fc=$3 conf=$4 out="$tmp/seq-$1" d prov=() j line rb n=0
  [ "$conf" = - ] && conf=/dev/null || conf="$FIXT/$conf"
  [ "$(jq -r .provider "$tmp/$fc.out")" = github ] && prov=(--provider github)
  HARNESS_CONFIG_JSON=$conf python3 "$RE" --plan "$PLAN" --prd "$M" --facts "$tmp/$fc.out" --out-dir "$out" --check --date 2026-12-08 > /dev/null || return 9
  for d in "$out"/items/*/; do d=${d%/}; render-ticket --model "$d/model.json" --facts "$tmp/$fc.out" --out-dir "$d" --check ${prov[@]+"${prov[@]}"} > /dev/null || return 9; done
  : > "$tmp/seq-$name.calls"; : > "$tmp/seq-$name.log"
  while [ $n -lt 12 ]; do
    n=$((n + 1))
    j=$(HARNESS_CONFIG_JSON=$conf python3 "$EP" next --dir "$out" 2>> "$tmp/seq-$name.log") || { echo "next: stopped" >> "$tmp/seq-$name.log"; return 1; }
    if printf '%s' "$j" | grep -q '"done": true'; then echo "done" >> "$tmp/seq-$name.log"; return 0; fi
    line=$(printf '%s' "$j" | jq -r .run)
    echo "run $(printf '%s' "$j" | jq -r .item)" >> "$tmp/seq-$name.log"
    PRODUCT_FIXTURE=$scen STUB_LOG="$tmp/seq-$name.calls" bash -c "$line"
    j=$(python3 "$EP" record --dir "$out" --item "$(printf '%s' "$line" | sed -E 's#.*/items/([^/]+)/create\.rc.*#\1#')" 2>> "$tmp/seq-$name.log") \
      || { echo "record: stopped" >> "$tmp/seq-$name.log"; return 1; }
    rb=$(printf '%s' "$j" | jq -r .run)
    PRODUCT_FIXTURE=$scen STUB_LOG="$tmp/seq-$name.calls" bash -c "$rb" 2>> "$tmp/seq-$name.log"
    python3 "$EP" verify --dir "$out" --item "$(printf '%s' "$rb" | sed -E 's#.*/items/([^/]+)/readback\.json.*#\1#')" > /dev/null 2>> "$tmp/seq-$name.log" \
      || { echo "verify: stopped" >> "$tmp/seq-$name.log"; return 1; }
  done
  return 8
}
simrun jira-ok seq-jira-ok ef-jira-declared config-buckets-jira.json; chk $? "sequence: a Jira run creates and reads back every item"
S="$tmp/seq-jira-ok.calls"
ck "sequence: the epic is created first, then the children in dependency order" \
  [ "$(grep '^jira create' "$S" | awk '{print $4}' | tr '\n' ' ')" = "Epic Story Story Task " ]
# the log holds one entry per call; a jira create's --description spans lines, so only lines that
# start with "jira " begin a call
ck "sequence: every create is followed by its read-back before the next create" \
  [ "$(grep '^jira ' "$S" | awk '{print $2}' | tr '\n' ' ')" = "create get create get create get create get " ]
ck "sequence: every create carries the agent-drafted label" [ "$(grep -c -- '--field labels=\["agent-drafted"\]' "$S")" = 4 ]
ck "sequence: the children mention the created epic (re-rendered after its read-back)" \
  sh -c "[ \"\$(grep -c '^jira create PROJ \(Story\|Task\) .*Part of the epic PROJ-200 for the PRD' '$S')\" = 3 ] && ! grep -q 'created first by this plan' '$S'"
ck "sequence: only create and get reach the tracker (no set, label, link, transition)" \
  sh -c "! grep '^jira ' '$S' | grep -vqE '^jira (create|get) '"
python3 "$EP" report --dir "$tmp/seq-jira-ok" > "$tmp/seq-jira-ok.report"; chk $? "sequence: report exits 0 after a complete run"
FV_REAL="jira set PROJ-201 fixVersions '[{\"name\":\"1.4.0\"}]'   # now"
ck "sequence: the report says every item was created and read back" grep -q '^Every item was created and read back' "$tmp/seq-jira-ok.report"
ck "sequence: the report lists each key with its URL" grep -qxF '| 4 | C3 | PROJ-203 | https://jira.example.com/browse/PROJ-203 | yes |' "$tmp/seq-jira-ok.report"
ck "sequence: the report prints the fixVersion commands with the real keys" grep -qxF "$FV_REAL" "$tmp/seq-jira-ok.report"
python3 "$EP" next --dir "$tmp/seq-jira-ok" > /dev/null 2>&1; chk $? "sequence: next after a complete run says done"
python3 "$EP" record --dir "$tmp/seq-jira-ok" --item 02-C1 > /dev/null 2> "$tmp/twice.err"; rc=$?
ok=1; [ "$rc" = 1 ] && grep -q 'already recorded as PROJ-201; never create it twice' "$tmp/twice.err" && ok=0
chk "$ok" "sequence: an item is never recorded twice"

simrun jira-fail seq-jira-fail ef-jira-declared config-buckets-jira.json; rc=$?
chk "$([ "$rc" = 1 ] && echo 0 || echo 1)" "sequence: a failed create stops the run"
S="$tmp/seq-jira-fail.calls"
ck "sequence: nothing is created after the failure (epic, C1, then the failing C2)" \
  [ "$(grep -c '^jira create' "$S")" = 3 ]
python3 "$EP" report --dir "$tmp/seq-jira-fail" > "$tmp/seq-jira-fail.report"; rc=$?
ck "sequence: report exits 1 on a stopped run" [ "$rc" = 1 ]
record seq-jira-fail-report "$tmp/seq-jira-fail.report"
ck "sequence: the report says exactly what exists and what does not" \
  sh -c "grep -q '^## Created (2 of 4)' '$tmp/seq-jira-fail.report' && grep -q '| PROJ-200 |' '$tmp/seq-jira-fail.report' && grep -q '| PROJ-201 |' '$tmp/seq-jira-fail.report' && grep -q '^## Not created (2)' '$tmp/seq-jira-fail.report' && grep -q 'exited 1 (jira: HTTP 400' '$tmp/seq-jira-fail.report'"
python3 "$EP" next --dir "$tmp/seq-jira-fail" > /dev/null 2> "$tmp/resume.err"; rc=$?
ok=1; [ "$rc" = 1 ] && grep -q 'never resumed or retried here' "$tmp/resume.err" && ok=0
chk "$ok" "sequence: a stopped run is never resumed or retried"

simrun jira-bad-readback seq-jira-bad-readback ef-jira-declared -; rc=$?
ck "sequence: a read-back without the label stops before the next create" \
  sh -c "[ $rc = 1 ] && [ \"\$(grep -c '^jira create' '$tmp/seq-jira-bad-readback.calls')\" = 2 ] && grep -q 'lack agent-drafted; report it, never fix it' '$tmp/seq-jira-bad-readback/report.md'"
simrun jira-no-key seq-jira-no-key ef-jira-declared -; rc=$?
ck "sequence: a create that prints no key stops with an unknown outcome to check, nothing more created" \
  sh -c "[ $rc = 1 ] && [ \"\$(grep -c '^jira create' '$tmp/seq-jira-no-key.calls')\" = 1 ] && grep -q 'printed no key .*whether it was created is unknown' '$tmp/seq-jira-no-key/report.md'"

simrun github-ok seq-github-ok ef-github-repo config-buckets-github.json; chk $? "sequence: a GitHub run creates and reads back every item"
S="$tmp/seq-github-ok.calls"
ck "sequence (GitHub): epic first, a read-back after each create, -l agent-drafted on each" \
  sh -c "[ \"\$(awk '{print \$2}' '$S' | tr '\n' ' ')\" = 'issue issue issue issue issue issue issue issue ' ] && [ \"\$(awk '{print \$3}' '$S' | tr '\n' ' ')\" = 'create view create view create view create view ' ] && [ \"\$(grep -c '^gh issue create .* -l agent-drafted' '$S')\" = 4 ] && grep '^gh issue create' '$S' | head -1 | grep -q ' -t CSV export for reports '"
ck "sequence (GitHub): the children's bodies mention the epic #40 (gh reads them with -F)" \
  [ "$(cat "$tmp"/seq-github-ok/items/0[234]-C*/body.md | grep -c 'Part of the epic #40 for the PRD')" = 3 ]
ck "sequence (GitHub): the report prints the milestone commands with the real numbers" \
  grep -q '^gh issue edit 42 -R owner/repo --milestone v1.5   # next$' "$tmp/seq-github-ok/report.md"
# order is enforced: a record for any item but the next is refused
python3 "$RE" --plan "$PLAN" --prd "$M" --facts "$tmp/ef-jira-declared.out" --out-dir "$tmp/order" --check --date 2026-12-08 > /dev/null
python3 "$EP" record --dir "$tmp/order" --item 03-C2 > /dev/null 2> "$tmp/order.err"; rc=$?
ok=1; [ "$rc" = 1 ] && grep -q '03-C2 is not the next item (01-epic is): create in order, the epic first' "$tmp/order.err" && ok=0
chk "$ok" "sequence: records out of order are refused"

# ------------------------------------------------------------------ inlined blocks
core="$hub/bundles/core/lib"
for b in harness_config shape_check closing_rewrite prd_extract; do
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  [ -n "$(blk "$RE")" ] && cmp -s <(blk "$RE") <(blk "$core/$b.py")
  chk $? "render-epic: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done
for b in hn_timeout hcfg hrepo; do
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  case "$b" in hn_timeout) src="$core/compat.sh" ;; hcfg) src="$core/harness_config.sh" ;; *) src="$core/harness_repo.sh" ;; esac
  [ -n "$(blk "$EF")" ] && cmp -s <(blk "$EF") <(blk "$src")
  chk $? "epic-facts: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done

pd_finish plan-epic
