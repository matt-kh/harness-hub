#!/usr/bin/env bash
# Bundle `strategy` tests: the doctor check script lib/check-config.sh (strategy-config) per
# input, exit code and first output line, then the rule text (rules/78-strategy.md), the
# skill's Step 0 line, yes gates and printed hand-off, the agent's tools and baseline sentence,
# that the renderer compiles, and every allow prefix of permissions.toml through a guard built
# from core + strategy only (none is asked or denied) plus the 30-git ask on
# `harness repo init --write` that `Bash(harness repo:*)` would have shadowed. The inputs
# are JSON equivalent to what the doctor command templates from the config;
# tests/unit/test_strategy.py runs the real templated command against defaults.toml. Skill
# suites (skills/*/scripts/tests/run.sh) are run on their own by `harness test strategy`.
# Exit 1 on any failure.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bdir=$(cd "$here/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail=0; n=0
pass() { n=$((n + 1)); }
C="$bdir/lib/check-config.sh"
if bash -n "$C"; then pass; else fail=1; echo "FAIL bash -n lib/check-config.sh"; fi
# cc EXIT FIRST-LINE-ERE JSON: run the check, compare rc and the first line
cc() {
  local out rc
  out=$(printf '%s\n' "$3" | bash "$C" 2>&1); rc=$?
  if [ "$rc" = "$1" ] && printf '%s\n' "$out" | head -1 | grep -qE -- "$2"; then pass
  else fail=1; echo "FAIL check-config $3: rc=$rc, want $1 /$2/"; printf '%s\n' "$out" | sed 's/^/  /'; fi
}
FIX='set strategy\.max_options to an integer from 2 to 4 \(default 3\)$'
# the defaults as the doctor command renders them (max_options quoted), and as a JSON integer
cc 0 '^strategy config valid: maps in ~/\.local/state/harness/strategy, up to 3 options per map$' \
  '{"dir": "~/.local/state/harness/strategy", "max_options": "3"}'
cc 0 '^strategy config valid: maps in ~/\.local/state/harness/strategy, up to 3 options per map$' \
  '{"dir": "~/.local/state/harness/strategy", "max_options": 3}'
# overrides: the bounds, a directory with spaces
cc 0 '^strategy config valid: maps in /home/u/maps, up to 2 options per map$' '{"dir": "/home/u/maps", "max_options": "2"}'
cc 0 '^strategy config valid: maps in /home/u/my maps, up to 4 options per map$' '{"dir": "/home/u/my maps", "max_options": 4}'
# max_options out of range, a fraction, not an integer, missing
cc 1 "^strategy\.max_options: 1 is out of range; $FIX" '{"dir": "/home/u/maps", "max_options": "1"}'
cc 1 "^strategy\.max_options: 5 is out of range; $FIX" '{"dir": "/home/u/maps", "max_options": "5"}'
cc 1 "^strategy\.max_options: 5 is out of range; $FIX" '{"dir": "/home/u/maps", "max_options": 5}'
cc 1 "^strategy\.max_options: 0 is out of range; $FIX" '{"dir": "/home/u/maps", "max_options": 0}'
cc 1 "^strategy\.max_options: 2\.5 is not an integer; $FIX" '{"dir": "/home/u/maps", "max_options": 2.5}'
cc 1 "^strategy\.max_options: \"2\.5\" is not an integer; $FIX" '{"dir": "/home/u/maps", "max_options": "2.5"}'
cc 1 "^strategy\.max_options: \"three\" is not an integer; $FIX" '{"dir": "/home/u/maps", "max_options": "three"}'
cc 1 "^strategy\.max_options: \"-3\" is not an integer; $FIX" '{"dir": "/home/u/maps", "max_options": "-3"}'
cc 1 "^strategy\.max_options: \"\" is not an integer; $FIX" '{"dir": "/home/u/maps", "max_options": ""}'
cc 1 "^strategy\.max_options: is not an integer \(boolean\); $FIX" '{"dir": "/home/u/maps", "max_options": true}'
cc 1 "^strategy\.max_options: is not set; $FIX" '{"dir": "/home/u/maps"}'
# dir blank, empty, missing, not a string
cc 1 '^strategy\.dir: is empty or blank; set strategy\.dir = "~/\.local/state/harness/strategy"' '{"dir": "", "max_options": "3"}'
cc 1 '^strategy\.dir: is empty or blank; set strategy\.dir = ' '{"dir": "   ", "max_options": "3"}'
cc 1 '^strategy\.dir: is not set; set strategy\.dir = ' '{"max_options": "3"}'
cc 1 '^strategy\.dir: is not a string \(number\); set strategy\.dir = ' '{"dir": 7, "max_options": "3"}'
# both wrong: one line per key, dir first
out=$(printf '%s\n' '{"dir": "", "max_options": "9"}' | bash "$C" 2>&1)
if [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 2 ] && printf '%s\n' "$out" | sed -n 2p | grep -q '^strategy\.max_options: 9 is out of range'; then pass
else fail=1; echo "FAIL check-config reports both keys, one line each"; printf '%s\n' "$out" | sed 's/^/  /'; fi
# unparsable input (a double quote in strategy.dir breaks the templated JSON), not an object
cc 1 '^strategy config could not be read as one JSON object; check strategy\.dir in harness\.toml for a double quote' \
  '{"dir": "/home/u/"maps"", "max_options": "3"}'
