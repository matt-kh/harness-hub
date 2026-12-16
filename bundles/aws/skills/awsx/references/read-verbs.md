# AWS reads and changes: how the guard tells them apart

The list the `aws` bundle's guard section (`guard.d/27-aws.sh`) quotes for its change rule.
Every raw `aws` call in a command is a **read** or a **change**. Reads pass, production
included. A change is the human's: exactly one per command, which the user approves. The
credential and secret lists in `references/secrets.md` are checked first and win.

**Verify against `aws <svc> help`** (and `aws <svc> <op> help`) when an operation surprises
you. The AWS CLI adds operations with every release; an operation that is not a read by the
rules below is a change, so a new read asks until this list learns it. Report it as a gap.

## Reads

### By operation prefix

An operation is a read when its name is one of these words, or starts with one of them
followed by `-`:

| prefix | examples |
|---|---|
| `describe` | `ec2 describe-instances`, `rds describe-db-instances` |
| `list` | `iam list-roles`, `s3api list-objects-v2`, `configure list`, `configure list-profiles`, `history list` |
| `get` | `sts get-caller-identity`, `iam get-role`, `configure get region` |
| `head` | `s3api head-object` |
| `lookup` | `cloudtrail lookup-events` |
| `search` | `resource-groups search-resources` |
| `batch-get` | `dynamodb batch-get-item`, `codebuild batch-get-builds` |
| `scan`, `query` | `dynamodb scan`, `dynamodb query`, `timestream-query query` |
| `filter` | `logs filter-log-events` |
| `select` | `s3api select-object-content` |
| `validate`, `estimate` | `cloudformation validate-template`, `cloudformation estimate-template-cost` |
| `simulate` | `iam simulate-principal-policy` |
| `preview` | preview operations that report a planned result |
| `wait` | `ec2 wait instance-running` (polls a describe call) |
| `help` | `aws ec2 help` |

**Read-named, but changes.** The service models (AWS CLI 2.24 botocore `service-2.json`
documentation) show four operations whose prefix says read but which send, create or start
something; they ask like any change:

| operation | what the model documents |
|---|---|
| `cognito-idp get-user-attribute-verification-code` | sends a verification code to the user's email or phone (SMS is billed) |
| `cognito-identity get-id` | generates (or retrieves) an identity id, creating the identity and linking logins |
| `iot describe-endpoint` | "the first time" it is called for a type, it creates the endpoint |
| `sagemaker get-scaling-configuration-recommendation` | starts a recommendation job for the endpoint |

Four more print a bearer URL and are in list (a) of `references/secrets.md` instead (denied):
`quicksight get-dashboard-embed-url`, `quicksight get-session-embed-url` (and the
`generate-embed-url-for-registered-user|anonymous-user` operations) and `emr-serverless
get-dashboard-for-job-run` (which also creates the URL).

**Not reads, on purpose:** `test-`, `check-` and `detect-`. Their names sound like reads but
several act: `elasticache test-failover` forces a failover, `apigateway test-invoke-method`
calls the backend, `iot test-invoke-authorizer` runs the authorizer,
`cloudformation detect-stack-drift` starts a drift-detection job, and `rekognition detect-*`
is a billed inference. They ask like any change.

### Explicit reads

| command | why it is a read |
|---|---|
| `aws`, `aws --version`, `aws SVC` (no operation) | usage only, no API call; `aws configure` alone is the setup wizard and asks |
| `aws help`, `aws SVC help`, `aws SVC OP help` (`help` the last word, right after the operation) | prints help, runs nothing |
| `s3 ls` | lists buckets or keys |
| `s3 cp` / `s3 sync` **from S3 to a local path or `-`** | a download: the source is the first positional argument and starts with `s3://`, and no other argument names `s3://`. `sync --delete` then deletes local files only |
| `logs tail` (without `--follow`, which asks) | reads log events |
| `logs start-query` | starts a CloudWatch Logs Insights query; it changes no resource (it is billed per GB scanned) |
| `kms decrypt`, `kms generate-random` | no state change; they print secrets, so the secret gate of `references/secrets.md` decides first |
| any `ec2` operation with `--dry-run` (or an abbreviation down to `--dry`) and no `--no-dry-run` | EC2 checks the permissions and stops before acting (`DryRunOperation`) |
| `s3 cp|mv|rm|sync` with `--dryrun` (or down to `--dry`) | prints what would happen, changes nothing |
| any operation with `--generate-cli-skeleton` (with or without `input`, `output`, `yaml-input`) | prints a JSON skeleton without sending a request |

