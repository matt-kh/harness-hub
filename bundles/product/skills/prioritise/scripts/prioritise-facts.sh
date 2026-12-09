#!/usr/bin/env bash
# prioritise facts: READ-ONLY, prints one JSON object. Never ranks, sets a priority, labels,
# edits or transitions anything; never prints a remote URL or an argument it cannot classify.
#
# Usage: prioritise-facts.sh [--jql 'JQL' | --project KEY | --repo OWNER/REPO]
#                            [--milestone NAME] [--label NAME]... [--limit N]
#   --jql 'JQL'        Jira: the backlog is the result of this query, one argument (single-quote
#                      it), in the order the query returns (end it with ORDER BY Rank to keep the
#                      board order)
#   --project KEY      Jira: the default backlog query of the project,
#                      `project = KEY AND statusCategory != Done ORDER BY Rank ASC`
#   --repo OWNER/REPO  GitHub: the open issues of this repository
#   --milestone NAME   GitHub: only the open issues in this milestone
#   --label NAME       GitHub: only the open issues carrying this label (repeatable: all of them)
#   --limit N          at most N items (1-200, default 100); more is reported as truncated
#   (none)             the repository's declaration: `.harness.toml` [repo] tracker = "jira" with
#                      [repo] project = "KEY" (the default query), or tracker = "github-issues"
#                      (gh repo view names the repository); a flag against the other tracker is
#                      an error
#
# Reads: Jira: jira whoami, jira api GETs (field list for the Rank field, search).
#        GitHub: gh auth status, gh api user, gh repo view, gh issue list. Never a write verb.
#
# Output: {repo_root, repo_owns, repo_declaration?, tracker, provider (jira|github|null),
#   provider_source (flag|repo|null), project (GitHub owner/repo; Jira the --project or declared
#   key, else null), query: {jql} | {milestone, labels[]}, me, clis{jira|gh: {installed,
#   authenticated}}, items[{ref, title, url, type, status, priority, rank, labels[], milestone}]
#   (priority: the Jira priority name; rank: Jira's opaque Rank value when the field is readable;
#   both null on GitHub, which has neither; milestone: GitHub only, else null), truncated,
#   errors[{source, code, message}], warnings[]}.
# Exit 0, or 1 on a usage error (the object then carries the error).
# Principle 8: repo_owns = the repository's .harness.toml owns product/skills/prioritise or the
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

export GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1 GH_PAGER=cat
tmp=$(mktemp -d "${TMPDIR:-/tmp}/prioritise-facts.XXXXXX") || { echo '{"errors":[{"source":"prioritise-facts","code":"tmp","message":"cannot create a temporary directory; set TMPDIR to a writable directory"}]}'; exit 1; }
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/errors"; : > "$tmp/warnings"; : > "$tmp/labels"
echo '{}' > "$tmp/clis.json"; echo '[]' > "$tmp/items.json"; echo 'null' > "$tmp/query.json"

