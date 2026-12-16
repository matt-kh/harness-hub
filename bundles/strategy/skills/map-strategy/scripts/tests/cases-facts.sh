# shellcheck shell=bash disable=SC2016,SC2319,SC2154  # vars from run.sh; `[ test ]; ok $?` reads the test's status
# strategy-facts.sh cases, sourced by run.sh (helpers: golden, ok, tree_sum; vars: here, tmp, S, SYSPATH).
# Every case runs on a fixed PATH: symlinks to the system tools the scripts need ($tmp/sysbin) after
# the stubs (stubs/git, gh, glab), so no real gh, glab or git is ever asked. The strategy dir is a
# copy of fixtures/facts/maps under $HOME/strategy plus two unreadable maps (maps-two under $HOME/strategy-two), the lessons
# index a copy of fixtures/facts/lessons; repositories are $tmp/repos/<name> with `mkdir .git`
# (owns gets fixtures/facts/repos/owns). The installed layout ($tmp/inst/skills/<skill>/scripts/)
# holds a copy of this script beside a copy of the real route-facts.sh (bad: beside stubs/
# route-facts-bad.sh). Invariants: fixtures and copies unchanged, nothing written into .git, the
# stubs are asked only read calls and never a token, injected text only as JSON string values,
# every golden one object with exactly the contract keys (none for usage errors), bash -n, the
# inlined core blocks byte-identical to bundles/core/lib.
F="$S/strategy-facts.sh"
# HOME for these cases is $tmp/u (restored at the end): the default sandbox home path would read as
# a real home directory to tools/gate/private-ids.sh
_home=$HOME; export HOME="$tmp/u"; mkdir -p "$HOME"
FX="$here/fixtures/facts"
fx_before=$(tree_sum "$here/fixtures")
cp -R "$FX/maps" "$HOME/strategy"; cp -R "$FX/maps-two" "$HOME/strategy-two"; cp -R "$FX/lessons" "$HOME/lessons"
# unreadable maps are made here, not tracked (the check-json hook refuses invalid JSON in the tree):
# a half-written file, two JSON values, and a revision file whose N is not a number
mkdir -p "$HOME/strategy/broken" "$HOME/strategy/two-values"
printf '%s\n' '{"goal": "half written' > "$HOME/strategy/broken/strategy.json"
printf '%s\n' '{"goal": "a"} {"goal": "b"}' > "$HOME/strategy/two-values/strategy.json"
: > "$HOME/strategy/alpha/strategy.vX.json"
# version files the renderer would not read: a leading zero, a zero (latest_version stays 10)
: > "$HOME/strategy/alpha/strategy.v011.json"; : > "$HOME/strategy/alpha/strategy.v0.json"
# a map directory whose name is not a slug (the renderer can never write it): left out, counted in problems
mkdir -p "$HOME/strategy/Not_A_Slug"
cp "$FX/maps/beta/strategy.json" "$HOME/strategy/Not_A_Slug/strategy.json"
# only the dirs the facts script reads: other files under $HOME (e.g. the macOS system
# python bytecode cache in ~/Library/Caches) are not the script's doing
state_sum() { for d in strategy strategy-two lessons; do printf '== %s\n' "$d"; tree_sum "$HOME/$d"; done; }
maps_before=$(state_sum)
for r in plain owns; do
  mkdir -p "$tmp/repos/$r"
  [ ! -d "$FX/repos/$r" ] || cp -R "$FX/repos/$r/." "$tmp/repos/$r/"
  mkdir "$tmp/repos/$r/.git"
done
mkdir -p "$tmp/outside" "$tmp/repos/plain/sub"
repos_before=$(tree_sum "$tmp/repos")
# system tools (the scripts, the stubs, golden's sed/cp/diff) and the stub directories
mkdir -p "$tmp/sysbin" "$tmp/stubs-all" "$tmp/stubs-git"
for b in bash jq python3 dirname cat sed cp diff wc tr timeout; do
  p=$(PATH=$SYSPATH command -v "$b" 2>/dev/null) && ln -s "$p" "$tmp/sysbin/$b"
done
for t in git gh glab; do ln -s "$here/stubs/$t" "$tmp/stubs-all/$t"; done
ln -s "$here/stubs/git" "$tmp/stubs-git/git"
PA="$tmp/stubs-all:$tmp/sysbin"
# installed layouts: map-strategy beside the real route-task (inst) or a failing one (inst-bad)
for i in inst inst-bad; do
  mkdir -p "$tmp/$i/skills/map-strategy/scripts" "$tmp/$i/skills/route-task/scripts"
  cp "$F" "$tmp/$i/skills/map-strategy/scripts/strategy-facts.sh"
