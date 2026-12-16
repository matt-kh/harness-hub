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
# origin's main is the base; the checkout is on a topic branch whose commit must not be reported
git -C "$hub" update-ref refs/remotes/origin/main HEAD
git -C "$hub" symbolic-ref HEAD refs/heads/topic
echo c > "$d/rules/10-demo.md"; echo c > "$d/rules/50-topic.md"; commit 2026-10-25 "Topic branch only"
# the private overlay: ignored by the hub, like local/ in a real checkout
echo local/ >> "$hub/.git/info/exclude"; mkdir -p "$hub/local/bundles/site/rules"; echo a > "$hub/local/bundles/site/rules/20-site.md"
hubstate() { git -C "$hub" status --porcelain; git -C "$hub" for-each-ref; git -C "$hub" rev-parse HEAD; cat "$hub/.git/config"; find "$hub/local" "$hub/bundles" -type f | sort; }
before=$(hubstate)

mkrepo() {  # DIR [FIXTURE]: a git repository on branch topic, no commits
  mkdir -p "$1"; git -C "$1" init -q 2>/dev/null; git -C "$1" symbolic-ref HEAD refs/heads/topic
  [ -z "${2:-}" ] || cp -R "$2/." "$1/"
}
mkrepo "$tmp/repos/shop"; mkrepo "$tmp/repos/owns" "$here/fixtures/repos/owns"; mkrepo "$tmp/repos/owns-base" "$here/fixtures/repos/owns-base"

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
golden repo-owns-base       "$tmp/repos/owns-base" base-001 --offline
STUB_READ_RC=4 golden show-and-stats-fail "$tmp/repos/shop" base-001 --offline
# origin/HEAD names the default branch when it is not main or master; without any remote branch: HEAD
git -C "$hub" update-ref refs/remotes/origin/trunk refs/remotes/origin/main
git -C "$hub" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
golden origin-head          "$tmp/repos/shop" base-001
git -C "$hub" symbolic-ref -d refs/remotes/origin/HEAD; git -C "$hub" update-ref -d refs/remotes/origin/trunk
main=$(git -C "$hub" rev-parse refs/remotes/origin/main); git -C "$hub" update-ref -d refs/remotes/origin/main
golden no-remote-branch     "$tmp/repos/shop" base-001
git -C "$hub" update-ref refs/remotes/origin/main "$main"
golden bad-id               "$tmp/repos/shop" '../base-001'
# the CLI found on PATH through a symlink: the hub is the checkout the link points into
mkdir -p "$tmp/pathbin"; ln -s "$hub/bin/harness" "$tmp/pathbin/harness"
HARNESS_HOME="$tmp/nohub" PATH="$tmp/pathbin:$PATH" golden cli-on-path "$tmp/repos/shop" base-001 --offline
# neither the CLI nor gh
mkdir -p "$tmp/sysbin"; for b in bash git jq sed cat grep mkdir dirname readlink wc cp diff; do ln -s "$(command -v "$b")" "$tmp/sysbin/$b" 2>/dev/null; done
printf '#!/usr/bin/env bash\nshift; exec "$@"\n' > "$tmp/sysbin/timeout"; chmod +x "$tmp/sysbin/timeout"   # hn_timeout needs one
HARNESS_HOME="$tmp/nohub" PATH="$tmp/sysbin" golden no-cli "$tmp/repos/shop"
PATH="$tmp/sysbin" golden no-gh "$tmp/repos/shop" base-001
(cd "$tmp/repos/shop" && STUB_GH_MANY=1 bash "$F" base-001) > "$tmp/many.raw" 2> "$tmp/many.err"
[ "$(jq -c '[.issues.truncated, .prs.truncated]' "$tmp/many.raw")" = '[true,false]' ]; ok $? "200 issues are reported as truncated, 3 PRs are not"
# a relation the goldens could lose in an UPDATE=1: assert it directly
jq_ok() { jq -e "$1" "$tmp/$2.raw" >/dev/null; ok $? "$3"; }
jq_ok '[.prs.items[] | [.number, .in_base]] == [[8,false],[6,false],[5,true]]' all-open "a PR merged into a stack branch is not in_base"
jq_ok '(.lessons | length) == 1 and .issues.reason == "gh not found"' no-gh "without gh the lessons are still read"
jq_ok '.hub.base_ref == "origin/main" and ([.lessons[].guide.commits // [] | .[].subject] | index("Topic branch only") | not)' all-open "commits come from origin/main, not from the checked-out branch"
jq_ok '.lessons[] | select(.id == "delivery-002") | .sensor.exists and .sensor.at_base == false and .guide.path == "local/bundles/site/rules/20-site.md" and .guide.commits == null' all-open "branch-only and overlay components are told apart from unchanged ones"

diff -r "$here/fixtures/state" "$tmp/state" >/dev/null; ok $? "lessons fixture byte-identical after every run"
after=$(hubstate)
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