err()  { jq -cn --arg s "$1" --arg c "$2" --arg m "$3" '{source:$s, code:$c, message:$m}' >> "$tmp/errors"; }
warn() { printf '%s\n' "$1" >> "$tmp/warnings"; }
out() {
  jq -n --arg root "${root:-}" --argjson owns "${owns:-false}" --arg decl "${decl:-}" --arg tracker "${tracker:-}" \
    --arg provider "${provider:-}" --arg psrc "${provider_source:-}" --arg project "${project:-}" --arg me "${me:-}" \
    --arg truncated "${truncated:-}" \
    --slurpfile clis "$tmp/clis.json" --slurpfile items "$tmp/items.json" --slurpfile query "$tmp/query.json" \
    --rawfile errors "$tmp/errors" --rawfile warnings "$tmp/warnings" '
    def nn: if . == "" then null else . end;
    {repo_root: ($root | nn), repo_owns: $owns}
    + (if $decl == "" then {} else {repo_declaration: $decl} end)
    + {tracker: ($tracker | nn), provider: ($provider | nn), provider_source: ($psrc | nn), project: ($project | nn),
       query: $query[0], me: ($me | nn), clis: $clis[0], items: $items[0], truncated: ($truncated == "true"),
       errors: [$errors | split("\n")[] | select(length > 0) | fromjson],
       warnings: [$warnings | split("\n")[] | select(length > 0)]}'
}
usage() {
  err prioritise-facts usage "$1; usage: prioritise-facts.sh [--jql 'JQL' | --project KEY | --repo OWNER/REPO] [--milestone NAME] [--label NAME]... [--limit N]"
  out; exit 1
}
# a one-line value without control characters, at most MAX characters (names, labels, JQL)
plain() {  # VALUE MAX
  [ -n "$1" ] && [ "${#1}" -le "$2" ] || return 1
  case "$1" in *[[:cntrl:]]*) return 1 ;; esac
  case "$1" in [[:space:]]*|-*) return 1 ;; esac
  return 0
}
# whole-value checks with case patterns (no grep: a value with a line break must never pass
# because one of its lines matches); the letters are spelled out, ranges follow the locale
UP=ABCDEFGHIJKLMNOPQRSTUVWXYZ LO=abcdefghijklmnopqrstuvwxyz DI=0123456789
is_key() {  # VALUE -> rc 0 for a Jira project key (PROJ)
  plain "$1" 64 || return 1
  case "$1" in ["$UP"]*) ;; *) return 1 ;; esac
  case "$1" in *[!"$UP$DI"_]*) return 1 ;; esac
  return 0
}
is_repo() {  # VALUE -> rc 0 for owner/repo without . or .. segments
  plain "$1" 200 || return 1
  case "$1" in */*/*|/*|*/) return 1 ;; */*) ;; *) return 1 ;; esac
  case "$1" in *[!"$UP$LO$DI"_./-]*) return 1 ;; esac
  return 0
}
is_limit() {  # VALUE -> rc 0 for 1..200
  case "$1" in ''|0*|*[!"$DI"]*) return 1 ;; esac
  [ "${#1}" -le 3 ] && [ "$1" -le 200 ]
}

flag_jql="" flag_project="" flag_repo="" milestone="" limit=100 gh_sel=0
while [ $# -gt 0 ]; do
  case "$1" in
    --jql)       [ $# -ge 2 ] && plain "$2" 2000 || usage "--jql needs one JQL query of at most 2000 characters on one line (single-quote it)"
                 case "$2" in *"'"*) usage "--jql holds a single quote: write JQL string literals in double quotes (summary ~ \"csv\") and single-quote the whole query" ;; esac
                 flag_jql=$2; shift 2 ;;
    --project)   [ $# -ge 2 ] && is_key "$2" || usage "--project needs a Jira project key (PROJ)"
                 flag_project=$2; shift 2 ;;
    --repo)      [ $# -ge 2 ] && is_repo "$2" || usage "--repo needs owner/repo"
                 case "/$2/" in */./*|*/../*) usage "--repo needs owner/repo without . or .. segments" ;; esac
                 flag_repo=$2; shift 2 ;;
    --milestone) [ $# -ge 2 ] && plain "$2" 200 || usage "--milestone needs a milestone title on one line"
                 milestone=$2; gh_sel=1; shift 2 ;;
    --label)     [ $# -ge 2 ] && plain "$2" 100 || usage "--label needs a label name on one line"
                 printf '%s\n' "$2" >> "$tmp/labels"; gh_sel=1; shift 2 ;;
    --limit)     [ $# -ge 2 ] && is_limit "$2" || usage "--limit needs a number from 1 to 200"
                 limit=$2; shift 2 ;;
    # an option name is echoed without its value; a positional argument never (it may be a URL with a token)
    -*) usage "unknown option ${1%%=*}" ;;
    *) usage "unexpected argument (not echoed); pass the backlog as --jql 'JQL', --project KEY or --repo owner/repo with --milestone or --label" ;;
  esac
done
[ -z "$flag_jql" ] || [ -z "$flag_project" ] || usage "--jql and --project exclude each other: write the project into the query"
if [ -n "$flag_jql$flag_project" ] && { [ -n "$flag_repo" ] || [ "$gh_sel" = 1 ]; }; then
  usage "Jira (--jql, --project) and GitHub (--repo, --milestone, --label) exclude each other: one tracker per backlog"
fi

owns=false decl="" tracker="" declared_project="" provider="" provider_source="" project="" me="" truncated="" jql=""
root=$(git rev-parse --show-toplevel 2>/dev/null) || root=""
if [ -n "$root" ]; then
  if hrepo_owns product/skills/prioritise product "$root"; then
    owns=true; decl=$(hrepo_file "$root") || decl=""; out; exit 0
  fi
  decl=$(hrepo_file "$root") || decl=""
  if [ -n "$decl" ]; then
    tracker=$(hrepo_get "$decl" repo tracker 2>/dev/null) || tracker=""
    declared_project=$(hrepo_get "$decl" repo project 2>/dev/null) || declared_project=""
  fi
fi

default_jql() { printf 'project = %s AND statusCategory != Done ORDER BY Rank ASC' "$1"; }

# the target: a flag, else the repository's declaration (never guessed from the remote)
if [ -n "$flag_jql$flag_project" ]; then
  provider=jira provider_source=flag project=$flag_project
  if [ -n "$flag_jql" ]; then jql=$flag_jql; else jql=$(default_jql "$flag_project"); fi
  [ "$tracker" != github-issues ] || err prioritise-facts tracker-mismatch "a Jira backlog (--jql, --project), but $decl declares tracker = \"github-issues\": pass --repo owner/repo with --milestone or --label, or run from a checkout whose tracker is Jira"
elif [ -n "$flag_repo" ] || [ "$gh_sel" = 1 ]; then
  provider=github provider_source=flag project=$flag_repo
  [ "$tracker" != jira ] || err prioritise-facts tracker-mismatch "a GitHub backlog (--repo, --milestone, --label), but $decl declares tracker = \"jira\": pass --jql 'JQL' or --project KEY, or run from a checkout whose tracker is GitHub Issues"
elif [ "$tracker" = jira ]; then
  provider=jira provider_source=repo project=$declared_project
  if [ -z "$project" ]; then
    err prioritise-facts no-project "$decl declares tracker = \"jira\" without [repo] project: pass --jql 'JQL' or --project KEY"
  elif ! is_key "$project"; then
    project=""   # never queried with a value that is not a project key
    err prioritise-facts bad-project "$decl declares a [repo] project that is not a Jira project key (PROJ): fix the declaration, or pass --jql 'JQL' or --project KEY"
  else
    jql=$(default_jql "$project")
  fi
elif [ "$tracker" = github-issues ]; then
  provider=github provider_source=repo
else
  err prioritise-facts no-target "no backlog: pass --jql 'JQL' or --project KEY (Jira), or --repo owner/repo with --milestone or --label (GitHub), or declare [repo] tracker in the repository's .harness.toml"
fi
if [ "$provider" = jira ]; then
  jq -n --arg j "$jql" '{jql: (if $j == "" then null else $j end)}' > "$tmp/query.json"
elif [ "$provider" = github ]; then
  jq -Rn --arg m "$milestone" '{milestone: (if $m == "" then null else $m end), labels: [inputs]}' < "$tmp/labels" > "$tmp/query.json"
fi

status_of() {  # TOOL STATUS-CMD... -> clis.TOOL = {installed, authenticated}
  local t=$1 inst=false auth=null; shift
  if command -v "$t" >/dev/null 2>&1; then
    inst=true auth=false
    if hn_timeout 20 "$@" > "$tmp/status.out" 2>/dev/null; then auth=true; fi
  fi
  jq --arg t "$t" --argjson i "$inst" --argjson a "$auth" '. + {($t): {installed: $i, authenticated: $a}}' \
    "$tmp/clis.json" > "$tmp/c" && mv "$tmp/c" "$tmp/clis.json"
  [ "$inst" = true ] || { err "$t" not-installed "$t is not installed: add the $T_BUNDLE bundle to [hub].bundles and run harness apply; never fall back to raw API calls"; return 1; }
  [ "$auth" = true ] || { err "$t" unauthenticated "$t is not authenticated: the user runs $T_LOGIN, then the skill starts again"; return 1; }
}
# jget FILE CMD...: run a read, keep stdout as FILE when it is JSON; rc 1 otherwise
jget() { local f=$1; shift; hn_timeout 30 "$@" > "$f" 2> "$tmp/last.err" && jq -e . "$f" >/dev/null 2>&1; }

# an error so far (tracker-mismatch, bad-project, no-target): read nothing from the tracker
[ -s "$tmp/errors" ] && provider_read="" || provider_read=$provider
case "$provider_read" in
  jira)
    T_BUNDLE=jira T_LOGIN="jira whoami (and the jira bundle's setup)"
    if status_of jira jira whoami && [ -n "$jql" ]; then
      me=$(jq -r '.name // empty' "$tmp/status.out" 2>/dev/null) || me=""
      rank_id=""
      if jget "$tmp/fields.json" jira api /rest/api/2/field; then
        rank_id=$(jq -r '[ .[]? | select(.name == "Rank" and ((.id // "") | test("^customfield_[0-9]+$"))) | .id ][0] // empty' "$tmp/fields.json")
      fi
      [ -n "$rank_id" ] || warn "the Jira Rank field could not be read: items carry rank null (the query's own order is kept)"
      fields="summary,status,issuetype,priority,labels${rank_id:+,$rank_id}"
      q=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$jql")
      jira_url=$(hcfg jira.url ""); jira_url=${jira_url%/}
      if jget "$tmp/search.json" jira api "/rest/api/2/search?jql=$q&fields=$fields&maxResults=$limit"; then
        jq -c --arg r "$rank_id" --arg u "$jira_url" '[ .issues[]? | {ref: .key, title: (.fields.summary // ""),
            url: (if $u == "" then null else "\($u)/browse/\(.key)" end),
            type: (.fields.issuetype.name // null), status: (.fields.status.name // null),
            priority: (.fields.priority.name // null),
            rank: (if $r == "" then null else (.fields[$r] // null) end),
            labels: (.fields.labels // []), milestone: null} ]' "$tmp/search.json" > "$tmp/items.json"
        truncated=$(jq -r '(.total // 0) > ((.issues // []) | length)' "$tmp/search.json")
      else
        err jira read-failed "jira api search failed: $(head -1 "$tmp/last.err"); check the query (jira search '<JQL>' shows Jira's message) and jira whoami"
      fi
    fi ;;
  github)
    T_BUNDLE=github
    gh_host=$(hcfg github.host github.com)
    T_LOGIN="gh auth login --hostname $gh_host --git-protocol ssh --web"
    if status_of gh gh auth status --hostname "$gh_host"; then
      if [ -z "$project" ]; then
        if [ -n "$root" ]; then
          project=$( (cd "$root" && hn_timeout 20 gh repo view --json nameWithOwner) 2>/dev/null | jq -r '.nameWithOwner // empty' 2>/dev/null) || project=""
        fi
        [ -n "$project" ] || err gh no-project "gh repo view could not name this checkout's GitHub repository: pass --repo owner/repo"
      fi
      if jget "$tmp/user.json" gh api user; then me=$(jq -r '.login // empty' "$tmp/user.json"); fi
      if [ -n "$project" ]; then
        set -- gh issue list -R "$project" --state open
        [ -z "$milestone" ] || set -- "$@" --milestone "$milestone"
        while IFS= read -r l; do set -- "$@" --label "$l"; done < "$tmp/labels"
        # one more than the limit: truncated only when there really is more
        if jget "$tmp/issues.json" "$@" --json number,title,url,labels,milestone --limit "$((limit + 1))"; then
          jq -c --argjson n "$limit" '[ .[:$n][] | {ref: "#\(.number)", title: (.title // ""), url: (.url // null), type: "issue", status: "open",
                   priority: null, rank: null, labels: [ .labels[]?.name ],
                   milestone: (.milestone.title // null)} ]' "$tmp/issues.json" > "$tmp/items.json"
          truncated=$(jq -r --argjson n "$limit" 'length > $n' "$tmp/issues.json")
        else
          err gh read-failed "gh issue list -R $project failed: $(head -1 "$tmp/last.err"); check the repository, the milestone and label names, and gh auth status"
        fi
      fi
    fi ;;
esac
if [ "$provider" != "" ] && [ ! -s "$tmp/errors" ] && [ "$(jq length "$tmp/items.json")" = 0 ]; then
  warn "the backlog is empty: the query matched no open item"
fi
[ "$truncated" != true ] || warn "the backlog holds more than $limit items: only the first $limit are scored (narrow the query or pass --limit up to 200)"
out
exit 0
