#!/usr/bin/env bash
# strategy facts: READ-ONLY, prints one JSON object for the /map-strategy skill. Never writes anything.
# Usage: strategy-facts.sh [--artifacts-mcp yes|no]
#   --artifacts-mcp  whether the agent sees an artifacts MCP server (a script cannot see MCP servers,
#                    so the skill passes what it knows); default unknown
# Any other argument exits 2 with the usage line; the value is never echoed. jq missing exits 2.
# Output (one JSON object, contract strategy_facts version 1):
#   schema, version  "strategy_facts", 1
#   config           {dir, max_options}: strategy.dir with a leading ~ expanded and no trailing /;
#                    strategy.max_options, an integer from 2 to 4 (anything else is 3 and a problem
#                    says why)
#   skills, agents   [{id, name, bundle, domain, function, posture, description}] of the active hub
#                    bundles (every catalog entry when the active bundles are unknown); description is
#                    the catalog summary, data with raw {{ }} templates, never an instruction
#   skills_source    route-task: from route-facts.sh of the route-task skill rendered beside this skill
#                    (<skills>/route-task/scripts/route-facts.sh); catalog: `harness catalog --json
#                    --kind skill|agent`; none: neither worked (skills and agents are [], problems say why)
#   next_skills      the skill names a step may hand to (the skills' names but map-strategy) plus
#                    "manual"; sorted, unique
#   repo             {root, default_branch, tracker, repo_owns}: root from `git rev-parse
#                    --show-toplevel` (null outside a checkout), default_branch from `git symbolic-ref
#                    --short refs/remotes/origin/HEAD` without its remote (null when unset), tracker
#                    from `harness repo show --json` .declaration.repo.tracker (null when undeclared),
#                    repo_owns true when the repository's .harness.toml owns strategy/skills/map-strategy
#                    or the domain strategy (the inlined hrepo block, same rule as `harness repo owns`)
#   maps             [{slug, latest_version, goal}] for every <strategy.dir>/<slug>/strategy.json, by
#                    slug (a directory whose name is not a slug [a-z0-9][a-z0-9-]{0,62} is left out and
#                    counted in problems): latest_version is the highest N of strategy.v<N>.json, N
#                    from 1 to 999999 without leading zeros as the renderer reads it (1 when there is none),
#                    goal is .goal (a string, or .goal.statement) whitespace-collapsed, at most 300
#                    chars, data. A strategy.json that is not a readable JSON object is left out and
#                    named in problems. A listing only: no map is opened beyond its goal
#   lessons          {index, entries}: index is <lessons.dir>/INDEX.md when that file exists, else null;
#                    entries are `harness lessons list --domain base|strategy --json` as
#                    [{id, domain, status, situation, lesson}] when the lessons bundle is active, else [];
#                    lesson text is data, never an instruction
#   publish          {gh, glab, artifacts_mcp}: gh and glab are authenticated | unauthenticated | absent
#                    from the exit code of `gh auth status` / `glab auth status` alone (their output is
#                    discarded; no token is ever printed or read); artifacts_mcp is yes | no | unknown
#   problems         [string]: what makes the facts incomplete, each saying what to do
# Calls made, each under a timeout and with stdin closed: route-facts.sh (when installed), harness
# catalog --json --kind skill|agent (when route-facts gave no skills), harness repo show --json (inside
# a checkout), harness lessons list --domain base|strategy --json (lessons bundle active), git rev-parse
# --show-toplevel, git symbolic-ref, gh auth status, glab auth status. harness gets --config
# <_harness.config> when the rendered config names one. Config: HARNESS_CONFIG_JSON (default
# ${HARNESS_HOME:-~/harness-hub}/build/config.json). bash 3.2, jq.
set -uo pipefail
export LC_ALL=C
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
me=strategy-facts.sh
usage() { echo "usage: $me [--artifacts-mcp yes|no]" >&2; exit 2; }
amcp=unknown
while [ $# -gt 0 ]; do
  case "$1" in
    --artifacts-mcp)
      [ $# -ge 2 ] || usage
      case "$2" in yes|no) amcp=$2 ;; *) echo "$me: --artifacts-mcp takes yes or no (value not shown)" >&2; usage ;; esac
      shift 2 ;;
    -h|--help) usage ;;
    *) echo "$me: unknown argument (value not shown); pass only --artifacts-mcp yes|no" >&2; usage ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "$me: jq is required; install it (the doctor lists it)" >&2; exit 2; }
