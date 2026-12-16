#!/usr/bin/env bash
# Fake `aws` for the awsx tests: canned JSON, no network, no account, never reads any AWS
# config file. Every invocation is appended to $STUB_LOG as `aws <args>` so run.sh can
# assert that each call is on awsx's allow-list.
#
#   --profile expired   -> SSO token expired (exit 255)
#   --profile missing   -> config profile could not be found (exit 255)
#   --profile slow      -> sleeps past AWSX_TIMEOUT
#   --profile example-noalias -> iam list-account-aliases AccessDenied (exit 254)
#   configure get <credential key> -> prints a fake secret, so a broken allow-list shows up
#   anything else       -> "stub: no fixture for: <args>", exit 1
set -u
[ -n "${STUB_LOG:-}" ] && printf 'aws %s\n' "$*" >> "$STUB_LOG"

profile=""; prev=""
for a in "$@"; do
  [ "$prev" = "--profile" ] && profile=$a
  prev=$a
done

case "$profile" in
  expired)
    echo "Error when retrieving token from sso: Token has expired and refresh failed" >&2
    exit 255 ;;
  missing)
    echo "" >&2
    echo "The config profile (missing) could not be found" >&2
    exit 255 ;;
  slow)
    exec sleep 5 ;;
esac

# configure get KEY [--profile P]: per-profile settings; unset keys exit 1 with no output.
if [ "${1:-}" = configure ] && [ "${2:-}" = get ]; then
  key=${3:-}
  case "$key" in
    aws_secret_access_key|aws_access_key_id|aws_session_token)
      echo "FAKE-SECRET-should-never-be-asked-0001"; exit 0 ;;  # pragma: allowlist secret (fake)
  esac
  case "${profile:-default}:$key" in
    example-dev:region|example-dev-ro:region|default:region) echo "eu-west-1" ;;
    example-prod:region) echo "us-east-1" ;;
    example-dev:output|example-prod:output) echo "json" ;;
    example-dev:sso_start_url|example-prod:sso_start_url|example-dev-ro:sso_start_url)
      echo "https://example.awsapps.com/start" ;;
    example-dev:sso_account_id|example-dev-ro:sso_account_id) echo "123456789012" ;;
    example-prod:sso_account_id) echo "111122223333" ;;
    example-dev:sso_role_name|example-prod:sso_role_name) echo "AdministratorAccess" ;;
    example-dev-ro:sso_role_name) echo "ReadOnlyAccess" ;;
    example-assume:role_arn) echo "arn:aws:iam::123456789012:role/example-reader" ;;
    example-assume:source_profile) echo "example-dev-ro" ;;
    *) exit 1 ;;
  esac
  exit 0
fi

case "${1:-} ${2:-}" in
  "--version "*)
    echo "aws-cli/2.17.0 Python/3.11.9 Linux/6.0 exe/x86_64" ;;
  "configure list-profiles")
    printf 'example-dev\nexample-dev-ro\nexample-prod\nexample-assume\n' ;;
  "sts get-caller-identity")
    case "$profile" in
      example-prod) acct=111122223333 ;;
      *) acct=123456789012 ;;
    esac
    cat <<JSON
{
    "UserId": "AROAEXAMPLEID0000001:dev@example.com",
    "Account": "$acct",
    "Arn": "arn:aws:sts::$acct:assumed-role/ExampleRole/dev@example.com"
}
JSON
    ;;
  "iam list-account-aliases")
    case "$profile" in
      example-noalias)
        echo "An error occurred (AccessDenied) when calling the ListAccountAliases operation: not authorized" >&2
        exit 254 ;;
      example-prod) echo '{"AccountAliases": ["example-prod"]}' ;;
      *) echo '{"AccountAliases": ["example-dev"]}' ;;
    esac ;;
  *)
    echo "stub: no fixture for: $*" >&2
    exit 1 ;;
esac
exit 0
