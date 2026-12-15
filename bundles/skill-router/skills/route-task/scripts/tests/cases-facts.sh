# shellcheck shell=bash disable=SC2016,SC2319,SC2154,SC2088  # vars from run.sh; a literal ~ argument is tested
# route-facts.sh cases, sourced by run.sh (helpers: golden, ok, tree_sum; vars: here, tmp, S, SYSPATH).
# The provider skills directory is a copy of fixtures/skills-dir under $HOME/.claude/skills plus a
# symlinked skill made here (git keeps no symlink we rely on); repositories are copies of
# fixtures/repos/<name> with `mkdir .git`. Invariants: the fixtures and the copy are unchanged after
# every run, the stub is asked only the four reads, bash -n parses, each golden holds one JSON
# object (none for usage errors), the inlined core blocks are byte-identical to bundles/core/lib.
F="$S/route-facts.sh"
fx_before=$(tree_sum "$here/fixtures")
SK="$HOME/.claude/skills"
mkdir -p "$HOME/.claude"; cp -R "$here/fixtures/skills-dir" "$SK"
ln -s "$here/fixtures/linked-target/linked-skill" "$SK/linked-skill"
sk_before=$(tree_sum "$SK")
for r in plain owns-id owns-base collision; do
  mkdir -p "$tmp/repos/$r"
  [ ! -d "$here/fixtures/repos/$r" ] || cp -R "$here/fixtures/repos/$r/." "$tmp/repos/$r/"
  mkdir "$tmp/repos/$r/.git"
done
mkdir -p "$tmp/outside" "$tmp/repos/plain/sub/dir"

golden facts-plain           "$tmp/repos/plain" bash "$F" --skills-dir '~/.claude/skills'
golden facts-subdir          "$tmp/repos/plain/sub/dir" bash "$F" --skills-dir "$SK/"
STUB_REPO=owns-id   golden facts-owns-id   "$tmp/repos/owns-id" bash "$F" --skills-dir "$SK"
STUB_REPO=owns-base golden facts-owns-base "$tmp/repos/owns-base" bash "$F" --skills-dir "$SK"
STUB_REPO=collision golden facts-collision "$tmp/repos/collision" bash "$F" --skills-dir "$SK"
golden facts-max-other       "$tmp/repos/plain" bash "$F" --skills-dir "$SK" --max-other 2
HARNESS_CONFIG_JSON="$here/fixtures/config-no-lessons.json" golden facts-no-lessons "$tmp/repos/plain" bash "$F" --skills-dir "$SK"
HARNESS_CONFIG_JSON="$here/fixtures/config-strategy.json" golden facts-strategy "$tmp/repos/plain" bash "$F" --skills-dir "$SK"
HARNESS_CONFIG_JSON=/nonexistent golden facts-no-config "$tmp/repos/plain" bash "$F" --skills-dir "$SK"
golden facts-outside-checkout "$tmp/outside" bash "$F" --skills-dir "$SK"
golden facts-missing-skills-dir "$tmp/repos/plain" bash "$F" --skills-dir "$tmp/nowhere/skills"
STUB_CATALOG_RC=3 golden facts-catalog-fail "$tmp/repos/plain" bash "$F" --skills-dir "$SK"
STUB_REPO_RC=1 STUB_REPO=plain golden facts-repo-show-rc1 "$tmp/repos/plain" bash "$F" --skills-dir "$SK"   # exit 1 with JSON: declaration problems, facts still used
STUB_REPO_RC=2 STUB_REPO=plain golden facts-repo-show-fail "$tmp/repos/plain" bash "$F" --skills-dir "$SK"
# the CLI found on PATH when HARNESS_HOME has none
HARNESS_HOME="$tmp/nohub" PATH="$here/stub-hub/bin:$SYSPATH" golden facts-cli-on-path "$tmp/repos/plain" bash "$F" --skills-dir "$SK"
# no CLI at all: skills and agents are null, errors names it, no call is made
mkdir -p "$tmp/sysbin"
for b in bash jq python3 dirname wc cat sed cp diff; do ln -s "$(command -v "$b")" "$tmp/sysbin/$b" 2>/dev/null; done
HARNESS_HOME="$tmp/nohub" PATH="$tmp/sysbin" golden facts-no-cli "$tmp/repos/plain" bash "$F" --skills-dir "$SK"
# usage errors exit 2 and never echo the value
golden facts-usage-unknown   "$tmp/repos/plain" bash "$F" --token s3cr3t-VALUE-42
! grep -q 's3cr3t-VALUE-42' "$tmp/facts-usage-unknown.err" && grep -q '^usage: route-facts.sh' "$tmp/facts-usage-unknown.err"
ok $? "route-facts: an unknown argument prints the usage and never its value"
golden facts-usage-max-other "$tmp/repos/plain" bash "$F" --max-other 's3cr3t-VALUE-43'
! grep -q 's3cr3t-VALUE-43' "$tmp/facts-usage-max-other.err"; ok $? "route-facts: a bad --max-other value is not echoed"

[ "$(tree_sum "$here/fixtures")" = "$fx_before" ]; ok $? "route-facts: the fixtures are unchanged after every run"
[ "$(tree_sum "$SK")" = "$sk_before" ]; ok $? "route-facts: the provider skills directory is unchanged after every run"
for r in plain owns-id owns-base collision; do
  [ "$(ls -A "$tmp/repos/$r/.git")" = "" ]; ok $? "route-facts: nothing was written into repos/$r/.git"
done
bad=$(cat "$tmp"/facts-*.out | sed -n '/^# calls:/,/^# exit/p' | grep -vE '^# |^(catalog --json --kind (skill|agent)|repo show --json|lessons list --json)( --config /home/u/harness.toml)?$' || true)
[ -z "$bad" ]; ok $? "route-facts: the stub is only asked the four reads${bad:+ — $bad}"
bash -n "$F"; ok $? "bash -n route-facts.sh"
for g in "$here"/golden/facts-*.txt; do
  n=$(sed -e '1d' -e '/^# calls:/,$d' "$g" | jq -s 'map(select(type == "object")) | length' 2>/dev/null)
  all=$(sed -e '1d' -e '/^# calls:/,$d' "$g" | jq -s 'length' 2>/dev/null)
  case "$(basename "$g")" in facts-usage-*) want=0 ;; *) want=1 ;; esac
  [ "$n" = "$want" ] && [ "$all" = "$want" ]; ok $? "$(basename "$g") holds $want JSON object(s)"
done
core="$here/../../../../../core/lib"
for b in hn_timeout hcfg hrepo; do
  case $b in hn_timeout) src="$core/compat.sh" ;; hcfg) src="$core/harness_config.sh" ;; hrepo) src="$core/harness_repo.sh" ;; esac
  blk() { sed -n "/^# >>> $b\$/,/^# <<< $b\$/p" "$1"; }
  [ -n "$(blk "$F")" ] && cmp -s <(blk "$F") <(blk "$src")
  ok $? "route-facts: the inlined $b block matches bundles/core/lib (run bundles/core/lib/sync_inline.py)"
done
