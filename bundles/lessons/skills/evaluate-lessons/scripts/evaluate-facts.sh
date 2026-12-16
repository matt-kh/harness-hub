#!/usr/bin/env bash
# evaluate-lessons facts: READ-ONLY, prints one JSON object for the /evaluate-lessons skill.
# Usage: evaluate-facts.sh [ID...] [--domain D] [--stale] [--offline]
# Default: every open lesson (every status but retired). Output keys:
#   harness      path of the harness CLI used (as in retro-facts.sh), or null (then lessons is null)
#   hub          {root, branch, base_ref, base_date, repo}: the checkout the CLI belongs to; base_ref
#                is the ref the commits are read from (origin's default branch as last fetched, else
#                HEAD), base_date the date of its newest commit; repo is owner/name for a github.com
#                origin, else null. null outside a checkout
#   repo_owns    true when the cwd repository's .harness.toml owns lessons/skills/evaluate-lessons
#                or the domain base (the inlined hrepo block, same rule as `harness repo owns`)
#   filter       {ids, domain, stale} as asked
#   unknown_ids  asked ids that name no open lesson (under the other filters)
#   lessons      `harness lessons list --json` records, each with:
#                  history   the lines of the record's History section (`harness lessons show`),
#                            null when it could not be read
#                  stats     its `harness lessons stats --json` rows (before / after), maybe [];
#                            null when stats failed
#                  guide, sensor  {ref, exists, at_base, path, commits, more}: exists = the id is in
#                            `harness catalog`, i.e. in the hub's working tree (null when the
#                            catalog is unavailable); path = its file or directory in the hub, or
#                            null; at_base = path exists at base_ref (false: only on this branch);
#                            commits = at most 10 {sha, date, subject, since_update} touching it
#                            since the lesson was created, newest first, read from base_ref
#                            (since_update: not before `updated`); more = true when there were
#                            others. at_base and commits are null when base_ref cannot tell: no
#                            path, or a private component under local/, which the hub does not track
#                  can       {confirm, propose}: what the CLI would accept for this status
#                or null when the list could not be read
#   unreadable   {id, reason} of the records the CLI could not parse (not in lessons)
#   issues, prs  {items, truncated} of the hub repository, every state, newest first, at most 200;
#                or {items: null, reason}: offline, no gh, no github.com origin, or a gh failure.
#                A PR also has in_base: merged into the branch of base_ref (false for one merged into
#                another branch, such as a stack part; null when base_ref is HEAD)
# Config: HARNESS_CONFIG_JSON (default ${HARNESS_HOME:-~/harness-hub}/build/config.json); the CLI
# runs with --config <_harness.config> when the config names one. HARNESS_OFFLINE=1 = --offline.
# Never writes, never fetches. bash 3.2, jq, git; gh optional.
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
usage() { echo "usage: evaluate-facts.sh [ID...] [--domain D] [--stale] [--offline]" >&2; exit 2; }
ids=""; domain=""; stale=false; offline=false
[ "${HARNESS_OFFLINE:-}" != 1 ] || offline=true
while [ $# -gt 0 ]; do
  case "$1" in
    --domain) [ $# -ge 2 ] || usage; domain=$2; shift 2 ;;
    --stale) stale=true; shift ;;
    --offline) offline=true; shift ;;
    -*) usage ;;
    *) printf '%s' "$1" | grep -Eq '^[a-z]+-[0-9][0-9][0-9]$' || { echo "evaluate-facts.sh: not a lesson id: $1" >&2; usage; }
       ids="$ids$1 "; shift ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "evaluate-facts.sh: jq is required" >&2; exit 2; }
MAX_COMMITS=10; MAX_ITEMS=200

hb=""
if [ -f "${HARNESS_HOME:-${HOME:-}/harness-hub}/bin/harness" ]; then hb="${HARNESS_HOME:-${HOME:-}/harness-hub}/bin/harness"
else  # the CLI on PATH (the hub links bin/harness into ~/.local/bin)
  _ifs=$IFS; IFS=:
  for _d in ${PATH:-}; do
    if [ -n "$_d" ] && [ -f "$_d/harness" ]; then hb="$_d/harness"; break; fi
  done
  IFS=$_ifs
fi
cfg=$(hcfg _harness.config "")
promote=$(hcfg lessons.promote_after 3)
case "$promote" in ''|*[!0-9]*) promote=3 ;; esac

cli() { hn_timeout 30 bash "$hb" "$@" ${cfg:+--config "$cfg"} </dev/null 2>/dev/null; }   # stdout and rc of the CLI
json_or_null() {  # TEXT -> TEXT when it is one JSON value, else null
  if [ -n "$1" ] && printf '%s' "$1" | jq -e -s 'length == 1' >/dev/null 2>&1; then printf '%s' "$1"; else printf 'null'; fi
}
unavailable() { jq -cn --arg r "$1" '{items: null, reason: $r}'; }

