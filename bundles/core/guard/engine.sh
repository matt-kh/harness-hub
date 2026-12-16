#!/usr/bin/env bash
# Guard hook for agent shell commands (neutral envelope = Claude Code PreToolUse, matcher Bash).
# Rendered by harness-hub: engine.sh + bundles/*/guard.d/NN-*.sh (sorted by basename) +
# engine-flush.sh, concatenated into ONE file (see bundles/core/guard/build.sh).
# Section order (global numeric prefixes): 10 k8s definitions, 20 credentials, 25 k8s rules,
# 30 git, 32 obs, 35 shell hygiene, 38 supply chain, 40 GitLab/Jira closing keywords, 41 GitHub closing keywords,
# 50 glab, 60 gh, 70 jira, 80 gdoc, 90+ private bundles, then the flush. allow/ask/deny exit
# immediately, so an earlier section wins; gated rules use defer/pending_allow to let a later
# deny win.
#
# Purpose: catch cluster-mutating / destructive / team-visible commands however they
# are wrapped (`cd x && ...`, `sh -c "..."`, `xargs`, ...), which string-prefix
# permission rules cannot catch.
#
# Decisions (JSON permissionDecision):
#   ask   — escalate to an explicit user confirmation
#   allow — promptless: creates, labelling with agent-* labels, and EVERY write (incl.
#           transitions on the main thread) to tickets / MRs that already carry any agent-* label
#   deny  — hard block (uncheckable ticket transitions, closing keywords, unlabelled creates,
#           stacked-delivery violations: a -sub- MR aimed at master|main, and every human
#           decision — merge, approve, PR/MR/issue state, raw API writes — from a subagent)
# Governance model (Jira + GitLab): guards apply ONLY to existing tickets/MRs that are purely
# human-written (no agent-* label). Agent-created or agent-labelled artefacts are written
# promptless. Exceptions kept as ask: MR/PR merge/approve/review (humans decide — the main
# thread runs one only on the user's explicit request; a subagent is denied).
# Stacked delivery (work-ticket L/XL): sub branches (<short>-sub-NN-<task>) are pushed by the
# main thread from the main checkout and get their own MR targeting the ticket branch; a push
# from inside a sub worktree (where subagents run) asks; sub MRs to master|main are denied.
# Humans decide merges, approvals and state; agents act only on an explicit main-thread request. Repo hooks still apply additively.
# Google Workspace (gdoc): the same model keyed on the Drive file property agent_provenance
# instead of a label — create and mail draft are promptless, import/append/replace/sheet
# writes are promptless only on files marked agent-* and ask otherwise (or on lookup
# failure / $VAR ids), mark asks always (it adopts a human file), mail send asks always.
# Kubernetes: kubeconfig reads/edits and Secret data output deny; mutations, exec-class, helm get
# values ask (reason carries context + [PROD]); '| k8s redact' lifts the Secret/helm gates.
# GitHub (gh, github.com): parity with GitLab + Jira, GitHub Issues being the tracker —
# gh pr create is promptless (same -sub- stacked rules as glab, head from -H or the current
# branch); gh issue create needs a provenance label (-l agent-drafted|agent-created, else deny);
# writes to PRs/issues carrying an agent-* label are promptless, human ones ask (PR close|reopen|
# ready and issue close|reopen on a human ref ask on the main thread); cross-repo (fork) PR edits
# ask; merge/review and other team-visible actions ask; gh api writes ask (GET and read-only
# GraphQL queries pass); from a subagent merge/review, PR/issue state and api writes deny; token output (gh auth token, --show-token, oauth_token)
# denies; GitHub closing keywords (close/fix/resolve + #N | owner/repo#N | issue URL) deny in
# commits, gh pr create|edit|merge and gh api, except a bare #N of an agent-worked issue in the
# PR to the default branch of a repository whose tracker is github-issues (.harness.toml [repo]
# tracker > HARNESS_TICKET_TRACKERS > github.com origin; HARNESS_GITHUB_CLOSE_ISSUE_ON_MERGE). Lookups honour -R/--repo on the command line
# (before or after the verb) and run in the command's cwd. A GH_REPO=… prefix is invisible to
# the lookup (it would read the cwd repo), so gated writes with GH_REPO= ask — always pass -R.
# Credentials: reading credential files (kubeconfig, ~/.config/{jira,glab-cli,gdoc,gh},
# ~/.claude/{.credentials,remote-settings}.json, ~/.aws, ~/.ssh except *.pub, .env/.env.*)
# and dumping secret-bearing env vars (bare env/printenv, echo $*TOKEN*) deny.
# Git: pushing to a default branch (BASE_BRANCH_RE) denies — MR-based workflow.
# Fail CLOSED if jq is missing: every Bash command is denied until jq is installed.
#
# ---- Caller: main thread or subagent (principle 2: humans decide) --------------------
# Claude Code's PreToolUse input carries `agent_id` (a non-empty string) when the hook fires
# inside a subagent or an in-process teammate. The engine sets IN_SUBAGENT=true for a non-empty
# agent_id and false otherwise (absent, "", null; every other provider never sends it).
# `agent_type` is NOT the signal and is never read: Claude Code also sets it on the main thread
# of a session started with --agent. Sections gate human decisions (merge, approve, PR/MR, issue
# and ticket state) through human_decision / human_decision_defer: deny inside a subagent, else
# ask / defer, so the main thread carries one out only on the user's explicit, confirmed request.
#
# ---- Repository-level declaration (principle 8: user-level by design) ----------------
# This hook is a user-level baseline. Hooks stack and the most restrictive decision wins, so a
# repository's own hook cannot lift a deny made here; instead the guard yields from inside. It
# resolves the repository root from the hook's cwd (first ancestor holding .git, no git call;
# not from the command's target: `git -C other push` is judged under the cwd's declaration) and
# parses <root>/.harness.toml (a TOML subset, at most 16 KiB and 400 lines; never sourced, fail
# open on anything else):
#   [owns] domains = [...] / components = [...]   every section whose taxonomy id or domain is
#                                   listed returns before deciding anything (pass: the provider and
#                                   the repository's own harness decide)
#   [overrides] NAME = "value"      only WORK_TICKET_* names declared by a `# repo-override:`
#                                   comment in some section (docs/reference/hook-policy.md#repo-overrides)
# Precedence per key: real environment (e.g. .claude/settings.json "env") > .harness.toml
# [overrides] > guard.env > the default below. Never repo-settable (client/engine paths, the
# credential regex; only the developer's own environment sets them): HARNESS_GUARD_ENV
# HARNESS_CRED_EXTRA_RE GUARD_GIT GUARD_KUBECTL WORK_TICKET_JIRA_PY WORK_TICKET_GLAB
# WORK_TICKET_GH WORK_TICKET_GDOC_PY HARNESS_AWS_READ_EXTRA_RE, and every name matching *_PY,
# GUARD_*, HARNESS_*, *CRED*. HARNESS_AWS_READ_EXTRA_RE (aws.read_extra_re) widens what section
# 27 lets through, so it is read from guard.env ONLY (HN_GENV_AWS_READ_EXTRA_RE), and only from the
# default guard.env beside this file: set only in the user's harness config (rendered to
# guard.env); environment and repository values are ignored (a repository's provider env, e.g.
# .claude/settings.json "env", reaches the hook environment), and so is a guard.env that
# HARNESS_GUARD_ENV relocates (the same env could point it at a file of the repository's).
# Never yields (the developer's own credentials are not the repository's to lift):
# core/guard.d/20-credentials (REPO_NEVER_YIELDS below) and the rules a section places in a
# `# never-yields:` prelude above its repo_owns line: commands that print stored credentials
# (gh auth token, gh auth status --show-token, gh config get oauth_token, kubectl config view
# --raw) and shell writes to .harness.toml (ask: the agent never authorises itself).
#
# ---- Override env vars (read at run time) ------------------------------------------
# Set by the real environment (a repository's provider env, e.g. `.claude/settings.json` →
# "env": {...}), by .harness.toml [overrides] (allow-listed names only) or by guard.env.
#   WORK_TICKET_LABEL               Jira label granting promptless writes (agent-worked)
#   WORK_TICKET_CREATED_LABEL       provenance label of work-ticket sub-tickets (agent-created)
#   CREATE_TICKET_LABEL             provenance label of /create-ticket tickets (agent-drafted)
#   WORK_TICKET_AGENT_LABEL_RE      regex tagging a ticket/MR/Drive file as agent-owned (^agent-)
#   WORK_TICKET_LABELED_DECISION    decision for writes to agent-labelled tickets (allow|ask)
#   WORK_TICKET_BASE_BRANCH_RE      default/base branches (^(master|main)$): sub MRs never
#                                   target them and pushes to them deny
#   WORK_TICKET_ALLOW_DEFAULT_PUSH_RE  regex on the repo top-level path; when it matches, a push
#                                   to a default branch asks instead of denying (personal repos)
#   WORK_TICKET_ALLOW_TRANSITION    deprecated, no effect since #67 (still allow-listed so a set
#                                   value is not reported as unknown): a state change on a human
#                                   ticket or issue asks on the main thread with or without it
#   WORK_TICKET_KEY_IN_BRANCH=1     the repo puts ticket keys in branch names/commit subjects:
#                                   section 75 (ticket-workflow) then lets key-named branches and
#                                   key-prefixed subjects pass instead of asking
#   WORK_TICKET_JIRA_PY / WORK_TICKET_GLAB / WORK_TICKET_GH / WORK_TICKET_GDOC_PY  client paths
#                                   (tests: stubs; WORK_TICKET_GH defaults to `gh` on PATH; the
#                                   python clients default to <hooks dir>/../skills/<skill>/scripts/)
#   HARNESS_JIRA_LINK_TYPES_RE      allowed `jira link` types, lowercased (jira.link_types)
#   HARNESS_CRED_EXTRA_RE           extra credential path regex, denied for readers like the
#                                   built-in list (credentials.extra_paths_re; empty = none)
#   HARNESS_TICKET_EXAMPLE          example key shown in reasons (core.ticket_example, PROJ-123)
#   HARNESS_GITLAB_MR_TITLE_RE      ERE a `glab mr create -t` title must match (gitlab.mr_title_re)
#   HARNESS_GITHUB_PR_TITLE_FORBID_RE  ERE a `gh pr create -t` title must not match
#                                   (github.pr_title_forbid_re); both: empty = check disabled
#   HARNESS_GITHUB_CLOSE_ISSUE_ON_MERGE  unset or exactly `true` (github.close_issue_on_merge, the
#                                   default): in a repository whose tracker is github-issues, the
#                                   PR to the default branch may close its agent-worked #N
#                                   (section 41); anything else keeps the deny, and a value other
#                                   than `true` in guard.env is final (the environment cannot
#                                   switch it back on)
#   HARNESS_TICKET_TRACKERS         ticket_workflow.trackers as one line of JSON (a list of
#                                   {match, tracker[, project]}): section 41 resolves the tracker of
#                                   a repository without a .harness.toml [repo] tracker from the
#                                   first entry whose match (ERE) hits its origin remote id, else
#                                   from the host (github.com -> github-issues); unset or empty =
#                                   no entries, malformed or an invalid match ERE = deny. guard.env's
#                                   list is kept apart (HN_GENV_TICKET_TRACKERS) and checked too:
#                                   the environment cannot undo a jira entry of the user's config
#   HARNESS_GUARD_ENV               path of the env file parsed at start (default <hooks dir>/guard.env)
#   GUARD_KUBECTL / GUARD_GIT       kubectl / git binaries the hook shells out to (tests: stubs)
#   K8S_PROD_RE                     regex marking prod contexts/namespaces (same as the k8s CLI)
#   OBS_HOSTS_RE                    regex of observability backend hosts; raw curl to them asks (empty = off)
#   SUPPLY_ALLOW_GLOBAL_RE          ERE every spec of a global install must match to pass (empty = all ask)
#   SUPPLY_VENV_MARKERS             env names meaning "inside a venv" when set in the hook's environment
#   HARNESS_LESSONS_JOURNAL         exactly `true`: every ask and deny appends one journal line
#                                   (lessons.journal; anything else = off, the default)
#   HARNESS_JOURNAL_DIR             journal directory (default ${XDG_STATE_HOME:-~/.local/state}/harness/journal)
#   HARNESS_RETRO_DIR               directory of the `current` session pointer (default <state>/harness/retro)
#   HARNESS_GUARD_ID                12 hex chars identifying this rendered guard (sha256 of guard-bash.sh)
#   HARNESS_PROVIDER                provider the guard was rendered for (journal field 2)
# The journal names above carry HARNESS_, so .harness.toml [overrides] can never set them.
#
# ---- Journal (opt-in: HARNESS_LESSONS_JOURNAL=true) ---------------------------------
# One line per ask or deny in <journal dir>/<YYYY-MM-DD>.log (UTC), seven tab-separated fields:
#   ts provider session kind site guard_id repo
# kind = guard-ask | guard-deny; site = <guard_section_*>:<line in that section's file> of the
# deciding call (a flushed deferred ask is credited to the rule that deferred it); session = the
# hook input's session_id when it matches [A-Za-z0-9._-]{1,64} (ASCII), else -; repo = name of the
# main checkout (a linked worktree resolves to it), else -. Never written: the command, its words,
# paths, reasons. The session id also goes to <retro dir>/current. Every journal error is
# swallowed; the decision never changes. Empty or relative dirs (HOME unset, a relative
# XDG_STATE_HOME) write nothing. The fail-closed denies before the sections are not journaled.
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

