#!/usr/bin/env bash
# shellcheck disable=SC2319  # `[ test ]; ok $? DESC` deliberately reads the status of the test before it
# Golden tests for the map-strategy scripts. This runner sets up a hermetic sandbox (LC_ALL=C, an
# empty HOME, HARNESS_HOME=stub-hub, HARNESS_CONFIG_JSON=fixtures/config.json) and sources every
# cases-*.sh beside it; each case file uses the helpers below. Goldens are golden/<name>.txt:
# `# exit N`, stdout with the sandbox as TMP and this directory as HERE, `# calls:` and the stub
# log. UPDATE=1 rewrites the goldens (review the diff); KEEP=1 keeps the sandbox.
set -uo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC2034  # S and SYSPATH are used by the sourced cases-*.sh
S="$here/.."
tmp=$(mktemp -d); tmp=$(cd "$tmp" && pwd -P)   # real path: /private/var/… on macOS
[ "${KEEP:-0}" = 1 ] && echo "sandbox: $tmp" || trap 'rm -rf "$tmp"' EXIT
fail=0; cases=0
ok() { cases=$((cases + 1)); if [ "$1" = 0 ]; then echo "PASS $2"; else echo "FAIL $2"; fail=1; fi; }
export HOME="$tmp/home" HARNESS_HOME="$here/stub-hub" HARNESS_CONFIG_JSON="$here/fixtures/config.json"
mkdir -p "$HOME"
# shellcheck disable=SC2034
SYSPATH=$PATH

# golden NAME DIR CMD [ARGS...]: run CMD in DIR (env prefixes select the stub's answers) and
# compare `# exit`, stdout and the stub log with golden/NAME.txt
golden() {
  local name=$1 dir=$2; shift 2
  cases=$((cases + 1))
  : > "$tmp/stub.log"
  (cd "$dir" && STUB_LOG="$tmp/stub.log" "$@") > "$tmp/$name.raw" 2> "$tmp/$name.err"
  local rc=$?
  { printf '# exit %s\n' "$rc"; sed -e "s#$tmp#TMP#g" -e "s#$here#HERE#g" "$tmp/$name.raw"
    printf '# calls:\n'; sed -e "s#$tmp#TMP#g" "$tmp/stub.log"; } > "$tmp/$name.out"
  if [ "${UPDATE:-0}" = 1 ]; then cp "$tmp/$name.out" "$here/golden/$name.txt"; echo "UPDATED $name"; return; fi
  if diff -u "$here/golden/$name.txt" "$tmp/$name.out" > "$tmp/$name.diff"; then echo "PASS $name"
  else echo "FAIL $name"; cat "$tmp/$name.diff"; fail=1; fi
}
# hn_sha256 (sha256sum -> shasum -> python3) from the core portability helpers
. "$here/../../../../../core/lib/compat.sh"
# tree_sum DIR: one line per entry (type, path, content sha256) to prove a tree is unchanged
tree_sum() { (cd "$1" && find . | sort | while IFS= read -r p; do
  if [ -L "$p" ]; then printf 'l %s\n' "$p"; elif [ -f "$p" ]; then printf 'f %s %s\n' "$p" "$(hn_sha256 "$p")"; else printf 'd %s\n' "$p"; fi
done); }

for c in "$here"/cases-*.sh; do
  [ -f "$c" ] || continue
  # shellcheck source=/dev/null
  . "$c"
done

[ $fail -eq 0 ] && echo "map-strategy scripts: $cases case(s) passed" || echo "map-strategy scripts: FAILED"
exit $fail
