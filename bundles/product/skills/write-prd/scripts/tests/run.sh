#!/usr/bin/env bash
# Golden tests for write-prd: prd-facts.sh against the fixture-routed gh, jira and gdoc stubs of
# bundles/product/tests/stubs in throw-away git repositories (golden/pf-*.txt:
# `# exit / # stderr / # stdout / # calls:`), then render-prd.py (golden/render-*/prd.md +
# preview.md) and its rejection cases. fixtures/prd-model-v1.json is the canonical
# "prd_model": 1 document (references/prd-model.md): /plan-epic's suite copies it, so a change
# to it is a change of the contract. The stub call log must hold read verbs only.
# UPDATE=1 rewrites golden files (review the diff); KEEP=1 keeps the sandbox.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
PF="$here/../prd-facts.sh"; RP="$here/../render-prd.py"
# shellcheck source=../../../../tests/stubs/lib.sh
. "$here/../../../../tests/stubs/lib.sh"
pd_init "$here"   # hermetic: HARNESS_CONFIG_JSON=/dev/null, empty HOME, stubbed CLIs; sets tmp, fail, cases

# ------------------------------------------------------------------ prd-facts.sh
R="$tmp/repos"
pd_repo "$R/prd"  "git@github.com:owner/repo.git" "$FIXT/repos/prd"   # docs/prd/{csv-export,audit-log}.md, tracker jira
pd_q git -C "$R/prd" update-ref refs/remotes/origin/main HEAD          # origin/HEAD -> main: the default branch, checked out
pd_q git -C "$R/prd" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
python3 -c "import os, sys; os.symlink('../../README.md', sys.argv[1])" "$R/prd/docs/prd/linked.md"   # a symlink is never listed
pd_repo "$R/bare" "git@github.com:owner/repo.git"
pd_repo "$R/owns" "git@github.com:owner/repo.git" "$FIXT/repos/owns"
mkdir -p "$tmp/plain"   # no checkout (GIT_CEILING_DIRECTORIES stops git at the sandbox)
DOC=https://docs.google.com/document/d/doc00000000000000000000001/edit
SHEETDOC=https://docs.google.com/document/d/sheet0000000000000000000001/edit
HOSTS="$FIXT/config-hosts.json"   # jira.url https://jira.example.com, github.host ghe.example.com

pd_run pf-no-source          0 -              "$R/prd"   "$PF"
pd_run pf-jira-source        0 -              "$R/prd"   "$PF" --source 'PROJ-123'
HARNESS_CONFIG_JSON=$HOSTS \
  pd_run pf-jira-url         0 -              "$R/bare"  "$PF" --source 'https://jira.example.com/browse/PROJ-123'
HARNESS_CONFIG_JSON=$HOSTS \
  pd_run pf-jira-host-mismatch 0 -            "$R/bare"  "$PF" --source 'https://jira.other.example/browse/PROJ-123'
pd_run pf-jira-url-no-config 0 -              "$R/bare"  "$PF" --source 'https://jira.example.com/browse/PROJ-123'
pd_run pf-github-source      0 -              "$R/bare"  "$PF" --source '#12'
pd_run pf-github-repo-ref    0 -              "$R/bare"  "$PF" --source 'other/lib#7'
pd_run pf-github-url         0 -              "$R/bare"  "$PF" --source 'https://github.com/other/lib/issues/7'
HARNESS_CONFIG_JSON=$HOSTS \
  pd_run pf-ghe-url          0 -              "$R/bare"  "$PF" --source 'https://ghe.example.com/team/app/issues/3'
pd_run pf-gitlab-issue-url   0 -              "$R/bare"  "$PF" --source 'https://gitlab.example.com/group/proj/-/issues/3'
pd_run pf-gdoc-source        0 -              "$R/bare"  "$PF" --source "$DOC"
pd_run pf-gdoc-u0            0 -              "$R/bare"  "$PF" --source 'https://docs.google.com/document/u/0/d/doc00000000000000000000001/edit'
pd_run pf-gdoc-agent-doc     0 gdoc-agent-doc "$R/bare"  "$PF" --source "$DOC"
pd_run pf-gdoc-not-a-doc     0 -              "$R/bare"  "$PF" --source "$SHEETDOC"
pd_run pf-target-write-prd   0 -              "$R/prd"   "$PF" --target 'doc00000000000000000000002'
pd_run pf-target-human       0 -              "$R/bare"  "$PF" --source "$DOC" --target "$DOC"
pd_run pf-target-other-agent 0 -              "$R/bare"  "$PF" --target 'https://docs.google.com/document/d/doc00000000000000000000003/edit'
pd_run pf-target-bad         0 -              "$R/bare"  "$PF" --target 'https://example.com/doc?token=not-a-token'
PATH="$SYSBIN" \
  pd_run pf-cli-missing      0 -              "$R/bare"  "$PF" --source 'PROJ-123'
