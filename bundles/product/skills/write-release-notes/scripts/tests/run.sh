#!/usr/bin/env bash
# Golden tests for write-release-notes: release-facts.sh against the fixture-routed gh, glab and
# jira stubs of bundles/product/tests/stubs in throw-away git repositories (golden/rf-*.txt:
# `# exit / # stderr / # stdout / # calls:`), then render-release-notes.py over those facts
# (golden/render-*/notes.md + preview.md) and its rejection cases. The stub call log must hold
# read verbs only. UPDATE=1 rewrites golden files (review the diff); KEEP=1 keeps the sandbox.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
RF="$here/../release-facts.sh"; RR="$here/../render-release-notes.py"
# shellcheck source=../../../../tests/stubs/lib.sh
. "$here/../../../../tests/stubs/lib.sh"
pd_init "$here"   # hermetic: HARNESS_CONFIG_JSON=/dev/null, empty HOME, stubbed CLIs; sets tmp, fail, cases

# ------------------------------------------------------------------ release-facts.sh
RP="$tmp/repos"
mkrepo() {  # DIR URL [LAYOUT] [head]: base commit 2026-01-01, v1.0.0 2026-01-10, v1.1.0 2026-02-10,
            # HEAD 2026-03-01; `head` also sets origin/main and origin/HEAD (the default branch offline)
  pd_repo "$1" "$2" "${3:-}"
  pd_commit "$1" 2026-01-10T00:00:00Z v1.0.0
  pd_commit "$1" 2026-02-10T00:00:00Z v1.1.0
  pd_commit "$1" 2026-03-01T00:00:00Z
  if [ "${4:-}" = head ]; then
    pd_q git -C "$1" update-ref refs/remotes/origin/main HEAD
    pd_q git -C "$1" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  fi
}
mkrepo "$RP/gh"   "git@github.com:owner/repo.git" "" head
mkrepo "$RP/ghapi" "git@github.com:owner/repo.git"
mkrepo "$RP/gl"   "https://dev:not-a-token@gitlab.example.com/group/sub/repo.git/"  # pragma: allowlist secret (fake credential: must never reach the output)
mkrepo "$RP/owns" "https://github.com/owner/repo" "$FIXT/repos/owns"
mkrepo "$RP/odd"  "ssh://git@git.example.com:2222/team/repo.git"
mkrepo "$RP/slash" "https://dev/ops:not-a-token@git.example.com/owner/repo.git"  # pragma: allowlist secret (fake credential with a '/')
pd_repo "$RP/none" ""

pd_run rf-github              0 -            "$RP/gh"   "$RF" v1.0.0
pd_run rf-github-status       0 -            "$RP/gh"   "$RF" v1.0.0 --status-update
pd_run rf-tag-range           0 -            "$RP/gh"   "$RF" v1.0.0 --until v1.1.0
pd_run rf-date-range          0 -            "$RP/gh"   "$RF" 2026-01-20 --until 2026-02-05
pd_run rf-github-jira         0 -            "$RP/gh"   "$RF" v1.0.0 --until v1.1.0 --jira
pd_run rf-gitlab-jira         0 -            "$RP/gl"   "$RF" v1.0.0 --until v1.1.0
pd_run rf-gitlab-status       0 -            "$RP/gl"   "$RF" v1.0.0 --status-update
pd_run rf-gitlab-jira-unauth  0 jira-unauth  "$RP/gl"   "$RF" v1.0.0
pd_run rf-unauthenticated     0 gh-unauth    "$RP/gh"   "$RF" v1.0.0
pd_run rf-gh-failed           0 gh-failed    "$RP/gh"   "$RF" v1.0.0
PATH="$SYSBIN" \
  pd_run rf-not-installed     0 -            "$RP/gh"   "$RF" v1.0.0
PATH="$SYSBIN" \
  pd_run rf-glab-not-installed 0 -           "$RP/gl"   "$RF" v1.0.0
