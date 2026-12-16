#!/usr/bin/env bash
# Offline golden tests for awsx.py, driven entirely by aws-stub.sh (no network, no account).
# Every awsx run goes through audit_open.py, which records any file awsx opens or lists below
# $HOME/.aws; HOME is a throw-away directory holding a fake credentials file. Invariants:
#   - every argv the stub logged is on awsx's read allow-list;
#   - run_aws refuses a non-allow-listed operation and the credential `configure get` keys,
#     before any process starts;
#   - awsx never opens anything under ~/.aws, and no fake secret reaches its output.
# UPDATE=1 rewrites golden/. Exits non-zero on any failure.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
CLI="$here/../awsx.py"
GOLD="$here/golden"
AUDIT="$here/audit_open.py"
export AWSX_AWS="$here/aws-stub.sh"
unset HARNESS_AWS_PROD_RE HARNESS_AWS_DEFAULT_PROFILE AWSX_TIMEOUT AWS_PROFILE AWS_DEFAULT_PROFILE \
      AWS_REGION AWS_DEFAULT_REGION HARNESS_HOME
export HARNESS_CONFIG_JSON=/dev/null   # hermetic: never read a real build/config.json
tmp=$(mktemp -d); tmp=$(cd "$tmp" && pwd -P); trap 'rm -rf "$tmp"' EXIT
export STUB_LOG="$tmp/stub.log"; : > "$STUB_LOG"
mkdir -p "$GOLD" "$tmp/hm/.aws" "$tmp/work"
# A fake credentials file awsx must never open; its values must never reach any output.
printf '[default]\naws_access_key_id = FAKEKEYID0001NOTREAL\naws_secret_access_key = fakeSecretValue0002\n' \
  > "$tmp/hm/.aws/credentials"   # pragma: allowlist secret (fake fixture values)
chmod 600 "$tmp/hm/.aws/credentials"
SECRETS_RE='FAKEKEYID0001NOTREAL|fakeSecretValue0002|FAKE-SECRET-should-never-be-asked-0001'  # pragma: allowlist secret
# redact fixtures: every secret is FIXTURE-SECRET-NN; base64 blobs start with the base64 of
# `FIXTURE-SECRET-` or of `#!/bin/bash` (UserData), so an unmasked blob is caught too.
SECRETS_RE="$SECRETS_RE"'|FIXTURE-SECRET-|RklYVFVSRS1TRUNSRVQt|IyEvYmluL2Jhc2gK|internal-4711'
FIX="$here/fixtures/redact"
AUDIT_LOG="$tmp/aws-dir-access.log"; : > "$AUDIT_LOG"
fail=0; cases=0

