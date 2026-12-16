---
name: awsx
description: >-
  Read-only AWS client via the `awsx` CLI and explicit-profile AWS CLI reads. Use when the user
  mentions AWS, an AWS account or profile, an ARN, EC2, S3, IAM, Lambda, ECS, RDS, CloudWatch,
  CloudFormation, SSO login, or asks which AWS account or role they are using. Never changes
  AWS, never prints a credential, never reads ~/.aws.
model: {{ core.model_policy.execute }}
---

# AWS (read-only client)

Generic client for the AWS accounts your AWS CLI profiles reach.

**Step 0 — repository-level harness (principle 8).** This is a user-level skill. Read the
repository's declaration first:

```bash
harness repo owns aws/skills/awsx   # rc 0 = owned (prints why) → stop; rc 1 = carry on
```

If it is owned (by id or by its domain `infrastructure`), or the repository ships its own skill for
the same workflow, this skill yields: say so in one line, name the repository-level skill or
convention, and stop — nothing below runs and nothing is merged. If the repository owns the
*workflow* but not the client, stay available as the plain client underneath it. Never edit
the repository's harness to fit this skill. `harness repo` explains everything the
repository declares and any `.claude/skills|agents` name collisions.

## Tooling

- **`awsx` CLI** (this skill's `scripts/awsx.py`, on PATH). Every AWS CLI call it makes goes
  through one allow-listed, read-only, time-bounded chokepoint; it never opens a file under
  `~/.aws` and refuses to ask the AWS CLI for a credential.
- **The AWS CLI v2** for other reads, always with an explicit `--profile` and `--region`.

```bash
# hook: allow
awsx whoami [--profile P] [--region R] [--json|--md]   # ALWAYS first: account, ARN, alias, region, [PROD]
awsx profiles [--json|--md]                            # configured profiles, SSO/role settings, default and [PROD]
awsx redact [--text] < input                           # stdin -> stdout: AWS JSON with secret values masked
```

## Contract & rules

- **`awsx whoami` first**, with the profile you are about to use. Quote the profile and the
  account in every answer.
- **Banner** on stderr: `profile=<p> account=<id> [PROD]`. A profile is `[PROD]` when its name
  matches `aws.prod_re`, or when it is empty or unknown (not in `aws configure list-profiles`)
  and is not `aws.default_profile`. On `[PROD]` reads stay free, but every remediation is a
  **suggestion for the human**, with its blast radius.
- **Explicit profile and region.** Pass `--profile P --region R` on every AWS CLI read; never
  rely on, or change, the shell's `AWS_PROFILE` or the CLI's default profile.
- **Reads only.** Describe, list and get calls. A command made only of plain `aws` reads,
  `awsx` and stdin filters (`jq`, `head`, `tail`, `grep`, `sort`, `uniq`, `wc`, `cut`, `tr`,
  `column`) runs without a prompt; write reads that way (`aws … --profile P --region R | jq …`,
  no `sudo`, path, `$VAR`, `$( )`, redirection but `2>/dev/null`, or other command in the same
  line). `references/read-verbs.md` ("The read fast path") lists the exclusions. Any change (create, update, delete, put,
  start, stop, invoke, deploy) is the human's: write it as **one** command with its profile,
  region and blast radius and hand it over. `references/read-verbs.md` lists what the guard
  counts as a read; everything else asks (one change per command), and a subagent is denied.
  Check a change without making it with `--dry-run` (EC2), `--dryrun` (`aws s3`) or
  `--generate-cli-skeleton`. Read with the plain `aws` CLI: an `aws` call or SDK use
  (`boto3`) inside `python3 -c`, `ssh`, `docker` or code piped into `sh` counts as a change.
- **Never a credential.** Never print or read access keys, session tokens or SSO tokens, never
  open files under `~/.aws`, and never `configure get` a key. `awsx profiles` shows only the
  non-secret settings.
- **Exit codes**: `0` ok · `1` usage error (or a bad `aws.prod_re` / `aws.redact_extra_re`) · `2` access error (AWS CLI
  missing, not logged in, SSO session expired, unknown profile, timeout) · `3` refused by
  awsx's allow-list. On exit 2 name the profile and the error line, and point the user at the
  manual step it names (`aws-cli-install`, `aws-sso-login`); never log in for them.

## Secret values: `awsx redact`

Some reads print secret values: Secrets Manager and SSM SecureString values, KMS plaintext,
EC2 password data, and the environment variables, template parameters and user data that
Lambda, ECS, App Runner, CodeBuild, CloudFormation and EC2 describe calls carry. Read them
only through the pipe, with JSON output and no `--query`:

```bash
aws ssm get-parameter --name /app/db/url --with-decryption --profile P --region R --output json | awsx redact
aws lambda get-function-configuration --function-name api --profile P --region R | awsx redact
```

- **JSON only.** `awsx redact` keeps every key and the structure and masks the values: the
  core redactor (secret-looking key names, token shapes, `aws.redact_extra_re`) plus the AWS
  shapes listed in `references/secrets.md`. Text becomes `***REDACTED***`, base64 blobs
  (`SecretBinary`, `Plaintext`, `PasswordData`, `UserData`) become `<N bytes>`.
- **It fails closed.** Anything that is not a JSON object, or an array of objects, prints one
  line, `<N bytes redacted: awsx redact needs JSON — rerun with --output json and without
  --query>`, and exits 0. That is why `--query` and `--output text|table|yaml` are refused:
  they drop or rename the keys the redactor masks by, so it could not tell a secret from a
  name. Narrow the redacted JSON with `jq` *after* the pipe instead.
- **`--text` is for logs only** (`key=value`, access key ids, JWTs, PEM keys, URL
  credentials). It cannot see a secret without a key, so the guard never accepts
  `awsx redact --text` as the pipe that makes a secret read safe.
- A missing SSM `Type` masks the `Value` (fail safe); `String` and `StringList` values stay.
- Credential-printing commands (`configure export-credentials`, `sts get-session-token`,
  `ecr get-login-password`, …) are never run, piped or not; the full list, and the
  secret-minting changes the human runs in their own terminal, is `references/secrets.md`.

## Procedure

**Step 1 — Orient.**

```bash
# hook: allow
awsx profiles --md
awsx whoami --profile example-dev --md
```

**Step 2 — Read.** Narrow AWS CLI reads with the profile and region from Step 1, `--output
json` and `--max-items`, and keep only the fields you need (`jq`):

```bash
# hook: allow
aws ec2 describe-instances --profile example-dev --region eu-west-1 --output json --max-items 50 | jq -r '.Reservations[].Instances[] | [.InstanceId, .State.Name] | @tsv'
```

**Step 3 — Report.** Profile, account (and `[PROD]`) · what you found, with the command and the
field that proves it · **changes for the human**, one command each, with its blast radius.

## Deliberately not implemented

Not gaps — decisions. Tell the user what to run instead.

- **Any AWS change** through awsx.
- **Logging in** (`aws sso login`) or editing profiles (`aws configure`): the human runs them.
- **Printing a credential** in any form, and **unredacted secret values**.