owns=false
hrepo_owns lessons/skills/evaluate-lessons base "$PWD" && owns=true

# ---- the hub checkout the CLI belongs to ---------------------------------------------
hub_json=null; root=""; base=""; bname=""; slug=""
if [ -n "$hb" ]; then
  real=$hb; n=0
  while [ -L "$real" ] && [ $n -lt 20 ]; do   # no readlink -f on BSD
    t=$(readlink "$real"); n=$((n + 1))
    case "$t" in /*) real=$t ;; *) real="$(dirname "$real")/$t" ;; esac
  done
  root=$(cd "$(dirname "$real")/.." 2>/dev/null && pwd -P) || root=""
  if [ -n "$root" ] && [ "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" = "$root" ]; then
    branch=$(git -C "$root" symbolic-ref --short -q HEAD 2>/dev/null) || branch=""
    base=$(git -C "$root" symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null) || base=""
    if [ -z "$base" ]; then
      for b in origin/main origin/master HEAD; do
        if git -C "$root" rev-parse -q --verify "$b^{commit}" >/dev/null 2>&1; then base=$b; break; fi
      done
    fi
    case "$base" in origin/*) bname=${base#origin/} ;; esac
    bdate=""; [ -z "$base" ] || bdate=$(TZ=UTC git -C "$root" log -1 --date=short-local --format=%cd "$base" -- 2>/dev/null) || bdate=""
    # only owner/name leaves this block: the URL itself may carry a credential
    slug=$(git -C "$root" remote get-url origin 2>/dev/null \
      | sed -nE 's#^(git@|ssh://git@|https?://([^/@]*@)?)github\.com[:/]([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/?$#\3#p' | sed 's/\.git$//')
    hub_json=$(jq -cn --arg r "$root" --arg b "$branch" --arg base "$base" --arg bd "$bdate" --arg s "$slug" \
      'def n: if . == "" then null else . end; {root: $r, branch: ($b | n), base_ref: ($base | n), base_date: ($bd | n), repo: ($s | n)}')
  else root=""; fi
fi

# ---- lessons -------------------------------------------------------------------------
list=null; stats=null; catalog=null; unknown='[]'; unreadable='[]'
ids_json=$(printf '%s' "$ids" | jq -Rsc 'split(" ") | map(select(. != "")) | unique')
if [ -n "$hb" ]; then
  set -- lessons list --json
  [ -z "$domain" ] || set -- "$@" --domain "$domain"
  [ "$stale" = false ] || set -- "$@" --stale
  if l=$(cli "$@"); then list=$(json_or_null "$l"); fi
fi
if [ "$list" != null ]; then
  unknown=$(printf '%s' "$list" | jq -c --argjson ids "$ids_json" '$ids - map(.id)')
  unreadable=$(printf '%s' "$list" | jq -c --argjson ids "$ids_json" \
    'map(select(.status == "unreadable" and ($ids == [] or (.id as $i | $ids | index($i)))) | {id, reason})')
  list=$(printf '%s' "$list" | jq -c --argjson ids "$ids_json" 'map(select(.status != "unreadable")) | if $ids == [] then . else map(select(.id as $i | $ids | index($i))) end')
  if s=$(cli lessons stats --json); then stats=$(json_or_null "$s"); fi
  if c=$(cli catalog --json); then catalog=$(json_or_null "$c"); fi
fi

component() {  # REF CREATED UPDATED -> {ref, exists, at_base, path, commits, more}
  local entry exists=null path="" rel="" d at=null log=null raw
  entry=$(printf '%s' "$catalog" | jq -c --arg r "$1" 'if . == null then null else (map(select(.id == $r)) | .[0] // false) end')
  case "$entry" in null) ;; false) exists=false ;; *) exists=true
    rel=$(printf '%s' "$entry" | jq -r '"\(.bundle)/\(.ref // "")"') ;;
  esac
  if [ -n "$root" ] && [ -n "$rel" ]; then
    for d in bundles local/bundles; do
      # a doctor check or a manual step has no file of its own: its manifest is the place to look
      if [ -e "$root/$d/$rel" ]; then path="$d/$rel"; break
      elif [ -f "$root/$d/${rel%%/*}/bundle.toml" ]; then path="$d/${rel%%/*}/bundle.toml"; break; fi
    done
    path=${path%/}
    case "$path" in bundles/*)   # local/ is the user's overlay: the hub's history cannot tell
      if [ -n "$base" ]; then
        if git -C "$root" cat-file -e "$base:$path" 2>/dev/null; then at=true; else at=false; fi
        if raw=$(TZ=UTC git -C "$root" log "$base" -n $((MAX_COMMITS + 1)) --since="$2T00:00:00Z" --date=short-local \
                   --format='%h%x09%cd%x09%s' -- "$path" 2>/dev/null); then
          log=$(printf '%s' "$raw" | jq -Rnc --arg u "$3" \
            '[inputs | split("\t") | {sha: .[0], date: .[1], subject: (.[2:] | join(" ")), since_update: (.[1] >= $u)}]')
        fi
      fi ;;
    esac
  fi
  jq -cn --arg r "$1" --argjson e "$exists" --arg p "$path" --argjson at "$at" --argjson c "${log:-null}" --argjson max "$MAX_COMMITS" \
    '{ref: $r, exists: $e, at_base: $at, path: (if $p == "" then null else $p end),
      commits: (if $c == null then null else $c[:$max] end), more: (($c // []) | length > $max)}'
}

lessons=null
if [ "$list" != null ]; then
  lessons=$(
    printf '%s' "$list" | jq -r '.[] | [.id, .created, .updated, .guide_ref, .sensor_ref] | join(" ")' \
    | while read -r id created updated guide sensor; do
        hist=null
        if rec=$(cli lessons show "$id"); then
          hist=$(printf '%s\n' "$rec" | sed -n '/^## History$/,$p' | sed -n 's/^- //p' | jq -Rnc '[inputs]')
        fi
        jq -cn --arg id "$id" --argjson h "${hist:-null}" \
          --argjson g "$(component "$guide" "$created" "$updated")" --argjson s "$(component "$sensor" "$created" "$updated")" \
          '{id: $id, history: $h, guide: $g, sensor: $s}'
      done \
    | { printf '%s\n' "$list" "$stats"; cat; } \
    | jq -cs --argjson promote "$promote" '
        .[0] as $list | .[1] as $stats | (.[2:] | INDEX(.id)) as $x | $list | map(. as $l | . + {
          history: $x[.id].history,
          stats: (if $stats == null then null else
            [$stats[] | select(.lesson == $l.id) | {scope, window, sessions, asks, denies, corrections}] end),
          guide: $x[.id].guide, sensor: $x[.id].sensor,
          can: {confirm: (.status == "candidate" or .status == "recurring"),
                propose: (.status == "confirmed" or (.status == "recurring" and .recurred_objective >= $promote))}})'
  )
  lessons=$(json_or_null "$lessons")
fi

# ---- issues and PRs of the hub repository ----------------------------------------------
gh_items() {  # issue|pr FIELDS
  local out rc
  out=$(GH_PROMPT_DISABLED=1 hn_timeout 30 gh "$1" list -R "$slug" --state all --limit "$MAX_ITEMS" --json "$2" </dev/null 2>/dev/null); rc=$?
  if [ $rc -ne 0 ]; then unavailable "gh $1 list failed (rc $rc)"; return; fi
  out=$(json_or_null "$out")
  if [ "$out" = null ]; then unavailable "gh $1 list printed no JSON"; return; fi
  printf '%s' "$out" | jq -c --argjson max "$MAX_ITEMS" --arg b "$bname" \
    '{items: map(if has("labels") then .labels |= map(.name) else . end
                 | if has("baseRefName") then .in_base = (if $b == "" then null else .state == "MERGED" and .baseRefName == $b end) else . end),
      truncated: (length >= $max)}'
}
why=""
if [ -z "$hb" ]; then why="harness CLI not found"
elif [ "$offline" = true ]; then why="offline"
elif [ -z "$slug" ]; then why="the hub has no github.com origin"
elif ! command -v gh >/dev/null 2>&1; then why="gh not found"
fi
if [ -n "$why" ]; then issues=$(unavailable "$why"); prs=$issues
else
  issues=$(gh_items issue number,title,state,labels,updatedAt)
  prs=$(gh_items pr number,title,state,isDraft,headRefName,baseRefName,mergedAt)
fi

# the lists can outgrow one argument: stdin, one value per line
hbj=null; [ -z "$hb" ] || hbj=$(jq -cn --arg h "$hb" '$h')
printf '%s\n' "$hbj" "$hub_json" "$owns" "$ids_json" "$unknown" "$lessons" "$unreadable" "$issues" "$prs" \
  | jq -s --arg domain "$domain" --argjson stale "$stale" \
    '{harness: .[0], hub: .[1], repo_owns: .[2],
      filter: {ids: .[3], domain: (if $domain == "" then null else $domain end), stale: $stale},
      unknown_ids: .[4], lessons: .[5], unreadable: .[6], issues: .[7], prs: .[8]}'
