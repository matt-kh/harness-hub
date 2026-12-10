#!/usr/bin/env bash
# plan-epic facts: READ-ONLY, prints one JSON object. Never creates, edits, labels, links or
# transitions anything; never prints a remote URL or an argument it cannot classify.
#
# Usage: epic-facts.sh [--project KEY | --repo OWNER/REPO] [--roadmap]
#   --project KEY      the Jira project the epic and its children go into
#   --repo OWNER/REPO  the GitHub repository the epic issue and its child issues go into
#   (neither)          the repository's declaration: `.harness.toml` [repo] tracker = "jira" with
#                      [repo] project = "KEY", or tracker = "github-issues" (gh repo view names
#                      the repository); a flag against the other tracker is an error
#   --roadmap          also read the open epics (Jira: issuetype = Epic, not Done) or the open
#                      issues (GitHub) with their fixVersions / milestone, for the now/next/later
#                      table; nothing is written
#
# Reads: Jira: jira whoami, jira api GETs (mypermissions, createmeta, project versions, search).
#        GitHub: gh auth status, gh api user, gh repo view, gh label list, gh api milestones (GET),
#        gh issue list. Never a write verb.
#
# Output: {repo_root, repo_owns, repo_declaration?, tracker, provider (jira|github|null),
#   provider_source (flag|repo|null), project, me, creatable, clis{jira|gh: {installed,
#   authenticated}, render_ticket: {installed}}, types[] (Jira: name, subtask, required[{id, name,
#   schema, allowed[]}], has_description, field_ids{name: id}), epic_type, versions_unreleased[]
#   ({name, releaseDate}), labels[], label_pending (GitHub: agent-drafted missing; null when the
#   labels could not be read) and milestones[] (GitHub: names, open titles), can_assign (WRITE+),
#   roadmap: null | {items[{ref, title, url, status, versions[]}], truncated}, errors[{source,
#   code, message}], warnings[]}.
# The object is also the --facts render-ticket reads (Jira: project, types, versions_unreleased;
# GitHub: provider, project, creatable, labels, milestones, can_assign). It never carries
# priorities or components: plan-epic sets neither, and render-ticket checks a priority only when
# the facts list them.
# GitHub: a permission below TRIAGE (no labelling), or TRIAGE without the label (creating it needs
# WRITE), is the error no-label-permission. A declared [repo] project that is not a key is
# bad-project; --repo with a . or .. segment is a usage error.
# Exit 0, or 1 on a usage error (the object then carries the error).
# Principle 8: repo_owns = the repository's .harness.toml owns product/skills/plan-epic or the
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
tmp=$(mktemp -d "${TMPDIR:-/tmp}/epic-facts.XXXXXX") || { echo '{"errors":[{"source":"epic-facts","code":"tmp","message":"cannot create a temporary directory; set TMPDIR to a writable directory"}]}'; exit 1; }
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/errors"; : > "$tmp/warnings"
echo '{}' > "$tmp/clis.json"; echo '[]' > "$tmp/types.json"; echo '[]' > "$tmp/versions.json"
echo '[]' > "$tmp/labels.json"; echo '[]' > "$tmp/milestones.json"; echo 'null' > "$tmp/roadmap.json"

