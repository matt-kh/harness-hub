#!/usr/bin/env bash
# write-release-notes facts: READ-ONLY, prints one JSON object. Never writes to a remote, a ticket
# or the checkout; never prints the remote URL.
#
# Usage: release-facts.sh SINCE [--until UNTIL] [--base BRANCH] [--status-update]
#                         [--blocked-label NAME] [--provider github|gitlab] [--jira] [--limit N]
#        release-facts.sh --parse-remote URL    (test aid: prints host/path as parsed below)
#   SINCE    a tag (or any ref: items merged strictly after its commit time) or a date
#            YYYY-MM-DD (items merged on or after that day, UTC)
#   --until  a ref (merged at or before its commit time) or YYYY-MM-DD (to the end of that day,
#            UTC); default: no upper bound. Impossible dates (2026-02-31) are refused.
#   --base   count only MRs/PRs merged into BRANCH; default: the default branch (origin/HEAD,
#            else gh repo view / glab repo view), so merges into stacked sub branches never count
#   --status-update   also open MRs/PRs (in progress) and open items labelled NAME (blocked;
#                     --blocked-label, default "blocked")
#   --provider        override the provider read from the origin host
#   --jira            look up Jira keys found in titles on GitHub too (always on for GitLab when
#                     the `jira` CLI is on PATH)
#   --limit N         most merged MRs/PRs read (default 200; reaching it is reported as a warning)
#
# Provider: the origin host: github.com (or $HARNESS_GITHUB_HOST / github.host) -> github;
# $HARNESS_GITLAB_HOSTS_RE, $HARNESS_GITLAB_HOST / gitlab.host or a host containing "gitlab" ->
# gitlab. GitHub: gh pr list --state merged --base B --search merged:SINCE..UNTIL (or merged:>SINCE),
# linked issues from closingIssuesReferences (gh issue view per issue). GitLab: glab mr list
# --merged --target-branch B --order merged_at --sort desc, 100 per page (-p 1, 2, ...) until a
# short page, a page reaching back past SINCE, or --limit rows (then a warning); merged_at with
# any UTC offset is normalised and rows without a parseable merged_at are counted in a warning.
# Both providers filter the range and the base again here. Jira keys in titles: jira get KEY
# (read-only), skipping tokens that only look like keys (UTF-8, SHA-256, ISO-8601, RFC-…, CVE-…,
# AES-, TLS-, SSL-, HTTP-, RSA-, IEEE-, ECMA-).
# The origin is parsed here, not by work-ticket's rf_remote_norm block: promoting that block to
# bundles/core/lib is a follow-up; the suite checks both give the same host/path. A URL whose
# credential part contains "/" is refused (an error entry; the URL is never printed).
#
# Output: {provider, host, repo, base, repo_owns, range{since, since_kind, since_at, until, until_kind,
#   until_at}, items[{ref, number, title, labels[], merged_at, url, body, linked[{ref, title,
#   labels[], type, state, url}]}], open[], blocked[] (with --status-update), errors[{source,
#   code, message}], warnings[]}. A missing or unauthenticated CLI is an error entry, never a
#   crash: items stay empty and the skill stops with the message. Exit 0, or 1 on a usage error
#   or a range that does not resolve (the object then carries the error).
# Principle 8: repo_owns = the repository's .harness.toml owns product/skills/write-release-notes
# or the domain product -> nothing else is read; the skill hands over.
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

tmp=$(mktemp -d "${TMPDIR:-/tmp}/release-facts.XXXXXX") || { echo '{"errors":[{"source":"release-facts","code":"tmp","message":"cannot create a temporary directory; set TMPDIR to a writable directory"}]}'; exit 1; }
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/errors"; : > "$tmp/warnings"