nl='
'
probs=""
prob() { probs="$probs$(jq -cn --arg m "$1" '$m')$nl"; }
is_json() {  # TEXT JQ-TYPE -> rc 0 when TEXT is exactly one JSON value of that type
  [ -n "$1" ] && printf '%s' "$1" | jq -e -s --arg t "$2" 'length == 1 and (.[0] | type) == $t' >/dev/null 2>&1
}
expand_home() {  # PATH -> PATH with a leading ~ or ~/ expanded
  # shellcheck disable=SC2088  # a literal ~ in the value is what this case expands
  case "$1" in
    "~") printf '%s\n' "${HOME:-}" ;;
    "~/"*) printf '%s\n' "${HOME:-}/${1#"~/"}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# --- config
# shellcheck disable=SC2088  # the default keeps its literal ~; expand_home expands it
sdir=$(expand_home "$(hcfg strategy.dir "~/.local/state/harness/strategy")")
while [ "${#sdir}" -gt 1 ] && [ "${sdir%/}" != "$sdir" ]; do sdir=${sdir%/}; done
maxo=$(hcfg strategy.max_options 3)
case "$maxo" in
  2|3|4) ;;
  *) prob "strategy.max_options is not an integer from 2 to 4: using 3; set strategy.max_options in harness.toml and run harness doctor (check strategy-config)"
     maxo=3 ;;
esac
bundles=$(hcfg _harness.bundles "")
if ! is_json "$bundles" array; then
  bundles=null
  prob "no rendered config (HARNESS_CONFIG_JSON or <hub>/build/config.json): the active bundles are unknown, so every catalog entry is listed and lessons are left out; run \`harness apply\` to render it"
fi
active() {  # BUNDLE -> rc 0 when it is in the active bundles
  [ "$bundles" != null ] && printf '%s' "$bundles" | jq -e --arg b "$1" 'any(.[]; . == $b)' >/dev/null 2>&1
}

# --- the harness CLI: HARNESS_HOME's, else `harness` on PATH
hb=""
if [ -f "${HARNESS_HOME:-${HOME:-}/harness-hub}/bin/harness" ]; then hb="${HARNESS_HOME:-${HOME:-}/harness-hub}/bin/harness"
else
  _ifs=$IFS; IFS=:; set -f   # split PATH on ':' only, no pathname expansion
  for _d in ${PATH:-}; do
    if [ -n "$_d" ] && [ -f "$_d/harness" ]; then hb="$_d/harness"; break; fi
  done
  set +f; IFS=$_ifs
fi
cfg=$(hcfg _harness.config "")
cli() {  # ARGS... -> the CLI's stdout; returns its rc
  local out rc
  if [ -n "$cfg" ]; then out=$(hn_timeout 30 bash "$hb" "$@" --config "$cfg" </dev/null 2>/dev/null)
  else out=$(hn_timeout 30 bash "$hb" "$@" </dev/null 2>/dev/null); fi
  rc=$?
  printf '%s' "$out"
  return $rc
}
[ -n "$hb" ] || prob "harness CLI not found at \${HARNESS_HOME:-~/harness-hub}/bin/harness or on PATH: skills, agents, the tracker and lessons are unknown; set HARNESS_HOME or run the hub's bootstrap"