pd_run rf-repo-owns           0 -            "$RP/owns" "$RF" v1.0.0
pd_run rf-unknown-provider    0 -            "$RP/odd"  "$RF" v1.0.0
pd_run rf-provider-flag       0 provider-flag          "$RP/odd"  "$RF" v1.0.0 --provider gitlab --until v1.1.0
pd_run rf-no-origin           0 -            "$RP/none" "$RF" 2026-01-01
pd_run rf-unknown-tag         1 -            "$RP/gh"   "$RF" v9.9.9
pd_run rf-until-before-since  1 -            "$RP/gh"   "$RF" v1.1.0 --until v1.0.0
pd_run rf-usage               1 -            "$RP/gh"   "$RF"
pd_run rf-bad-option          1 -            "$RP/gh"   "$RF" v1.0.0 --publish
pd_run rf-github-default-api  0 -            "$RP/ghapi" "$RF" v1.0.0 --until v1.1.0
pd_run rf-base-override       0 -            "$RP/gh"   "$RF" v1.0.0 --base feature-sub-01-csv
pd_run rf-gitlab-paged        0 gl-paged     "$RP/gl"   "$RF" v1.0.0 --until v1.1.0
pd_run rf-gitlab-page-stop    0 gl-page-stop "$RP/gl"   "$RF" v1.0.0
pd_run rf-gitlab-limit        0 gl-limit     "$RP/gl"   "$RF" v1.0.0 --limit 100
pd_run rf-impossible-date     1 -            "$RP/gh"   "$RF" 2026-02-31
pd_run rf-empty-until         1 -            "$RP/gh"   "$RF" v1.0.0 --until ""
pd_run rf-slash-credential    0 -            "$RP/slash" "$RF" v1.0.0

A="$tmp/calls.all"
bad=$(grep '^gh ' "$A" | grep -vE '^gh (auth status --hostname [^ ]+|repo view [^ ]+ --json defaultBranchRef|pr list -R [^ ]+ --state (merged --base [^ ]+ --search merged:[^ ]+|open) --json [^ ]+ --limit [0-9]+|issue view [0-9]+ -R [^ ]+ --json [^ ]+|issue list -R [^ ]+ --state open --label [^ ]+ --json [^ ]+ --limit [0-9]+)$' | head -3)
ck "release-facts: gh calls are reads (auth status, repo view, pr list, issue view, issue list)${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep '^glab ' "$A" | grep -vE '^glab (auth status --hostname [^ ]+|repo view [^ ]+ -F json|mr list -R [^ ]+ --merged --target-branch [^ ]+ --order merged_at --sort desc -F json -P 100 -p [0-9]+|mr list -R [^ ]+ -F json --per-page [0-9]+|issue list -R [^ ]+ --label [^ ]+ -F json --per-page [0-9]+)$' | head -3)
ck "release-facts: glab calls are reads (auth status, repo view, mr list, issue list)${bad:+ — $bad}" [ -z "$bad" ]
bad=$(grep '^jira ' "$A" | grep -vE '^jira (whoami|get [A-Z][A-Z0-9]*-[0-9]+)$' | head -3)
ck "release-facts: jira calls are whoami and get${bad:+ — $bad}" [ -z "$bad" ]
ck "release-facts: never calls gdoc" sh -c "! grep -q '^gdoc ' '$A'"
bad=$(grep -E -- ' (-f|-F [^j]|--field|--raw-field|--input|-X|--method|create|edit|merge|close|delete|release|label create)( |=|$)' "$A" | head -3)
ck "release-facts: no write verbs or flags in any call${bad:+ — $bad}" [ -z "$bad" ]
ck "release-facts: the remote URL's credential never reaches the output" sh -c "! grep -rq 'not-a-token' '$tmp/run'"
ck "release-facts: a ref's own commit time belongs to the previous release (#9 left out)" \
  sh -c "! jq -e '.items[] | select(.ref == \"#9\")' '$tmp/rf-github.out' >/dev/null"
ck "release-facts: the until ref bounds the range (#13 and #14 left out)" \
  [ "$(jq -c '[.items[].ref]' "$tmp/rf-tag-range.out")" = '["#10","#11","#12"]' ]