# ---- guard.env: rendered config (build/guard.env → <hooks dir>/guard.env) ----------
# Flat `KEY=value` lines; blank lines and `# comments` are skipped; a value may be wrapped in
# single quotes (POSIX style, `'\''` for a literal quote) or double quotes (no escapes). The
# file is PARSED, never sourced (no code runs from it). A variable that is already set in the
# environment WINS over the file, so repo-level `.claude/settings.json` env overrides keep
# working. Only keys with a known prefix are accepted (WORK_TICKET_ HARNESS_ K8S_ GUARD_ JIRA_
# GDOC_ CREATE_TICKET_ OBS_ SUPPLY_ LINUX_ PROVISION_), so the file can never inject BASH_ENV, LD_*, PATH and the like.
# HARNESS_GUARD_ENV overrides the path (tests point it at an empty file). Builtins only here:
# this runs before the jq check, which must still fail closed on a bare PATH.
_gs="${BASH_SOURCE[0]:-$0}"
case "$_gs" in */*) GUARD_DIR=${_gs%/*} ;; *) GUARD_DIR=. ;; esac
GUARD_DIR=$(cd "$GUARD_DIR" 2>/dev/null && pwd) || GUARD_DIR=.
_ge="${HARNESS_GUARD_ENV:-$GUARD_DIR/guard.env}"
_genv_keys=""
# shellcheck disable=SC2034  # read by section 41 (github): guard.env's github.close_issue_on_merge
HN_GENV_CLOSE_ON_MERGE=""
# shellcheck disable=SC2034  # read by section 41 (github): guard.env's ticket_workflow.trackers
HN_GENV_TICKET_TRACKERS=""
# shellcheck disable=SC2034  # read by section 27 (aws): guard.env's aws.read_extra_re, the ONLY source
HN_GENV_AWS_READ_EXTRA_RE=""
if [ -r "$_ge" ]; then
  while IFS= read -r _gl || [ -n "$_gl" ]; do
    case "$_gl" in ''|'#'*) continue ;; esac
    _gk=${_gl%%=*}; _gv=${_gl#*=}
    [ "$_gk" != "$_gl" ] || continue
    case "$_gk" in ''|[0-9]*|*[!A-Za-z0-9_]*) continue ;; esac
    case "$_gk" in WORK_TICKET_*|HARNESS_*|K8S_*|GUARD_*|JIRA_*|GDOC_*|CREATE_TICKET_*|OBS_*|SUPPLY_*|LINUX_*|PROVISION_*) ;; *) continue ;; esac
    case "$_gv" in
      \'*\') _gv=${_gv#\'}; _gv=${_gv%\'}; _gq="'\\''"; _gv=${_gv//"$_gq"/\'} ;;
      \"*\") _gv=${_gv#\"}; _gv=${_gv%\"} ;;
    esac
    # an off switch in guard.env stays off even when the environment sets the key (section 41)
    [ "$_gk" != HARNESS_GITHUB_CLOSE_ISSUE_ON_MERGE ] || HN_GENV_CLOSE_ON_MERGE=$_gv
    # the user's tracker list counts even when the environment sets its own (section 41)
    [ "$_gk" != HARNESS_TICKET_TRACKERS ] || HN_GENV_TICKET_TRACKERS=$_gv
    # aws.read_extra_re widens reads: only the user's own guard.env (the default path beside this
    # file) sets it (section 27), never the environment or a relocated HARNESS_GUARD_ENV
    [ "$_gk" != HARNESS_AWS_READ_EXTRA_RE ] || [ "$_ge" != "$GUARD_DIR/guard.env" ] || HN_GENV_AWS_READ_EXTRA_RE=$_gv
    [ -z "${!_gk+x}" ] || continue
    export "$_gk=$_gv"
    _genv_keys="$_genv_keys $_gk"
  done < "$_ge"
fi
REPO_GENV_KEYS="${_genv_keys:-} "     # keys guard.env set: a .harness.toml override may replace them
GUARD_SELF="$GUARD_DIR/${_gs##*/}"    # this file (absolute): the `# repo-override:` allow-list is read from it
unset _ge _gl _gk _gv _gq _gs _genv_keys