err()  { jq -cn --arg s "$1" --arg c "$2" --arg m "$3" '{source:$s, code:$c, message:$m}' >> "$tmp/errors"; }
warn() { printf '%s\n' "$1" >> "$tmp/warnings"; }
# out [EXTRA_JSON]: the one JSON object (fields read from the variables and $tmp files below)
out() {
  local f
  for f in items open blocked; do [ -s "$tmp/$f.json" ] || echo '[]' > "$tmp/$f.json"; done
  jq -n --arg provider "${provider:-}" --arg host "${host:-}" --arg repo "${repo:-}" --arg base "${base:-}" \
    --argjson owns "${owns:-false}" --arg decl "${decl:-}" --argjson status "${status:-false}" \
    --arg since "${since:-}" --arg sk "${since_kind:-}" --arg sat "${since_at:-}" \
    --arg until "${until:-}" --arg uk "${until_kind:-}" --arg uat "${until_at:-}" \
    --slurpfile items "$tmp/items.json" --slurpfile open "$tmp/open.json" --slurpfile blocked "$tmp/blocked.json" \
    --rawfile errors "$tmp/errors" --rawfile warnings "$tmp/warnings" '
    def nn: if . == "" then null else . end;
    {provider: ($provider | nn), host: ($host | nn), repo: ($repo | nn), base: ($base | nn), repo_owns: $owns}
    + (if $decl == "" then {} else {repo_declaration: $decl} end)
    + {range: {since: ($since | nn), since_kind: ($sk | nn), since_at: ($sat | nn),
               until: ($until | nn), until_kind: ($uk | nn), until_at: ($uat | nn)},
       items: $items[0]}
    + (if $status then {open: $open[0], blocked: $blocked[0]} else {} end)
    + {errors: [$errors | split("\n")[] | select(length > 0) | fromjson],
       warnings: [$warnings | split("\n")[] | select(length > 0)]}'
}
usage() {
  err release-facts usage "$1; usage: release-facts.sh SINCE(tag|YYYY-MM-DD) [--until REF|YYYY-MM-DD] [--base BRANCH] [--status-update] [--blocked-label NAME] [--provider github|gitlab] [--jira] [--limit N]"
  out; exit 1
}