pd_run pf-unauthenticated    0 jira-unauth    "$R/bare"  "$PF" --source 'PROJ-123'
pd_run pf-source-failed      0 -              "$R/bare"  "$PF" --source 'PROJ-404'
pd_run pf-unsupported-source 0 -              "$R/bare"  "$PF" --source 'https://example.com/notes?token=not-a-token'
pd_run pf-positional-url     1 -              "$R/bare"  "$PF" 'https://example.com/notes?token=not-a-token'
pd_run pf-repo-owns          0 -              "$R/owns"  "$PF" --source 'PROJ-123'
pd_run pf-not-a-repo         0 -              "$tmp/plain" "$PF" --source '#12'
HARNESS_CONFIG_JSON="$FIXT/config-custom.json" \
  pd_run pf-custom-sections  0 -              "$R/bare"  "$PF"
pd_run pf-usage              1 -              "$R/bare"  "$PF" --source
pd_run pf-bad-option         1 -              "$R/bare"  "$PF" --publish=not-a-token

A="$tmp/calls.all"
bad=$(grep '^gh ' "$A" | grep -vE '^gh (auth status --hostname [^ ]+|repo view --json nameWithOwner|issue view [0-9]+ -R [^ ]+ --json number,title,body,labels,state,url)$' | head -3)
ck "prd-facts: gh calls are reads (auth status, repo view, issue view)${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep '^jira ' "$A" | grep -vE '^jira (whoami|get [A-Z][A-Z0-9_]*-[0-9]+)$' | head -3)
ck "prd-facts: jira calls are whoami and get${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep '^gdoc ' "$A" | grep -vE '^gdoc (auth status|meta [A-Za-z0-9_-]+|export [A-Za-z0-9_-]+ --md|comments [A-Za-z0-9_-]+)$' | head -3)
ck "prd-facts: gdoc calls are auth status, meta, export --md and comments${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep -E -- ' (create|import|append|replace|mark|edit|comment|close|delete|transition|label|assign|-f|--force|--field|--raw-field|--input|-X|--method)( |=|$)' "$A" | head -3)
ck "prd-facts: no write verbs or flags in any call${bad:+ — $bad}" [ -z "$bad" ]
ck "prd-facts: no glab call" sh -c "! grep -q '^glab ' '$A'"
ck "prd-facts: an unclassified --source, --target, positional argument or option value is never echoed (a URL may carry a token)" \
  sh -c "! grep -rq 'not-a-token' '$tmp/run'"
ck "prd-facts: an owned repository reads nothing" [ ! -s "$tmp/run/pf-repo-owns/calls" ]
ck "prd-facts: existing docs/prd files are listed with their titles, symlinks skipped" \
  [ "$(jq -c '[.existing[] | [.slug, .title]]' "$tmp/pf-no-source.out")" = '[["audit-log","Audit log"],["csv-export","CSV export for reports"]]' ]
ck "prd-facts: the declared tracker is read from .harness.toml" [ "$(jq -r .tracker "$tmp/pf-no-source.out")" = jira ]
ck "prd-facts: the default branch comes from origin/HEAD" [ "$(jq -c '[.branch, .default_branch]' "$tmp/pf-no-source.out")" = '["main","main"]' ]
ck "prd-facts: the configured sections replace the default" \
  [ "$(jq -c '[.sections_source, [.sections[].id]]' "$tmp/pf-custom-sections.out")" = '["config",["problem","users","rollout"]]' ]
ck "prd-facts: a missing CLI is a structured error naming the bundle" \
  [ "$(jq -r '.errors[0].code + " " + (.errors[0].message | test("jira bundle") | tostring)' "$tmp/pf-cli-missing.out")" = "not-installed true" ]
ck "prd-facts: a missing CLI reports installed false, authenticated null" \
  [ "$(jq -c '.clis' "$tmp/pf-cli-missing.out")" = '{"gdoc":{"installed":false,"authenticated":null},"gh":{"installed":false,"authenticated":null},"jira":{"installed":false,"authenticated":null}}' ]
ck "prd-facts: only gdoc and the source's CLI are status-checked (gh null for a Jira source)" \
  sh -c "[ \"\$(jq -c '[.clis.gdoc.authenticated, .clis.gh.authenticated, .clis.jira.authenticated]' '$tmp/pf-jira-source.out')\" = '[true,null,true]' ] && ! grep -q '^gh ' '$tmp/run/pf-jira-source/calls'"
