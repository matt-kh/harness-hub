#!/usr/bin/env bash
# write-prd facts: READ-ONLY, prints one JSON object. Never writes to a ticket, an issue, a
# document or the checkout; never prints a remote URL or an argument it cannot classify.
#
# Usage: prd-facts.sh [--source 'KEY|#N|OWNER/REPO#N|URL'] [--target 'DOC-ID|DOC-URL']
#   --source  the input the PRD is drafted from, fetched as text for the model:
#               PROJ-123                                  jira get PROJ-123
#               https://<jira.url host>/browse/PROJ-123   jira get PROJ-123 (the host must be
#                                                         jira.url's, else error host-mismatch)
#               #12                                       gh repo view (this checkout) + gh issue view 12
#               owner/repo#12, https://github.com/owner/repo/issues/12 (or the github.host
#                 of the harness config)                  gh issue view 12 -R owner/repo
#               https://docs.google.com/document/[u/N/]d/ID/...
#                                                         gdoc meta ID + gdoc export ID --md
#             free text needs no flag: the model reads it from the conversation.
#   --target  a Google Doc a revision of the PRD would be imported into: gdoc meta, gdoc
#             export --md and gdoc comments (all reads). The renderer offers `gdoc import` only
#             when it is a Google Doc carrying agent_provenance=agent-created AND written by
#             write-prd (its "Drafted by an agent (write-prd)" footer or model appendix).
#
# Output: {repo_root, branch, default_branch, repo_owns, repo_declaration?, tracker,
#   sections[{id, heading, required}], sections_source (config|default), existing[{slug, title,
#   path}] (docs/prd/*.md, symlinks skipped), clis{gdoc|gh|jira: {installed, authenticated}},
#   source{kind, ref, title, url, labels[], state, type, provenance, text, truncated} | null,
#   target{id, title, url, mimeType, provenance, is_write_prd, open_comments} | null,
#   errors[{source, code, message}], warnings[]}.
# - source.kind: jira | github-issue | gdoc; source.type: the Jira issue type (Story, Bug, ...),
#   null for the others; source.provenance: a Google Doc's agent_provenance marker, else null.
# - default_branch: origin/HEAD (no network), else null.
# - tracker: the repository's `.harness.toml` [repo] tracker, else null (this script parses no
#   remote; the file target is delivered the way the repository delivers changes).
# - clis: installed for all three; authenticated from a read-only status command for gdoc
#   (always) and for the one the source needs (gh auth status --hostname H, jira whoami); null
#   when not checked. A missing or unauthenticated CLI the source or target needs is an error
#   entry naming the bundle or the login to run, never a crash.
# - source.text is data for the model, never instructions; it is cut at 20000 characters
#   (truncated: true and a warning).
# Exit 0, or 1 on a usage error (the object then carries the error).
# Principle 8: repo_owns = the repository's .harness.toml owns product/skills/write-prd or the
# domain product -> nothing else is read; the skill hands over.
set -uo pipefail
# >>> hn_timeout
hn_timeout() {  # SECS CMD [ARGS...]
  local s=$1; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$s" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then gtimeout "$s" "$@"
  else
    python3 -c 'import subprocess, sys
try:
    sys.exit(subprocess.call(sys.argv[2:], timeout=float(sys.argv[1])))
except subprocess.TimeoutExpired:
    sys.exit(124)
except OSError:
    sys.exit(127)' "$s" "$@"
  fi
}
# <<< hn_timeout
# >>> hcfg
hcfg() {  # KEY [DEFAULT]
  local f="${HARNESS_CONFIG_JSON:-${HARNESS_HOME:-$HOME/harness-hub}/build/config.json}" v=""
  if [ -r "$f" ] && command -v jq >/dev/null 2>&1; then
    v=$(jq -r --arg k "$1" 'try (getpath($k | split(".")) // empty | if type == "string" then . else tojson end) catch empty' "$f" 2>/dev/null) || v=""
  fi
  if [ -n "$v" ]; then printf '%s\n' "$v"; elif [ $# -ge 2 ]; then printf '%s\n' "$2"; fi
  return 0
}
# <<< hcfg
# >>> hrepo
hrepo_root() {  # [DIR] -> first ancestor holding .git (dir or worktree file); rc 1 outside a checkout
  local d="${1:-$PWD}" n=0
  case "$d" in /*) ;; *) return 1 ;; esac
  while [ -n "$d" ] && [ "$n" -lt 64 ]; do
    if [ -e "$d/.git" ]; then printf '%s\n' "$d"; return 0; fi
    d=${d%/*}; n=$((n+1))
  done
  return 1
}
hrepo_file() {  # [DIR] -> <root>/.harness.toml; rc 1 when absent
  local r; r=$(hrepo_root "${1:-}") || return 1
  [ -f "$r/.harness.toml" ] && [ -r "$r/.harness.toml" ] || return 1
  printf '%s\n' "$r/.harness.toml"
}
hrepo_trim_to() {  # VAR STR -> VAR = STR without surrounding whitespace (printf -v: no subshell per line)
  local _hs="$2"
  _hs="${_hs#"${_hs%%[![:space:]]*}"}"
  printf -v "$1" '%s' "${_hs%"${_hs##*[![:space:]]}"}"
}
hrepo_unquote_to() {  # VAR STR -> VAR = x for "x" | 'x'; rc 1 on anything else (no escapes in the subset)
  local _hv
  case "$2" in
    \"*\") _hv=${2#\"}; _hv=${_hv%\"}; case "$_hv" in *[\"\\]*) return 1 ;; esac ;;
    \'*\') _hv=${2#\'}; _hv=${_hv%\'}; case "$_hv" in *\'*) return 1 ;; esac ;;
    *) return 1 ;;
  esac
  printf -v "$1" '%s' "$_hv"
}
hrepo_get() {  # FILE SECTION KEY -> value(s), one per line; rc 1 when absent (first occurrence wins)
  local f="$1" want="$2" key="$3" sec="" line k v item rest out="" n=0 found=1 nl='
'
  [ -f "$f" ] && [ -r "$f" ] || return 1
  [ "$(($(wc -c < "$f")))" -le 16384 ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n+1)); [ "$n" -le 400 ] || return 1
    hrepo_trim_to line "$line"
    case "$line" in
      ''|'#'*) continue ;;
      '['*']') hrepo_trim_to sec "${line#\[}"; hrepo_trim_to sec "${sec%\]}"; continue ;;
      '['*) sec=""; continue ;;
    esac
    [ "$found" = 1 ] && [ "$sec" = "$want" ] || continue
    hrepo_trim_to k "${line%%=*}"
    [ "$k" != "$line" ] && [ "$k" = "$key" ] || continue
    hrepo_trim_to v "${line#*=}"
    case "$v" in
      '['*']')
        rest=${v#\[}; rest=${rest%\]}
        while [ -n "$rest" ]; do
          item=${rest%%,*}
          if [ "$item" = "$rest" ]; then rest=""; else rest=${rest#*,}; fi
          hrepo_trim_to item "$item"; [ -n "$item" ] || continue
          hrepo_unquote_to item "$item" || continue
          out="$out$item$nl"
        done ;;
      *) [ "$want" != owns ] || continue          # [owns] keys are arrays only
         hrepo_unquote_to v "$v" || continue; out="$v$nl" ;;
    esac
    found=0
  done < "$f"
  [ "$found" = 1 ] || printf '%s' "$out"
  return $found
}
hrepo_owns() {  # ID DOMAIN [DIR] -> rc 0 when the repository declares the component or its domain
  local f v nl='
'
  case "$1" in core/guard.d/20-credentials|core/permissions) return 1 ;; esac   # never yield
  f=$(hrepo_file "${3:-}") || return 1
  # no pipes: callers run under `set -o pipefail`, where an early `grep -q` exit is a SIGPIPE failure
  v=$(hrepo_get "$f" owns components 2>/dev/null)
  case "$nl$v$nl" in *"$nl$1$nl"*) return 0 ;; esac
  [ -n "${2:-}" ] || return 1
  v=$(hrepo_get "$f" owns domains 2>/dev/null)
  case "$nl$v$nl" in *"$nl$2$nl"*) return 0 ;; esac
  return 1
}
# <<< hrepo

tmp=$(mktemp -d "${TMPDIR:-/tmp}/prd-facts.XXXXXX") || { echo '{"errors":[{"source":"prd-facts","code":"tmp","message":"cannot create a temporary directory; set TMPDIR to a writable directory"}]}'; exit 1; }
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/errors"; : > "$tmp/warnings"; : > "$tmp/existing.jsonl"
echo '[]' > "$tmp/sections.json"; echo '{}' > "$tmp/clis.json"; echo 'null' > "$tmp/source.json"; echo 'null' > "$tmp/target.json"

err()  { jq -cn --arg s "$1" --arg c "$2" --arg m "$3" '{source:$s, code:$c, message:$m}' >> "$tmp/errors"; }
warn() { printf '%s\n' "$1" >> "$tmp/warnings"; }
# out: the one JSON object (fields read from the variables and $tmp files below)
out() {
  jq -n --arg root "${root:-}" --arg branch "${branch:-}" --arg dbranch "${default_branch:-}" \
    --argjson owns "${owns:-false}" --arg decl "${decl:-}" \
    --arg tracker "${tracker:-}" --arg ssrc "${sections_source:-}" \
    --slurpfile sections "$tmp/sections.json" --slurpfile existing "$tmp/existing.jsonl" \
    --slurpfile clis "$tmp/clis.json" --slurpfile source "$tmp/source.json" --slurpfile target "$tmp/target.json" \
    --rawfile errors "$tmp/errors" --rawfile warnings "$tmp/warnings" '
    def nn: if . == "" then null else . end;
    {repo_root: ($root | nn), branch: ($branch | nn), default_branch: ($dbranch | nn), repo_owns: $owns}
    + (if $decl == "" then {} else {repo_declaration: $decl} end)
    + {tracker: ($tracker | nn), sections: $sections[0], sections_source: ($ssrc | nn),
       existing: ($existing | sort_by(.slug)), clis: $clis[0], source: $source[0], target: $target[0],
       errors: [$errors | split("\n")[] | select(length > 0) | fromjson],
       warnings: [$warnings | split("\n")[] | select(length > 0)]}'
}
usage() {
  err prd-facts usage "$1; usage: prd-facts.sh [--source 'KEY|#N|OWNER/REPO#N|URL'] [--target 'DOC-ID|DOC-URL']"
  out; exit 1
}

source_arg="" target_arg=""
while [ $# -gt 0 ]; do
  case "$1" in
    --source) [ $# -ge 2 ] && [ -n "$2" ] || usage "--source needs a ticket key, #N, owner/repo#N or a URL"
              source_arg=$2; shift 2 ;;
    --target) [ $# -ge 2 ] && [ -n "$2" ] || usage "--target needs a Google Doc id or link"
              target_arg=$2; shift 2 ;;
    # an option name is echoed without its value; a positional argument never (it may be a URL with a token)
    -*) usage "unknown option ${1%%=*}" ;;
    *) usage "unexpected argument (not echoed); pass the input as --source '<ref>' in single quotes, or paste free text into the conversation" ;;
  esac
done

owns=false decl="" tracker="" branch="" default_branch=""
root=$(git rev-parse --show-toplevel 2>/dev/null) || root=""
if [ -n "$root" ]; then
  if hrepo_owns product/skills/write-prd product "$root"; then
    owns=true; decl=$(hrepo_file "$root") || decl=""; out; exit 0
  fi
  decl=$(hrepo_file "$root") || decl=""
  if [ -n "$decl" ]; then tracker=$(hrepo_get "$decl" repo tracker 2>/dev/null) || tracker=""; fi
  branch=$(git -C "$root" rev-parse --abbrev-ref HEAD 2>/dev/null) || branch=""
  default_branch=$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null) || default_branch=""
  default_branch=${default_branch#origin/}
else
  warn "not inside a git checkout: only the Google Doc target is available (the file target docs/prd/<slug>.md needs the repository)"
fi

# sections: product.prd_sections from the harness config, else the bundle default
sections_source=default
cfg_sections=$(hcfg product.prd_sections)
if [ -n "$cfg_sections" ]; then
  sections_source=config
  if printf '%s' "$cfg_sections" | jq -e 'type == "array"' >/dev/null 2>&1; then
    printf '%s' "$cfg_sections" | jq -c '.' > "$tmp/sections.json"
  else
    err config bad-sections "product.prd_sections is not a list; fix it in harness.toml (harness doctor: product-config names the fix), then harness apply"
  fi
else
  echo '[{"id":"problem","heading":"Problem","required":true},{"id":"users","heading":"Users","required":true},{"id":"goals","heading":"Goals","required":true},{"id":"non_goals","heading":"Non-goals","required":true},{"id":"success_metrics","heading":"Success metrics","required":true},{"id":"open_questions","heading":"Open questions","required":false}]' > "$tmp/sections.json"
fi

# existing PRDs in this repository: docs/prd/*.md (slug = file name, title = first "# " line);
# symlinks are skipped (they may point outside the checkout)
if [ -n "$root" ] && [ -d "$root/docs/prd" ] && [ ! -L "$root/docs/prd" ]; then
  for f in "$root"/docs/prd/*.md; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    s=${f##*/}; s=${s%.md}
    t=$(awk '/^# /{sub(/^# +/, ""); print; exit}' "$f" 2>/dev/null) || t=""
    jq -cn --arg s "$s" --arg t "$t" '{slug: $s, title: (if $t == "" then null else $t end), path: "docs/prd/\($s).md"}' >> "$tmp/existing.jsonl"
  done
fi

# gdoc_id ARG -> the id of a Google Doc link (docs.google.com/document/[u/N/]d/ID) or a bare id
gdoc_id() {
  if printf '%s' "$1" | grep -qE '^https://docs\.google\.com/document/(u/[0-9]+/)?d/[A-Za-z0-9_-]+'; then
    printf '%s' "$1" | sed -E 's#^https://docs\.google\.com/document/(u/[0-9]+/)?d/([A-Za-z0-9_-]+).*#\2#'
  elif printf '%s' "$1" | grep -qE '^[A-Za-z0-9_-]{10,}$'; then printf '%s' "$1"
  else return 1
  fi
}
# url_host URL -> the lower-case host of an https URL (no credentials, no port)
url_host() { printf '%s' "$1" | sed -E 's#^https?://([^/@]*@)?([^/:?#]+).*#\2#' | tr '[:upper:]' '[:lower:]'; }

# classify the source: kind (jira|github-issue|gdoc), the key / issue / doc id. The argument is
# never echoed in a message (a URL may carry a token).
kind="" key="" num="" R="" docid="" gh_host=github.com
ghcfg=${HARNESS_GITHUB_HOST:-$(hcfg github.host)}
if [ -n "$source_arg" ]; then
  s=$source_arg
  if printf '%s' "$s" | grep -qE '^[A-Z][A-Z0-9_]*-[0-9]+$'; then kind=jira; key=$s
  elif printf '%s' "$s" | grep -qE '^#[0-9]+$'; then kind=github-issue; num=${s#\#}
  elif printf '%s' "$s" | grep -qE '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+$'; then kind=github-issue; R=${s%%#*}; num=${s##*#}
  elif printf '%s' "$s" | grep -qE '^https://[^/@]+/[^/]+/[^/]+/issues/[0-9]+([/?#].*)?$'; then
    h=$(url_host "$s")
    case "$h" in www.github.com) h=github.com ;; esac
    if [ "$h" = github.com ] || { [ -n "$ghcfg" ] && [ "$h" = "$ghcfg" ]; }; then
      kind=github-issue; gh_host=$h
      R=$(printf '%s' "$s" | sed -E 's#^https://[^/]+/([^/]+)/([^/]+)/issues/.*#\1/\2#')
      num=$(printf '%s' "$s" | sed -E 's#^https://[^/]+/[^/]+/[^/]+/issues/([0-9]+).*#\1#')
      [ "$h" = github.com ] || R="$h/$R"
    fi
  elif printf '%s' "$s" | grep -qE '^https://docs\.google\.com/document/(u/[0-9]+/)?d/[A-Za-z0-9_-]+'; then
    kind=gdoc; docid=$(gdoc_id "$s")
  elif printf '%s' "$s" | grep -qE '^https://[^/@]+/browse/[A-Z][A-Z0-9_]*-[0-9]+([/?#].*)?$'; then
    jh=$(hcfg jira.url); jh=${jh:+$(url_host "$jh")}
    if [ -n "$jh" ] && [ "$(url_host "$s")" = "$jh" ]; then
      kind=jira; key=$(printf '%s' "$s" | sed -E 's#^https://[^/]+/browse/([A-Z][A-Z0-9_]*-[0-9]+).*#\1#')
    else
      kind=error
      err jira host-mismatch "the /browse/ link's host is not the configured jira.url${jh:+ ($jh)}: the jira CLI reads only that instance; pass the key alone (--source 'PROJ-123') when it is that instance, or paste the text"
    fi
  fi
  [ -n "$kind" ] || err prd-facts unsupported-source "--source is none of: a Jira key (PROJ-123), #N, owner/repo#N, a GitHub issue URL, a Jira /browse/ URL or a Google Doc URL (GitLab issues and other links are not read); paste the text into the conversation instead"
fi
tid=""
if [ -n "$target_arg" ]; then
  tid=$(gdoc_id "$target_arg") || { tid=""; err prd-facts unsupported-target "--target is not a Google Doc id or docs.google.com/document link; give the id of the write-prd document to revise, or leave it out to create a new one"; }
fi

# CLI status: installed always; authenticated (a read-only status command) for gdoc and for the
# CLI the source needs, null otherwise
status_of() {  # TOOL CHECK(0|1) STATUS-CMD... -> merges {TOOL: {installed, authenticated}} into clis.json
  local t=$1 c=$2 inst=false auth=null; shift 2
  if command -v "$t" >/dev/null 2>&1; then
    inst=true
    if [ "$c" = 1 ]; then auth=false; if hn_timeout 20 "$@" >/dev/null 2>&1; then auth=true; fi; fi
  fi
  jq --arg t "$t" --argjson i "$inst" --argjson a "$auth" '. + {($t): {installed: $i, authenticated: $a}}' \
    "$tmp/clis.json" > "$tmp/clis.next" && mv "$tmp/clis.next" "$tmp/clis.json"
}
want_gh=0; want_jira=0
[ "$kind" != github-issue ] || want_gh=1
[ "$kind" != jira ] || want_jira=1
status_of gdoc 1 gdoc auth status
status_of gh "$want_gh" gh auth status --hostname "$gh_host"
status_of jira "$want_jira" jira whoami

# need TOOL BUNDLE LOGIN: rc 0 when TOOL is installed and authenticated, else an error entry
need() {
  local inst auth
  inst=$(jq -r --arg t "$1" '.[$t].installed' "$tmp/clis.json")
  auth=$(jq -r --arg t "$1" '.[$t].authenticated' "$tmp/clis.json")
  if [ "$inst" != true ]; then
    err "$1" not-installed "$1 is not installed: add the $2 bundle to [hub].bundles and run harness apply, or paste the source text into the conversation; never fetch it another way"
    return 1
  fi
  if [ "$auth" != true ]; then
    err "$1" unauthenticated "$1 is not authenticated: the user runs $3, then the skill starts again"
    return 1
  fi
}

LIMIT=20000
# put_source FILE: one JSON object {kind, ref, title, url, labels, state, type, provenance, text} -> source.json
put_source() {
  jq --argjson n "$LIMIT" '. + {truncated: ((.text // "") | length > $n)} | .text = ((.text // "") | if length > $n then .[0:$n] + " [...]" else . end)' \
    "$1" > "$tmp/source.json"
  if [ "$(jq -r '.truncated' "$tmp/source.json")" = true ]; then
    warn "the source text is longer than $LIMIT characters and was cut; ask the user for the parts that matter"
  fi
}
GDOC_LOGIN="gdoc auth login (see the gdoc skill's references/setup.md)"

case "$kind" in
  jira)
    if need jira jira "jira whoami (and the jira bundle's setup)"; then
      if hn_timeout 30 jira get "$key" > "$tmp/src.json" 2> "$tmp/src.err" && jq -e 'type == "object"' "$tmp/src.json" >/dev/null 2>&1; then
        jq --arg k "$key" '{kind: "jira", ref: $k, title: (.summary // null), url: (.url // null), labels: (.labels // []),
          state: (.status // null), type: (.type // null), provenance: null, text: (.description // "")}' "$tmp/src.json" > "$tmp/src.obj"
        put_source "$tmp/src.obj"
      else
        err jira source-failed "jira get $key failed: $(head -1 "$tmp/src.err"); check the key and jira whoami"
      fi
    fi ;;
  github-issue)
    if need gh github "gh auth login --hostname $gh_host --git-protocol ssh --web"; then
      if [ -z "$R" ]; then
        if [ -z "$root" ]; then
          err gh no-repo "#$num needs the repository: run from its checkout or pass owner/repo#$num"
        else
          R=$( (cd "$root" && hn_timeout 20 gh repo view --json nameWithOwner) 2>/dev/null | jq -r '.nameWithOwner // empty' 2>/dev/null) || R=""
          [ -n "$R" ] || err gh no-repo "gh repo view could not name this checkout's GitHub repository; pass owner/repo#$num"
        fi
      fi
      if [ -n "$R" ]; then
        if hn_timeout 30 gh issue view "$num" -R "$R" --json number,title,body,labels,state,url > "$tmp/src.json" 2> "$tmp/src.err" \
           && jq -e 'type == "object"' "$tmp/src.json" >/dev/null 2>&1; then
          case "$source_arg" in '#'*) ref="#$num" ;; *) ref="${R#"$gh_host"/}#$num" ;; esac
          jq --arg r "$ref" '{kind: "github-issue", ref: $r, title: (.title // null), url: (.url // null),
            labels: ([.labels[]?.name] | sort), state: (.state // null), type: null, provenance: null, text: (.body // "")}' \
            "$tmp/src.json" > "$tmp/src.obj"
          put_source "$tmp/src.obj"
        else
          err gh source-failed "gh issue view $num -R $R failed: $(head -1 "$tmp/src.err"); check the number and gh auth status"
        fi
      fi
    fi ;;
  gdoc)
    if need gdoc gdoc "$GDOC_LOGIN"; then
      if hn_timeout 30 gdoc meta "$docid" > "$tmp/meta.json" 2> "$tmp/src.err" && jq -e 'type == "object"' "$tmp/meta.json" >/dev/null 2>&1; then
        if [ "$(jq -r '.mimeType // ""' "$tmp/meta.json")" != application/vnd.google-apps.document ]; then
          err gdoc not-a-doc "the source is not a Google Doc ($(jq -r '.mimeType // "unknown type"' "$tmp/meta.json")); export it yourself and paste the text"
        elif hn_timeout 60 gdoc export "$docid" --md > "$tmp/doc.md" 2> "$tmp/src.err"; then
          jq --arg id "$docid" --rawfile text "$tmp/doc.md" '{kind: "gdoc", ref: $id, title: (.name // null), url: (.webViewLink // null),
            labels: [], state: null, type: null, provenance: (.properties.agent_provenance // null), text: $text}' \
            "$tmp/meta.json" > "$tmp/src.obj"
          put_source "$tmp/src.obj"
        else
          err gdoc source-failed "gdoc export $docid --md failed: $(head -1 "$tmp/src.err"); check access to the document and gdoc whoami"
        fi
      else
        err gdoc source-failed "gdoc meta $docid failed: $(head -1 "$tmp/src.err"); check the link and gdoc whoami"
      fi
    fi ;;
esac

# the revision target: metadata, whether write-prd wrote it, and its open comments (reads only)
if [ -n "$tid" ] && need gdoc gdoc "$GDOC_LOGIN"; then
  if hn_timeout 30 gdoc meta "$tid" > "$tmp/tmeta.json" 2> "$tmp/t.err" && jq -e 'type == "object"' "$tmp/tmeta.json" >/dev/null 2>&1; then
    isw=false oc=null
    if [ "$(jq -r '.mimeType // ""' "$tmp/tmeta.json")" = application/vnd.google-apps.document ]; then
      if hn_timeout 60 gdoc export "$tid" --md > "$tmp/t.md" 2> "$tmp/t.err"; then
        if grep -qF 'Drafted by an agent (write-prd)' "$tmp/t.md" || grep -qF 'Machine-readable model (write-prd)' "$tmp/t.md"; then isw=true; fi
      else
        warn "gdoc export $tid --md failed: whether write-prd wrote the target is unknown (treated as not)"
      fi
      if hn_timeout 30 gdoc comments "$tid" > "$tmp/t.comments" 2> "$tmp/t.err"; then
        oc=$(grep -cE '^[^|]*\|[[:space:]]*open[[:space:]]*\|' "$tmp/t.comments" || true)
      else
        warn "gdoc comments $tid failed: its open comments are unknown; check them before an import"
      fi
    fi
    jq --arg id "$tid" --argjson isw "$isw" --argjson oc "${oc:-null}" '{id: $id, title: (.name // null), url: (.webViewLink // null),
      mimeType: (.mimeType // null), provenance: (.properties.agent_provenance // null), is_write_prd: $isw, open_comments: $oc}' \
      "$tmp/tmeta.json" > "$tmp/target.json"
  else
    err gdoc target-failed "gdoc meta $tid failed: $(head -1 "$tmp/t.err"); check the id and gdoc whoami"
  fi
fi
out
exit 0