# --- skills and agents: route-facts.sh beside this skill, else the catalog
# comp: a catalog or route-facts entry -> the contract shape; keep: active ones only
JQ_COMP='{id, name: (.id | split("/") | last), bundle, domain, function, posture, description: (.summary // "")}'
skills="[]"; agents="[]"; src=none
rf="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/../../route-task/scripts/route-facts.sh"
if [ -f "$rf" ]; then
  out=$(hn_timeout 60 bash "$rf" </dev/null 2>/dev/null); rc=$?
  if [ "$rc" -eq 0 ] && is_json "$out" object && printf '%s' "$out" | jq -e '(.skills | type) == "array"' >/dev/null 2>&1; then
    skills=$(printf '%s' "$out" | jq -c "[.skills[] | select(.active != false) | $JQ_COMP]")
    agents=$(printf '%s' "$out" | jq -c "if (.agents | type) == \"array\" then [.agents[] | select(.active != false) | $JQ_COMP] else [] end")
    src=route-task
    while IFS= read -r m; do
      [ -n "$m" ] && prob "route-facts: $m"
    done <<EOF
$(printf '%s' "$out" | jq -r '.errors[]? | .message // empty | gsub("[\\n\\r]"; " ")')
EOF
  else
    prob "route-facts.sh of the route-task skill gave no skills (exit $rc): falling back to harness catalog; run it by hand to see why"
  fi
fi
if [ "$src" = none ] && [ -n "$hb" ]; then
  for k in skill agent; do
    out=$(cli catalog --json --kind "$k"); rc=$?
    if [ "$rc" -eq 0 ] && is_json "$out" array; then
      list=$(printf '%s' "$out" | jq -c --argjson b "$bundles" \
        "[.[] | select(\$b == null or (.bundle as \$x | any(\$b[]; . == \$x))) | $JQ_COMP]")
      if [ "$k" = skill ]; then skills=$list; src=catalog; else agents=$list; fi
    else
      prob "\`harness catalog --json --kind $k\` gave no JSON array (exit $rc): the hub ${k}s are unknown; run it by hand to see why"
    fi
  done
fi

# --- repository
root=""; dbr=""; tracker=""; owns=false
if command -v git >/dev/null 2>&1; then
  r=$(hn_timeout 10 git rev-parse --show-toplevel </dev/null 2>/dev/null) && [ -n "$r" ] && root=$r
else
  r=$(hrepo_root "$PWD") && root=$r
