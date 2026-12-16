# shellcheck shell=bash
# shellcheck disable=SC2154  # here and ok come from run.sh, which sources this file
# Bridge rows (sourced by run.sh): the hand-written render fixture fixtures/render/facts.json has
# the same top-level keys as the facts strategy-facts.sh really prints (golden/facts-plain.txt),
# so a key the facts script adds or drops cannot go unnoticed by the render cases.

# golden_body NAME: the JSON stdout of a facts golden (between `# exit N` and `# calls:`)
golden_body() { sed -e '1d' -e '/^# calls:$/,$d' "$here/golden/$1.txt"; }
want=$(golden_body facts-plain | jq -c 'keys' 2>/dev/null)
have=$(jq -c 'keys' "$here/fixtures/render/facts.json" 2>/dev/null)
if [ -n "$want" ] && [ "$have" = "$want" ]; then r=0; else r=1; fi
[ $r = 0 ] || echo "  render fixture keys $have, facts script keys $want"
ok $r "bridge: fixtures/render/facts.json has the top-level keys of golden/facts-plain.txt"
want=$(golden_body facts-plain | jq -c '[.schema, .version, (.config | keys)]' 2>/dev/null)
have=$(jq -c '[.schema, .version, (.config | keys)]' "$here/fixtures/render/facts.json" 2>/dev/null)
if [ -n "$want" ] && [ "$have" = "$want" ]; then r=0; else r=1; fi
ok $r "bridge: the render fixture's schema, version and config keys match the facts script's"