A `$VAR`, `$( )` or backtick argument, or `--cli-input-json|yaml`, voids the `--dry-run`,
`--dryrun`, `--generate-cli-skeleton` and S3-download readings: the hidden value could be
`--no-dry-run` or an `s3://` destination. The command then asks. One exception: an S3
download stays a read when every `$`-word is a double-quoted word starting with `s3://` (the
source) and the destination is a literal local path or `-`: `aws s3 cp "s3://$B/x" ./x` and
`aws s3 sync "s3://$B" ./d` read; `aws s3 cp s3://$B/x ./x` (unquoted) and
`aws s3 cp "s3://$B/x" "$D"` ask.

The S3-download reading skips the values of the options it knows take one (`--acl`,
`--exclude`, `--include`, `--storage-class`, `--sse*`, `--content-*`, `--metadata`, the global
`--profile`, `--region`, `--output`, …). An option it does not know, or an abbreviation of one,
makes it fail closed: `aws s3 cp --excl '*.tmp' s3://b/p ./p --recursive` asks.

### Billed reads

Reads are free to run, not free of charge. Keep them narrow (`--max-items`, a time window):

- `ce get-cost-and-usage` and the other Cost Explorer (`ce`) reads cost about USD 0.01 per
  request each; they pass like any read, so batch the question into one call.
- `logs start-query`, `logs filter-log-events` and `s3api select-object-content` are billed by
  the data they scan.
- `dynamodb scan` consumes read capacity on the whole table.
- `athena start-query-execution` is **a change** (it writes results to S3 and is billed by the
  data scanned): it asks.

### Asks that look like reads

These change nothing you would notice, but they are not reads by the rules above and ask; run
them only with the user's approval, or use the read named instead:

- `sts decode-authorization-message`: decodes a denied request's message (it can reveal
  policy details); a change by name, so it asks.
- `rds download-db-log-file-portion`: reads a log file, but its prefix is `download`; it asks.
  `rds describe-db-log-files` lists them.
- `logs stop-query`: stops a running Insights query (a change to the query, not a resource).
- `dynamodb execute-statement`: PartiQL that may be a `SELECT` or an `UPDATE`; the guard
  cannot tell, so it asks. Use `dynamodb query` or `scan` for reads.

## Changes

Everything that is not a read, including:

- unknown operations, and operations whose name the guard cannot read (`aws $SVC …`,
  `aws ec2 "$(…)"`, a brace word, `xargs aws ec2` with the operation from stdin);
- `s3 cp|mv|rm|sync` towards S3 (an upload or a copy between buckets), every `s3 mv`,
  `s3 mb|rb|website`;
- `cloudformation deploy|package`, `lambda invoke`, `ssm send-command|start-session`,
  `sqs receive-message` (it hides the messages it returns), `logs stop-query`, every
  `start-*`, `stop-*`, `tag-*`, `put-*`, `create-*`, `update-*`, `delete-*`, `execute-*`,
  `batch-*` other than `batch-get-*`;
- outside the AWS CLI, deployment tools (also through `npx`, `pnpm`, `yarn`, `bunx`,
  `npm exec`, `uvx`, `pipx`): `cdk|aws-cdk deploy|destroy|bootstrap|watch|import|rollback|gc`,
  `sam deploy|delete|sync`, `copilot deploy|delete`, `eb deploy|terminate|create`,
  `serverless|sls deploy|remove`, `cdktf deploy|destroy`, `chalice deploy|delete`,
  `amplify push|publish|delete`, and `awscurl` with a method other than GET, HEAD or OPTIONS
  (or with data). Their reason carries the tool's `--profile` and `--region`, and `[bulk:
  --all]`. Their previews read: `cdk diff|synth`, `sam build|validate`, `serverless package`.
  `curl --aws-sigv4` asks too, since the guard cannot tell a signed read from a signed change.

Commands the guard reads only in part count as changes too:

- **an unknown command word in front of aws** (`aws-vault exec P --`, `op run --`,
  `doppler run --`, `envchain NS`, `noglob`, `=aws`): the first unquoted `aws` word among its
  arguments is read as the call; reads under them still pass.
- **a shell reading code from a pipe** that decodes or rewrites it (`sed … | sh`,
  `base64 -d | sh`, `tr`, `xxd -r`, `gzip -d`, `printf` with escapes or `%`) or whose upstream
  names `aws` (`aws s3 cp s3://b/x - | sh`): one change per `aws` word upstream, at least one.
  A literal `echo '…' | sh` is read as code instead; `yes … | sh` is a loop. A download piped
  into a shell (`curl … | sh`) is the shell-hygiene rule's, and `cat file | sh` is a script
  file (not seen).