err()  { jq -cn --arg s "$1" --arg c "$2" --arg m "$3" '{source:$s, code:$c, message:$m}' >> "$tmp/errors"; }
warn() { printf '%s\n' "$1" >> "$tmp/warnings"; }
out() {
  jq -n --arg root "${root:-}" --argjson owns "${owns:-false}" --arg decl "${decl:-}" --arg tracker "${tracker:-}" \
    --arg provider "${provider:-}" --arg psrc "${provider_source:-}" --arg project "${project:-}" --arg me "${me:-}" \
    --arg creatable "${creatable:-}" --arg can_assign "${can_assign:-}" --arg epic_type "${epic_type:-}" \
    --arg label_pending "${label_pending:-}" \
    --slurpfile clis "$tmp/clis.json" --slurpfile types "$tmp/types.json" --slurpfile versions "$tmp/versions.json" \
    --slurpfile labels "$tmp/labels.json" --slurpfile milestones "$tmp/milestones.json" --slurpfile roadmap "$tmp/roadmap.json" \
    --rawfile errors "$tmp/errors" --rawfile warnings "$tmp/warnings" '
    def nn: if . == "" then null else . end;
    def nb: if . == "" then null else (. == "true") end;
    {repo_root: ($root | nn), repo_owns: $owns}
    + (if $decl == "" then {} else {repo_declaration: $decl} end)
    + {tracker: ($tracker | nn), provider: ($provider | nn), provider_source: ($psrc | nn), project: ($project | nn),
       me: ($me | nn), creatable: ($creatable | nb), clis: $clis[0]}
    + (if $provider == "jira" then {types: $types[0], epic_type: ($epic_type | nn), versions_unreleased: $versions[0]}
       elif $provider == "github" then {labels: $labels[0], label_pending: ($label_pending | nb), milestones: $milestones[0],
             can_assign: ($can_assign | nb)}
       else {} end)
    + {roadmap: $roadmap[0],
       errors: [$errors | split("\n")[] | select(length > 0) | fromjson],
       warnings: [$warnings | split("\n")[] | select(length > 0)]}'
}
usage() {
  err epic-facts usage "$1; usage: epic-facts.sh [--project KEY | --repo OWNER/REPO] [--roadmap]"
  out; exit 1
}

