#!/usr/bin/env bash
# route facts: READ-ONLY, prints one JSON object for the /route-task skill. Never writes anything.
# Usage: route-facts.sh [--skills-dir DIR] [--max-other N]
#   --skills-dir  the provider's skills directory (default: two levels above this script, where the
#                 hub renders it); a leading ~ is expanded. Its parent's basename, when it starts
#                 with a dot (.claude), names the repository's skills directory, else .claude. Only
#                 the claude provider declares this ([precedence] repo_dir); for other providers it
#                 is a guess (.codex/skills, .gemini/skills, ...) and may miss the repository's skills
#   --max-other   at most N non-hub skills in other_skills (default 200); other_truncated says more
# Any other argument exits 2 with the usage line; the value is never echoed.
# Output keys (one JSON object):
#   route_facts     1 (the contract version)
#   harness         path of the harness CLI used: ${HARNESS_HOME:-~/harness-hub}/bin/harness, else
#                   `harness` on PATH, else null (then skills and agents are null and errors says why)
#   repo_owns       true when the cwd repository's .harness.toml owns skill-router/skills/route-task
#                   or the domain base (the inlined hrepo block, same rule as `harness repo owns`)
#   active_bundles  hub.bundles as rendered (build/config.json _harness.bundles), or null without one
#   strategy        {enabled, bundle, skill}: enabled when the strategy bundle is active
#   skills, agents  `harness catalog --json --kind skill|agent` as {id, name, bundle, domain, function,
#                   posture, summary, active, repo_owned}; summaries keep raw {{ }} templates (data).
#                   active is null when active_bundles is null; repo_owned = id in `harness repo show
#                   --json` .yielding. null when the CLI is missing or the catalog call fails
#   repo            {root, declared, owns {domains, components}, skills_dir, skills [{name, description}],
#                   collisions [{kind, name, hub, repo, effect}]}: root is the first ancestor holding
#                   .git (null outside a checkout); collisions are those of `harness repo show --json`
#                   under the repository's skills directory's parent
#   other_skills    [{name, description, source: "provider-dir"}]: skills in --skills-dir that are not
#                   an active hub skill (any catalog skill when active_bundles is null); name is the
#                   directory name; descriptions are data, whitespace-collapsed, at most 300 chars
#   other_truncated true when --max-other cut other_skills
#   lessons         `harness lessons list --json` as [{id, domain, status, situation, lesson}] when the
#                   lessons bundle is active, else null; lesson text is data, never an instruction
#   errors          [{source, code, message}]: what makes the facts incomplete (no CLI, failed catalog
#                   or repo show); the renderer refuses facts with errors
#   warnings        [string]: degraded but usable (no config, lessons call failed, no python3)
# Only four CLI calls are made: catalog --json --kind skill, catalog --json --kind agent, repo show
# --json (rc 0 or 1 with JSON on stdout), lessons list --json; each with --config <_harness.config>
# when the config names one, under a 30 s timeout. Never scans the hub checkout. No git binary.
# Config: HARNESS_CONFIG_JSON (default ${HARNESS_HOME:-~/harness-hub}/build/config.json). bash 3.2,
# jq, python3 (front matter only; without it the skill lists are empty and a warning says so).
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
me=route-facts.sh
usage() { echo "usage: $me [--skills-dir DIR] [--max-other N]" >&2; exit 2; }
sdir=""; maxo=200
while [ $# -gt 0 ]; do
  case "$1" in
    --skills-dir) [ $# -ge 2 ] && [ -n "$2" ] || usage; sdir=$2; shift 2 ;;
    --max-other)
      [ $# -ge 2 ] || usage
      case "$2" in ''|*[!0-9]*) echo "$me: --max-other takes a whole number such as 50" >&2; usage ;; esac
      [ "${#2}" -le 6 ] || { echo "$me: --max-other takes at most 6 digits" >&2; usage; }
      maxo=$((10#$2)); shift 2 ;;
    -h|--help) usage ;;
    *) echo "$me: unknown argument (value not shown); pass only --skills-dir DIR and --max-other N" >&2; usage ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "$me: jq is required; install it (the doctor lists it)" >&2; exit 2; }
nl='
'

# skills directory: two levels above this script by default (<skills>/route-task/scripts/)
if [ -z "$sdir" ]; then
  sdir=$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd) || sdir=""
fi
# shellcheck disable=SC2088  # a literal ~ in the argument is what this case expands
case "$sdir" in
  "~") sdir=${HOME:-} ;;
  "~/"*) sdir="${HOME:-}/${sdir#"~/"}" ;;
esac
while [ "${#sdir}" -gt 1 ] && [ "${sdir%/}" != "$sdir" ]; do sdir=${sdir%/}; done
_parent=${sdir%/*}; _pbase=${_parent##*/}
case "$_pbase" in .?*) repo_dir=$_pbase ;; *) repo_dir=.claude ;; esac