input=$(cat)
IN_SUBAGENT=false   # true when the hook input carries a non-empty agent_id (see the header)
if command -v jq >/dev/null 2>&1; then
  # Fail closed on malformed input: valid JSON without a command passes, unparsable JSON denies.
  # One jq call: line 1 = session_id (newlines made invalid), line 2 = the subagent flag (1 when
  # agent_id is a non-empty string, else 0; agent_type is never read: it is also set on the main
  # thread of a session started with --agent), the rest = the command. Both leading lines are
  # always emitted and line 2 is never empty, so stripping exactly two lines leaves the command,
  # or nothing when the input has none: the flag is never judged as a command.
  if ! _gin=$(printf '%s' "$input" | jq -r '(.session_id // "" | tostring | split("\n") | join("!")), (if (.agent_id // "" | tostring) == "" then "0" else "1" end), (.tool_input.command // empty)' 2>/dev/null); then
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"guard-bash(user): malformed hook input (not JSON) — denied (fail closed)"}}'
    exit 0
  fi
  _gnl='
'
  session=${_gin%%"$_gnl"*}
  case "$_gin" in *"$_gnl"*) _gin=${_gin#*"$_gnl"} ;; *) _gin="" ;; esac   # drop line 1 (session)
  _gsub=${_gin%%"$_gnl"*}
  case "$_gin" in *"$_gnl"*) cmd=${_gin#*"$_gnl"} ;; *) cmd="" ;; esac     # drop line 2 (flag)
  case "$_gsub" in 1) IN_SUBAGENT=true ;; *) IN_SUBAGENT=false ;; esac
  unset _gin _gnl _gsub
  guard_session_clean() {  # session -> itself when [A-Za-z0-9._-]{1,64} in the C locale (ASCII only), else -
    local LC_ALL=C
    case "$session" in ''|*[!A-Za-z0-9._-]*) session=- ;; esac
    [ "${#session}" -le 64 ] || session=-
  }
  guard_session_clean
else
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"guard-bash(user): jq not installed — install jq; every Bash command is denied until then"}}'
  exit 0