- **inside an interpreter, `ssh` or `docker`** (`python3 -c`, `node -e`, `ssh host aws …`,
  `docker run amazon/aws-cli …`): each bare `aws` word or `aws-cli` image whose next two
  words are not a read is a change (inside `ssh` or `docker` the profile is `unknown`);
  otherwise an AWS SDK name (`boto3`, `botocore`, `@aws-sdk/`, `aws-sdk`, `Aws::`) counts as
  one change, unless a package manager installs it (`uv add boto3`). A loop construct in the
  same text (`for`, `while`, `map(`, `forEach`, `range(`, `xargs`) makes it a loop.
- **a bare `aws` word among an aws call's arguments** (`aws s3 ls aws s3 rb …`) adds one
  change the guard cannot read.
- **a `$`-command word** (`c=aws; $c s3 rb s3://b`, `$AWS …`), odd quoting or more than 64
  nested items: each counts as one change when the command names `aws` (as a whole word:
  `~/dev/aws-infra` does not, `${A:-aws}` does) more often than the readable calls explain.

**Not seen** (review these by hand; the credential backstop of `references/secrets.md` still
applies, and IAM, a `ReadOnlyAccess` default profile, is what limits them): script files
(`bash deploy.sh`, `python3 tool.py`), `make`, `npm run` and `just` targets, `curl -K` config
files, and what SDK code does beyond its name.

## The one-change rule

- **Exactly one change** in a command asks on the main thread. The reason names it:
  `aws s3 rb profile=example-prod region=eu-west-1 [PROD] [bulk: --force] — a human approves
  every AWS change; …`. A subagent is denied: it hands the exact command back to the main
  thread.
- **Two or more changes** in one command (deployment tools and `curl --aws-sigv4` count), or
  one inside a loop (`for` / `while` / `until` / `select` / zsh `repeat`, their `{ }` bodies
  too, `xargs`, `parallel`, `rush`, `xe`, `sem`, `watch`, `find -exec`, `fd -x|-X`, a
  `DEBUG` / `ERR` / `RETURN` trap, `yes` into a shell), or one in a command that defines a
  shell function or alias (`f() {`, `function f`, `alias [-g|-s] x=`, also inside quoted
  `eval` text), are **denied**: run them one at a time, each as its own command the user
  approves. Reads may loop.
- **Profile**: `--profile` on the call, else `AWS_PROFILE=` on the same clause (or on the
  clause whose `sh -c`, `eval` or heredoc holds the call), else an `export AWS_PROFILE=` in
  the command (a plain `AWS_PROFILE=x;` only when the environment already exports it), else
  the hook's environment, shown as `profile=NAME (hook env)` (the environment the guard runs
  in, which may differ from the shell that runs the command), else `unknown`. Without
  `--profile` it is `unknown` too when the command otherwise mentions `AWS_PROFILE`, sets
  `AWS_CONFIG_FILE`, `AWS_SHARED_CREDENTIALS_FILE`, `AWS_ACCESS_KEY_ID` or
  `AWS_SESSION_TOKEN`, exports with `declare|typeset -x` or `set -a`, sources a file, `read`s
  `AWS_PROFILE` or appends to it. **Region** likewise with `AWS_REGION` /
  `AWS_DEFAULT_REGION`. `unset` or `env -i` in the command drops the environment's values.
- **[PROD]** when the profile matches `aws.prod_re` (`HARNESS_AWS_PROD_RE`, case-insensitive),
  when it is `unknown` (shown as `profile=unknown (treat as production)`), or when the regex
  does not compile.
- **[bulk: …]** lists what widens the blast radius: `--recursive`, `s3 sync` and its
  `--delete`, `s3 rb --force`, a `batch-*` write (never `batch-get-*`, a read),
  `--cli-input-json|yaml`, `--include`/`--exclude` filters on a recursive copy or sync, and a
  deployment tool's `--all`.
- `awsx redact` never lifts a change, and there is no allow-list escape: an approved change
  is approved once, by the human, for that command.
