#!/usr/bin/env bash
# shellcheck disable=SC2319  # `[ test ]; ok $? DESC` deliberately reads the status of the test before it
# Golden tests for evaluate-facts.sh: one JSON object per case (golden/<case>.txt) against a stub
# `harness` inside a throw-away hub checkout with fixed commits, and a stub `gh`. Invariants: the
# lessons fixture and the hub checkout are unchanged after every run (the script is read-only),
# only reading subcommands are ever asked, no credential of the origin URL is printed, and the
# skill's own command blocks hold no writing or human `harness lessons` verb.
# UPDATE=1 rewrites the goldens (review the diff); KEEP=1 keeps the sandbox.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); F="$here/../evaluate-facts.sh"; SKILL="$here/../../SKILL.md"
tmp=$(mktemp -d); tmp=$(cd "$tmp" && pwd -P)   # real path: git prints /private/var/… on macOS
[ "${KEEP:-0}" = 1 ] && echo "sandbox: $tmp" || trap 'rm -rf "$tmp"' EXIT
fail=0; cases=0
ok() { cases=$((cases + 1)); if [ "$1" = 0 ]; then echo "PASS $2"; else echo "FAIL $2"; fail=1; fi; }

cp -R "$here/fixtures/state" "$tmp/state"
export HOME="$tmp/home" XDG_STATE_HOME="$tmp/state" HARNESS_CONFIG_JSON="$here/fixtures/config.json"
export STUB_FIXTURES="$here/fixtures" GIT_CONFIG_NOSYSTEM=1
unset HARNESS_OFFLINE
mkdir -p "$HOME"
SYSPATH=$PATH

# the hub: fixed identity and dates, so the commit ids in the goldens are stable
hub="$tmp/hub"; mkdir -p "$hub/bundles/demo/rules" "$hub/bundles/demo/guard.d" "$hub/bundles/demo/skills/demo"
cp -R "$here/stub-hub/bin" "$hub/bin"
git -C "$hub" init -q 2>/dev/null; git -C "$hub" symbolic-ref HEAD refs/heads/main
commit() {  # DATE SUBJECT
  git -C "$hub" add -A
  GIT_AUTHOR_DATE="$1T12:00:00Z" GIT_COMMITTER_DATE="$1T12:00:00Z" git -C "$hub" -c user.name=u -c user.email=u@example.com \
    -c commit.gpgsign=false commit -q --no-verify -m "$2"
}
d="$hub/bundles/demo"
echo 'name = "demo"' > "$d/bundle.toml"; echo a > "$d/rules/10-demo.md"; echo a > "$d/guard.d/10-demo.sh"; echo a > "$d/skills/demo/SKILL.md"
commit 2026-09-01 "Add the demo bundle"
echo b > "$d/rules/10-demo.md"; commit 2026-10-10 "Say what to do in the demo rule"
for i in 01 02 03 04 05 06 07 08 09 10 11; do echo "$i" > "$d/skills/demo/SKILL.md"; commit "2026-10-$((10#$i + 10))" "Demo skill edit $i"; done
fake=hunter2   # a made-up password in the origin URL: it must never reach the output
git -C "$hub" remote add origin "https://u:${fake}@github.com/acme/hub.git"
before=$(git -C "$hub" status --porcelain; git -C "$hub" for-each-ref; git -C "$hub" rev-parse HEAD)

mkrepo() {  # DIR [FIXTURE]: a git repository on branch topic, no commits
  mkdir -p "$1"; git -C "$1" init -q 2>/dev/null; git -C "$1" symbolic-ref HEAD refs/heads/topic
  [ -z "${2:-}" ] || cp -R "$2/." "$1/"
}
mkrepo "$tmp/repos/shop"; mkrepo "$tmp/repos/owns" "$here/fixtures/repos/owns"