# parse_remote URL -> sets host (lower case, ssh./www.github.com read as github.com) and repo (no
# scheme, credentials, port, leading or trailing slash or .git); rc 2 when the credential part
# holds a "/" (ambiguous: refused, never parsed), rc 1 when there is no host or path.
# Same results as rf_remote_norm in ticket-workflow's repo-facts.sh (follow-up: one core block).
parse_remote() {
  local u=$1 rest auth hp
  host="" repo=""
  case "$u" in
    [A-Za-z]*://*)
      rest=${u#*://}
      case "$rest" in *@*) case "${rest%@*}" in */*) return 2 ;; esac ;; esac
      auth=${rest%%/*}; hp=${auth##*@}; host=${hp%%:*}
      repo=${rest#"$auth"} ;;
    *:*)
      hp=${u%%:*}; host=${hp##*@}; repo=${u#*:} ;;
    *) return 1 ;;
  esac
  while :; do case "$repo" in */) repo=${repo%/} ;; /*) repo=${repo#/} ;; *) break ;; esac; done
  repo=${repo%.git}
  host=$(printf '%s' "$host" | LC_ALL=C tr '[:upper:]' '[:lower:]')
  case "$host" in ssh.github.com|www.github.com) host=github.com ;; esac
  [ -n "$host" ] && [ -n "$repo" ]
}
if [ "${1:-}" = --parse-remote ]; then
  parse_remote "${2:-}"; rc=$?
  case "$rc" in
    0) printf '%s/%s\n' "$host" "$repo" ;;
    2) echo "refused: the credential part of the URL holds a '/'" >&2 ;;
    *) echo "no host and path" >&2 ;;
  esac
  exit "$rc"
fi

since="" until="" base="" status=false blocked_label=blocked provider="" jira_on=false limit=200
while [ $# -gt 0 ]; do
  case "$1" in
    --until) [ $# -ge 2 ] && [ -n "$2" ] || usage "--until needs a ref or a date"; until=$2; shift 2 ;;
    --base) [ $# -ge 2 ] && [ -n "$2" ] || usage "--base needs a branch name"; base=$2; shift 2 ;;
    --status-update) status=true; shift ;;
    --blocked-label) [ $# -ge 2 ] && [ -n "$2" ] || usage "--blocked-label needs a label name"; blocked_label=$2; shift 2 ;;
    --provider) case "${2:-}" in github|gitlab) provider=$2 ;; *) usage "--provider is github or gitlab" ;; esac; shift 2 ;;
    --jira) jira_on=true; shift ;;
    --limit) case "${2:-}" in ''|*[!0-9]*) usage "--limit needs a positive number" ;; esac; limit=$2; shift 2 ;;
    -*) usage "unknown option $1" ;;
    *) [ -z "$since" ] || usage "one SINCE only (got $since and $1)"; since=$1; shift ;;
  esac
done
[ -n "$since" ] || usage "SINCE is missing"
[ "$limit" -gt 0 ] 2>/dev/null || usage "--limit needs a positive number"

root=$(git rev-parse --show-toplevel 2>/dev/null) || { err git not-a-repo "not inside a git checkout; run it from the repository the notes are for"; out; exit 1; }

decl=$(hrepo_file "$root") || decl=""
owns=false
if hrepo_owns product/skills/write-release-notes product "$root"; then owns=true; out; exit 0; fi

# point ARG WHICH -> sets <WHICH>_kind, <WHICH>_at (ISO, UTC) and <WHICH>_epoch; rc 1 when ARG
# is neither a date nor a ref of this checkout. Dates: since = the day's start, until = its end.
point() {
  local a=$1 w=$2 e k
  case "$a" in
    [0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9])
      # the round trip refuses impossible dates (2026-02-31 would roll over into March)
      e=$(jq -rn --arg d "$a" 'try ("\($d)T00:00:00Z" | fromdateiso8601 | select(todate[0:10] == $d)) catch empty') || e=""
      [ -n "$e" ] || return 1
      [ "$w" = since ] || e=$((e + 86399))
      k="date" ;;
    *)
      git -C "$root" rev-parse -q --verify "$a^{commit}" >/dev/null 2>&1 || return 1
      e=$(git -C "$root" log -1 --format=%ct "$a^{commit}" 2>/dev/null) || return 1
      k="ref" ;;
  esac
  printf -v "${w}_kind" '%s' "$k"
  printf -v "${w}_epoch" '%s' "$e"
  printf -v "${w}_at" '%s' "$(jq -rn --argjson e "$e" '$e | todate')"
}
since_kind="" since_at="" since_epoch="" until_kind="" until_at="" until_epoch=""
point "$since" since || { err git bad-range "SINCE '$since' is neither a tag or ref of this checkout nor a date YYYY-MM-DD; list tags with git tag --sort=-creatordate (fetch them with git fetch --tags)"; out; exit 1; }
if [ -n "$until" ]; then
  point "$until" until || { err git bad-range "--until '$until' is neither a tag or ref of this checkout nor a date YYYY-MM-DD"; out; exit 1; }
  [ "$until_epoch" -ge "$since_epoch" ] || { err git bad-range "--until '$until' ($until_at) is before SINCE '$since' ($since_at); swap them"; out; exit 1; }
fi
# items strictly after this epoch: a ref's own commit time belongs to the previous release
after=$since_epoch; [ "$since_kind" = ref ] || after=$((since_epoch - 1))
ubound=${until_epoch:-null}

# origin -> host and repository path (no scheme, credentials, port, trailing slash or .git)
u=$(git -C "$root" remote get-url origin 2>/dev/null) || u=""
parse_remote "$u"; prc=$?
if [ "$prc" = 2 ]; then
  host="" repo=""
  err git bad-origin "the origin URL carries a credential part with a '/' that cannot be parsed safely; set origin to an SSH or credential-free HTTPS URL (git remote set-url origin ...)"
  out; exit 0
fi
if [ "$prc" != 0 ]; then
  err git no-origin "this checkout has no origin remote with a host and a path; add one (git remote add origin ...) or run from a clone"
  out; exit 0
fi
if [ -z "$provider" ]; then
  ghh=${HARNESS_GITHUB_HOST:-$(hcfg github.host)}
  re=${HARNESS_GITLAB_HOSTS_RE:-}
  if [ -z "$re" ]; then
    gl=${HARNESS_GITLAB_HOST:-$(hcfg gitlab.host)}
    [ -z "$gl" ] || re="^$(printf '%s' "$gl" | sed 's/[.]/\\./g')\$"
  fi
  if [ "$host" = github.com ] || { [ -n "$ghh" ] && [ "$host" = "$ghh" ]; }; then provider=github
  elif [ -n "$re" ] && printf '%s' "$host" | grep -qiE -- "$re"; then provider=gitlab
  else case "$host" in *gitlab*) provider=gitlab ;; esac
  fi
fi
if [ -z "$provider" ]; then
  err release-facts unknown-provider "origin host $host is neither GitHub nor GitLab; pass --provider github|gitlab (or set github.host / gitlab.host in the harness config)"
  out; exit 0
fi

# trunc: a body is context for the model, never copied whole into the notes
TRUNC='def trunc: (. // "") | if length > 1500 then .[0:1500] + " [...]" else . end;'

# keys_in: Jira-style keys in a title, without tokens that only look like keys (a small stoplist)
JIRA_KEYS='def keys_in: [match("(?<![A-Za-z0-9])[A-Z][A-Z0-9]{1,9}-[0-9]+(?![A-Za-z0-9])"; "g").string
  | select((split("-")[0]) as $p | ["UTF", "SHA", "ISO", "RFC", "CVE", "AES", "TLS", "SSL", "HTTP", "RSA", "IEEE", "ECMA"] | index([$p]) | not)] | unique;'
# epoch: a GitLab timestamp (fraction optional, Z or a +HH:MM / -HHMM offset) -> UTC seconds, or null
EPOCH='def epoch: if type != "string" then null else
  ([capture("^(?<d>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})(\\.[0-9]+)?(?<z>Z|[+-][0-9]{2}:?[0-9]{2})$")] | .[0]) as $c
  | if $c == null then null else
      (try (($c.d + "Z") | fromdateiso8601) catch null) as $n
      | if $n == null then null
        elif $c.z == "Z" then $n
        else ($c.z | gsub(":"; "")) as $z
          | (($z[1:3] | tonumber) * 3600 + ($z[3:5] | tonumber) * 60) as $off
          | if $z[0:1] == "-" then $n + $off else $n - $off end
        end
    end
  end;'

# default_branch: --base, else origin/HEAD, else the provider (read-only); empty -> error
resolve_base() {
  [ -z "$base" ] || return 0
  base=$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null) || base=""
  base=${base#origin/}
  [ -z "$base" ] || return 0
  if [ "$provider" = github ]; then
    base=$(hn_timeout 20 gh repo view "$R" --json defaultBranchRef 2>/dev/null | jq -r '.defaultBranchRef.name // empty' 2>/dev/null) || base=""
  else
    base=$( (cd "$root" && GITLAB_HOST=$host hn_timeout 20 glab repo view "$repo" -F json) 2>/dev/null | jq -r '.default_branch // empty' 2>/dev/null) || base=""
  fi
  [ -n "$base" ] && return 0
  err "$provider" no-base "cannot resolve the default branch (no origin/HEAD and the $provider CLI did not say); pass --base BRANCH or run git remote set-head origin --auto"
  out; exit 0
}

jira_lookup() {  # enrich $tmp/items.json: Jira keys in titles -> linked entries
  local keys k n=0
  keys=$(jq -r "$JIRA_KEYS"'[.[] | .title | keys_in] | add // [] | unique | .[]' "$tmp/items.json")
  [ -n "$keys" ] || return 0
  if ! command -v jira >/dev/null 2>&1; then
    warn "jira is not on PATH: Jira keys in titles stay plain mentions (add the jira bundle to look them up)"; return 0
  fi
  if ! hn_timeout 20 jira whoami >/dev/null 2>&1; then
    warn "jira whoami failed (not authenticated or unreachable): Jira keys in titles stay plain mentions; the user checks jira whoami"; return 0
  fi
  echo '{}' > "$tmp/jira.json"
  for k in $keys; do
    n=$((n + 1)); [ "$n" -le 50 ] || { warn "more than 50 Jira keys: the rest stay plain mentions"; break; }
    if hn_timeout 20 jira get "$k" > "$tmp/jget.json" 2>/dev/null && jq -e 'type == "object"' "$tmp/jget.json" >/dev/null 2>&1; then
      jq --arg k "$k" --slurpfile g "$tmp/jget.json" '. + {($k): ($g[0] | {ref: $k, title: .summary, labels: (.labels // []), type, state: .status, url})}' \
        "$tmp/jira.json" > "$tmp/jira.next" && mv "$tmp/jira.next" "$tmp/jira.json"
    else
      warn "jira get $k failed: kept as a plain mention"
    fi
  done
  jq --slurpfile j "$tmp/jira.json" "$JIRA_KEYS"'
    map(. as $it | .linked += [$it.title | keys_in | .[] | select($j[0][.] != null) | $j[0][.]])' \
    "$tmp/items.json" > "$tmp/items.next" && mv "$tmp/items.next" "$tmp/items.json"
}

if [ "$provider" = github ]; then
  R=$repo; [ "$host" = github.com ] || R="$host/$repo"
  if ! command -v gh >/dev/null 2>&1; then
    err gh not-installed "gh is not installed: add the github bundle to [hub].bundles and run harness apply; never call the GitHub API another way"
    out; exit 0
  fi
  if ! hn_timeout 20 gh auth status --hostname "$host" >/dev/null 2>&1; then
    err gh unauthenticated "gh is not authenticated to $host: the user runs gh auth login --hostname $host --git-protocol ssh --web, then the skill starts again"
    out; exit 0
  fi
  resolve_base
  # the server narrows the range (inclusive bounds); the jq filter below applies the strict start
  s=$since_at; [ "$since_kind" = ref ] || s=$since
  if [ -n "$until" ]; then
    e=$until_at; [ "$until_kind" = ref ] || e=$until
    q="merged:$s..$e"
  elif [ "$since_kind" = ref ]; then q="merged:>$s"
  else q="merged:>=$s"
  fi
  if ! hn_timeout 60 gh pr list -R "$R" --state merged --base "$base" --search "$q" \
       --json number,title,labels,mergedAt,url,body,closingIssuesReferences,baseRefName --limit "$limit" > "$tmp/prs.json" 2> "$tmp/gh.err"; then
    err gh failed "gh pr list failed: $(head -1 "$tmp/gh.err"); check gh auth status and the repository $R"
    out; exit 0
  fi
  [ "$(jq 'length' "$tmp/prs.json")" -lt "$limit" ] || warn "gh returned $limit merged PRs (the --limit): older ones may be missing; narrow the range or raise --limit"
  jq --argjson after "$after" --argjson until "$ubound" --arg repo "$repo" --arg base "$base" "$TRUNC"'
    [ .[] | select((.baseRefName // $base) == $base)
      | (.mergedAt | fromdateiso8601) as $t | select($t > $after and ($until == null or $t <= $until))
      | {ref: "#\(.number)", number, title, labels: [.labels[]?.name] | sort, merged_at: .mergedAt, url,
         body: (.body | trunc),
         linked: [ .closingIssuesReferences[]? | ((.repository.owner.login // "") + "/" + (.repository.name // "")) as $r
                   | {ref: (if $r == $repo or $r == "/" then "#\(.number)" else "\($r)#\(.number)" end),
                      repo: (if $r == "/" then $repo else $r end), number, title: null, labels: [], type: null,
                      state: null, url} ] } ]
    | sort_by(.merged_at, .number)' "$tmp/prs.json" > "$tmp/items.json"
  # linked issues: one read each (title, labels, state)
  echo '{}' > "$tmp/issues.json"
  jq -r '[.[].linked[] | "\(.repo) \(.number)"] | unique | .[]' "$tmp/items.json" > "$tmp/linked.txt"
  while read -r lr ln; do
    [ -n "$lr" ] || continue
    LR=$lr; [ "$host" = github.com ] || LR="$host/$lr"
    if hn_timeout 20 gh issue view "$ln" -R "$LR" --json number,title,labels,state,url > "$tmp/iv.json" 2>/dev/null; then
      jq --arg k "$lr#$ln" --slurpfile v "$tmp/iv.json" '. + {($k): ($v[0] | {title, labels: [.labels[]?.name] | sort, state})}' \
        "$tmp/issues.json" > "$tmp/issues.next" && mv "$tmp/issues.next" "$tmp/issues.json"
    else
      warn "gh issue view $ln -R $lr failed: the linked issue keeps its number only"
    fi
  done < "$tmp/linked.txt"
  jq --slurpfile iss "$tmp/issues.json" '
    map(.linked |= map(. as $l | ($iss[0]["\($l.repo)#\($l.number)"] // {}) as $v
                       | {ref, title: ($v.title // null), labels: ($v.labels // []), type: null, state: ($v.state // null), url}))' \
    "$tmp/items.json" > "$tmp/items.next" && mv "$tmp/items.next" "$tmp/items.json"
  [ "$jira_on" = false ] || jira_lookup
  if [ "$status" = true ]; then
    if hn_timeout 60 gh pr list -R "$R" --state open --json number,title,labels,url,isDraft --limit 100 > "$tmp/open-prs.json" 2> "$tmp/gh.err" \
       && hn_timeout 60 gh issue list -R "$R" --state open --label "$blocked_label" --json number,title,labels,url --limit 100 > "$tmp/blk.json" 2>> "$tmp/gh.err"; then
      jq --arg b "$blocked_label" '[.[] | {ref: "#\(.number)", kind: "pr", title, labels: [.labels[]?.name] | sort, draft: .isDraft, url}
        | select(.labels | index($b) | not)] | sort_by(.ref | ltrimstr("#") | tonumber)' "$tmp/open-prs.json" > "$tmp/open.json"
      jq -s --arg b "$blocked_label" '
        ([.[0][] | {ref: "#\(.number)", kind: "pr", title, labels: [.labels[]?.name] | sort, url} | select(.labels | index($b))]
         + [.[1][] | {ref: "#\(.number)", kind: "issue", title, labels: [.labels[]?.name] | sort, url}])
        | unique_by(.ref) | sort_by(.ref | ltrimstr("#") | tonumber)' "$tmp/open-prs.json" "$tmp/blk.json" > "$tmp/blocked.json"
    else
      err gh failed "reading open PRs or $blocked_label issues failed: $(head -1 "$tmp/gh.err"); the status sections cannot be drafted"
    fi
    [ "$(jq 'length' "$tmp/open-prs.json" 2>/dev/null || echo 0)" -lt 100 ] || warn "gh returned 100 open PRs (the most read): the in-progress list may be incomplete"
    [ "$(jq 'length' "$tmp/blk.json" 2>/dev/null || echo 0)" -lt 100 ] || warn "gh returned 100 open $blocked_label issues (the most read): the blocked list may be incomplete"
  fi
else
  if ! command -v glab >/dev/null 2>&1; then
    err glab not-installed "glab is not installed: add the gitlab bundle to [hub].bundles and run harness apply; never call the GitLab API another way"
    out; exit 0
  fi
  if ! hn_timeout 20 glab auth status --hostname "$host" >/dev/null 2>&1; then
    err glab unauthenticated "glab is not authenticated to $host: the user runs glab auth login --hostname $host, then the skill starts again"
    out; exit 0
  fi
  resolve_base
  # newest merge first, 100 per page (the API's maximum): stop at a short page, at a page whose
  # oldest merge is at or before the range start, or after --limit rows (then warn)
  page=1; total=0; : > "$tmp/mrs.jsonl"
  while :; do
    if ! (cd "$root" && GITLAB_HOST=$host hn_timeout 60 glab mr list -R "$repo" --merged --target-branch "$base" \
          --order merged_at --sort desc -F json -P 100 -p "$page") > "$tmp/page.json" 2> "$tmp/gl.err" \
       || ! jq -e 'type == "array"' "$tmp/page.json" >/dev/null 2>&1; then
      err glab failed "glab mr list (page $page) failed: $(head -1 "$tmp/gl.err"); check glab auth status and the repository $repo"
      out; exit 0
    fi
    n=$(jq 'length' "$tmp/page.json"); total=$((total + n))
    jq -c '.[]' "$tmp/page.json" >> "$tmp/mrs.jsonl"
    [ "$n" -ge 100 ] || break
    oldest=$(jq "$EPOCH"'[.[] | .merged_at | epoch | select(. != null)] | min // empty' "$tmp/page.json")
    if [ -n "$oldest" ] && [ "$oldest" -le "$after" ]; then break; fi
    if [ "$total" -ge "$limit" ]; then
      warn "read $total merged MRs (--limit $limit) without reaching the range start: older ones may be missing; narrow the range or raise --limit"
      break
    fi
    page=$((page + 1))
  done
  jq -s '.' "$tmp/mrs.jsonl" > "$tmp/mrs.json"
  bad=$(jq --arg base "$base" "$EPOCH"'[.[] | select((.target_branch // $base) == $base) | select(.merged_at | epoch == null)] | length' "$tmp/mrs.json")
  [ "$bad" = 0 ] || warn "$bad merged MR(s) without a parseable merged_at were left out; check them by hand"
  jq --argjson after "$after" --argjson until "$ubound" --arg base "$base" "$TRUNC$EPOCH"'
    [ .[] | select((.target_branch // $base) == $base) | (.merged_at | epoch) as $t
      | select($t != null and $t > $after and ($until == null or $t <= $until))
      | {ref: "!\(.iid)", number: .iid, title, labels: (.labels // []) | sort, merged_at: ($t | todate), url: .web_url,
         body: (.description | trunc), linked: []} ]
    | sort_by(.merged_at, .number)' "$tmp/mrs.json" > "$tmp/items.json"
  jira_lookup
  if [ "$status" = true ]; then
    if (cd "$root" && GITLAB_HOST=$host hn_timeout 60 glab mr list -R "$repo" -F json --per-page 100) > "$tmp/open-mrs.json" 2> "$tmp/gl.err" \
       && (cd "$root" && GITLAB_HOST=$host hn_timeout 60 glab issue list -R "$repo" --label "$blocked_label" -F json --per-page 100) > "$tmp/blk.json" 2>> "$tmp/gl.err"; then
      jq --arg b "$blocked_label" '[.[] | {ref: "!\(.iid)", kind: "mr", title, labels: (.labels // []) | sort, draft: (.draft // false), url: .web_url}
        | select(.labels | index($b) | not)] | sort_by(.ref | ltrimstr("!") | tonumber)' "$tmp/open-mrs.json" > "$tmp/open.json"
      jq -s --arg b "$blocked_label" '
        [.[0][] | {ref: "!\(.iid)", kind: "mr", title, labels: (.labels // []) | sort, url: .web_url} | select(.labels | index($b))]
        + ([.[1][] | {ref: "#\(.iid)", kind: "issue", title, labels: (.labels // []) | sort, url: .web_url}] | sort_by(.ref | ltrimstr("#") | tonumber))' \
        "$tmp/open-mrs.json" "$tmp/blk.json" > "$tmp/blocked.json"
    else
      err glab failed "reading open MRs or $blocked_label issues failed: $(head -1 "$tmp/gl.err"); the status sections cannot be drafted"
    fi
    [ "$(jq 'length' "$tmp/open-mrs.json" 2>/dev/null || echo 0)" -lt 100 ] || warn "glab returned 100 open MRs (the most read): the in-progress list may be incomplete"
    [ "$(jq 'length' "$tmp/blk.json" 2>/dev/null || echo 0)" -lt 100 ] || warn "glab returned 100 open $blocked_label issues (the most read): the blocked list may be incomplete"
  fi
fi
out
exit 0