flag_project="" flag_repo="" roadmap=0
while [ $# -gt 0 ]; do
  case "$1" in
    --project) [ $# -ge 2 ] && printf '%s' "$2" | grep -qE '^[A-Z][A-Z0-9_]*$' || usage "--project needs a Jira project key (PROJ)"
               flag_project=$2; shift 2 ;;
    --repo)    [ $# -ge 2 ] && printf '%s' "$2" | grep -qE '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' || usage "--repo needs owner/repo"
               case "/$2/" in */./*|*/../*) usage "--repo needs owner/repo without . or .. segments" ;; esac
               flag_repo=$2; shift 2 ;;
    --roadmap) roadmap=1; shift ;;
    # an option name is echoed without its value; a positional argument never (it may be a URL with a token)
    -*) usage "unknown option ${1%%=*}" ;;
    *) usage "unexpected argument (not echoed); the PRD is read by render-epic.py --read-prd, not here" ;;
  esac
done
[ -z "$flag_project" ] || [ -z "$flag_repo" ] || usage "--project and --repo exclude each other: one tracker per plan"

owns=false decl="" tracker="" declared_project="" provider="" provider_source="" project="" me="" creatable="" can_assign="" epic_type="" label_pending="" perm=""
root=$(git rev-parse --show-toplevel 2>/dev/null) || root=""
if [ -n "$root" ]; then
  if hrepo_owns product/skills/plan-epic product "$root"; then
    owns=true; decl=$(hrepo_file "$root") || decl=""; out; exit 0
  fi
  decl=$(hrepo_file "$root") || decl=""
  if [ -n "$decl" ]; then
    tracker=$(hrepo_get "$decl" repo tracker 2>/dev/null) || tracker=""
    declared_project=$(hrepo_get "$decl" repo project 2>/dev/null) || declared_project=""
  fi
fi

# render-ticket: the ticket-workflow bundle's renderer on PATH; never improvised
if command -v render-ticket >/dev/null 2>&1; then rt=true; else rt=false
  err render-ticket not-installed "render-ticket is not on PATH: add the ticket-workflow bundle to [hub].bundles and run harness apply (it links ~/.local/bin/render-ticket); never render or write a create command another way"
fi
jq --argjson i "$rt" '. + {render_ticket: {installed: $i}}' "$tmp/clis.json" > "$tmp/c" && mv "$tmp/c" "$tmp/clis.json"

# the target: a flag, else the repository's declaration (never guessed from the remote)
if [ -n "$flag_project" ]; then
  provider=jira provider_source=flag project=$flag_project
  [ "$tracker" != github-issues ] || err epic-facts tracker-mismatch "--project $flag_project, but $decl declares tracker = \"github-issues\": pass --repo owner/repo, or run from a checkout whose tracker is Jira"
elif [ -n "$flag_repo" ]; then
  provider=github provider_source=flag project=$flag_repo
  [ "$tracker" != jira ] || err epic-facts tracker-mismatch "--repo $flag_repo, but $decl declares tracker = \"jira\": pass --project KEY, or run from a checkout whose tracker is GitHub Issues"
elif [ "$tracker" = jira ]; then
  provider=jira provider_source=repo project=$declared_project
  if [ -z "$project" ]; then
    err epic-facts no-project "$decl declares tracker = \"jira\" without [repo] project: pass --project KEY"
  elif ! printf '%s' "$project" | grep -qE '^[A-Z][A-Z0-9_]*$'; then
    project=""   # never read with a value that is not a project key (it lands in API paths)
    err epic-facts bad-project "$decl declares a [repo] project that is not a Jira project key (PROJ): fix the declaration or pass --project KEY"
  fi
elif [ "$tracker" = github-issues ]; then
  provider=github provider_source=repo
else
  err epic-facts no-target "no tracker: pass --project KEY (Jira) or --repo owner/repo (GitHub), or declare [repo] tracker in the repository's .harness.toml"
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

case "$provider" in
  jira)
    T_BUNDLE=jira T_LOGIN="jira whoami (and the jira bundle's setup)"
    if status_of jira jira whoami; then
      me=$(jq -r '.name // empty' "$tmp/status.out" 2>/dev/null) || me=""
      if [ -n "$project" ]; then
        if jget "$tmp/perm.json" jira api "/rest/api/2/mypermissions?projectKey=$project"; then
          creatable=$(jq -r '.permissions.CREATE_ISSUES.havePermission == true' "$tmp/perm.json")
          [ "$creatable" = true ] || err jira not-creatable "the token cannot create issues in $project: pick a project you can create in (--project KEY)"
        else
          err jira read-failed "jira api mypermissions for $project failed: $(head -1 "$tmp/last.err"); check the key and jira whoami"
        fi
        if jget "$tmp/meta.json" jira api "/rest/api/2/issue/createmeta?projectKeys=$project&expand=projects.issuetypes.fields"; then
          jq -c '[ .projects[0].issuetypes[]? | {
              name, subtask: (.subtask // false),
              required: [ (.fields // {}) | to_entries[] | select(.value.required == true)
                          | select((.key | IN("project","issuetype","summary")) | not)
                          | {id: .key, name: .value.name, schema: .value.schema.type,
                             allowed: [ .value.allowedValues[]? | (.value // .name) ]} ],
              has_description: ((.fields // {}) | has("description")),
              field_ids: ( (.fields // {}) | to_entries | map({key: .value.name, value: .key}) | from_entries ) } ]' \
            "$tmp/meta.json" > "$tmp/types.json"
          epic_type=$(jq -r '[.[] | select(.name == "Epic" and (.subtask | not))][0].name // empty' "$tmp/types.json")
          [ -n "$epic_type" ] || warn "$project has no Epic issue type: plan-epic cannot create the epic there (pick another project)"
        else
          err jira read-failed "jira api createmeta for $project failed: $(head -1 "$tmp/last.err")"
        fi
        if jget "$tmp/vers.json" jira api "/rest/api/2/project/$project/versions"; then
          jq -c '[ .[] | select(((.released // false) or (.archived // false)) | not) | {name, releaseDate: (.releaseDate // null)} ]' \
            "$tmp/vers.json" > "$tmp/versions.json"
        else
          warn "jira api versions for $project failed: the roadmap buckets cannot be matched to fixVersions"
        fi
        if [ "$roadmap" = 1 ]; then
          jql="project%3D$project%20AND%20issuetype%3DEpic%20AND%20statusCategory%21%3DDone%20ORDER%20BY%20key"
          if jget "$tmp/rm.json" jira api "/rest/api/2/search?jql=$jql&fields=summary,status,fixVersions&maxResults=100"; then
            jq -c '{items: [ .issues[]? | {ref: .key, title: (.fields.summary // ""), url: null,
                      status: (.fields.status.name // null), versions: [ .fields.fixVersions[]?.name ]} ],
                    truncated: ((.total // 0) > ((.issues // []) | length))}' "$tmp/rm.json" > "$tmp/roadmap.json"
          else
            err jira read-failed "jira api search for the open epics of $project failed: $(head -1 "$tmp/last.err")"
          fi
        fi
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
        if jget "$tmp/repo.json" gh repo view "$project" --json hasIssuesEnabled,viewerPermission,nameWithOwner; then
          project=$(jq -r --arg p "$project" '.nameWithOwner // $p' "$tmp/repo.json")
          creatable=$(jq -r '.hasIssuesEnabled == true' "$tmp/repo.json")
          perm=$(jq -r '.viewerPermission // ""' "$tmp/repo.json")
          # TRIAGE applies labels; assigning and creating a label need WRITE
          can_assign=false; case "$perm" in WRITE|MAINTAIN|ADMIN) can_assign=true ;; esac
          [ "$creatable" = true ] || err gh not-creatable "issues are disabled in $project: enable them or pick another repository"
          case "$perm" in
            TRIAGE|WRITE|MAINTAIN|ADMIN) ;;
            *) err gh no-label-permission "your permission in $project is ${perm:-unknown}, below TRIAGE: you cannot label issues there, so no issue can carry agent-drafted (the guard denies an unlabelled issue create); file the issues yourself or ask for TRIAGE" ;;
          esac
        else
          err gh read-failed "gh repo view $project failed: $(head -1 "$tmp/last.err"); check the name and gh auth status"
        fi
        if jget "$tmp/lbl.json" gh label list -R "$project" --json name --limit 200; then
          jq -c '[ .[].name ]' "$tmp/lbl.json" > "$tmp/labels.json"
          if jq -e 'index("agent-drafted")' "$tmp/labels.json" >/dev/null; then label_pending=false
          else
            label_pending=true
            case "$perm" in
              TRIAGE) err gh no-label-permission "$project has no agent-drafted label and your permission is TRIAGE: creating a label needs WRITE; ask a maintainer to run gh label create agent-drafted -R $project -c 5319e7 -d \"Drafted by an agent\", then start again" ;;
              *) warn "$project has no agent-drafted label (label_pending): the dry run is rendered as if it existed; after the user's Create all, epic-progress.py next prints gh label create agent-drafted -R $project as the first action, then the facts are gathered again" ;;
            esac
          fi
        else
          warn "gh label list -R $project failed: labels unknown (render-ticket --check refuses without agent-drafted; gather the facts again)"
        fi
        if jget "$tmp/ms.json" gh api "repos/$project/milestones?state=open&per_page=100"; then
          jq -c '[ .[] | select((.state // "open") == "open") | .title ]' "$tmp/ms.json" > "$tmp/milestones.json"
        else
          warn "gh api milestones for $project failed: the roadmap buckets cannot be matched to milestones"
        fi
        if [ "$roadmap" = 1 ]; then
          if jget "$tmp/rm.json" gh issue list -R "$project" --state open --json number,title,milestone,url --limit 200; then
            jq -c '{items: ([ .[] | {ref: "#\(.number)", title: (.title // ""), url: (.url // null), status: "open",
                      versions: (if .milestone then [.milestone.title] else [] end)} ] | sort_by(.ref | ltrimstr("#") | tonumber)),
                    truncated: (length >= 200)}' "$tmp/rm.json" > "$tmp/roadmap.json"
          else
            err gh read-failed "gh issue list -R $project failed: $(head -1 "$tmp/last.err")"
          fi
        fi
      fi
    fi ;;
esac
out
exit 0