ck "release-facts: dates are whole UTC days (2026-01-20 .. 2026-02-05)" \
  [ "$(jq -c '[.items[].ref]' "$tmp/rf-date-range.out")" = '["#11","#12"]' ]
ck "release-facts: a missing gh is a structured error naming the bundle" \
  [ "$(jq -r '.errors[0].code + " " + (.errors[0].message | test("github bundle") | tostring)' "$tmp/rf-not-installed.out")" = "not-installed true" ]
ck "release-facts: an owned repository reads nothing" [ ! -s "$tmp/run/rf-repo-owns/calls" ]
ck "release-facts: GitHub searches merged:SINCE..UNTIL when --until is set" \
  grep -q -- '--search merged:2026-01-10T00:00:00Z\.\.2026-02-10T00:00:00Z ' "$tmp/run/rf-tag-range/calls"
ck "release-facts: GitHub date range searches merged:DATE..DATE" grep -q -- '--search merged:2026-01-20\.\.2026-02-05 ' "$tmp/run/rf-date-range/calls"
ck "release-facts: a PR merged into a sub branch never counts (#15)" \
  sh -c "! jq -e '.items[] | select(.ref == \"#15\")' '$tmp/rf-github.out' >/dev/null"
ck "release-facts: --base selects that branch's merges only" [ "$(jq -c '[.items[].ref]' "$tmp/rf-base-override.out")" = '["#15"]' ]
ck "release-facts: without origin/HEAD the default branch comes from gh repo view" \
  sh -c "grep -q '^gh repo view owner/repo ' '$tmp/run/rf-github-default-api/calls' && [ \"\$(jq -r .base '$tmp/rf-github-default-api.out')\" = main ]"
ck "release-facts: GitLab MRs into a sub branch never count, --until bounds the range (!43, !44 out)" \
  [ "$(jq -c '[.items[].ref]' "$tmp/rf-gitlab-jira.out")" = '["!40","!41","!42"]' ]
ck "release-facts: GitLab merged_at offsets are normalised to UTC" \
  [ "$(jq -c '[.items[].merged_at]' "$tmp/rf-gitlab-jira.out")" = '["2026-01-12T08:00:00Z","2026-01-25T08:30:00Z","2026-02-01T00:00:00Z"]' ]
ck "release-facts: rows without a parseable merged_at are counted in a warning" \
  grep -q '"2 merged MR(s) without a parseable merged_at were left out' "$tmp/rf-gitlab-jira.out"
ck "release-facts: a full GitLab page reads the next one (101 in range)" \
  sh -c "grep -q -- ' -p 2\$' '$tmp/run/rf-gitlab-paged/calls' && [ \"\$(jq '.items | length' '$tmp/rf-gitlab-paged.out')\" = 101 ]"
ck "release-facts: a full page reaching back past SINCE stops paging" sh -c "! grep -q -- ' -p 2\$' '$tmp/run/rf-gitlab-page-stop/calls'"
ck "release-facts: --limit reached on a full page is a warning, no further page" \
  sh -c "! grep -q -- ' -p 2\$' '$tmp/run/rf-gitlab-limit/calls' && grep -q 'read 100 merged MRs (--limit 100)' '$tmp/rf-gitlab-limit.out'"
ck "release-facts: impossible dates are refused" grep -q "SINCE '2026-02-31' is neither" "$tmp/rf-impossible-date.out"
ck "release-facts: an empty --until is a usage error" grep -q '"--until needs a ref or a date' "$tmp/rf-empty-until.out"
ck "release-facts: a credential part with a '/' is refused, never printed" \
  sh -c "grep -q '\"bad-origin\"' '$tmp/rf-slash-credential.out' && ! grep -rq 'ops:not' '$tmp/run/rf-slash-credential'"