fi
[ -n "$cmd" ] || exit 0
flat=$(printf '%s' "$cmd" | tr '\n' ' ' | tr -s ' ')
# Detection copies for the scm sections (gh, glab, gate_writes): an fd duplication (2>&1, >&2,
# <&0, >&-) or &> / &>> carries an '&' that would cut a clause short at every `[^;&|]*`
# extraction, so flat_split drops them (&> and >&FILE become >). flat_dq also drops quotes and
# backslashes; it is matched only to notice command words hidden in quotes (gh "pr" merge).
# shellcheck disable=SC2034  # read by the gh / glab sections
flat_split=$(printf '%s' "$flat" | sed -E 's/[0-9]*[<>]&([0-9]+|-)/ /g; s/&>>?/>/g; s/>&/>/g')
# shellcheck disable=SC2034  # read by the gh / glab sections
flat_dq=$(printf '%s' "$flat_split" | tr -d "\"'\\\\")
# flat_code: $flat minus literal text that the command only writes, so a rule that looks for a
# command (sections 20 and 25) does not fire on a note, an issue comment or a commit message that
# merely mentions one. Built from $cmd (newlines kept) by the awk below, a small quote-aware
# matcher (not a shell parser) that drops text ONLY when all of this holds; otherwise
# flat_code = $flat (fail closed):
#   1. Every stage of the whole command (all clauses across ; & && || | and newlines) is a plain
#      command word from a set that never runs anything: cat, tee, echo, printf (not -v), mkdir,
#      cd, true, git / gh / glab with a built-in subcommand first (no global option such as -c,
#      --config or -C, no alias or extension name). No VAR=x prefix, wrapper, path, quoted or
#      $-word command, and with git / gh / glab present no tee and no > to anything but /dev/null.
#   2. No ${, $(, backtick, unquoted ( ) { } or backslash (bar a heredoc delimiter), $'…', `#`
#      inside a word, backslash-newline (outside a quoted heredoc body), /dev/tcp or /dev/udp,
#      unbalanced quote or heredoc without its terminator line.
# Then it drops exactly two things:
#   - the body and terminator line of a heredoc with a QUOTED delimiter (<<'EOF', <<"EOF",
#     <<\EOF, E"O"F): bash neither expands nor joins it, so it is literal text. Unquoted-delimiter
#     bodies are always kept (bash expands $NAME and $( ) there);
#   - a single-quoted argument of echo or printf.
# The command's own words and redirection targets are never dropped (`cat <path> <<'EOF'` still
# reads <path>). GUARD_CODE_ON=0 (set by the guard tests' reference build only) turns it off; the
# rows prove no deny or ask row gets weaker with it on (bundles/core/guard/tests/lib.sh).
GUARD_CODE_ON=1
GUARD_CODE_AWK='
function quit() { printf "%s", s; exit }
function flush() { if (cur != "") { np++; P[np] = cur; PT[np] = "C"; cur = "" } }
function cand(t, typ, g) { flush(); np++; P[np] = t; PT[np] = typ; PS[np] = g }
function qtok(t,   k, e) { for (k = 1; k <= length(t); k++) { e = substr(t, k, 1); ST = ST ((e ~ /[A-Za-z0-9._\/-]/) ? e : M) } }
# scan(T): judge one stage (words of T, quoted text masked as M); BAD = 1 unless rule 1 holds
function scan(t,   na, a, k, w, cw, sub1, tgt) {
  na = split(t, a, /[ \t]+/); cw = ""; sub1 = ""
  for (k = 1; k <= na; k++) {
    w = a[k]; if (w == "") continue
    if (w ~ /^[0-9]*(<|>|&>)/) {                        # a redirection: judge its target
      if (w ~ /^[0-9]*<<_$/) continue                    # heredoc marker
      if (w ~ /^[0-9]*(<|<<<|>|>>|>[|]|&>|&>>|<>)$/) { k++; tgt = a[k] } else { tgt = w; sub(/^[0-9]*(<<<|<>|>>|>[|]|&>>|&>|<|>)/, "", tgt) }
      if (w ~ />/ && tgt !~ /^(\/dev\/null|&[0-9]+|&-|[0-9]+)$/) WR = 1
      continue
    }
    if (cw == "") {
      if (index(w, M) || index(w, "$") || index(w, "/") || index(w, "=")) { BAD = 1; return }
      if (w !~ /^(cat|tee|echo|printf|mkdir|cd|true|git|gh|glab)$/) { BAD = 1; return }
      cw = w; if (w == "tee") TEE = 1; if (w ~ /^g/) GIT = 1
      continue
    }
    if (cw == "printf" && w ~ /^-v/) { BAD = 1; return }
    if (cw ~ /^(git|gh|glab)$/ && sub1 == "") {
      sub1 = w
      if (cw == "git" && w !~ /^(add|commit|tag|notes|status|log|diff|show|push|fetch|pull|switch|checkout|branch|stash|rebase|merge|reset|restore|rm|mv)$/) { BAD = 1; return }
      if (cw == "gh" && w !~ /^(issue|pr|api|release|label|repo|run|search)$/) { BAD = 1; return }
      if (cw == "glab" && w !~ /^(mr|issue|api|release|label|repo|ci)$/) { BAD = 1; return }
    }
  }
  if (cw ~ /^(git|gh|glab)$/ && sub1 == "") BAD = 1
  CWD = cw
}
function endst() { CWD = ""; scan(ST); CW[st] = CWD; st++; ST = "" }
BEGIN { RS = "\001"; M = sprintf("%c", 4) }
{ s = s (NR > 1 ? "\001" : "") $0 }
END {
  if (index(s, "/dev/tcp") || index(s, "/dev/udp")) quit()
  n = length(s); i = 1; st = 1; ST = ""; cur = ""; np = 0; nh = 0; BAD = 0; WR = 0; TEE = 0; GIT = 0
  while (i <= n) {
    c = substr(s, i, 1); nx = substr(s, i + 1, 1); p = (i > 1) ? substr(s, i - 1, 1) : ""
    if (c == "\\" || c == "`" || c ~ /[(){}]/) quit()
    if (c == "$" && (nx == "(" || nx == "{" || nx == sq)) quit()
    if (c == sq) {
      j = i + 1; while (j <= n && substr(s, j, 1) != sq) j++
      if (j > n) quit()
      t = substr(s, i, j - i + 1)
      if (index(t, "\\\n") || index(t, "${") || index(t, "$(") || index(t, "`")) quit()
      qtok(t); cand(t, "Q", st); i = j + 1; continue
    }
    if (c == "\"") {
      j = i + 1
      while (j <= n) {
        e = substr(s, j, 1)
        if (e == "\\") { if (substr(s, j + 1, 1) == "\n") quit(); j += 2; continue }
        if (e == "\"") break
        if (e == "`" || (e == "$" && substr(s, j + 1, 1) ~ /[({]/)) quit()
        j++
      }
      if (j > n) quit()
      t = substr(s, i, j - i + 1); qtok(t); cur = cur t; i = j + 1; continue
    }
    if (c == "#") {
      if (!(p == "" || p ~ /[ \t\n;&|]/)) quit()
      j = i; while (j <= n && substr(s, j, 1) != "\n") j++
      cur = cur substr(s, i, j - i); i = j; continue
    }
    if (c == "<" && nx == "<") {
      if (substr(s, i + 2, 1) == "<") { cur = cur "<<<"; ST = ST " <<< "; i += 3; continue }
      j = i + 2; hs = 0; q = 0; w = ""
      if (substr(s, j, 1) == "-") { hs = 1; j++ }
      while (j <= n && substr(s, j, 1) ~ /[ \t]/) j++
      while (j <= n) {
        e = substr(s, j, 1)
        if (e ~ /[ \t\n;&|<>()]/) break
        if (e == sq || e == "\"") {
          q = 1; j++
          while (j <= n && substr(s, j, 1) != e) { if (substr(s, j, 1) ~ /[\\$`\n]/) quit(); w = w substr(s, j, 1); j++ }
          if (j > n) quit()
          j++; continue
        }
        if (e == "\\") { q = 1; if (substr(s, j + 1, 1) ~ /[\n]/ || j + 1 > n) quit(); w = w substr(s, j + 1, 1); j += 2; continue }
        if (e == "$" || e == "`") quit()
        w = w e; j++
      }
      if (w == "") quit()
      nh++; HW[nh] = w; HT[nh] = hs; HQ[nh] = q
      cur = cur substr(s, i, j - i); ST = ST " <<_ "; i = j; continue
    }
    if (c == "\n") {
      endst(); cur = cur c; i++
      for (h = 1; h <= nh; h++) {
        b0 = i; found = 0
        while (i <= n) {
          k = i; while (k <= n && substr(s, k, 1) != "\n") k++
          line = substr(s, i, k - i); i = k + 1
          if (HT[h]) sub(/^\t+/, "", line)
          if (line == HW[h]) { found = 1; break }
          if (!HQ[h] && line ~ /\\$/) quit()          # bash joins the next line: unparseable here
        }
        if (!found) quit()
        t = substr(s, b0, i - b0)
        if (HQ[h]) cand(t, "H", 0); else cur = cur t
      }
      nh = 0; continue
    }
    if (c == ";" || c == "|") { endst(); cur = cur c; i++; continue }
    if (c == "&") {
      if (p == ">" || p == "<" || nx == ">") { cur = cur c; ST = ST c; i++; continue }
      endst(); cur = cur c; i++; continue
    }
    cur = cur c; ST = ST ((c == "\t") ? " " : c); i++
  }
  endst()
  if (nh > 0 || BAD || (GIT && (TEE || WR))) quit()
  flush(); out = ""
  for (k = 1; k <= np; k++) {
    if (PT[k] == "H" || (PT[k] == "Q" && CW[PS[k]] ~ /^(echo|printf)$/)) out = out " "
    else out = out P[k]
  }
  printf "%s", out
}'
flat_code=$flat
if [ "$GUARD_CODE_ON" = 1 ]; then
  case "$cmd" in
    *'<<'*|*echo*|*printf*)
      if _gfc=$(printf '%s' "$cmd" | LC_ALL=C awk -v sq="'" "$GUARD_CODE_AWK" 2>/dev/null) && [ -n "$_gfc" ]; then
        flat_code=$(printf '%s' "$_gfc" | tr '\n' ' ' | tr -s ' ')
      fi ;;
  esac
fi
unset _gfc
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
cwd_base=$(basename -- "${cwd:-/}")
in_sub_worktree=false; printf '%s' "$cwd_base" | grep -qE '_[^/]*-sub-' && in_sub_worktree=true

# ---- Repository-level declaration: <repo root>/.harness.toml (principle 8) ------------
# See the header. Fail open everywhere: an unreadable, oversized (> 16 KiB or > 400 lines) or
# malformed file (or line) changes nothing and prints one note on stderr per ignored line (at
# most 5, then a count).
REPO_NEVER_YIELDS='core/guard.d/20-credentials'
REPO_OVERRIDE_DENY='HARNESS_GUARD_ENV HARNESS_CRED_EXTRA_RE GUARD_GIT GUARD_KUBECTL WORK_TICKET_JIRA_PY WORK_TICKET_GLAB WORK_TICKET_GH WORK_TICKET_GDOC_PY HARNESS_AWS_READ_EXTRA_RE'
REPO_ROOT=""; REPO_DECL=""; REPO_OWNS_IDS=""; REPO_OWNS_DOMAINS=""; REPO_SET=""; REPO_OVERRIDE_NAMES=""; REPO_NOTES=0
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
repo_note() {  # LINE WHY -> one stderr note per ignored line; at most 5 per run, then a count
  REPO_NOTES=$((REPO_NOTES+1))
  [ "$REPO_NOTES" -le 5 ] || return 0
  echo "guard-bash(user): ${REPO_DECL:-.harness.toml}:$1 ignored ($2)" >&2
}
repo_override_names() {  # -> REPO_OVERRIDE_NAMES: every `# repo-override: NAME` of this guard, space-delimited
  [ -z "$REPO_OVERRIDE_NAMES" ] || return 0
  REPO_OVERRIDE_NAMES=" $(grep -oE '^# repo-override: [A-Z][A-Z0-9_]* ' "$GUARD_SELF" 2>/dev/null | awk '{print $3}' | sort -u | tr '\n' ' ')"
}
# Parse [owns] and [overrides] into locals first and apply them only after the whole file was
# read: a file over 16 KiB or 400 lines is ignored as a whole. No subshell per line (the hook
# has a time budget; a slow parse would time out and fail open). Overrides: allow-listed
# WORK_TICKET_* names only, exported unless the real environment set them.
repo_load_decl() {
  local sec="" n=0 line k v item rest list seen=" " ids="" doms="" sets="" kv nl='
'
  [ -n "${cwd:-}" ] || return 0                       # no cwd in the hook input: no lookup
  REPO_ROOT=$(hrepo_root "$cwd") || { REPO_ROOT=""; return 0; }
  [ -f "$REPO_ROOT/.harness.toml" ] && [ -r "$REPO_ROOT/.harness.toml" ] || return 0
  REPO_DECL="$REPO_ROOT/.harness.toml"
  if [ "$(($(wc -c < "$REPO_DECL")))" -gt 16384 ]; then
    echo "guard-bash(user): $REPO_DECL ignored (larger than 16 KiB; keep the declaration short)" >&2; REPO_DECL=""; return 0
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n+1))
    if [ "$n" -gt 400 ]; then
      echo "guard-bash(user): $REPO_DECL ignored (more than 400 lines; keep the declaration short)" >&2; REPO_DECL=""; return 0
    fi
    hrepo_trim_to line "$line"
    case "$line" in
      ''|'#'*) continue ;;
      '['*']') hrepo_trim_to sec "${line#\[}"; hrepo_trim_to sec "${sec%\]}"; continue ;;
      '['*) repo_note "$n" "unterminated section header"; sec=""; continue ;;
    esac
    hrepo_trim_to k "${line%%=*}"; hrepo_trim_to v "${line#*=}"
    if [ "$k" = "$line" ] || [ -z "$k" ]; then repo_note "$n" "not key = value"; continue; fi
    case "$k" in *[!A-Za-z0-9_]*) repo_note "$n" "bad key"; continue ;; esac
    case "$sec" in owns|overrides) ;; *) continue ;; esac
    case "$seen" in *" $sec.$k "*) repo_note "$n" "duplicate key $k in [$sec]; the first one counts"; continue ;; esac
    case "$sec" in
      owns)
        case "$v" in '['*']') ;; *) repo_note "$n" "$k must be a one-line array of strings (no inline comments)"; continue ;; esac
        case "$k" in domains|components) ;; *) repo_note "$n" "unknown [owns] key $k (domains, components)"; continue ;; esac
        rest=${v#\[}; rest=${rest%\]}; list=""
        while [ -n "$rest" ]; do
          item=${rest%%,*}
          if [ "$item" = "$rest" ]; then rest=""; else rest=${rest#*,}; fi
          hrepo_trim_to item "$item"; [ -n "$item" ] || continue
          hrepo_unquote_to item "$item" || { repo_note "$n" "unquoted or escaped array item"; continue; }
          case "$item" in ''|*[!A-Za-z0-9./_-]*) repo_note "$n" "bad id or domain '$item'"; continue ;; esac
          list="$list $item"
        done
        seen="$seen$sec.$k "
        if [ "$k" = domains ]; then doms="$doms$list"; else ids="$ids$list"; fi ;;
      overrides)
        hrepo_unquote_to v "$v" || { repo_note "$n" "$k must be a quoted string (no inline comments or escapes)"; continue; }
        seen="$seen$sec.$k "
        [ "$k" != HARNESS_AWS_READ_EXTRA_RE ] || { repo_note "$n" "$k is settable only in your own harness config (aws.read_extra_re, rendered to guard.env), never from a repository or the environment"; continue; }
        case " $REPO_OVERRIDE_DENY " in *" $k "*) repo_note "$n" "$k is settable only from your own environment, never from a repository"; continue ;; esac
        case "$k" in *_PY|GUARD_*|HARNESS_*|*CRED*) repo_note "$n" "$k is settable only from your own environment, never from a repository"; continue ;; esac
        case "$k" in WORK_TICKET_*) ;; *) repo_note "$n" "$k is not a repo override (only allow-listed WORK_TICKET_* names; see docs/reference/hook-policy.md#repo-overrides)"; continue ;; esac
        repo_override_names
        case "$REPO_OVERRIDE_NAMES" in *" $k "*) ;; *) repo_note "$n" "$k is not a repo override (see docs/reference/hook-policy.md#repo-overrides)"; continue ;; esac
        sets="$sets$k=$v$nl" ;;
    esac
  done < "$REPO_DECL"
  [ "$REPO_NOTES" -le 5 ] || echo "guard-bash(user): $REPO_DECL: $((REPO_NOTES-5)) more lines ignored (run 'harness repo' for the full list)" >&2
  REPO_OWNS_IDS=$ids; REPO_OWNS_DOMAINS=$doms
  # the real environment wins; a value that came from guard.env is replaced
  while [ -n "$sets" ]; do
    kv=${sets%%"$nl"*}; sets=${sets#*"$nl"}
    k=${kv%%=*}; v=${kv#*=}
    if [ -z "${!k+x}" ] || [ "${REPO_GENV_KEYS#* $k }" != "$REPO_GENV_KEYS" ]; then
      export "$k=$v"; REPO_SET="$REPO_SET $k"
    fi
  done
  return 0
}
repo_owns() {  # ID DOMAIN -> rc 0 when the repository declares the component or its domain (never credentials)
  [ -n "$REPO_DECL" ] || return 1
  case " $REPO_NEVER_YIELDS " in *" $1 "*) return 1 ;; esac
  case "$REPO_OWNS_IDS " in *" $1 "*) return 0 ;; esac
  case "$REPO_OWNS_DOMAINS " in *" $2 "*) return 0 ;; esac
  return 1
}
repo_load_decl

