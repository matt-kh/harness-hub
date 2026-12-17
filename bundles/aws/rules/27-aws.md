## AWS
- **Read-only by default.** Use the `awsx` CLI (skill `awsx`) first: `awsx whoami` shows which
  profile, account and region a command reaches, with a `[PROD]` banner. Production reads are
  free, but there **remediations are suggestions for the human**, never executed.
- **Explicit `--profile` and `--region` on every raw `aws` command.** Never rely on a default
  that someone else's shell may have changed.
- **Credentials are never printed.** `aws configure export-credentials`, `configure get` of a
  stored key, `sts get-session-token` / `assume-role*`, `eks get-token`,
  `ecr get-login-password`, `rds generate-db-auth-token`, `history show` and the rest of the
  skill's `references/secrets.md` list (a) are **denied**, as is an `aws` command that names
  the AWS credentials or config file or an ssh private key in its arguments. Check the identity
  with `awsx whoami`; registry and database tokens, `codeartifact login` and `s3 presign` URLs
  are for the human's own terminal. Write `aws` commands plainly: one hidden in a `$VAR`, a
  brace word, `python3 -c`, a script or `… | bash` is **denied** when it names such an
  operation.
- **Secret-minting commands are the human's** (`iam create-access-key`, `ec2 create-key-pair`,
  `kms generate-data-key*`, `sso-oidc create-token*` …): **denied**, so the secret never enters
  the transcript. Hand the command to the user.
- **Secret values only through the redactor.** `secretsmanager get-secret-value`,
  `ssm get-parameter(s)`, `kms decrypt`, `ec2 get-password-data` (list b) are **denied** unless
  each one's JSON output is piped directly into bare `awsx redact`:
  `aws ssm get-parameter --name N --with-decryption --profile P --region R | awsx redact`.
  `--query`, a non-JSON `--output` or anything between the command and `awsx redact`
  (`| jq . | awsx redact`), a redirection of its output, `--debug` without `2>/dev/null` still
  **denies**, and `awsx redact --text` or `./awsx` never counts. Narrow with
  `jq` after the redactor. Reads that often carry secrets in environment variables or
  parameters (Lambda, ECS, Batch, App Runner, CodeBuild, CloudFormation, EC2 user data; list c)
  **ask** unless piped the same way. The redactor masks by key and shape, so the guard trusts
  the pipe only for reads it is proven to mask: any other secret-bearing read **asks** even
  when piped (the awsx skill's references/secrets.md, "Which reads the redactor proves").
- **Local config and sessions are the human's.** `aws configure set|import|add-model` and
  `aws eks update-kubeconfig` are **denied** (pass `--profile` / `--region` / `--context` per
  command instead); `aws sso login|logout`, `aws login` and `aws configure sso` **ask** (a
  browser or wizard step: ask the user to run it).
  `aws logs tail --follow` **asks**: pass `--since` instead.
- **Plain reads run without a prompt.** A command made only of `aws` reads (`describe-*`,
  `list-*`, `get-*`, … ; the skill's `references/read-verbs.md`), `awsx` and stdin filters
  (`jq`, `head`, `tail`, `grep`, `sort`, `uniq`, `wc`, `cut`, `tr`, `column`) is **allowed**:
  `aws ec2 describe-instances --profile P --region R | jq -r '.Reservations[].Instances[].InstanceId'`.
  Keep it that shape to stay promptless: the plain word `aws`, only `AWS_PROFILE=` /
  `AWS_REGION=` in front, no `sudo`/`env`/path, no redirection but `2>/dev/null`, no `$VAR`,
  unquoted glob or `{X..Y}` word (quote patterns: `grep -v '/x*'`, `--query 'R[*]'`), `$( )`,
  `sh -c`, loop or other command in the same line. Downloads (`s3 cp|sync`, outfile
  operations such as `s3api get-object`), `--dry-run` checks, `logs start-query`, `file://`
  arguments, `--endpoint-url`, `--ca-bundle` and secret-bearing reads not piped as JSON into
  bare `awsx redact` still pass to the normal prompt; a secret-bearing read the redactor is not
  proven to mask asks even when piped.
- **Every AWS change is one command a human approves.** Reads pass (`describe-*`, `list-*`,
  `get-*`, … , `s3 ls`, an `s3 cp` from S3 to local, `ec2 … --dry-run`; the skill's
  `references/read-verbs.md`); `test-*`, `check-*` and `detect-*` are not reads. Any other
  `aws` operation **asks**, with `profile=… region=… [PROD] [bulk: …]` in the reason (an
  unknown profile counts as production), and is **denied** from a subagent: hand the exact
  command back. Two changes in one command, or one in a loop, `xargs`, `parallel`, `watch`,
  `find -exec`, a trap, a function or an alias, are **denied**: run them one at a time.
  Deployment tools (`cdk deploy`, `sam deploy`, `serverless deploy`, `amplify push`, …),
  `awscurl -X POST` and `curl --aws-sigv4` ask the same way. Write each `aws` call literally
  and on its own: a `$VAR` service or operation, code piped into a shell through `sed` or
  `base64 -d`, and an `aws` call or SDK use inside `python3 -c`, `ssh` or `docker` each count
  as a change the guard cannot read.
- **Unsure how a command is decided?** `awsx classify 'COMMAND' [--subagent]` asks the
  installed guard and prints `decision: allow|ask|deny|pass` without running the command. For
  an incident that needs many reads, delegate to the read-only `aws-triage` agent.

A repository's own instructions for the same action replace this block.
