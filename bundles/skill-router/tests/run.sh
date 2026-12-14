#!/usr/bin/env bash
# Bundle `skill-router` tests: the rule text (rules/05-routing.md), the skill's Step 0 line and
# that its renderer compiles, then every allow prefix of permissions.toml through a guard built
# from core + skill-router only (none is asked or denied), and the 30-git ask on
# `harness repo init --write` that `Bash(harness repo:*)` would have shadowed. Skill suites (skills/*/scripts/tests/run.sh) are discovered and run on their
# own by `harness test skill-router`. Exit 1 on any failure.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bdir=$(cd "$here/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail=0; cases=0
ok() { cases=$((cases + 1)); if [ "$1" = 0 ]; then echo "PASS $2"; else echo "FAIL $2"; fail=1; fi; }
# ck DESC CMD...: one case, passed when CMD succeeds
ck() { local d=$1; shift; if "$@"; then ok 0 "$d"; else ok 1 "$d"; fi; }

# --- the rule text
R="$bdir/rules/05-routing.md"
ck "rule ends with the repository sentence" \
  [ "$(tail -n 1 "$R")" = "A repository's own instructions for the same action replace this block." ]
head -n 1 "$R" | grep -qx '## Choosing skills'; ok $? "rule heading is '## Choosing skills'"
grep -q '`/route-task`' "$R"; ok $? "rule names /route-task"
grep -q '`/map-strategy`' "$R"; ok $? "rule names /map-strategy"
grep -q '`strategy`' "$R" && grep -q 'not installed, say so and name the bundle' "$R"
ok $? "rule names the strategy bundle and what to say when it is missing"
grep -q "only after the" "$R" && grep -q "user's yes" "$R"; ok $? "rule: the first skill runs only after the user's yes"

# --- the skill
SK="$bdir/skills/route-task/SKILL.md"
grep -q '^harness repo owns skill-router/skills/route-task ' "$SK"; ok $? "SKILL.md carries harness repo owns skill-router/skills/route-task"
grep -q 'render-route.py --facts' "$SK" && grep -q -- '--check$' "$SK"; ok $? "SKILL.md renders the route with render-route.py --check"
PYTHONDONTWRITEBYTECODE=1 python3 -m py_compile "$bdir/skills/route-task/scripts/render-route.py"; ok $? "render-route.py compiles"

# --- permissions through a core + skill-router guard
core=$(cd "$bdir/../core" && pwd)
HARNESS_GUARD_BUNDLES=skill-router bash "$core/guard/build.sh" "$tmp/g/guard-bash.sh"; ok $? "build the core + skill-router guard"
mkdir -p "$tmp/cwd"
decide() {
  jq -cn --arg cwd "$tmp/cwd" --arg c "$1" '{cwd:$cwd,tool_input:{command:$c}}' \
    | HARNESS_GUARD_ENV=/dev/null bash "$tmp/g/guard-bash.sh" 2>/dev/null \
    | jq -r '.hookSpecificOutput.permissionDecision // "pass"'
}
P="$bdir/permissions.toml"
prefixes=$(sed -n 's/^ *"Bash(\(.*\):\*)",*$/\1/p' "$P")
n=$(printf '%s\n' "$prefixes" | grep -c .)
ck "permissions.toml allows exactly the three harness prefixes and the two scripts ($n)" [ "$n" = 5 ]
if grep -q '"Bash(harness repo:\*)"' "$P"; then r=1; else r=0; fi; ok $r "permissions.toml never allows Bash(harness repo:*)"
sample() {
  case "$1" in
    "harness catalog") printf '%s' " --json --kind skill" ;;
    "harness repo owns") printf '%s' " skill-router/skills/route-task base" ;;
    "harness repo show") printf '%s' " --json" ;;
    "bash ~/.claude/skills/route-task/scripts/route-facts.sh") printf '%s' " --skills-dir ~/.claude/skills" ;;
    "python3 ~/.claude/skills/route-task/scripts/render-route.py")
      printf '%s' ' --facts "$SCRATCH/facts.json" --route "$SCRATCH/route.json" --out-dir "$SCRATCH/out" --check' ;;
    *) printf '%s' "" ;;
  esac
}
old_ifs=$IFS; IFS='
'
for p in $prefixes; do
  IFS=$old_ifs
  for c in "$p" "$p$(sample "$p")"; do
    d=$(decide "$c"); [ -n "$d" ] || d=pass
    case "$d" in ask|deny) r=1 ;; *) r=0 ;; esac
    ok $r "guard leaves the allowed '$c' alone ($d)"
  done
done
IFS=$old_ifs
d=$(decide "harness repo init --write"); ck "harness repo init --write still asks ($d)" [ "$d" = ask ]

[ $fail -eq 0 ] && echo "all skill-router tests passed ($cases)" || echo "skill-router tests FAILED"
exit $fail