# ---- Journal (see the header). Builtins only until HARNESS_LESSONS_JOURNAL=true is seen. --
_jsite=""; deferred_site=""
journal_site() {  # -> _jsite = <guard_section_*>:<line in the section file> of the call deciding now, or -
  local i=1 n=${#FUNCNAME[@]} fn line def
  _jsite=-
  while [ "$i" -lt "$n" ]; do
    fn=${FUNCNAME[i]}
    case "$fn" in
      guard_section_*)
        line=${BASH_LINENO[i-1]}
        # `fn() {` line of the wrapper in this file (the section file's line 1 is the next one).
        # Not `declare -F` under extdebug: it reports the last nested function's line instead.
        def=$(grep -n -e "^$fn() {\$" "$GUARD_SELF" 2>/dev/null); def=${def%%:*}
        case "$def" in ''|*[!0-9]*) ;; *) line=$((line - def)) ;; esac
        _jsite="$fn:$line"
        return 0 ;;
    esac
    i=$((i+1))
  done
  return 0
}
journal_field() {  # VAR VALUE -> VAR = VALUE with every character outside [A-Za-z0-9._-] as _, at most 64, or -
  local LC_ALL=C
  local _jv="${2:-}"
  _jv=${_jv//[!A-Za-z0-9._-]/_}
  printf -v "$1" '%s' "${_jv:0:64}"
  [ -n "${!1}" ] || printf -v "$1" '%s' -
}
journal_repo() {  # -> _jrepo: directory name of the main checkout of REPO_ROOT (a linked worktree's
  # `<repo>_<branch>` name would leak the branch), else the checkout's own name, else empty.
  # Builtins only; any surprise falls back to the checkout's name.
  local r="${REPO_ROOT%/}" line="" d
  _jrepo=${r##*/}
  [ -n "$r" ] && [ -f "$r/.git" ] && [ -r "$r/.git" ] || return 0
  IFS= read -r line 2>/dev/null < "$r/.git" || [ -n "$line" ] || return 0
  case "$line" in 'gitdir: '?*) d=${line#gitdir: } ;; *) return 0 ;; esac
  d=${d%/}
  case "$d" in /*) ;; *) d="$r/$d" ;; esac          # relative gitdir (worktree.useRelativePaths)
  case "$d" in */worktrees/?*) ;; *) return 0 ;; esac   # e.g. a submodule: keep the checkout name
  d=${d%/worktrees/*}                                # <main>/.git (or a bare <main>.git)
  case "$d" in */.git) d=${d%/.git} ;; *.git) d=${d%.git} ;; *) return 0 ;; esac
  d=${d##*/}
  case "$d" in ''|.|..) return 0 ;; esac
  _jrepo=$d
  return 0
}
journal_write() {  # KIND (guard-ask | guard-deny) -> one journal line; always returns 0
  [ "${HARNESS_LESSONS_JOURNAL:-}" = true ] || return 0
  local site prov gid repo _jrepo=""
  if [ -n "$_jsite" ]; then site=$_jsite
  else journal_site; site=$_jsite; [ "$site" != - ] || site=${deferred_site:--}; fi
  journal_field prov "${HARNESS_PROVIDER:-}"
  journal_field gid "${HARNESS_GUARD_ID:-}"
  journal_repo; journal_field repo "$_jrepo"
  # Everything that can fail (HOME unset under set -u, relative dirs, I/O) runs in this subshell:
  # it may only ever exit, never stop the hook before the decision is printed.
  (
    state="${XDG_STATE_HOME:-${HOME:+$HOME/.local/state}}"
    jdir="${HARNESS_JOURNAL_DIR:-${state:+$state/harness/journal}}"
    rdir="${HARNESS_RETRO_DIR:-${state:+$state/harness/retro}}"
    # never relative: a relative dir would land in the hook's cwd (the repository)
    case "$jdir" in /*) ;; *) exit 0 ;; esac
    case "$rdir" in /*) ;; *) exit 0 ;; esac
    umask 077
    ts=$(date -u +%Y-%m-%dT%H:%M:%SZ) || exit 0
    mkdir -p "$jdir" || exit 0
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$ts" "$prov" "$session" "$1" "$site" "$gid" "$repo" >> "$jdir/${ts%%T*}.log" || exit 0
    [ "$session" != - ] || exit 0
    mkdir -p "$rdir" && printf '%s\n' "$session" > "$rdir/current"
  ) </dev/null >/dev/null 2>&1 || true
  return 0
}

decide() {  # $1 = allow|ask|deny, $2 = reason
  case "$1" in ask|deny) journal_write "guard-$1" ;; esac
  jq -cn --arg d "$1" --arg reason "guard-bash(user): $2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$reason}}'
  exit 0
}
ask()   { decide ask   "$1 — requires explicit user confirmation"; }
allow() { [ -z "${deferred:-}" ] || { _jsite=${deferred_site:-}; ask "$deferred"; }; decide allow "$1"; }   # never allow over a deferred ask
deny()  { decide deny  "$1"; }
# Deferred decisions: gated rules record the first ask reason instead of exiting, so a later deny
# in the same command still wins; allow() refuses to allow over it and the script end flushes it.
# Creates / clean write gates record pending_allow, emitted at the very end (after every section).
deferred=""; pending_allow=""
defer() {  # the first deferred reason wins; its rule site is kept for the journal
  [ -z "$deferred" ] || return 0
  deferred="$1"
  if [ "${HARNESS_LESSONS_JOURNAL:-}" = true ]; then journal_site; deferred_site=$_jsite; _jsite=""; fi
  return 0
}
# Human decisions (merge, approve, PR/MR, issue and ticket state; principle 2): a subagent caller
# (IN_SUBAGENT, from the hook input's agent_id) is always denied; the main thread asks (or defers
# the ask), so the user confirms a call they explicitly requested. Journaled like deny/ask/defer.
# The optional SUBAGENT_NOTE replaces the default subagent text, so a bundle can route its own
# human-approved actions (e.g. cloud changes) through the same mechanism with its own wording;
# it must still say what to do instead. The main thread never sees the note.
HUMAN_DECISION_SUBAGENT="a subagent never merges, approves or changes PR/MR, issue or ticket state — hand the command back to the main thread, which runs it only on the user's explicit request"
human_decision() {  # REASON [SUBAGENT_NOTE] -> deny in a subagent (REASON — NOTE), else ask
  [ "$IN_SUBAGENT" != true ] || deny "$1 — ${2:-$HUMAN_DECISION_SUBAGENT}"
  ask "$1"
}
human_decision_defer() {  # REASON [SUBAGENT_NOTE] -> deny in a subagent, else defer (a later deny still wins)
  [ "$IN_SUBAGENT" != true ] || deny "$1 — ${2:-$HUMAN_DECISION_SUBAGENT}"
  defer "$1"
}

# ---- Shared governance config -----------------------------------------------------
GOV_LABEL="${WORK_TICKET_LABEL:-agent-worked}"                 # Jira: grants promptless writes
CREATED_LABEL="${WORK_TICKET_CREATED_LABEL:-agent-created}"    # Jira: work-ticket sub-tickets
DRAFTED_LABEL="${CREATE_TICKET_LABEL:-agent-drafted}"          # Jira: create-ticket provenance (no rights)
AGENT_LABEL_RE="${WORK_TICKET_AGENT_LABEL_RE:-^agent-}"        # any agent-* label tags a ticket/MR as agent-owned → writes promptless
LABELED_DECISION="${WORK_TICKET_LABELED_DECISION:-allow}"
BASE_BRANCH_RE="${WORK_TICKET_BASE_BRANCH_RE:-^(master|main)$}"   # sub MRs must never target these
ALLOW_DEFAULT_PUSH_RE="${WORK_TICKET_ALLOW_DEFAULT_PUSH_RE:-}"   # repo top-level paths where a default-branch push asks
# shellcheck disable=SC2034  # read by section 75 (ticket-workflow) when that bundle is active
KEY_IN_BRANCH="${WORK_TICKET_KEY_IN_BRANCH:-}"                  # =1: key-named branches / key-prefixed subjects pass
KEY_RE='[A-Z][A-Z0-9_]*-[0-9]+'

# Normalised MR/PR/issue record used by gate_writes: {labels:[names], src, tgt, cross}
NORM_JQ='{labels: [(.labels // [])[] | if type == "object" then .name else . end], src: (.src // ""), tgt: (.tgt // ""), cross: (.cross // false)}'
# flag_val FLAGS_RE TEXT -> value of the first "--flag value" / "--flag=value" / "-f value" occurrence
flag_val() { printf '%s' "$2" | grep -oE -- "(^|[[:space:]])($1)[= ]+[\"']?[^\"' ]+" | head -1 | sed -E "s/^[[:space:]]*($1)[= ]+[\"']?//"; }
labels_have()     { printf '%s' "$1" | jq -e --arg l "$2" 'index($l) != null' >/dev/null 2>&1; }
labels_match_re() { printf '%s' "$1" | jq -e --arg re "$2" 'any(.[]; test($re))' >/dev/null 2>&1; }
labels_have_write() { labels_match_re "$1" "$AGENT_LABEL_RE"; }

# shell_words STR -> one word per line, quotes removed ('…', "…", \x). An unquoted '#' at word
# start ends the input (a shell comment: `gh pr edit #1 …` never passes 1 — gh would act on the
# current branch's PR); '<<' ends it too (the heredoc body follows in $flat); other redirections
# drop their target word. rc 1 on an unbalanced quote (callers then ask/deny, never allow).
shell_words() {
  local LC_ALL=C s="$1" n=${#1} i=0 c w="" inw=0 q="" drop=0
  while [ "$i" -lt "$n" ]; do
    c=${s:i:1}; i=$((i+1))
    if [ -n "$q" ]; then
      if [ "$c" = "$q" ]; then q=""
      elif [ "$q" = '"' ] && [ "$c" = '\' ] && [ "$i" -lt "$n" ]; then w+=${s:i:1}; i=$((i+1))
      else w+=$c; fi
      continue
    fi
    case "$c" in
      ' '|$'\t')
        if [ "$inw" = 1 ]; then
          if [ "$drop" = 1 ]; then drop=0; else printf '%s\n' "$w"; fi
          w=""; inw=0
        fi ;;
      "'"|'"') q=$c; inw=1 ;;
      '\') w+=${s:i:1}; i=$((i+1)); inw=1 ;;
      '#') if [ "$inw" = 1 ]; then w+=$c; else break; fi ;;
      '<'|'>')
        if [ "$c" = '<' ] && [ "${s:i:1}" = '<' ]; then inw=0; break; fi   # heredoc / herestring
        if [ "$inw" = 1 ]; then
          case "$w" in *[!0-9]*) printf '%s\n' "$w" ;; esac                  # '2>' : drop the fd number
          w=""; inw=0
        fi
        while [ "${s:i:1}" = '>' ]; do i=$((i+1)); done
        drop=1 ;;
      *) w+=$c; inw=1 ;;
    esac
  done
  [ -z "$q" ] || return 1
  if [ "$inw" = 1 ] && [ "$drop" = 0 ]; then printf '%s\n' "$w"; fi
  return 0
}

# sub_create_rules KIND SRC TGT — stacked delivery for MR/PR creates whose source/head is a -sub-
# branch: no target → deny, $VAR target → ask (deferred), target ∈ BASE_BRANCH_RE → deny.
sub_create_rules() {
  case "$2" in *-sub-*) ;; *) return 0 ;; esac
  [ -n "$3" ] || deny "sub $1 ($2) without a target/base branch — sub ${1}s target the ticket branch (or their blocker's sub branch), never the base"
  case "$3" in *'$'*) defer "sub $1 ($2) with a \$VAR target — use a literal branch name"; return 0 ;; esac
  if printf '%s' "$3" | grep -qE -e "$BASE_BRANCH_RE"; then
    deny "sub $1 ($2) must not target $3 — target the ticket branch (stacked delivery; humans merge bottom-up)"
  fi
  return 0
}

# head_repo HEAD -> the -R/--repo value inside a clause head (-R x, -Rx, -R=x, --repo x, --repo=x), or empty
head_repo() {
  local w nxt=false
  for w in $1; do
    if $nxt; then printf '%s' "$w"; return 0; fi
    case "$w" in
      -R|--repo) nxt=true ;;
      --repo=*)  printf '%s' "${w#*=}"; return 0 ;;
      -R=*)      printf '%s' "${w#-R=}"; return 0 ;;
      -R?*)      printf '%s' "${w#-R}"; return 0 ;;
    esac
  done
  return 0
}

# gate_writes CLAUSE_RE FETCH_FN LABEL_FLAG_RE RETARGET_FLAG_RE STATE_VERB_RE BOOL_FLAG_RE KIND SIGIL
#             [STATE_FLAG_RE [STATE_FLAG_VERB_RE [STATE_TEXT_RE]]]
# Label gate for writes to existing MRs/PRs/issues (glab mr update|note|close, gh pr …, gh issue …).
# CLAUSE_RE matches up to and including the verb (an -R/--repo inside it scopes the lookup, as does
# one after the verb). Per clause: every positional ref is gated; $VAR refs ask; a clause whose only
# flags are LABEL_FLAG_RE with agent-* values is free; FETCH_FN REF REPO → normalised JSON (fail →
# ask); a -sub- src retargeted (RETARGET_FLAG_RE) to BASE_BRANCH_RE denies ($VAR → ask);
# cross-repository (fork) PRs ask; unlabelled refs ask. Flags are parsed the way the CLIs parse
# them: --flag=value, -f=value, attached short values (-Ro/r) and clusters of short booleans
# (-yr) all count. A state change — a verb matching STATE_VERB_RE, or a flag matching
# STATE_FLAG_RE on a verb matching STATE_FLAG_VERB_RE (glab mr update --ready) — is a human
# decision: denied from a subagent before any lookup (STATE_TEXT_RE, an ERE on the raw clause
# text, is the subagent's fail-closed second check for the flag); on the main thread a human ref
# asks (deferred), an agent-labelled ref keeps the label decision, and labelling flags never make
# it free. Asks are deferred; a clean gate records pending_allow.
gate_writes() {
  local cre="$1" fetch="$2" lre="$3" rre="$4" sre="$5" bre="$6" kind="$7" sig="$8" sfre="${9:-}" sfvre="${10:-}" stre="${11:-}"
  local n_cmds n_seen=0 clause head verb repo rest words tok f v i j s c ref r mj ml msrc mcross rtgt labelonly hint state sflags
  local -a toks refs lbls pf pv
  printf '%s' "$flat" | grep -qE "$cre" || return 0
  n_cmds=$(printf '%s' "$flat" | grep -oE "$cre" | wc -l)
  while IFS= read -r clause; do
    [ -n "$clause" ] || continue
    n_seen=$((n_seen+1))
    head=$(printf '%s' "$clause" | grep -oE "^$cre" | head -1)
    verb=$(printf '%s' "$head" | awk '{print $NF}')
    repo=$(head_repo "$head")
    rest=${clause:${#head}}
    state=false
    if [ -n "$sre" ] && printf '%s' "$verb" | grep -qE "$sre"; then state=true; fi
    sflags=false
    if [ -n "$sfre" ] && { [ -z "$sfvre" ] || printf '%s' "$verb" | grep -qE "$sfvre"; }; then sflags=true; fi
    # a subagent never changes state: deny before any parsing or label lookup (the main thread
    # decides per ref below); the raw-text check fails closed on flags the parser could miss
    if [ "$IN_SUBAGENT" = true ]; then
      $state && human_decision_defer "$kind $verb changes PR/MR/issue state, a human decision; ask the user instead"
      if $sflags && [ -n "$stre" ] && printf '%s' "$rest" | grep -qE -- "$stre"; then
        human_decision_defer "$kind $verb with a state flag (ready/draft) changes MR state, a human decision; ask the user instead"
      fi
    fi
    words=$(shell_words "$rest") || words=$(shell_words "${rest%[\"\']}") \
      || { defer "$kind $verb — could not parse the command line (unbalanced quotes); pass balanced literal arguments instead"; continue; }
    toks=(); [ -z "$words" ] || while IFS= read -r _w; do toks+=("$_w"); done <<<"$words"
    # 1. tokens -> refs + (flag, value) pairs
    refs=(); pf=(); pv=(); i=0
    while [ "$i" -lt "${#toks[@]}" ]; do
      tok=${toks[i]}; i=$((i+1))
      case "$tok" in
        --)    while [ "$i" -lt "${#toks[@]}" ]; do refs+=("${toks[i]}"); i=$((i+1)); done ;;
        --*=*) pf+=("${tok%%=*}"); pv+=("${tok#*=}") ;;
        --?*)  if [ -n "$bre" ] && printf '%s' "$tok" | grep -qE "$bre"; then pf+=("$tok"); pv+=("")
               else pf+=("$tok"); pv+=("${toks[i]:-}"); i=$((i+1)); fi ;;
        -?*)   s=${tok#-}
               while [ -n "$s" ]; do
                 c=${s:0:1}; s=${s:1}; f="-$c"
                 case "$s" in =*) pf+=("$f"); pv+=("${s#=}"); break ;; esac
                 if [ -n "$bre" ] && printf '%s' "$f" | grep -qE "$bre"; then pf+=("$f"); pv+=(""); continue; fi
                 if [ -n "$s" ]; then v=$s; else v=${toks[i]:-}; i=$((i+1)); fi
                 pf+=("$f"); pv+=("$v"); break
               done ;;
        *)     refs+=("$tok") ;;
      esac
    done
    # 2. pairs -> repo, labels, retarget, state flags
    lbls=(); rtgt=""; labelonly=true; j=0
    while [ "$j" -lt "${#pf[@]}" ]; do
      f=${pf[j]}; v=${pv[j]}; j=$((j+1))
      case "$f" in -R|--repo) repo=$v; continue ;; esac
      if [ -n "$lre" ] && printf '%s' "$f" | grep -qE "$lre"; then
        while IFS= read -r r; do [ -n "$r" ] && lbls+=("$r"); done <<<"$(printf '%s' "$v" | tr ',' '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
      else
        labelonly=false
      fi
      if [ -n "$rre" ] && printf '%s' "$f" | grep -qE "$rre"; then rtgt=$v; fi
      if $sflags && printf '%s' "$f" | grep -qE "$sfre"; then state=true; verb="$verb $f"; fi
    done
    if $state && [ "$IN_SUBAGENT" = true ]; then
      human_decision_defer "$kind $verb changes PR/MR state, a human decision; ask the user instead"
    fi
    [ "${#refs[@]}" -gt 0 ] || { defer "$kind $verb without an explicit ref — pass the number so its labels can be checked"; continue; }
    for ref in "${refs[@]}"; do
      case "$ref" in *'$'*|*'`'*) defer "$kind $verb on \$VAR — use a literal number"; continue 2 ;; esac
    done
    case "$repo" in *'$'*|*'`'*) defer "$kind $verb with a \$VAR repo — use a literal owner/repo"; continue ;; esac
    if ! $state && $labelonly && [ "${#lbls[@]}" -gt 0 ] && ! printf '%s\n' "${lbls[@]}" | grep -vqE "$AGENT_LABEL_RE"; then
      continue   # labelling only with agent-* labels → free
    fi
    for ref in "${refs[@]}"; do
      r=${ref#\#}
      case "$kind" in
        "glab mr") hint="glab mr update $r --label $GOV_LABEL" ;;
        *)         hint="$kind edit $r --add-label $GOV_LABEL" ;;
      esac
      mj=$("$fetch" "$ref" "$repo") || { defer "$kind $verb $sig$r — could not read it ($kind view failed: auth/timeout/not found)"; continue; }
      ml=$(jq -c '.labels' <<<"$mj"); msrc=$(jq -r '.src' <<<"$mj"); mcross=$(jq -r '.cross' <<<"$mj")
      # retargeting a -sub- MR/PR to master|main is always wrong (auto-retarget misfire or a mistake)
      if [ -n "$rtgt" ] && printf '%s' "$msrc" | grep -q -- '-sub-'; then
        case "$rtgt" in *'$'*) defer "retarget of sub $kind $sig$r to a \$VAR — use a literal branch name"; continue ;; esac
        if printf '%s' "$rtgt" | grep -qE -e "$BASE_BRANCH_RE"; then
          deny "retarget of sub $kind $sig$r ($msrc) to $rtgt refused — sub MRs/PRs target the ticket branch; retarget there instead"
        fi
      fi
      if [ "$mcross" = true ]; then defer "$kind $verb $sig$r — cross-repository (fork) PR; edits there ask"; continue; fi
      if ! labels_match_re "$ml" "$AGENT_LABEL_RE"; then
        if $state; then
          human_decision_defer "$kind $verb $sig$r — the state of a human-written PR/MR/issue is a human decision; run it only on the user's explicit request (they confirm it), or ask the user to do it instead"; continue
        fi
        defer "$kind $verb $sig$r — not agent-labelled (label it first: $hint)"
        continue
      fi
      [ "$LABELED_DECISION" = allow ] || defer "$kind $verb $sig$r (agent-labelled; WORK_TICKET_LABELED_DECISION=$LABELED_DECISION)"
    done
  done <<EOF
$(printf '%s' "$flat" | grep -oE "${cre}[^;&|]*")
EOF
  [ "$n_seen" -ge "$n_cmds" ] || defer "$kind mutation — could not parse every clause"
  pending_allow="$kind mutation(s) on agent-labelled ref(s)"
}