done
cp "$here/../../../../../skill-router/skills/route-task/scripts/route-facts.sh" "$tmp/inst/skills/route-task/scripts/route-facts.sh"
cp "$here/stubs/route-facts-bad.sh" "$tmp/inst-bad/skills/route-task/scripts/route-facts.sh"

R="$tmp/repos/plain"
PATH=$PA golden facts-plain "$R" bash "$F"
PATH=$PA golden facts-subdir "$R/sub" bash "$F" --artifacts-mcp yes
PATH=$PA golden facts-route-task "$R" bash "$tmp/inst/skills/map-strategy/scripts/strategy-facts.sh"
PATH=$PA golden facts-route-facts-bad "$R" bash "$tmp/inst-bad/skills/map-strategy/scripts/strategy-facts.sh"
# no harness CLI: neither HARNESS_HOME's nor one on PATH; git still answers the repository
HARNESS_HOME="$tmp/nohub" PATH=$PA golden facts-no-cli "$R" bash "$F"
# the CLI found on PATH when HARNESS_HOME has none
HARNESS_HOME="$tmp/nohub" PATH="$here/stub-hub/bin:$PA" golden facts-cli-on-path "$R" bash "$F"
STUB_CATALOG_RC=3 PATH=$PA golden facts-catalog-fail "$R" bash "$F"
STUB_REPO_RC=2 PATH=$PA golden facts-repo-show-fail "$R" bash "$F"
PATH=$PA golden facts-outside-checkout "$tmp/outside" bash "$F"
STUB_REPO=owns STUB_GIT_HEAD=none PATH=$PA golden facts-owns "$tmp/repos/owns" bash "$F"
HARNESS_CONFIG_JSON="$FX/config-maps-none.json" PATH=$PA golden facts-maps-none "$R" bash "$F"
HARNESS_CONFIG_JSON="$FX/config-maps-two.json" STUB_GIT_HEAD=upstream/release/2.x PATH=$PA golden facts-maps-two "$R" bash "$F"
HARNESS_CONFIG_JSON="$FX/config-no-lessons.json" PATH=$PA golden facts-no-lessons "$R" bash "$F"
HARNESS_CONFIG_JSON="$FX/config-bad-options.json" PATH=$PA golden facts-bad-options "$R" bash "$F"
HARNESS_CONFIG_JSON=/nonexistent PATH=$PA golden facts-no-config "$R" bash "$F"
STUB_GH_RC=1 STUB_GLAB_RC=4 PATH=$PA golden facts-publish-unauthenticated "$R" bash "$F"
PATH="$tmp/stubs-git:$tmp/sysbin" golden facts-publish-absent "$R" bash "$F" --artifacts-mcp no
# usage errors exit 2 and never echo the value
PATH=$PA golden facts-usage-unknown "$R" bash "$F" --token s3cr3t-VALUE-42
! grep -q 's3cr3t-VALUE-42' "$tmp/facts-usage-unknown.err" && grep -q '^usage: strategy-facts.sh' "$tmp/facts-usage-unknown.err"
ok $? "strategy-facts: an unknown argument prints the usage and never its value"
PATH=$PA golden facts-usage-artifacts "$R" bash "$F" --artifacts-mcp 's3cr3t-VALUE-43'
! grep -q 's3cr3t-VALUE-43' "$tmp/facts-usage-artifacts.err"; ok $? "strategy-facts: a bad --artifacts-mcp value is not echoed"
PATH=$PA golden facts-usage-missing "$R" bash "$F" --artifacts-mcp

[ "$(tree_sum "$here/fixtures")" = "$fx_before" ]; ok $? "strategy-facts: the fixtures are unchanged after every run"
[ "$(state_sum)" = "$maps_before" ]; ok $? "strategy-facts: the strategy dirs and the lessons index are unchanged after every run"
[ "$(tree_sum "$tmp/repos")" = "$repos_before" ]; ok $? "strategy-facts: the repositories are unchanged after every run"
for r in plain owns; do
  [ "$(ls -A "$tmp/repos/$r/.git")" = "" ]; ok $? "strategy-facts: nothing was written into repos/$r/.git"