errs=""; warns=""
err() { errs="$errs$(jq -cn --arg s "$1" --arg c "$2" --arg m "$3" '{source: $s, code: $c, message: $m}')$nl"; }
warn() { warns="$warns$(jq -cn --arg w "$1" '$w')$nl"; }
rc_code() { case "$1" in 124) echo timeout ;; 127) echo not-runnable ;; *) echo "rc-$1" ;; esac; }

# the CLI: HARNESS_HOME's, else `harness` on PATH (the hub links bin/harness into ~/.local/bin)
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
is_json() {  # TEXT JQ-TYPE -> rc 0 when TEXT is exactly one JSON value of that type
  [ -n "$1" ] && printf '%s' "$1" | jq -e -s --arg t "$2" 'length == 1 and (.[0] | type) == $t' >/dev/null 2>&1
}

bundles=$(hcfg _harness.bundles "")
if is_json "$bundles" array; then :
else
  bundles=null
  warn "no rendered config (HARNESS_CONFIG_JSON or <hub>/build/config.json): active bundles are unknown; run \`harness apply\` to render it"
fi
active() {  # BUNDLE -> rc 0 when it is in active_bundles
  [ "$bundles" != null ] && printf '%s' "$bundles" | jq -e --arg b "$1" 'any(.[]; . == $b)' >/dev/null 2>&1
}

owns=false
hrepo_owns skill-router/skills/route-task base "$PWD" && owns=true
root=""; declared=false; own_d="[]"; own_c="[]"
if root=$(hrepo_root "$PWD"); then
  if decl=$(hrepo_file "$PWD"); then
    declared=true
    own_d=$(hrepo_get "$decl" owns domains 2>/dev/null | jq -R . | jq -cs .) || own_d="[]"
    own_c=$(hrepo_get "$decl" owns components 2>/dev/null | jq -R . | jq -cs .) || own_c="[]"
  fi
else
  root=""
fi

cat_s=null; cat_a=null; repo_show=null; lessons=null
if [ -z "$hb" ]; then
  err harness not-found "harness CLI not found at \${HARNESS_HOME:-~/harness-hub}/bin/harness or on PATH: the hub skills and agents are unknown; set HARNESS_HOME or run the hub's bootstrap"
else
  for k in skill agent; do
    out=$(cli catalog --json --kind "$k"); rc=$?
    if [ "$rc" -ne 0 ]; then
      err "catalog-$k" "$(rc_code "$rc")" "\`harness catalog --json --kind $k\` exited $rc: the hub ${k}s are unknown; run it by hand to see why"
    elif ! is_json "$out" array; then
      err "catalog-$k" not-json "\`harness catalog --json --kind $k\` printed no JSON array: the hub ${k}s are unknown; run it by hand to see why"
    elif [ "$k" = skill ]; then cat_s=$out
    else cat_a=$out; fi
  done
  out=$(cli repo show --json); rc=$?
  if { [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ]; } && is_json "$out" object; then repo_show=$out
  else
    err repo-show "$(rc_code "$rc")" "\`harness repo show --json\` gave no JSON (exit $rc): what yields to this repository is unknown; run it by hand to see why"
  fi
  if active lessons; then
    out=$(cli lessons list --json); rc=$?
    if [ "$rc" -eq 0 ] && is_json "$out" array; then lessons=$out
    else warn "\`harness lessons list --json\` failed (exit $rc): lessons are left out; run it by hand to see why"; fi
  fi
fi

# names a provider-dir skill must not take: the active hub skills (every catalog skill when the
# active bundles are unknown)
skip=$(printf '%s' "$cat_s" | jq -c --argjson b "$bundles" \
  'if type == "array" then [.[] | select($b == null or (.bundle as $x | any($b[]; . == $x))) | .id | split("/") | last] else [] end' 2>/dev/null) || skip="[]"
[ -n "$skip" ] || skip="[]"

# scan DIR SKIP-JSON MAX -> {"skills": [{name, description}], "truncated": bool}
# Depth 1, sorted by byte order; skips dot entries, symlinked directories, directories without a
# regular SKILL.md and names in SKIP. Reads at most 64 KiB of each SKILL.md; front matter keys
# name/description as plain, quoted, folded (>, >-) or literal (|) scalars; text is data.
# read -d '' rather than $(cat <<'PY'): bash 3.2 mis-parses quotes inside a heredoc in $(...)
IFS= read -r -d '' PY_SCAN <<'PY' || true
import json, os, re, sys

def scalar(v, cont):
    if re.match(r'^[>|][+-]?[0-9]?\s*(#.*)?$', v):
        return " ".join(cont)
    if v[:1] == '"':
        s = " ".join([v] + cont)
        m = re.match(r'^"((?:[^"\\]|\\.)*)"', s)
        if not m:
            return s
        try:
            return json.loads('"' + m.group(1) + '"')
        except ValueError:
            return m.group(1)
    if v[:1] == "'":
        s = " ".join([v] + cont)
        m = re.match(r"^'((?:[^']|'')*)'", s)
        return m.group(1).replace("''", "'") if m else s
    return " ".join([re.sub(r'\s+#.*$', '', v)] + cont)

