#!/usr/bin/env bash
# Stub route-facts.sh that fails: copied into an installed-layout sandbox as
# route-task/scripts/route-facts.sh to prove strategy-facts.sh falls back to `harness catalog`.
printf 'route-facts-bad\n' >> "${STUB_LOG:-/dev/null}"
echo "not json"
exit 3