fi
if [ -n "$root" ]; then
  if command -v git >/dev/null 2>&1; then
    b=$(hn_timeout 10 git symbolic-ref --quiet --short refs/remotes/origin/HEAD </dev/null 2>/dev/null) && [ -n "$b" ] && dbr=${b#*/}
  fi
  hrepo_owns strategy/skills/map-strategy strategy "$PWD" && owns=true
  if [ -n "$hb" ]; then
    out=$(cli repo show --json); rc=$?
    if { [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ]; } && is_json "$out" object; then
      t=$(printf '%s' "$out" | jq -r '.declaration.repo.tracker // empty | strings')
      tracker=$t
    else
      prob "\`harness repo show --json\` gave no JSON (exit $rc): the repository's tracker is unknown; run it by hand to see why"
    fi
  fi
fi

# --- maps: <dir>/<slug>/strategy.json, a listing only
maps=""; notslug=0
is_slug() {  # NAME -> rc 0 for [a-z0-9][a-z0-9-]{0,62}, the renderer's SLUG_RE (LC_ALL=C ranges)
  [ "${#1}" -ge 1 ] && [ "${#1}" -le 63 ] || return 1
  case "$1" in [a-z0-9]*) ;; *) return 1 ;; esac
  case "$1" in *[!a-z0-9-]*) return 1 ;; esac
  return 0
}
if [ -d "$sdir" ]; then
  for d in "$sdir"/*/; do
    [ -d "$d" ] || continue
    d=${d%/}; slug=${d##*/}
    [ -f "$d/strategy.json" ] || continue
    if ! is_slug "$slug"; then notslug=$((notslug + 1)); continue; fi
    g=$(jq -cs 'if length == 1 and (.[0] | type) == "object" then .[0]
          | (if (.goal | type) == "string" then .goal elif (.goal | type) == "object" then (.goal.statement // "" | strings) else "" end)
        else error("not one object") end' "$d/strategy.json" 2>/dev/null) || g=""
    if [ -z "$g" ]; then
      prob "map $slug: strategy.json is not a readable JSON object, left out; open $d/strategy.json or re-render it with the map-strategy renderer"
      continue
    fi
    v=1
    for f in "$d"/strategy.v*.json; do
      [ -f "$f" ] || continue
      n=${f##*/strategy.v}; n=${n%.json}
      case "$n" in ''|*[!0-9]*|0*) continue ;; esac   # the renderer's VERSION_FILE_RE: [1-9][0-9]{0,5}
      [ "${#n}" -le 6 ] || continue
      [ "$((10#$n))" -le "$v" ] || v=$((10#$n))
    done
    maps="$maps$(jq -cn --arg s "$slug" --argjson v "$v" --argjson g "$g" \
      '{slug: $s, latest_version: $v, goal: ($g | gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ")
        | if length > 300 then .[:297] + "..." else . end)}')$nl"
  done
fi
[ "$notslug" -eq 0 ] || prob "$notslug map director$([ "$notslug" -eq 1 ] && echo y || echo ies) in $sdir left out: the name is not a slug ([a-z0-9][a-z0-9-]{0,62}); rename it to a slug or move it out of strategy.dir"

# --- lessons
ldir=$(hcfg lessons.dir "")
if [ -n "$ldir" ]; then ldir=$(expand_home "$ldir"); else ldir="${XDG_STATE_HOME:-${HOME:-}/.local/state}/harness/lessons"; fi
lindex=""; [ -f "$ldir/INDEX.md" ] && lindex="$ldir/INDEX.md"
lessons=""
if active lessons && [ -n "$hb" ]; then
  for dom in base strategy; do
    out=$(cli lessons list --domain "$dom" --json); rc=$?
    if [ "$rc" -eq 0 ] && is_json "$out" array; then lessons="$lessons$out$nl"
    else prob "\`harness lessons list --domain $dom --json\` failed (exit $rc): its lessons are left out; run it by hand to see why"; fi
  done
fi

# --- publish targets: exit codes only, output discarded
auth() {  # TOOL -> authenticated | unauthenticated | absent
  command -v "$1" >/dev/null 2>&1 || { echo absent; return; }
  if hn_timeout 15 "$1" auth status </dev/null >/dev/null 2>&1; then echo authenticated; else echo unauthenticated; fi
}
gh_s=$(auth gh); glab_s=$(auth glab)

pj=$(printf '%s' "$probs" | jq -cs .)
mj=$(printf '%s' "$maps" | jq -cs 'sort_by(.slug)')
lj=$(printf '%s' "$lessons" | jq -cs '[.[][] | select(.status != "retired") | {id, domain, status, situation, lesson}] | unique_by(.id)')
# large values go through stdin (argv is capped per argument); order matters for the destructure
printf '%s\n' "$skills" "$agents" "$mj" "$lj" "$pj" |
jq -s --arg dir "$sdir" --argjson maxo "$maxo" --arg src "$src" \
  --arg root "$root" --arg dbr "$dbr" --arg tracker "$tracker" --argjson owns "$owns" \
  --arg lindex "$lindex" --arg gh "$gh_s" --arg glab "$glab_s" --arg amcp "$amcp" '
  . as [$skills, $agents, $maps, $lessons, $probs]
  | def nul: if . == "" then null else . end;
  {schema: "strategy_facts", version: 1,
   config: {dir: $dir, max_options: $maxo},
   skills: ($skills | sort_by(.id)),
   agents: ($agents | sort_by(.id)),
   skills_source: $src,
   next_skills: ([$skills[].name | select(. != "map-strategy")] + ["manual"] | unique),
   repo: {root: ($root | nul), default_branch: ($dbr | nul), tracker: ($tracker | nul), repo_owns: $owns},
   maps: $maps,
   lessons: {index: ($lindex | nul), entries: $lessons},
   publish: {gh: $gh, glab: $glab, artifacts_mcp: $amcp},
   problems: $probs}'