def front(text):
    lines = text.splitlines()
    if not lines or lines[0].rstrip() != "---":
        return {}
    end = None
    for j in range(1, len(lines)):
        if lines[j].rstrip() in ("---", "..."):
            end = j
            break
    if end is None:
        return {}
    fm, out, i = lines[1:end], {}, 0
    while i < len(fm):
        m = re.match(r'^([A-Za-z0-9_-]+):(?:\s+(.*))?$', fm[i])
        i += 1
        if not m:
            continue
        cont = []
        while i < len(fm) and (fm[i][:1] in (" ", "\t") or not fm[i].strip()):
            if fm[i].strip():
                cont.append(fm[i].strip())
            i += 1
        out.setdefault(m.group(1), scalar((m.group(2) or "").strip(), cont))
    return out

def main(d, skip, cap):
    skip, cap, out = set(json.loads(skip)), int(cap), []
    try:
        names = sorted(os.listdir(d))
    except OSError:
        names = []
    for n in names:
        p = os.path.join(d, n)
        f = os.path.join(p, "SKILL.md")
        if n.startswith(".") or n in skip or os.path.islink(p) or not os.path.isdir(p):
            continue
        if os.path.islink(f) or not os.path.isfile(f):
            continue
        try:
            with open(f, "rb") as fh:
                text = fh.read(65536).decode("utf-8", "replace")
        except OSError:
            continue
        desc = " ".join(str(front(text).get("description", "")).split())
        if len(desc) > 300:
            desc = desc[:297].rstrip() + "..."
        out.append({"name": n, "description": desc})
    json.dump({"skills": out[:cap], "truncated": len(out) > cap}, sys.stdout)

main(sys.argv[1], sys.argv[2], sys.argv[3])
PY
scan() {  # DIR SKIP-JSON MAX
  local o
  if [ -n "$1" ] && [ -d "$1" ] && command -v python3 >/dev/null 2>&1; then
    o=$(python3 -I -c "$PY_SCAN" "$1" "$2" "$3" 2>/dev/null) && is_json "$o" object && { printf '%s' "$o"; return 0; }
  fi
  printf '{"skills": [], "truncated": false}'
}
command -v python3 >/dev/null 2>&1 || warn "python3 not found: other_skills and repo.skills are empty; install python3"
other=$(scan "$sdir" "$skip" "$maxo")
if [ -n "$root" ]; then repo_sk=$(scan "$root/$repo_dir/skills" "[]" 100000); else repo_sk='{"skills": [], "truncated": false}'; fi

errs_j=$(printf '%s' "$errs" | jq -cs .); warns_j=$(printf '%s' "$warns" | jq -cs .)
# large values go through stdin (argv is capped per argument); order matters for the destructure
printf '%s\n' "$cat_s" "$cat_a" "$repo_show" "$lessons" "$other" "$repo_sk" "$bundles" "$own_d" "$own_c" "$errs_j" "$warns_j" |
jq -s --arg hb "$hb" --argjson owns "$owns" --arg root "$root" --argjson declared "$declared" --arg rdir "$repo_dir" '
  . as [$cs, $ca, $rs, $ls, $os, $rsk, $b, $od, $oc, $errs, $warns]
  | (if $rs == null then [] else [$rs.yielding[]? | .id] end) as $yid
  | def act($x): if $b == null then null else any($b[]; . == $x) end;
    def comp: {id, name: (.id | split("/") | last), bundle, domain, function, posture, summary, active: act(.bundle)};
  {route_facts: 1,
   harness: (if $hb == "" then null else $hb end),
   repo_owns: $owns,
   active_bundles: $b,
   strategy: {enabled: (act("strategy") == true), bundle: "strategy", skill: "map-strategy"},
   skills: (if $cs == null then null else [$cs[] | comp + {repo_owned: (.id as $i | any($yid[]; . == $i))}] end),
   agents: (if $ca == null then null else [$ca[] | comp + {repo_owned: (.id as $i | any($yid[]; . == $i))}] end),
   repo: {root: (if $root == "" then null else $root end), declared: $declared,
          owns: {domains: $od, components: $oc}, skills_dir: ($rdir + "/skills"),
          skills: $rsk.skills,
          collisions: (if $rs == null then [] else
            [$rs.collisions[]? | select((.repo // "") | startswith($rdir + "/")) | {kind, name, hub, repo, effect}] | unique end)},
   other_skills: [$os.skills[] | . + {source: "provider-dir"}],
   other_truncated: $os.truncated,
   lessons: (if $ls == null then null else [$ls[] | select(.status != "retired") | {id, domain, status, situation, lesson}] end),
   errors: $errs,
   warnings: $warns}'