# golden NAME DIR [args...]  (env prefixes select the stubs' answers)
golden() {
  local name=$1 dir=$2; shift 2
  cases=$((cases + 1))
  : > "$tmp/stub.log"
  (cd "$dir" && STUB_LOG="$tmp/stub.log" bash "$F" "$@") > "$tmp/$name.raw" 2> "$tmp/$name.err"
  local rc=$?
  { printf '# exit %s\n' "$rc"; sed -e "s#$tmp#TMP#g" "$tmp/$name.raw"; printf '# calls:\n'; sed -e "s#$tmp#TMP#g" "$tmp/stub.log"; } > "$tmp/$name.out"
  if [ "${UPDATE:-0}" = 1 ]; then mkdir -p "$here/golden"; cp "$tmp/$name.out" "$here/golden/$name.txt"; echo "UPDATED $name"; return; fi
  if diff -u "$here/golden/$name.txt" "$tmp/$name.out" > "$tmp/$name.diff"; then echo "PASS $name"
  else echo "FAIL $name"; cat "$tmp/$name.diff" "$tmp/$name.err"; fail=1; fi
}
export HARNESS_HOME="$hub" PATH="$here/stub-gh:$SYSPATH"
golden all-open             "$tmp/repos/shop"
golden by-id                "$tmp/repos/shop" base-002 base-099
golden by-domain            "$tmp/repos/shop" --domain delivery --stale --offline
STUB_LIST=list-empty golden empty-library "$tmp/repos/shop"
STUB_LIST=none STUB_LIST_RC=4 golden list-error "$tmp/repos/shop" --offline
STUB_CATALOG_RC=1 golden no-catalog "$tmp/repos/shop" base-001 --offline
STUB_GH_RC=4 golden gh-fails "$tmp/repos/shop" base-001
golden repo-owns            "$tmp/repos/owns" base-001 --offline
golden bad-id               "$tmp/repos/shop" '../base-001'
# the CLI found on PATH through a symlink: the hub is the checkout the link points into
mkdir -p "$tmp/pathbin"; ln -s "$hub/bin/harness" "$tmp/pathbin/harness"
HARNESS_HOME="$tmp/nohub" PATH="$tmp/pathbin:$PATH" golden cli-on-path "$tmp/repos/shop" base-001 --offline
# neither the CLI nor gh
mkdir -p "$tmp/sysbin"; for b in bash git jq sed cat grep mkdir dirname readlink wc cp diff; do ln -s "$(command -v "$b")" "$tmp/sysbin/$b" 2>/dev/null; done
HARNESS_HOME="$tmp/nohub" PATH="$tmp/sysbin" golden no-cli "$tmp/repos/shop"

diff -r "$here/fixtures/state" "$tmp/state" >/dev/null; ok $? "lessons fixture byte-identical after every run"
after=$(git -C "$hub" status --porcelain; git -C "$hub" for-each-ref; git -C "$hub" rev-parse HEAD)
[ "$before" = "$after" ]; ok $? "hub checkout unchanged after every run"
bad=$(cat "$tmp"/*.out | sed -n '/^# calls:/,/^# exit/p' | grep -vE '^# |^lessons (list|stats) --json|^lessons show [a-z]+-[0-9]{3}( |$)|^catalog --json|^gh (issue|pr) list -R acme/hub --state all ' || true)
[ -z "$bad" ]; ok $? "only reading subcommands are asked${bad:+ — $bad}"
! grep -q "$fake" "$tmp"/*.raw "$tmp"/*.err; ok $? "no credential of the origin URL in the output"
bash -n "$F"; ok $? "bash -n evaluate-facts.sh"
for g in "$here"/golden/*.txt; do
  n=$(sed -e '1d' -e '/^# calls:/,$d' "$g" | jq -s 'length' 2>/dev/null)
  case "$(basename "$g")" in bad-id.txt) want=0 ;; *) want=1 ;; esac
  [ "$n" = "$want" ]; ok $? "$(basename "$g") holds $want JSON object(s)"
done
# what the agent runs (the ```bash blocks) never writes a record nor takes a human decision
run=$(awk '/^```bash/ {on = 1; next} /^```/ {on = 0} on' "$SKILL")
[ -n "$run" ] && ! printf '%s\n' "$run" | grep -Eq 'lessons +(new|note|index|journal|confirm|retire|propose|validate)'
ok $? "SKILL.md: no writing or human lessons verb in a command block"
[ $fail -eq 0 ] && echo "evaluate-facts: $cases case(s) passed" || echo "evaluate-facts: FAILED"
exit $fail