ck "release-facts: Jira stoplist tokens are never looked up (UTF-8, SHA-256)" sh -c "! grep -qE '^jira get (UTF|SHA)-' '$A'"
# the origin parse gives the host/path rf_remote_norm (ticket-workflow repo-facts.sh) gives
rfsh="$here/../../../../../ticket-workflow/skills/work-ticket/scripts/lib/repo-facts.sh"
pr_repo="$tmp/parse"; pd_repo "$pr_repo" "git@example.com:x/y.git"
while IFS='|' read -r url want; do
  case "$url" in ''|'#'*) continue ;; esac
  # fake passwords are spliced in here so no literal user:password@host sits in this file
  url=${url/@TOK@/not-a-token}; url=${url/@PW@/p@ss}
  got=$(bash "$RF" --parse-remote "$url" 2>/dev/null)
  ref=""; if [ -f "$rfsh" ]; then
    git -C "$pr_repo" remote set-url origin "$url"
    ref=$(cd "$pr_repo" && HARNESS_CONFIG_JSON=/dev/null bash -c '. "$1"; rf_remote_id "$(rf_root)"' _ "$rfsh" 2>/dev/null)
  fi
  label=$(printf '%s' "$url" | sed -E 's#://[^/@]*@#://***@#')
  ck "release-facts: --parse-remote $label -> $want${ref:+ (rf_remote_norm: $ref)}" \
    sh -c '[ "$1" = "$2" ] && { [ -z "$3" ] || [ "$3" = "$2" ]; }' _ "$got" "$want" "$ref"
done <<'URLS'
ssh://git@git.example.com:2222/team/repo.git|git.example.com/team/repo
git@gitlab.example.com:group/sub/repo.git|gitlab.example.com/group/sub/repo
https://dev:@TOK@@gitlab.example.com/group/repo.git/|gitlab.example.com/group/repo
https://dev:@PW@@gitlab.example.com/group/repo.git|gitlab.example.com/group/repo
https://github.com:443/owner/repo|github.com/owner/repo
ssh://git@ssh.github.com:443/owner/repo.git|github.com/owner/repo
HTTPS://WWW.GitHub.com/owner/repo|github.com/owner/repo
git.example.com:/srv/git/repo.git|git.example.com/srv/git/repo
URLS
bash "$RF" --parse-remote "https://u/x:tok@host.example.com/g/r" > "$tmp/slash.out" 2>&1; rc=$?
ck "release-facts: --parse-remote refuses a '/' in the credential part (rc 2, nothing echoed)" \
  sh -c '[ "$1" = 2 ] && ! grep -q tok "$2"' _ "$rc" "$tmp/slash.out"