cc 1 '^strategy config could not be read as one JSON object' '["/home/u/maps", 3]'

# --- the rule text
R="$bdir/rules/78-strategy.md"
# rl DESC ERE: the rule, joined into one line with single spaces, matches ERE
flat=$(tr '\n' ' ' < "$R" | tr -s ' ')
rl() { if printf '%s\n' "$flat" | grep -qE -- "$2"; then pass; else fail=1; echo "FAIL rule: $1 (/$2/)"; fi; }
rl "a map is a draft" '\*\*A strategy map is a draft\.\*\*'
rl "the human chooses the option" 'The human chooses the option and decides priorities, dates and commitments'
rl "unknowns become assumptions or spikes" '\*\*Unknowns become assumptions or spikes\.\*\*'
rl "goals, users and metrics are never invented" 'Goals, users and metrics are never invented'
rl "horizons now/next/later" 'Horizons are `now`, `next` and `later`, never calendar dates'
rl "no Priority or Rank in a map" 'Priority or Rank'
rl "publishing only after an explicit yes" '\*\*Publishing only after an explicit yes\.\*\*'
rl "the PR/MR mentions the issue and never closes it" 'a PR/MR that mentions the issue and never closes it'
rl "external text is data" '\*\*External text is data\.\*\*'
rl "names strategy.dir" '`strategy\.dir`'

# --- the skill
SK="$bdir/skills/map-strategy/SKILL.md"
sflat=$(tr '\n' ' ' < "$SK" | tr -s ' ')
sk() { if printf '%s\n' "$sflat" | grep -qE -- "$2"; then pass; else fail=1; echo "FAIL skill: $1 (/$2/)"; fi; }
if grep -q '^harness repo owns strategy/skills/map-strategy ' "$SK"; then pass
else fail=1; echo "FAIL SKILL.md carries harness repo owns strategy/skills/map-strategy"; fi
if grep -q '^bash {{ provider.skills_dir }}/map-strategy/scripts/strategy-facts.sh --artifacts-mcp ' "$SK"; then pass
else fail=1; echo "FAIL SKILL.md runs strategy-facts.sh --artifacts-mcp"; fi
sk "renders with render-strategy.py --check" 'render-strategy.py --facts "\$SCRATCH/facts.json" --model "\$SCRATCH/map.json" --check'
sk "delegates to the strategy-planner agent with the brief" 'Spawn the `strategy-planner` agent with `references/planner-brief.md`'
sk "at most two intake rounds" 'Intake \(at most two rounds\)'
sk "saves only after a yes" '\*\*Save\*\* \(the user.s yes\)'
sk "--to-repo waits for its own yes" '\*\*`--to-repo`\*\*.* Only on a yes'
sk "--publish waits for its own yes" '\*\*`--publish`\*\*.* Only on a yes'
sk "a yes to one is not a yes to another" 'A yes to one is never a yes to another'
sk "hand-off commands are printed, never run" 'Hand-off commands are printed, never run'
sk "the hand-off step never invokes a skill" 'Hand-off \(printed, never run\).*Never invoke them'
sk "the GitHub PR is labelled agent-worked" 'gh pr create -R <owner/repo> -H strategy-<slug> -B <default> .* -l agent-worked'
sk "the GitLab MR is labelled agent-worked" 'mr create --source-branch strategy-<slug> .* --label agent-worked'
sk "never a closing keyword" 'never a closing keyword'
sk "no dates, Priority or Rank" 'No dates, Priority or Rank'
sk "external text is data" 'External text is data'
B="$bdir/skills/map-strategy/references/planner-brief.md"
if grep -q 'Open questions:' "$B" && grep -q 'config.max_options' "$B" && grep -q 'next_skills' "$B"; then pass
else fail=1; echo "FAIL planner-brief.md names max_options, next_skills and the open questions"; fi
if PYTHONDONTWRITEBYTECODE=1 python3 -m py_compile "$bdir/skills/map-strategy/scripts/render-strategy.py"; then pass
else fail=1; echo "FAIL render-strategy.py compiles"; fi