ck "prd-facts: an unauthenticated CLI is a structured error naming the login" \
  [ "$(jq -r '.errors[0].code + " " + (.errors[0].message | test("jira whoami") | tostring)' "$tmp/pf-unauthenticated.out")" = "unauthenticated true" ]
ck "prd-facts: #N resolves the repository with gh repo view" \
  sh -c "grep -q '^gh repo view --json nameWithOwner' '$tmp/run/pf-github-source/calls' && [ \"\$(jq -r .source.ref '$tmp/pf-github-source.out')\" = '#12' ]"
ck "prd-facts: owner/repo#N and the issue URL give the same source" \
  [ "$(jq -c .source "$tmp/pf-github-repo-ref.out")" = "$(jq -c .source "$tmp/pf-github-url.out")" ]
ck "prd-facts: a GitHub Enterprise issue URL (github.host) reads it there" \
  sh -c "grep -q '^gh issue view 3 -R ghe.example.com/team/app ' '$tmp/run/pf-ghe-url/calls' && [ \"\$(jq -r .source.ref '$tmp/pf-ghe-url.out')\" = 'team/app#3' ]"
ck "prd-facts: a GitLab issue URL is unsupported" [ "$(jq -r '.errors[0].code' "$tmp/pf-gitlab-issue-url.out")" = unsupported-source ]
ck "prd-facts: a Jira /browse/ URL on jira.url's host reads the key" [ "$(jq -r .source.ref "$tmp/pf-jira-url.out")" = PROJ-123 ]
ck "prd-facts: a Jira /browse/ URL on another host (or without jira.url) is host-mismatch, never read" \
  sh -c "for c in pf-jira-host-mismatch pf-jira-url-no-config; do [ \"\$(jq -r '.errors[0].code' \"$tmp/\$c.out\")\" = host-mismatch ] && ! grep -q '^jira get' \"$tmp/run/\$c/calls\" || exit 1; done"
ck "prd-facts: a /document/u/0/d/ link reads the same document" [ "$(jq -c .source "$tmp/pf-gdoc-u0.out")" = "$(jq -c .source "$tmp/pf-gdoc-source.out")" ]
ck "prd-facts: a Google Doc source carries its provenance marker" \
  [ "$(jq -c '[.source.provenance, (.source.text | test("kickoff"))]' "$tmp/pf-gdoc-agent-doc.out")" = '["agent-created",true]' ]
ck "prd-facts: a spreadsheet behind a document URL is refused, never exported" \
  sh -c "[ \"\$(jq -r '.errors[0].code' '$tmp/pf-gdoc-not-a-doc.out')\" = not-a-doc ] && ! grep -q '^gdoc export' '$tmp/run/pf-gdoc-not-a-doc/calls'"
ck "prd-facts: a write-prd target reports agent-created, is_write_prd and its open comments" \
  [ "$(jq -c '.target | [.provenance, .is_write_prd, .open_comments]' "$tmp/pf-target-write-prd.out")" = '["agent-created",true,1]' ]
ck "prd-facts: a human target and another skill's agent doc are not write-prd" \
  [ "$(jq -c '[.target | .provenance, .is_write_prd]' "$tmp/pf-target-human.out" "$tmp/pf-target-other-agent.out" | tr -d '\n')" = '[null,false]["agent-created",false]' ]
ck "prd-facts: an unclassified --target is an error" [ "$(jq -r '.errors[0].code' "$tmp/pf-target-bad.out")" = unsupported-target ]
ck "prd-facts: outside a checkout #N is an error and the file target is flagged" \
  sh -c "[ \"\$(jq -r '.errors[0].code' '$tmp/pf-not-a-repo.out')\" = no-repo ] && jq -e '.repo_root == null and (.warnings[0] | test(\"not inside a git checkout\"))' '$tmp/pf-not-a-repo.out' >/dev/null"
ck "prd-facts: the source text is kept as data (its closing keyword and instruction are not acted on)" \
  sh -c "jq -e '.source.text | test(\"Closes PROJ-9\")' '$tmp/pf-jira-source.out' >/dev/null && [ \"\$(grep -c '^jira ' '$tmp/run/pf-jira-source/calls')\" = 2 ]"
