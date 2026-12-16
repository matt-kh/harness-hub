#!/usr/bin/env bash
# Bundle tests: this bundle's guard rows against a guard built from core + this bundle only
# (proves the sections do not depend on any other bundle), then every skill suite under
# skills/*/scripts/tests/run.sh. Exit 1 on any failure.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bdir=$(cd "$here/.." && pwd); name=$(basename "$bdir")
core=$(cd "$bdir/../core" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail=0

if [ -f "$bdir/guard.d/tests.sh" ]; then
  HARNESS_GUARD_BUNDLES=$name bash "$core/guard/build.sh" "$tmp/hooks/guard-bash.sh" || fail=1
  GUARD_BASH="$tmp/hooks/guard-bash.sh" HARNESS_TEST_ROWS=$name \
    bash "$core/guard/tests/run.sh" > "$tmp/guard.log" 2>&1 || { fail=1; grep -A1 '^FAIL' "$tmp/guard.log"; }
  echo "guard ($name rows, core + $name guard): $(tail -1 "$tmp/guard.log")"
fi
# aws.read_extra_re: the guard's canary changes and the doctor check's are one list
canary_g=$(sed -n "s/^AWS_RX_CANARY='\(.*\)'\$/\1/p" "$bdir/guard.d/27-aws.sh" | tr '|' '\n')
canary_d=$(grep -A3 '^id = "aws-read-extra-re"' "$bdir/bundle.toml" | sed -n 's/^cmd = //p' | grep -oE "'[a-z0-9-]+ [a-z0-9-]+'" | tr -d "'")
if [ -n "$canary_g" ] && [ "$canary_g" = "$canary_d" ]; then echo "canary changes: guard and doctor agree ($(printf '%s\n' "$canary_g" | wc -l | tr -d ' '))"
else fail=1; echo "FAIL canary changes differ: AWS_RX_CANARY in guard.d/27-aws.sh vs the aws-read-extra-re doctor cmd in bundle.toml — keep one list"; fi
# the redact-proven list (aws_redok): awsx redact masks every secret leaf of each listed read, proven
# from the committed leaves (tools/redact-leaves.txt), so it runs without the AWS CLI's models
python3 "$bdir/tools/redact-proof.py" --check "$bdir/guard.d/27-aws.sh" > "$tmp/proof.log" 2>&1 || { fail=1; head -40 "$tmp/proof.log"; }
echo "redact proof: $(tail -1 "$tmp/proof.log")"
# the generated lists of section 27 (aws_sensre, outfile operations, secret leaves) against the AWS CLI's models:
# only when AWSX_BOTOCORE_DATA names the models of the CLI version the lists were made from
if [ -n "${AWSX_BOTOCORE_DATA:-}" ]; then
  python3 "$bdir/tools/gen-read-lists.py" "$AWSX_BOTOCORE_DATA" --check "$bdir/guard.d/27-aws.sh" > "$tmp/gen.log" 2>&1 || { fail=1; head -40 "$tmp/gen.log"; }
  echo "generated lists: $(tail -1 "$tmp/gen.log")"
else echo "generated lists: skipped (set AWSX_BOTOCORE_DATA to the AWS CLI's botocore/data directory)"; fi
for t in "$bdir"/skills/*/scripts/tests/run.sh; do
  [ -f "$t" ] || continue
  bash "$t" > "$tmp/skill.log" 2>&1 || { fail=1; grep -E '^FAIL' "$tmp/skill.log" | head -20; }
  echo "$(basename "$(dirname "$(dirname "$(dirname "$t")")")"): $(tail -1 "$tmp/skill.log")"
done
[ $fail -eq 0 ] && echo "all $name tests passed" || echo "$name tests FAILED"
exit $fail
