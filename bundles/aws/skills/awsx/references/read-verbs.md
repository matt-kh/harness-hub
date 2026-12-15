# AWS reads and changes: how the guard tells them apart

The list the `aws` bundle's guard section (`guard.d/27-aws.sh`) quotes for its change rule.
Every raw `aws` call in a command is a **read** or a **change**. Reads pass, production
included, and a command made only of plain reads runs without a prompt (see "The read fast
path" below). A change is the human's: exactly one per command, which the user approves. The
credential and secret lists in `references/secrets.md` are checked first and win.

**Verify against `aws <svc> help`** (and `aws <svc> <op> help`) when an operation surprises
you. The AWS CLI adds operations with every release; an operation that is not a read by the
rules below is a change, so a new read asks until this list learns it. Report it as a gap.

**Your own additions: `aws.read_extra_re`.** A POSIX ERE (`grep -E`) in `local/harness.toml`
(rendered to the guard's `guard.env` as `HARNESS_AWS_READ_EXTRA_RE`), matched against the whole
`SERVICE OPERATION` of each call, e.g. `sts decode-authorization-message|route53
test-dns-answer`. A match makes an operation that would be a change a read: it passes and may
take the fast path, in a subagent too (reads are allowed there). It widens reads only. It never
lifts the credential and secret-minting denies, the secret-value and env-carrying gates of
`references/secrets.md`, `configure set|import|add-model`, `eks update-kubeconfig`, the
`sso login` / `configure sso` asks or the four read-named operations that act (below), and it
is no deployment tool or `curl --aws-sigv4`. Three more limits keep it narrow:

- **Set only in your harness config** (rendered to the guard's own `guard.env`, the default path
  beside the guard); environment and repository values are ignored: a
  `HARNESS_AWS_READ_EXTRA_RE` in the hook's environment (which a repository's
  `.claude/settings.json` `env` can set) or in a `.harness.toml` `[overrides]` changes nothing,
  and neither does a `guard.env` that `HARNESS_GUARD_ENV` relocates (that variable comes from
  the same environment).
- **Too broad is ignored whole**: a regex that matches any of the canary changes `ec2
  terminate-instances`, `ec2 run-instances`, `iam delete-user`, `iam create-access-key`, `iam
  attach-role-policy`, `s3 rb`, `s3 rm`, `s3 cp`, `s3api put-object`, `s3api delete-bucket`,
  `lambda invoke`, `lambda update-function-code`, `cloudformation delete-stack`, `rds
  delete-db-instance`, `dynamodb delete-table`, `kms schedule-key-deletion`, `secretsmanager
  put-secret-value`, `ssm send-command`, `ecs update-service`, `eks delete-cluster`, `route53
  change-resource-record-sets`, `sts assume-role` or `organizations leave-organization` (`.*`,
  `ec2 .*`, `[a-z-]+ [a-z-]+`) widens nothing: the guard fails closed and the doctor check
  `aws-read-extra-re` reports it.
- **Never a changing verb**: an operation whose name starts with `create`, `delete`, `put`,
  `update`, `modify`, `terminate`, `stop`, `start`, `reboot`, `run`, `invoke`, `attach`,
  `detach`, `tag`, `untag`, `remove`, `add`, `set`, `reset`, `restore`, `revoke`, `authorize`,
  `associate`, `disassociate`, `enable`, `disable`, `cancel`, `register`, `deregister`,
  `import`, `export`, `copy`, `send`, `publish`, `rotate`, `replace` or `apply` (each as the
  whole first word of the name), or is `rb`, `rm`, `mv`, `cp`, `sync` or `mb`, stays a change
  even when the regex matches it.

An invalid regex is ignored too (doctor check `aws-read-extra-re`). List exact operations.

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
  request each; they pass like any read, the fast path included (the cost per call is fixed
  and small), so batch the question into one call.
- `logs start-query`, `logs filter-log-events` and `s3api select-object-content` are billed by
  the data they scan. `logs start-query` and `select-object-content` never take the fast
  path (below).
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

## The read fast path

Reads that pass go to the provider's own permission prompt. A command made **only** of plain
reads is allowed by the guard instead, so it runs without a prompt, production included and in
a subagent too. The allow waits until every later guard section has run: the shell-hygiene and
supply-chain rules still deny or ask, and an ask or deny of this section (an env-carrying read
without the redactor, `sso login`, `logs tail --follow`) wins. Every stage of the command must
be one of:

| stage | condition |
|---|---|
| `aws …` | the plain word `aws` (not a path, `aws2`, `AWS`, a `$VAR`, a glob or a wrapper), with nothing in front but `AWS_PROFILE=P`, `AWS_REGION=R` (letters, digits, `_ . -`) and an empty `AWS_PAGER=` or `AWS_PAGER=cat` (any other pager is a program the CLI runs); a read by its operation name (the prefixes above), `help`, `--generate-cli-skeleton`, `aws.read_extra_re`, `aws`, `aws SVC`, `s3 ls`, `logs tail` without `--follow`, or a secret read the gates of `references/secrets.md` let through (piped into bare `awsx redact`); a secret-bearing read (below) only as JSON piped straight into bare `awsx redact` |
| `awsx …` | bare `awsx` or `~/.local/bin/awsx`, any subcommand (every AWS CLI call it makes is allow-listed and read-only) |
| a filter fed by a pipe | `jq`, `head`, `tail`, `grep`, `sort`, `uniq`, `wc`, `cut`, `tr`, `column`, reading stdin only: no file operand, and none of `jq -f/--from-file/--rawfile/--slurpfile/-L/--args` (nor `env`, `ENV` anywhere, `import` or `include` in the filter, nor a `$` before a blank, `#` or the line end (`$ ENV`): the environment may hold credentials), `tail -f/-F/--follow`, `grep -f/-r/-R/-d`, `sort -o/-T/--compress-program`, a second `uniq` operand (an output file), `wc --files0-from` |

The whole command must also hold no redirection other than `2>/dev/null` and `2>&1`, no `( )`,
lone `&`, `$( )`, backticks, `<( )`, heredoc, herestring, `sh -c`, `eval` or other nested code,
no loop, `if`, `!` or `{ }` group, no function or alias definition and no `PATH`, `BASH_ENV` or
`ENV` change, and nothing the guard could not read. A word the shell would still expand counts
as unreadable, like a `$VAR`: an unquoted glob (`*`, `?`, `[…]`: `grep -v /[de]tc/x*`,
`[-]-debug`, `.*` as a jq filter) or `{X..Y}` sequence (`--{d..d}ebug`, `.en{u..v}`), and so
does a word holding a control character (below 0x20 but tab and newline, or 0x7f, raw or from
`$'…'`). Quote the pattern (`grep -v '/etc/x*'`, `--query 'R[*]'`) to keep the fast path. Stages may be chained with `;`, `&&`, `||`,
newlines and pipes.

**Reads that never take the fast path** (they pass to the provider's prompt, or ask or deny by
the rules above):

| read | why |
|---|---|
| `s3 cp\|sync` downloads, every `s3` command but `ls` | they write local files (`-` to stdout too: kept simple) |
| operations whose CLI form writes an `outfile` argument | the AWS CLI 2.24 service models give them an output payload of type blob: `s3api get-object`, `get-object-torrent`, `select-object-content`; `apigateway get-export\|get-sdk`; `appconfig get-configuration\|get-hosted-configuration-version`; `appconfigdata get-latest-configuration`; `appsync get-introspection-schema`; `cloudfront get-function`; `codeartifact get-package-version-asset`; `codeguruprofiler get-profile`; `datazone get-lineage-event`; `ebs get-snapshot-block`; `geo-maps get-*`; `glacier get-job-output`; `iot-data get-thing-shadow`; `iotwireless get-position-estimate\|get-resource-position`; `kinesis-video-archived-media get-clip\|get-media-for-fragment-list`; `kinesis-video-media get-media`; `lakeformation get-work-unit-results`; `location get-map-*`; `medialive describe-input-device-thumbnail`; `mediastore-data get-object`; `medical-imaging get-image-frame\|get-image-set-metadata`; `omics get-read-set\|get-reference`; `sagemaker-geospatial get-tile`; `schemas get-code-binding-source`; `tnb get-sol-*`; `workmailmessageflow get-raw-message-content` |
| any other positional argument that looks like a local path (contains `/` or starts with `.` or `~`; not `arn:` or `scheme://`; `logs tail` and `s3 ls` aside) | a possible outfile of an operation the list does not know yet |
| `logs start-query` | starts a query billed by the data it scans |
| `--dry-run` / `--dryrun` readings | an `ec2 … --dry-run` or `s3 … --dryrun` is a read only by its flag; a flag the guard misparses would make it the change itself |
| `history` (`history list`) | replays past command lines, whose arguments may hold secrets |
| `configure` but `list` and `list-profiles` | `configure get` prints settings one by one |
| `--debug`, `--cli-auto-prompt` (interactive), `--no-verify-ssl`, `--ca-bundle` | debug logs carry request and response bodies; the prompt never returns; TLS off or trusting another root |
| `--cli-input-json\|yaml`, a `file://` or `fileb://` argument | parameters from a local file the guard cannot see (and send to AWS) |
| `--endpoint-url`, any host (AWS hosts too) | the guard cannot tell an AWS host from a look-alike reliably; plain reads need no endpoint |
| `emr get\|put\|ssh\|socks`, `gamelift get-game-session-log` | AWS CLI customisations (not in the service models): scp or ssh to a cluster, a downloaded file |
| a secret-bearing read not piped straight into bare `awsx redact` as JSON (no `--query`, no `--output` but `json`), or piped there but not redact-proven | its output carries a secret or sensitive field (see "Secret-bearing reads" below); an unproven one asks even when piped |
| a `$VAR`, `$( )` or backtick argument, also the quoted `"s3://$B/…"` download | the guard cannot see the value |

Bounded `logs tail` (no `--follow`) does take the fast path: it returns, reads only, and is the
same read as `logs filter-log-events`. Cost Explorer reads do too (a fixed, small cost per call).

Known gap: a future operation that writes an outfile, called with a bare file name (no `/`,
`.` or `~`, e.g. `out.bin`), would be allowed until the list above learns it.

### Secret-bearing reads

Defence in depth behind the gates of `references/secrets.md`: the guard section keeps a list
(`aws_sensre`, about 480 `SERVICE:OPERATION` pairs) of read-named operations whose output may
carry a secret, and gives them the fast path only when their JSON goes straight into bare
`awsx redact` and the redactor is proven to mask them (`aws_redok`, below); otherwise they pass
to the provider's prompt, or ask when piped into the redactor without the proof. The list is
generated, not hand-written:

1. Take every service model of the AWS CLI (`awscli/botocore/data/<service>/<date>/service-2.json`,
   2.24 when the list was made) and every operation whose CLI name (CamelCase split on case
   changes, lower case) starts with one of the read prefixes above (not `wait`).
2. Walk the output shape (structures, lists, maps; recursion cut at a shape already on the
   path) and report the operation when a member is
   - marked `"sensitive": true` (on the member or on its shape), unless its name is
     descriptive: a description, tag, name, title, message, comment, summary, label, note,
     reason, e-mail, address, phone, an id or ARN, a pagination token or marker, a position or
     coordinates, a port, a creator or owner, or a KMS key id; or
   - a string, blob or map whose member name looks like a secret (`password`, `passwd`,
     `passphrase`, `secret`, `credential`, `privatekey`, `apikey`, `streamkey`,
     `session|auth|access|refresh|id|bearer` + `token`, `token`, `connectionstring`,
     `plaintext`, `userdata`, `keymaterial`, `signingkey`), unless the name marks a reference
     or a setting (such as `…Arn`, `…Id`, `…Name`, `…Type`, `…Status`, `…Policy`, `…Config`,
     `…Parameter`, `…Endpoint`, `…Url`, expiry, rotation, length or KMS names).
3. Rename the model `s3` to the CLI's `s3api`.
4. Kept off by hand (false positives): operations whose only hits are tags (`list-tags-for-resource`
   of chime-sdk-*, cloud9, forecast, rolesanywhere, voice-id, workspaces-web) and the
   `PendingModifiedValues.MasterUserPassword` of `rds describe-db-instances|describe-db-clusters|describe-tenant-databases`,
   `docdb describe-db-instances`, `neptune describe-db-instances` and `redshift describe-clusters`
   (the API shows `****`).

Regenerate it when the AWS CLI moves on, and review the diff: a new entry costs a prompt, a
dropped one a fast path.

The same walk writes `bundles/aws/tools/redact-leaves.txt`: for each entry, every text leaf
(string, blob, document) at or below its secret fields, as a path (`[]` a list element, `{}` a
map value; numbers, booleans and timestamps are left out, they cannot carry a credential).
`bundles/aws/tools/redact-proof.py` builds each operation's output from those paths, runs it
through `awsx redact` and keeps the operations with no surviving secret leaf in the redact-proven
list `aws_redok` (`references/secrets.md` "Which reads the redactor proves" has the rule and the
reviewed identity/public list). An operation not on `aws_redok` never takes the fast path.

### Regenerating the lists

The generated lists of section 27, `aws_sensre` above, the outfile operations of "The read
fast path" and the secret leaves, come from one dev-only script in the hub checkout,
`bundles/aws/tools/gen-read-lists.py` (stdlib, never rendered). It reads the models of the AWS
CLI v2 you have installed; it does not run the CLI:

```bash
# hook: pass
B=/usr/local/aws-cli/v2/<version>/dist/awscli/botocore/data   # the AWS CLI's models (macOS: under /usr/local/aws-cli/)
python3 bundles/aws/tools/gen-read-lists.py "$B" --check bundles/aws/guard.d/27-aws.sh  # 0 in sync, 1 a diff
python3 bundles/aws/tools/gen-read-lists.py "$B"   # prints both blocks in the form the section embeds
python3 bundles/aws/tools/gen-read-lists.py "$B" --leaves > bundles/aws/tools/redact-leaves.txt
python3 bundles/aws/tools/redact-proof.py          # prints the aws_redok block; unproven reads on stderr
AWSX_BOTOCORE_DATA="$B" bin/harness test aws      # the bundle suite runs the --check too (skipped without it)
```

`redact-proof.py --check bundles/aws/guard.d/27-aws.sh` needs no models and always runs in the
bundle suite: it fails when `aws_redok` is not exactly the proven set, when a granted read
leaks a secret leaf, or when `aws_sensre` and `redact-leaves.txt` disagree. After teaching the
redactor a shape (or reviewing an identity/public leaf into `tools/redact-nonsecret.txt`),
paste the new `aws_redok` block and add guard rows.

The outfile operations are the read-named ones whose output payload is a blob or an event
stream (`s3api select-object-content`); `geo-maps get-*`, `location get-map-*` and `tnb
get-sol-*` are written as one glob each. `--check` compares `aws_sensre` line for line and the
outfile alternatives as a set. Paste a changed block into `27-aws.sh`, update the CLI version
named in the section's comments and here, add guard rows for new entries, and run
`bin/harness test aws`. Models of a newer CLI than the one the lists were made from show a
diff: that is the review, not a failure of the script.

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
  `~/dev/aws-infra` does not, `${A:-aws}` does) more often than the readable calls explain. A
  glob or `{X..Y}` command word whose last path part could match `aws`, `aws2` or `awscli`
  (`/usr/bin/a?s`, `aw{s..s}`, `A[W]S`) names `aws`; a glob or sequence service or operation
  (`aws e* describe-instances`, `aws s3 r{a..b} s3://b`) is a call the guard cannot read.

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