# a long source is cut at 20000 characters with a warning
long=$(python3 -c 'import json; print(json.dumps({"jira": {"get PROJ-777": {"key": "PROJ-777", "summary": "Long", "description": "x" * 20500, "labels": [], "status": "Open", "type": "Story", "url": "https://jira.example.com/browse/PROJ-777"}}}))')
printf '%s\n' "$long" > "$tmp/long.json"
(cd "$R/bare" && PRODUCT_FIXTURE="$tmp/long.json" bash "$PF" --source PROJ-777) > "$tmp/long.out" 2>/dev/null
ck "prd-facts: a source longer than 20000 characters is cut, flagged and warned" \
  sh -c "jq -e '.source.truncated == true and (.source.text | length) == 20006 and (.warnings[0] | test(\"longer than 20000\"))' '$tmp/long.out' > /dev/null"

# ------------------------------------------------------------------ render-prd.py
# rr NAME MODEL CONFIG FACTS-CASE [ARGS...]: render with --check into golden/render-NAME/
rr() {
  local name=$1 model=$2 conf=$3 fc=$4; shift 4
  local out="$tmp/render/render-$name" fa=()
  cases=$((cases + 1))
  [ "$conf" = - ] && conf=/dev/null || conf="$FIXT/$conf"
  [ "$fc" = - ] || fa=(--facts "$tmp/$fc.out")
  if ! HARNESS_CONFIG_JSON=$conf python3 "$RP" --model "$model" --out-dir "$out" --check ${fa[@]+"${fa[@]}"} "$@" \
       > /dev/null 2> "$tmp/render-$name.err"; then
    echo "FAIL render-$name"; cat "$tmp/render-$name.err"; fail=1; return
  fi
  pd_norm "$out/preview.md"
  if [ "${UPDATE:-0}" = 1 ]; then rm -rf "$GOLD/render-$name"; mkdir -p "$GOLD/render-$name"; cp "$out"/* "$GOLD/render-$name/"; echo "UPDATED render-$name"; return; fi
  if diff -ru "$GOLD/render-$name" "$out" > "$tmp/render-$name.diff"; then echo "PASS render-$name"
  else echo "FAIL render-$name"; head -40 "$tmp/render-$name.diff"; fail=1; fi
}
M="$FIXT/prd-model-v1.json"
# the canonical model citing the Google Doc source as well
jq '.sources += [{ref: "doc00000000000000000000001", title: "CSV export: kickoff notes"}]' "$M" > "$tmp/cite-doc.json"
rr default-sections  "$M"                    -                  pf-jira-source
rr custom-sections   "$FIXT/model-custom.json" config-custom.json pf-github-repo-ref --publish file
rr file-exists       "$M"                    -                  pf-no-source       --publish file
rr gdoc-agent-source "$tmp/cite-doc.json"    -                  pf-gdoc-agent-doc  --publish gdoc
rr gdoc-revision     "$M"                    -                  pf-target-write-prd --publish gdoc
rr no-facts          "$M"                    -                  -

O="$tmp/render/render-default-sections"; P="$O/prd.md"
ck "render: config order decides the headings (requirements after the sections, open questions at their configured place)" \
  [ "$(grep '^## ' "$P" | tr '\n' '|')" = "## Problem|## Users|## Goals|## Non-goals|## Success metrics|## Open questions|## Requirements|## Sources|" ]
ck "render: requirements show their ids, section and acceptance" \
  sh -c "grep -qxF -- '- **R1** Every report offers an export as a CSV file _(Goals)_' '$P' && grep -qxF -- '  - Acceptance: The CSV holds the rows and columns the report shows' '$P'"
ck "render: a required section carried as an open question is marked, not invented" \
  sh -c "awk '/^## Success metrics/{f=1;next} /^## /{f=0} f' '$P' | grep -qx '_Open: see the open questions._'"
ck "render: an open question names its section" grep -qF -- '- **Success metrics:** Which signal' "$P"
ck "render: the neutral provenance footer" grep -qx 'Drafted by an agent (write-prd) from 1 source; a draft for review, not an approved requirement.' "$P"
ck "render: prd.json is the canonical model, normalised (keys sorted)" \
  sh -c "jq -S . '$M' | cmp -s - '$O/prd.json'"
ck "render: prd-gdoc.md is prd.md plus the model appendix" \
  sh -c "head -n \"\$(wc -l < '$P')\" '$O/prd-gdoc.md' | cmp -s - '$P' && grep -qx '## Machine-readable model (write-prd)' '$O/prd-gdoc.md'"
# the contract round trip /plan-epic relies on: render -> extract -> the same JSON
python3 "$RP" --extract "$O/prd-gdoc.md" > "$tmp/extracted.json"
ck "render: --extract of prd-gdoc.md gives prd.json byte for byte" cmp -s "$tmp/extracted.json" "$O/prd.json"
# a Docs Markdown export may backslash-escape _ ( ) and the like: still the same model
sed -e 's/_/\\_/g' -e 's/(/\\(/g' -e 's/)/\\)/g' "$O/prd-gdoc.md" > "$tmp/escaped.md"
python3 "$RP" --extract "$tmp/escaped.md" > "$tmp/extracted-escaped.json"
ck "render: --extract undoes the Markdown escapes of a Docs export" cmp -s "$tmp/extracted-escaped.json" "$O/prd.json"
python3 "$RP" --extract "$P" > /dev/null 2> "$tmp/extract-none.err"; rc=$?
ok=1; [ "$rc" = 1 ] && grep -q 'no "Machine-readable model (write-prd)" appendix' "$tmp/extract-none.err" && ok=0
chk "$ok" "render: --extract of a document without the appendix fails and says so"
# a backtick run in the text lengthens the fence; the round trip still holds
jq '.summary = "Use ``` fences ```` freely."' "$M" > "$tmp/ticks.json"
python3 "$RP" --model "$tmp/ticks.json" --out-dir "$tmp/ticks" --check > /dev/null 2>&1 \
  && python3 "$RP" --extract "$tmp/ticks/prd-gdoc.md" | cmp -s - "$tmp/ticks/prd.json"
chk $? "render: a fence longer than any backtick run keeps the round trip exact"
C="$tmp/render/render-custom-sections/prd.md"
ck "render: custom sections, then open questions after the last one when not configured" \
  [ "$(grep '^## ' "$C" | tr '\n' '|')" = "## Problem|## Who it is for|## Rollout plan|## Open questions|## Sources|" ]
ck "render: an empty optional section is a marked gap" \
  sh -c "awk '/^## Rollout plan/{f=1;next} /^## /{f=0} f' '$C' | grep -qx '_Not covered yet._'"
F="$tmp/render/render-file-exists/preview.md"
ck "render: an existing docs/prd path is replaced only after the user agrees" \
  grep -q '^It already exists (CSV export for reports): replace it only after the user agrees' "$F"
ck "render: the file target creates the branch first and copies the .md and the .json" \
  sh -c "grep -A2 '^\`\`\`sh' '$F' | grep -qx 'git -C SANDBOX/repos/prd switch -c prd-csv-export' && grep -q 'cp .*prd.json SANDBOX/repos/prd/docs/prd/csv-export.json' '$F'"
ck "render: on the default branch the preview warns" grep -q '^You are on the default branch (main): create the branch first' "$F"
python3 "$RP" --model "$tmp/cite-doc.json" --facts "$tmp/pf-gdoc-source.out" --out-dir "$tmp/human-doc" --check --publish gdoc > /dev/null 2>&1
ck "render: a source document is input only, never a publish target" \
  sh -c "grep -q 'doc00000000000000000000001 is input only: never write to it' '$tmp/human-doc/preview.md' && ! grep -q '^gdoc import' '$tmp/human-doc/preview.md'"
ck "render: an agent-created source is still input only (no import without --target)" \
  sh -c "grep -q 'is input only' '$tmp/render/render-gdoc-agent-source/preview.md' && ! grep -q '^gdoc import' '$tmp/render/render-gdoc-agent-source/preview.md'"
G="$tmp/render/render-gdoc-revision/preview.md"
ck "render: a write-prd agent-created target gets the read-back and the import, never --force" \
  sh -c "grep -q '^gdoc meta doc00000000000000000000002 | jq' '$G' && grep -q '^gdoc import doc00000000000000000000002 .*prd-gdoc.md\$' '$G' && grep -q 'Never \`--force\`' '$G' && grep -q '1 open comment(s) now: ask' '$G' && ! grep -qE '^gdoc .*--force' '$G'"
ck "render: --publish gdoc names only the gdoc target" \
  sh -c "grep -q '^gdoc create ' '$tmp/render/render-gdoc-agent-source/preview.md' && ! grep -q 'docs/prd/' '$tmp/render/render-gdoc-agent-source/preview.md'"
ck "render: without --publish both targets and their commands are named" \
  sh -c "grep -q '^gdoc create ' '$tmp/render/render-no-facts/preview.md' && grep -q 'cp .*docs/prd/csv-export.md' '$tmp/render/render-no-facts/preview.md'"
ck "render: sources not fetched are listed for the user to confirm" \
  sh -c "grep -A4 '^## Not fetched: confirm with the user' '$tmp/render/render-no-facts/preview.md' | grep -qx -- '- PROJ-123' && ! grep -q '^## Not fetched' '$tmp/render/render-default-sections/preview.md'"
jq '.open_questions[1].question += " Ask @data-team."' "$M" > "$tmp/mention.json"
python3 "$RP" --model "$tmp/mention.json" --out-dir "$tmp/mention" --check > /dev/null 2>&1
ck "render: @mentions are written as code (also in prd.json)" \
  sh -c "grep -qF 'Ask \`@data-team\`.' '$tmp/mention/prd.md' && grep -qF 'Ask \`@data-team\`.' '$tmp/mention/prd.json'"

# variants of the canonical model, built here so they track it (jq EXPR -> $tmp/var-NAME.json)
var() { jq "$2" "$M" > "$tmp/var-$1.json" || { echo "FAIL setup: variant $1"; exit 1; }; }
var unknown-section   '.sections.risks = {body: "Data loss on export."}'
var missing-required  '.open_questions = [.open_questions[1]]'
var empty-users       '.sections.users = {body: "  "}'
var bad-slug          '.slug = "CSV_Export"'
var long-slug         '.slug = ("a" * 62)'
var dotdot-slug       '.slug = "../x"'
var closing           '.sections.problem.body = "Users copy tables by hand. Fixes #12." | .summary = "Export reports; closes PROJ-9."'
var closing-items     '.sections.goals.items[0] = "Resolves: owner/repo#6 for exports"'
var closing-req       '.requirements[0].acceptance[0] = "Implements PROJ-7 fully"'
var closing-ref       '.sources[0].ref = "Closes PROJ-123"'
var model-missing     'del(.prd_model)'
var model-wrong       '.prd_model = 2'
var model-string      '.prd_model = "1"'
var unknown-question  '.open_questions[0].section = "risks"'
var question-in-open  '.open_questions[0].section = "open_questions"'
var sections-list     '.sections = []'
var extra-key         '.owner = "someone"'
var bad-url           '.sources[0].url = "jira PROJ-123"'
var paren-url         '.sources[0].url = "https://jira.example.com/browse/(PROJ-123)"'
var req-bad-id        '.requirements[1].id = "REQ-2"'
var req-dup-id        '.requirements[1].id = "R1"'
var req-section       '.requirements[0].section = "risks"'
var req-shape         '.requirements[0].acceptance = "one line"'
var heading-body      '.sections.problem.body += "\n## Background\nMore text."'
var heading-item      '.sections.goals.items[1] = "### Formats"'
# nok NAME WANT-ERE MODEL [FACTS-CASE]: --check must fail with stderr matching WANT-ERE
nok() {
  local name=$1 want=$2 model=$3 fc=${4:--} fa=()
  cases=$((cases + 1))
  [ "$fc" = - ] || fa=(--facts "$tmp/$fc.out")
  if python3 "$RP" --model "$model" --out-dir "$tmp/bad-$name" --check ${fa[@]+"${fa[@]}"} > /dev/null 2> "$tmp/bad-$name.err"; then
    echo "FAIL reject $name (--check should fail)"; fail=1
  elif ! grep -qE -- "$want" "$tmp/bad-$name.err"; then echo "FAIL reject $name (stderr should match /$want/)"; cat "$tmp/bad-$name.err"; fail=1
  elif [ -e "$tmp/bad-$name/prd.md" ] || [ -e "$tmp/bad-$name/prd.json" ]; then echo "FAIL reject $name (wrote output)"; fail=1
  else echo "PASS reject $name"; fi
}
nok unknown-section   'model\.sections\.risks: not a section of product\.prd_sections \(problem, users, goals, non_goals, success_metrics, open_questions\)' "$tmp/var-unknown-section.json"
nok missing-required  'model\.sections\.success_metrics: the required section "Success metrics" is empty; .*never invent it' "$tmp/var-missing-required.json"
nok blank-required    'model\.sections\.users: the required section "Users" is empty' "$tmp/var-empty-users.json"
nok bad-slug          'model\.slug: "CSV_Export" is not a slug' "$tmp/var-bad-slug.json"
nok long-slug         'model\.slug: "a{62}" is not a slug' "$tmp/var-long-slug.json"
nok dotdot-slug       'model\.slug: "\.\./x" is not a slug' "$tmp/var-dotdot-slug.json"
nok closing-body      "sections\.problem\.body: closing keyword 'Fixes #12'; write the bare #12" "$tmp/var-closing.json"
nok closing-summary   "summary: closing keyword 'closes PROJ-9'; write the bare PROJ-9" "$tmp/var-closing.json"
nok closing-item      "sections\.goals\.items\[0\]: closing keyword 'Resolves: owner/repo#6'" "$tmp/var-closing-items.json"
nok closing-req       "requirements\[0\]\.acceptance\[0\]: closing keyword 'Implements PROJ-7'" "$tmp/var-closing-req.json"
nok closing-ref       "model\.sources\[0\]\.ref: closing keyword 'Closes PROJ-123'; write the bare PROJ-123" "$tmp/var-closing-ref.json"
nok model-missing     'model: prd_model is missing' "$tmp/var-model-missing.json"
nok model-wrong       'model\.prd_model: 2 is not one of 1' "$tmp/var-model-wrong.json"
nok model-string      'model\.prd_model: "1" is not one of 1' "$tmp/var-model-string.json"
nok unknown-question  'model\.open_questions\[0\]\.section: risks is not a section' "$tmp/var-unknown-question.json"
nok question-in-open  'model\.open_questions\[0\]\.section: open_questions is where the questions are listed' "$tmp/var-question-in-open.json"
nok sections-list     'model\.sections: expected an object keyed by section id, got list' "$tmp/var-sections-list.json"
nok extra-key         'model: unknown key\(s\) owner' "$tmp/var-extra-key.json"
nok bad-url           'model\.sources\[0\]\.url: not an http\(s\) URL' "$tmp/var-bad-url.json"
nok paren-url         'model\.sources\[0\]\.url: not an http\(s\) URL' "$tmp/var-paren-url.json"
nok req-bad-id        'model\.requirements\[1\]\.id: "REQ-2" is not R<number>' "$tmp/var-req-bad-id.json"
nok req-dup-id        'model\.requirements\[1\]\.id: R1 is listed twice' "$tmp/var-req-dup-id.json"
nok req-section       'model\.requirements\[0\]\.section: risks is not a section' "$tmp/var-req-section.json"
nok req-shape         'model\.requirements\[0\]\.acceptance: expected a list' "$tmp/var-req-shape.json"
nok heading-body      'model\.sections\.problem\.body: line 2 is a Markdown heading \("## Background"\)' "$tmp/var-heading-body.json"
nok heading-item      'model\.sections\.goals\.items\[1\]: line 1 is a Markdown heading' "$tmp/var-heading-item.json"
nok source-not-cited  'model\.sources: the source the facts fetched \(#12\) is not cited' "$M" pf-github-source
nok target-human      'facts\.target: doc00000000000000000000001 is not a write-prd document carrying agent_provenance=agent-created' "$tmp/cite-doc.json" pf-target-human
nok target-other      'facts\.target: doc00000000000000000000003 is not a write-prd document .*write-prd footer no' "$M" pf-target-other-agent
nok facts-error       'the facts carry an error \(not-installed\)' "$M" pf-cli-missing
nok repo-owns         'the repository owns write-prd' "$M" pf-repo-owns
# the default sections under a custom config: goals is no longer a section
HARNESS_CONFIG_JSON="$FIXT/config-custom.json" nok custom-unknown 'model\.sections\.goals: not a section of product\.prd_sections \(problem, users, rollout\)' "$M"

# without --check: closing keywords are rewritten (never emitted) and listed; an unknown
# section and a missing required section are warnings (skipped / marked, never invented)
python3 "$RP" --model "$tmp/var-closing.json" --out-dir "$tmp/rewrite" > /dev/null 2> "$tmp/rewrite.err"
chk $? "render: without --check a closing keyword is rewritten, not fatal"
ck "render: the rewritten text carries bare mentions" \
  sh -c "grep -qx 'Users copy tables by hand. #12.' '$tmp/rewrite/prd.md' && grep -qx 'Export reports; PROJ-9.' '$tmp/rewrite/prd.md'"
ck "render: no closing keyword + reference reaches the PRD, its JSON or the gdoc appendix" \
  sh -c "! grep -qiE '(close|fix|resolve)[a-z]*:? +(#|owner/|PROJ-)' '$tmp/rewrite/prd.md' '$tmp/rewrite/prd.json' '$tmp/rewrite/prd-gdoc.md'"
ck "render: the preview lists each rewrite" [ "$(grep -c '^- \(summary\|sections\.problem\.body\): `' "$tmp/rewrite/preview.md")" = 2 ]
python3 "$RP" --model "$tmp/var-heading-body.json" --out-dir "$tmp/demote" > /dev/null 2> "$tmp/demote.err"
chk $? "render: without --check a heading inside a body is a warning"
ck "render: the heading is demoted to bold, the renderer's headings stay intact" \
  sh -c "grep -qx '\*\*Background\*\*' '$tmp/demote/prd.md' && ! grep -q '^## Background' '$tmp/demote/prd.md' '$tmp/demote/prd.json'"
python3 "$RP" --model "$tmp/var-unknown-section.json" --out-dir "$tmp/unknown" > /dev/null 2> "$tmp/unknown.err"
chk $? "render: without --check an unknown section is a warning"
ck "render: the unknown section is skipped, never rendered nor kept in prd.json" \
  sh -c "grep -q '^render-prd: warning: model\.sections\.risks' '$tmp/unknown.err' && ! grep -q 'Data loss' '$tmp/unknown/prd.md' '$tmp/unknown/prd.json'"
python3 "$RP" --model "$tmp/var-missing-required.json" --out-dir "$tmp/missing" > /dev/null 2> "$tmp/missing.err"
chk $? "render: without --check a missing required section is a warning"
ck "render: the missing required section is marked, never filled" \
  sh -c "awk '/^## Success metrics/{f=1;next} /^## /{f=0} f' '$tmp/missing/prd.md' | grep -qx '_Missing: a required section with no input yet._'"
for v in bad-slug dotdot-slug; do
  python3 "$RP" --model "$tmp/var-$v.json" --out-dir "$tmp/slug-$v" > /dev/null 2>&1
  rc=$?; ok=1; [ "$rc" = 1 ] && [ ! -e "$tmp/slug-$v/prd.md" ] && ok=0
  chk "$ok" "render: a bad slug ($v) is refused even without --check (it becomes a path)"
done
python3 "$RP" --model "$M" --out-dir "$tmp/human-nocheck" --facts "$tmp/pf-target-human.out" --publish gdoc > /dev/null 2>&1
ck "render: without --check a non-write-prd target still gets gdoc create, never an import" \
  sh -c "grep -q '^gdoc create ' '$tmp/human-nocheck/preview.md' && ! grep -q '^gdoc import' '$tmp/human-nocheck/preview.md'"
# an invalid sections config names the doctor check: bad id, a reserved id, a closing keyword in a heading
cfgcase() {  # LABEL WANT-ERE CONFIG-JSON
  printf '%s\n' "$3" > "$tmp/bad-cfg.json"
  HARNESS_CONFIG_JSON="$tmp/bad-cfg.json" python3 "$RP" --model "$M" --out-dir "$tmp/badcfg" > /dev/null 2> "$tmp/badcfg.err"; rc=$?
  ok=1; [ "$rc" = 1 ] && grep -qE -- "$2.*product-config" "$tmp/badcfg.err" && ok=0
  chk "$ok" "render: a sections config with $1 is refused and names product-config"
}
cfgcase "a bad id"       'not lower-case snake_case' '{"product":{"prd_sections":[{"id":"Problem","heading":"P"}]}}'
cfgcase "a reserved id"  'id "requirements" is reserved' '{"product":{"prd_sections":[{"id":"problem","heading":"P"},{"id":"requirements","heading":"R"}]}}'
cfgcase "a closing keyword in a heading" "heading \"Fixes PROJ-1\" holds a closing keyword" '{"product":{"prd_sections":[{"id":"problem","heading":"Fixes PROJ-1"}]}}'

# the keyword alternation is the gitlab guard's, text for text (read the guard file, never import it)
g40="$here/../../../../../gitlab/guard.d/40-gitlab-closing.sh"
gk=$(python3 -c 'import sys
bs = chr(92)
for line in open(sys.argv[1]):
    if line.startswith("CLOSE_RE=" + chr(39) + bs + "b("):
        body = line.split(bs + "b(", 1)[1]
        print(body.split("):?" + bs + "s+", 1)[0] if "):?" + bs + "s+" in body else "")
        break' "$g40")
rk=$(python3 -c 'import re, sys
m = re.search(r"^CLOSING_KEYWORDS = r\"(.*)\"$", open(sys.argv[1]).read(), re.M)
print(m.group(1) if m else "")' "$RP")
ck "render: CLOSING_KEYWORDS equals the keyword alternation of CLOSE_RE in gitlab guard.d/40 (guard: '$gk', renderer: '$rk')" \
  sh -c '[ -n "$1" ] && [ "$1" = "$2" ]' _ "$gk" "$rk"
# the inlined blocks match core (sync_inline.py --check runs in the core suite; this is a fast local copy check)
core="$here/../../../../../core/lib"
for b in harness_config shape_check closing_rewrite prd_extract; do
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  src="$core/$b.py"
  [ -n "$(blk "$RP")" ] && cmp -s <(blk "$RP") <(blk "$src")
  chk $? "render: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done
for b in hn_timeout hcfg hrepo; do
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  case "$b" in hn_timeout) src="$core/compat.sh" ;; hcfg) src="$core/harness_config.sh" ;; *) src="$core/harness_repo.sh" ;; esac
  [ -n "$(blk "$PF")" ] && cmp -s <(blk "$PF") <(blk "$src")
  chk $? "prd-facts: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done

pd_finish write-prd