norm() {
  python3 - "$1" "$here" "$tmp" <<'PY'
import re, sys
p, here, tmp = sys.argv[1:4]
t = open(p).read().replace(tmp, "SANDBOX").replace(here, "HERE")
t = re.sub(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z", "TIMESTAMP", t)
open(p, "w").write(t)
PY
}

# c <name> <expected-exit> <args...>: one awsx run under the audit hook, recorded as a golden
# with its stderr, stdout and the stub calls it made.
c() {
  local name=$1 exp=$2; shift 2
  local before; before=$(wc -l < "$STUB_LOG" | tr -d ' ')
  (cd "$tmp/work" && HOME="$tmp/hm" python3 "$AUDIT" "$AUDIT_LOG" "$CLI" "$@") \
    < "${CIN:-/dev/null}" > "$tmp/$name.out" 2> "$tmp/$name.err"
  local rc=$? g="$tmp/$name.txt"
  { echo "# exit=$rc"; echo "# stderr:"; cat "$tmp/$name.err"; echo "# stdout:"; cat "$tmp/$name.out"
    echo "# calls:"; tail -n +"$((before + 1))" "$STUB_LOG"; } > "$g"
  norm "$g"
  cases=$((cases + 1))
  [ "$rc" = "$exp" ] || { echo "FAIL $name: exit $rc, expected $exp"; cat "$tmp/$name.err"; fail=1; }
  if grep -qE "$SECRETS_RE" "$g"; then echo "FAIL $name: a fake secret reached the output"; fail=1; fi
  if [ "${UPDATE:-0}" = 1 ]; then cp "$g" "$GOLD/$name.txt"; echo "UPDATED $name"; return; fi
  if [ ! -f "$GOLD/$name.txt" ]; then echo "FAIL $name (no golden — run UPDATE=1)"; fail=1; return; fi
  if diff -u "$GOLD/$name.txt" "$g" > "$tmp/$name.diff"; then echo "PASS $name"
  else echo "FAIL $name"; head -40 "$tmp/$name.diff"; fail=1; fi
}

# ----------------------------------------------------------------------------- whoami
c whoami-dev-json           0 whoami --profile example-dev --json
c whoami-prod-md            0 whoami --profile example-prod --md
c whoami-region             0 whoami --profile example-dev --region eu-central-1 --json
c whoami-iam-denied        0 whoami --profile example-noalias --md        # no alias permission: identity still shown
c whoami-unknown-profile    0 whoami --profile example-other --md          # unknown: [PROD]
c whoami-aws-cli-default    0 whoami --md                                  # no profile at all: [PROD]
HARNESS_AWS_DEFAULT_PROFILE=example-dev-ro c whoami-configured-default 0 whoami --md
AWS_PROFILE=example-dev c whoami-aws-profile-env 0 whoami --json
HARNESS_AWS_PROD_RE='(^|-)dev($|-)' c whoami-prod-re-env 0 whoami --profile example-dev --md
HARNESS_AWS_PROD_RE='(' c whoami-prod-re-invalid 1 whoami --profile example-dev --md
# --------------------------------------------------------------------- access errors
c whoami-expired            2 whoami --profile expired --md
c whoami-missing-profile    2 whoami --profile missing --md
AWSX_AWS="$tmp/no-such-aws" c whoami-no-aws-cli 2 whoami --md
AWSX_TIMEOUT=1 c whoami-timeout 2 whoami --profile slow --md
c whoami-bad-profile-name   1 whoami --profile 'x;rm' --md
# --------------------------------------------------------------------------- profiles
c profiles-json             0 profiles --json
HARNESS_AWS_DEFAULT_PROFILE=example-dev-ro c profiles-md 0 profiles --md
HARNESS_AWS_DEFAULT_PROFILE=example-gone c profiles-default-missing 0 profiles --md

# ----------------------------------------------------------------------------- redact
# One golden per AWS secret shape (CIN = the fixture on stdin); no fixture secret may reach
# any golden (SECRETS_RE above), and redact never starts the AWS CLI (the allow-list check
# below sees only whoami/profiles calls).
r() { local name=$1 exp=$2 fx=$3; shift 3; CIN="$FIX/$fx" c "$name" "$exp" redact "$@"; }
r redact-lambda-env              0 lambda-get-function-configuration.json
r redact-ssm-securestring        0 ssm-get-parameter-securestring.json
r redact-ssm-no-type             0 ssm-get-parameter-no-type.json
r redact-ssm-by-path             0 ssm-get-parameters-by-path.json        # String/StringList stay
r redact-secretsmanager-string   0 secretsmanager-get-secret-value.json
r redact-secretsmanager-binary   0 secretsmanager-get-secret-value-binary.json
r redact-kms-plaintext           0 kms-decrypt.json
r redact-kms-key-pair            0 kms-generate-data-key-pair.json
r redact-ec2-password-data       0 ec2-get-password-data.json
r redact-cfn-parameters          0 cloudformation-describe-stacks.json
r redact-ecs-env                 0 ecs-describe-task-definition.json
r redact-apprunner-env           0 apprunner-describe-service.json
r redact-codebuild-env           0 codebuild-batch-get-projects.json
r redact-ec2-userdata            0 ec2-describe-instance-attribute-userdata.json
r redact-launch-template-userdata 0 ec2-describe-launch-template-versions.json
HARNESS_AWS_REDACT_EXTRA_RE='internal-[0-9]+' r redact-extra-re 0 extra-re.json
HARNESS_AWS_REDACT_EXTRA_RE='(' r redact-extra-re-invalid 1 extra-re.json
# fail closed: never echo anything that is not a JSON object or an array of objects
r redact-bare-string             0 bare-string.json
r redact-array-of-strings        0 array-of-strings.json
r redact-array-mixed             0 array-mixed.json
r redact-output-text             0 output-text.txt
r redact-output-yaml             0 output-yaml.txt
CIN=/dev/null c redact-empty     0 redact
# --text: the core free-text redactor (logs); the guard never accepts it as a secret gate
r redact-text-log                0 log.txt --text
# Why the guard refuses --text as a gate: on `--output text` the free-text redactor has no key
# to go by, so a SecureString value passes. Asserted (not a golden) so the reason stays proven.
cases=$((cases + 1))
python3 "$CLI" redact --text < "$FIX/output-text.txt" > "$tmp/text-gap.out" 2>&1
if grep -q 'FIXTURE-SECRET-26' "$tmp/text-gap.out"; then echo "PASS redact-text-is-not-a-gate"
else echo "FAIL redact-text-is-not-a-gate: --text now masks text output; revisit references/secrets.md"; fail=1; fi

# ----------------------------------------------------- invariant: allow-listed argv only
cases=$((cases + 1))
calls='^aws (sts get-caller-identity|iam list-account-aliases)( --profile [A-Za-z0-9_.@+=,-]+)?( --region [a-z0-9-]+)? --no-cli-pager --output json$'
calls="$calls"'|^aws configure list-profiles --no-cli-pager$'
calls="$calls"'|^aws configure get (region|output|sso_start_url|sso_account_id|sso_role_name|role_arn|source_profile)( --profile [A-Za-z0-9_.@+=,-]+)? --no-cli-pager$'
bad=$(grep -vE "$calls" "$STUB_LOG")
if [ -n "$bad" ] || [ ! -s "$STUB_LOG" ]; then
  echo "FAIL allow-list: a call off the allow-list (or no call at all):"; echo "$bad"; fail=1
else echo "PASS allow-list ($(wc -l < "$STUB_LOG" | tr -d ' ') calls)"; fi

# ----------------------------------------------------- invariant: run_aws refuses
: > "$tmp/refuse.log"
STUB_LOG="$tmp/refuse.log" HOME="$tmp/hm" python3 - "$CLI" > "$tmp/refuse.out" 2>&1 <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("awsx", sys.argv[1])
awsx = importlib.util.module_from_spec(spec)
spec.loader.exec_module(awsx)
refuse = [
    ["configure", "get", "aws_secret_access_key"],
    ["configure", "get", "aws_access_key_id"],
    ["configure", "get", "aws_session_token"],
    ["configure", "get", "aws_secret_access_key", "--profile", "example-dev"],
    ["configure", "get", "profile.example-dev.aws_secret_access_key"],
    ["configure", "export-credentials"],
    ["configure", "set", "region", "eu-west-1"],
    ["configure", "list"],
    ["sts", "get-session-token"],
    ["sts", "assume-role", "--role-arn", "x"],
    ["s3", "rm", "s3://example-bucket/key"],
    ["ec2", "terminate-instances", "--instance-ids", "i-0123456789abcdef0"],
    ["secretsmanager", "get-secret-value", "--secret-id", "x"],
    ["sts", "get-caller-identity", "--query", "Account"],
    ["sts", "get-caller-identity", "--output", "text"],
    ["sts", "get-caller-identity", "--debug"],
    ["sts", "get-caller-identity", "--endpoint-url", "https://example.com"],
    ["sts", "get-caller-identity", "--profile", "x;rm -rf /"],
    ["sts", "get-caller-identity", "--profile"],
    ["sts"],
    [],
]
bad = 0
for argv in refuse:
    try:
        awsx.run_aws(argv)
    except awsx.Refused as e:
        print("refused %r: %s" % (argv, e))
        continue
    except Exception as e:  # any other outcome is a failure
        print("NOT REFUSED (other error) %r: %r" % (argv, e)); bad = 1; continue
    print("NOT REFUSED %r" % argv); bad = 1
sys.exit(bad)
PY
rc=$?
cases=$((cases + 1))
if [ "$rc" = 0 ] && [ ! -s "$tmp/refuse.log" ]; then echo "PASS run_aws-refuses ($(grep -c '^refused' "$tmp/refuse.out") argv, no process started)"
else echo "FAIL run_aws-refuses (exit $rc; stub calls: $(wc -l < "$tmp/refuse.log" | tr -d ' '))"; grep -v '^refused' "$tmp/refuse.out"; cat "$tmp/refuse.log"; fail=1; fi
if grep -qE "$SECRETS_RE" "$tmp/refuse.out"; then echo "FAIL run_aws-refuses: a fake secret reached the output"; fail=1; fi

# ----------------------------------------------------- invariant: ~/.aws never opened
cases=$((cases + 1))
if [ -s "$AUDIT_LOG" ]; then echo "FAIL aws-dir-untouched: awsx opened or listed files below ~/.aws:"; cat "$AUDIT_LOG"; fail=1
else echo "PASS aws-dir-untouched (audit hook saw no access below ~/.aws)"; fi
# The audit hook itself works: a direct open below ~/.aws is recorded.
: > "$tmp/audit-self.log"
printf 'import os\nopen(os.path.expanduser("~/.aws/credentials")).close()\n' > "$tmp/opener.py"
HOME="$tmp/hm" python3 "$AUDIT" "$tmp/audit-self.log" "$tmp/opener.py" 2>/dev/null
cases=$((cases + 1))
if grep -q '^open .*/credentials$' "$tmp/audit-self.log"; then echo "PASS audit-hook-self-test"
else echo "FAIL audit-hook-self-test: the hook did not record a direct open"; fail=1; fi

# ---------------------------------------------------------------------------- usage
python3 "$CLI" > "$tmp/usage.out" 2>&1; rc=$?
cases=$((cases + 1))
if [ "$rc" = 1 ] && grep -q 'whoami' "$tmp/usage.out"; then echo "PASS usage"; else echo "FAIL usage (exit $rc)"; fail=1; fi
python3 "$CLI" -h > /dev/null 2>&1; rc=$?
cases=$((cases + 1))
if [ "$rc" = 0 ]; then echo "PASS help"; else echo "FAIL help (exit $rc)"; fail=1; fi

echo "----"
[ $fail -eq 0 ] && echo "awsx: $cases cases passed" || echo "awsx: FAILED ($cases cases)"
exit $fail