done
allowed='^(harness (catalog --json --kind (skill|agent)|repo show --json|lessons list( --domain (base|strategy))? --json)( --config /home/u/harness.toml)?|git (rev-parse --show-toplevel|symbolic-ref --quiet --short refs/remotes/origin/HEAD)|(gh|glab) auth status|route-facts-bad)$'
bad=$(cat "$tmp"/facts-*.out | sed -n '/^# calls:/,/^# exit/p' | grep -vE '^# ' | grep -vE "$allowed" || true)
[ -z "$bad" ]; ok $? "strategy-facts: the stubs are asked only read calls${bad:+ — $bad}"
grep -l 'STUBTOKEN' "$tmp"/facts-*.out "$tmp"/facts-*.err >/dev/null 2>&1; [ $? -ne 0 ]
ok $? "strategy-facts: no gh/glab auth output (a stub token) reaches stdout or stderr"
grep -q '^gh auth status$' "$tmp/facts-plain.out" && grep -q '^glab auth status$' "$tmp/facts-plain.out" && ! grep -qE '^(gh|glab) ' "$tmp/facts-publish-absent.out"
ok $? "strategy-facts: gh and glab are asked only when on PATH"
grep -q '^git rev-parse --show-toplevel$' "$tmp/facts-no-cli.out"
ok $? "strategy-facts: git answers the repository without the harness CLI"
! grep -qE '^(harness repo show|git symbolic-ref)' "$tmp/facts-outside-checkout.out"
ok $? "strategy-facts: outside a checkout neither repo show nor symbolic-ref is asked"
# injected map goal and lesson text: present, intact, and only inside JSON string values
body() { sed -e '1d' -e '/^# calls:/,$d' "$1"; }
for m in INJECTED-GOAL INJECTED-LESSON; do
  n_val=$(body "$here/golden/facts-plain.txt" | jq --arg m "$m" '[.. | strings | select(contains($m))] | length')
  n_raw=$(body "$here/golden/facts-plain.txt" | grep -c "$m")
  n_key=$(body "$here/golden/facts-plain.txt" | grep "$m" | grep -cE '^ *"(goal|lesson)": ".*",?$')
  [ "$n_val" = 1 ] && [ "$n_raw" = 1 ] && [ "$n_key" = 1 ]; ok $? "strategy-facts: $m appears once, only as a JSON string value"
done
body "$here/golden/facts-plain.txt" | jq -e '(.maps[] | select(.slug == "injected") | .goal | contains("</script><script>alert(1)</script>") and contains("\"quoted\""))
  and (.lessons.entries[] | select(.id == "strategy-001") | .lesson | contains("</script>"))' >/dev/null
ok $? "strategy-facts: injected quotes and </script> survive as data"
body "$here/golden/facts-plain.txt" | jq -e '(.maps | map(.slug) | index("Not_A_Slug") == null)
  and (.maps[] | select(.slug == "alpha") | .latest_version) == 10
  and any(.problems[]; startswith("1 map directory in ") and contains("the name is not a slug"))' >/dev/null
ok $? "strategy-facts: a non-slug map directory is left out and counted, strategy.v011.json and v0 are no versions (alpha stays 10)"
bash -n "$F"; ok $? "bash -n strategy-facts.sh"
keys='["agents","config","lessons","maps","next_skills","problems","publish","repo","schema","skills","skills_source","version"]'
for g in "$here"/golden/facts-*.txt; do
  n=$(body "$g" | jq -s 'length' 2>/dev/null)
  case "$(basename "$g")" in facts-usage-*) want=0 ;; *) want=1 ;; esac
  if [ "$want" = 1 ]; then
    body "$g" | jq -e --argjson k "$keys" '(keys == $k) and .schema == "strategy_facts" and .version == 1
      and (.config | keys == ["dir", "max_options"]) and (.repo | keys == ["default_branch", "repo_owns", "root", "tracker"])
      and (.lessons | keys == ["entries", "index"]) and (.publish | keys == ["artifacts_mcp", "gh", "glab"])
      and (.next_skills | . == unique and index("manual") != null)' >/dev/null 2>&1 && [ "$n" = 1 ]
  else [ "$n" = 0 ]; fi
  ok $? "$(basename "$g") holds $want JSON object(s) with the strategy_facts keys"
done
core="$here/../../../../../core/lib"
for b in hn_timeout hcfg hrepo; do
  case $b in hn_timeout) src="$core/compat.sh" ;; hcfg) src="$core/harness_config.sh" ;; hrepo) src="$core/harness_repo.sh" ;; esac
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  [ -n "$(blk "$F")" ] && cmp -s <(blk "$F") <(blk "$src")
  ok $? "strategy-facts: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done
export HOME=$_home
