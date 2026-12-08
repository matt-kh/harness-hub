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
  **ask** unless piped the same way.
- **Local config and sessions are the human's.** `aws configure set|import|add-model` and
  `aws eks update-kubeconfig` are **denied** (pass `--profile` / `--region` / `--context` per
  command instead); `aws sso login|logout`, `aws login` and `aws configure sso` **ask** (a
  browser or wizard step: ask the user to run it).
  `aws logs tail --follow` **asks**: pass `--since` instead.

A repository's own instructions for the same action replace this block.