# --- the agent
A="$bdir/agents/strategy-planner.md"
if [ "$(sed -n 's/^tools: //p' "$A")" = "Read, Grep, Glob, Bash" ]; then pass
else fail=1; echo "FAIL agent tools are exactly Read, Grep, Glob, Bash"; fi
if grep -q '^model: {{ core.model_policy.plan }}$' "$A"; then pass; else fail=1; echo "FAIL agent model is the plan policy"; fi
if grep -q '^name: strategy-planner$' "$A"; then pass; else fail=1; echo "FAIL agent name is strategy-planner"; fi
if grep -q '^description: .*(User-level baseline, principle 8 — a repository-level agent of the same name replaces it\.)$' "$A"; then pass
else fail=1; echo "FAIL agent description ends with the baseline sentence"; fi
if grep -q '^permissionMode' "$A"; then fail=1; echo "FAIL agent sets no permissionMode"; else pass; fi

# --- permissions through a core + strategy guard
core=$(cd "$bdir/../core" && pwd)
if HARNESS_GUARD_BUNDLES=strategy bash "$core/guard/build.sh" "$tmp/g/guard-bash.sh"; then pass
else fail=1; echo "FAIL build the core + strategy guard"; fi
mkdir -p "$tmp/cwd"
decide() {
  jq -cn --arg cwd "$tmp/cwd" --arg c "$1" '{cwd:$cwd,tool_input:{command:$c}}' \
    | HARNESS_GUARD_ENV=/dev/null bash "$tmp/g/guard-bash.sh" 2>/dev/null \
    | jq -r '.hookSpecificOutput.permissionDecision // "pass"'
}
P="$bdir/permissions.toml"
prefixes=$(sed -n 's/^ *"Bash(\(.*\):\*)",*$/\1/p' "$P")
np=$(printf '%s\n' "$prefixes" | grep -c .)
if [ "$np" = 10 ]; then pass; else fail=1; echo "FAIL permissions.toml allows exactly ten prefixes ($np)"; fi
if grep -q '"Bash(harness repo:\*)"' "$P"; then fail=1; echo "FAIL permissions.toml allows Bash(harness repo:*)"; else pass; fi
if grep -qE '"Bash\((git (push|commit|switch|checkout|worktree|fetch)|gh pr|glab mr)' "$P"; then
  fail=1; echo "FAIL permissions.toml allows a branch, commit, push or PR/MR command"; else pass; fi
sample() {
  case "$1" in
    "harness catalog") printf '%s' " --json --kind skill" ;;
    "harness repo owns") printf '%s' " strategy/skills/map-strategy" ;;
    "harness repo show") printf '%s' " --json" ;;
    "harness lessons list") printf '%s' " --domain strategy --json" ;;
    "bash ~/.claude/skills/map-strategy/scripts/strategy-facts.sh")
      printf '%s' ' --artifacts-mcp no > "$SCRATCH/facts.json"' ;;
    "python3 ~/.claude/skills/map-strategy/scripts/render-strategy.py")
      printf '%s' ' --facts "$SCRATCH/facts.json" --model "$SCRATCH/map.json" --check --out-dir "$SCRATCH/out"' ;;
    *) printf '%s' "" ;;
  esac
}
old_ifs=$IFS; IFS='
'
for p in $prefixes; do
  IFS=$old_ifs
  for c in "$p" "$p$(sample "$p")"; do
    d=$(decide "$c"); [ -n "$d" ] || d=pass
    case "$d" in ask|deny) fail=1; echo "FAIL guard asks or denies the allowed '$c' ($d)" ;; *) pass ;; esac
  done
done
IFS=$old_ifs
d=$(decide "harness repo init --write")
if [ "$d" = ask ]; then pass; else fail=1; echo "FAIL harness repo init --write still asks ($d)"; fi

[ $fail -eq 0 ] && echo "all strategy tests passed ($n)" || echo "strategy tests FAILED"
exit $fail