# ------------------------------------------------------------------ render-release-notes.py
# rr NAME FACTS-CASE MODEL [CONFIG] [ARGS...]: render with --check into golden/render-NAME/
rr() {
  local name=$1 fc=$2 model=$3 conf=${4:--}; shift 4
  local out="$tmp/render/render-$name"
  cases=$((cases + 1))
  [ "$conf" = - ] && conf=/dev/null || conf="$FIXT/$conf"
  if ! HARNESS_CONFIG_JSON=$conf python3 "$RR" --facts "$tmp/$fc.out" --model "$FIXT/$model.json" --out-dir "$out" --check "$@" \
       > /dev/null 2> "$tmp/render-$name.err"; then
    echo "FAIL render-$name"; cat "$tmp/render-$name.err"; fail=1; return
  fi
  pd_norm "$out/preview.md"
  if [ "${UPDATE:-0}" = 1 ]; then rm -rf "$GOLD/render-$name"; mkdir -p "$GOLD/render-$name"; cp "$out"/* "$GOLD/render-$name/"; echo "UPDATED render-$name"; return; fi
  if diff -ru "$GOLD/render-$name" "$out" > "$tmp/render-$name.diff"; then echo "PASS render-$name"
  else echo "FAIL render-$name"; head -40 "$tmp/render-$name.diff"; fail=1; fi
}
rr default-categories rf-github        model-github        -
rr custom-categories  rf-gitlab-jira   model-gitlab        config-custom.json
rr gitlab-defaults    rf-gitlab-jira   model-gitlab        -
rr status-update      rf-github-status model-github-status -  --status-update

N="$tmp/render/render-default-categories/notes.md"
ck "render: an unknown category label goes under Other changes" grep -q '^- Dependencies are up to date\. (\[#13\]' "$N"
ck "render: a linked issue's label places an unlabelled PR (#11 under Fixed)" \
  sh -c "awk '/^## Fixed/{f=1;next} /^## /{f=0} f' '$N' | grep -q 'no longer crashes'"
ck "render: config order decides the headings" \
  [ "$(grep '^## ' "$N" | tr '\n' '|')" = "## Highlights|## Added|## Fixed|## Documentation|## Other changes|" ]
C="$tmp/render/render-custom-categories/notes.md"
ck "render: a Jira issue type is a category label (Story first, before the model's category)" \
  sh -c "awk '/^## New/{f=1;next} /^## /{f=0} f' '$C' | grep -q 'audit log'"

# nok NAME WANT-ERE MODEL [ARGS...]: --check must fail with stderr matching WANT-ERE
nok() {
  local name=$1 want=$2 model=$3; shift 3
  cases=$((cases + 1))
  if python3 "$RR" --facts "$tmp/rf-github.out" --model "$FIXT/$model.json" --out-dir "$tmp/bad-$name" --check "$@" \
       > /dev/null 2> "$tmp/bad-$name.err"; then echo "FAIL reject $name (--check should fail)"; fail=1
  elif ! grep -qE -- "$want" "$tmp/bad-$name.err"; then echo "FAIL reject $name (stderr should match /$want/)"; cat "$tmp/bad-$name.err"; fail=1
  elif [ -e "$tmp/bad-$name/notes.md" ]; then echo "FAIL reject $name (wrote notes.md)"; fail=1
  else echo "PASS reject $name"; fi
}
nok closing-keyword  "items\[0\]\.summary: closing keyword 'fixes #5'; write the bare #5" bad-closing
nok closing-repo-ref "closing keyword 'Resolves: owner/repo#6'; write the bare owner/repo#6" bad-closing
nok closing-jira     "closing keyword 'closes PROJ-123'; write the bare PROJ-123" bad-closing
nok unknown-ref      'model\.items\[5\]\.ref: #99 is not a merged item in the facts' bad-unknown-ref
nok empty-summary    'model\.items\[1\]\.summary: is empty or blank' bad-empty-summary
nok uncovered        'model: #14 neither in items nor in omitted' bad-uncovered
nok range            'model\.range: since/until v0\.9\.0/now differ from the facts v1\.0\.0/now' bad-range
nok duplicate        'model\.omitted\[0\]\.ref: #13 is listed twice \(also in items\)' bad-duplicate
nok shape            'model\.items\[0\]: unknown key\(s\) pr; keep only category, ref, summary' bad-shape
nok status-no-facts  'facts: no open/blocked lists; re-run release-facts\.sh with --status-update' model-github-status --status-update
nok status-no-flag   'model\.status is set but --status-update was not given' model-github-status
# every closing form the gitlab guard knows, in the title, the highlights and a summary
nok closing-title       "title: closing keyword 'closes #5'" bad-closing-forms
nok closing-implements  "highlights\[0\]: closing keyword 'Implements PROJ-2'" bad-closing-forms
nok closing-closing     "highlights\[1\]: closing keyword 'closing #6'" bad-closing-forms
nok closing-fixing      "highlights\[2\]: closing keyword 'fixing #7'" bad-closing-forms
nok closing-resolving   "highlights\[3\]: closing keyword 'Resolving #8'" bad-closing-forms
nok closing-issue-word  "highlights\[4\]: closing keyword 'Closes issue #5'" bad-closing-forms
nok closing-project-ref "highlights\[5\]: closing keyword 'Closes other-proj#9'" bad-closing-forms
nok closing-work-item   "highlights\[6\]: closing keyword 'Closes https://gitlab\.example\.com/g/p/-/work_items/14'" bad-closing-forms
nok closing-repeated    "items\[0\]\.summary: closing keyword 'fixes #1'" bad-closing-forms
python3 "$RR" --facts "$tmp/rf-github.out" --model "$FIXT/bad-closing-forms.json" --out-dir "$tmp/forms" > /dev/null 2> "$tmp/forms.err"
chk $? "render: without --check every closing form is rewritten (Fix fixes #1 does not abort)"
ck "render: the repeated keyword collapses to the bare reference" grep -qF -- '- #1 in the export ([#10]' "$tmp/forms/notes.md"
ck "render: the title and highlights carry bare mentions" \
  sh -c "grep -qx '# Example 1.1.0 #5' '$tmp/forms/notes.md' && grep -qx -- '- PROJ-2 for admins' '$tmp/forms/notes.md' && grep -qx -- '- other-proj#9' '$tmp/forms/notes.md'"
ck "render: @mentions are written as code, never as live mentions" grep -qF -- '- Thanks `@alice` for the review' "$tmp/forms/notes.md"
ck "render: the preview title is rewritten too" grep -qx '# Preview: Example 1.1.0 #5' "$tmp/forms/preview.md"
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
print(m.group(1) if m else "")' "$RR")
ck "render: CLOSING_KEYWORDS equals the keyword alternation of CLOSE_RE in gitlab guard.d/40 (guard: '$gk', renderer: '$rk')" \
  sh -c '[ -n "$1" ] && [ "$1" = "$2" ]' _ "$gk" "$rk"

# without --check: closing keywords are rewritten (never emitted) and the rewrite is reported
python3 "$RR" --facts "$tmp/rf-github.out" --model "$FIXT/bad-closing.json" --out-dir "$tmp/rewrite" > /dev/null 2> "$tmp/rewrite.err"
chk $? "render: without --check a closing keyword is rewritten, not fatal"
ck "render: the rewritten summary carries bare mentions" \
  grep -qF -- '- Export any report as CSV; #5 and owner/repo#6, PROJ-123. ([#10]' "$tmp/rewrite/notes.md"
ck "render: no closing keyword + reference reaches the notes" sh -c "! grep -qiE '(close|fix|resolve)[a-z]*:? +(#|owner/|PROJ-)' '$tmp/rewrite/notes.md'"
ck "render: the preview lists each rewrite" [ "$(grep -c '^- items\[0\]\.summary: `' "$tmp/rewrite/preview.md")" = 3 ]
# without --check an uncovered item keeps its title, an unknown ref is skipped (both warned)
python3 "$RR" --facts "$tmp/rf-github.out" --model "$FIXT/bad-uncovered.json" --out-dir "$tmp/uncov" > /dev/null 2> "$tmp/uncov.err"
chk $? "render: without --check an uncovered item is a warning"
ck "render: the uncovered item keeps its title, never dropped" grep -qF -- '- Fix rounding in totals ([#14]' "$tmp/uncov/notes.md"
# facts with an error never render
printf '{"errors":[{"source":"gh","code":"unauthenticated","message":"gh is not authenticated"}],"items":[]}\n' > "$tmp/err-facts.json"
python3 "$RR" --facts "$tmp/err-facts.json" --model "$FIXT/model-github.json" --out-dir "$tmp/errf" > /dev/null 2> "$tmp/errf.err"; rc=$?
[ "$rc" = 1 ] && grep -q 'unauthenticated' "$tmp/errf.err"; chk $? "render: facts carrying an error are refused"
# an invalid categories config names the doctor check
printf '{"product":{"release_notes":{"categories":[{"label":"bug"}]}}}\n' > "$tmp/bad-cfg.json"
HARNESS_CONFIG_JSON="$tmp/bad-cfg.json" python3 "$RR" --facts "$tmp/rf-github.out" --model "$FIXT/model-github.json" --out-dir "$tmp/badcfg" > /dev/null 2> "$tmp/badcfg.err"; rc=$?
[ "$rc" = 1 ] && grep -q 'heading is missing.*product-config' "$tmp/badcfg.err"; chk $? "render: a malformed categories config is refused and names product-config"
# the inlined blocks match core (sync_inline.py --check runs in the core suite; this is a fast local copy check)
core="$here/../../../../../core/lib"
for b in harness_config shape_check; do
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  src="$core/harness_config.py"; [ "$b" = shape_check ] && src="$core/shape_check.py"
  [ -n "$(blk "$RR")" ] && cmp -s <(blk "$RR") <(blk "$src")
  chk $? "render: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done

pd_finish write-release-notes
