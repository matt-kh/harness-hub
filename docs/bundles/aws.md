# Bundle: aws

A read-only AWS client for agents: the `awsx` CLI and its skill. Each AWS CLI call `awsx`
makes passes one allow-listed, time-bounded chokepoint. A `profile=<p> account=<id> [PROD]`
banner shows which account a read reaches. `awsx` never opens a file under `~/.aws`.

- `awsx whoami [--profile P] [--region R]` shows the caller identity, account alias and
  region. Run it first.
- `awsx profiles` lists the configured profiles with their region, SSO and role settings, and
  flags the default and `[PROD]` ones. It never shows a key.
- `… --output json | awsx redact` masks secret values in AWS JSON (Secrets Manager, SSM
  SecureString, KMS plaintext, EC2 password data and user data, CloudFormation parameters and
  outputs, Lambda/ECS/Batch/App Runner/CodeBuild/Amplify environment variables, VPN pre-shared
  keys, CloudFront origin headers, Cloud Control resource properties and more), then masks
  token shapes (access key ids, JWTs, PEM keys, URL credentials, presigned-URL signatures) in
  every string left, and keeps keys and structure. It fails closed: input that is not a JSON
  object or an array of objects, or that it cannot handle, prints only
  `<N bytes redacted: …>`. It masks by key and shape, not by meaning, so the guard trusts the
  pipe only for the secret-bearing reads it is proven to mask (below). `--text` redacts logs; the guard will never accept it as the pipe
  that makes a secret read safe. The skill's `references/secrets.md` lists the commands that
  print credentials or secrets.
- A profile is `[PROD]` when its name matches `aws.prod_re`. It is also `[PROD]` when it is
  empty or unknown (not in `aws configure list-profiles`) and is not `aws.default_profile`.
- Guard section `27-aws` reads raw `aws` commands, however they are wrapped (`sh -c`,
  `eval`, `$( )`, `xargs`, `env`, `sudo`, a heredoc fed to a shell, a quoted command word).
  It enforces these rules:
  - Credential-printing commands are **denied**, and so are `aws` commands that name a
    credential file in their arguments. Examples: `configure export-credentials`,
    `sts get-session-token`, `eks get-token`, `ecr get-login-password`. This holds even when
    the repository owns `infrastructure`.
  - Secret-minting commands are **denied**, e.g. `iam create-access-key` and
    `ec2 create-key-pair`. The human runs them in their own terminal.
  - Secret reads are **denied** unless each one's JSON output is piped directly into bare
    `awsx redact`. Examples: `secretsmanager get-secret-value`, `ssm get-parameter`,
    `kms decrypt`.
  - Reads that carry environment variables or parameters **ask** unless piped the same way.
    Examples: Lambda, ECS, CloudFormation, EC2 user data.
  - A secret-bearing read piped into `awsx redact` **asks** unless the redactor is proven to
    mask it: `bundles/aws/tools/redact-proof.py` builds each read's output from the AWS CLI
    models and fails on any secret field the redactor leaves (identity data such as user
    names, e-mail addresses and phone numbers, and public ids and keys, may stay; a reviewed
    list names them). With the 2.24 models 219 of 480 such reads are proven; the list fails
    closed.
  - `configure set|import|add-model` and `eks update-kubeconfig` are **denied**.
  - `sso login|logout`, `login`, `configure sso` and `logs tail --follow` **ask**.
  - It fails closed: a credential-printing or secret-minting operation the walker cannot read
    precisely (a `$VAR` or brace word, `python3 -c`, `bash script.sh`, `echo '…' | bash`,
    `xargs`) is **denied**, and so is a secret read with `--debug`, a stdout redirection, or an
    `awsx` function, alias or `PATH` change in the same command.
  - **Every AWS change is one command a human approves.** Each `aws` call is a read or a
    change; the skill's `references/read-verbs.md` holds the list. Reads pass, production
    included: operations starting with `describe`, `list`, `get`, `head`, `lookup`,
    `search`, `batch-get`, `scan`, `query`, `filter`, `select`, `validate`, `estimate`,
    `simulate`, `preview` or `wait`, plus `help`, `s3 ls`, an `s3 cp|sync` from S3 to a local
    path or `-`, `logs tail|start-query`, any `ec2` operation with `--dry-run`, `aws s3 …
    --dryrun` and `--generate-cli-skeleton`. `test-*`, `check-*` and `detect-*` are not reads
    (`elasticache test-failover` forces a failover).
  - Exactly one change **asks** on the main thread and is **denied** from a subagent, which
    hands the exact command back. The reason reads
    `aws s3 rb profile=example-prod region=eu-west-1 [PROD] [bulk: --force] — a human
    approves every AWS change; …`. The profile comes from `--profile`, then `AWS_PROFILE=`
    in the command (also around an `sh -c` or `eval`), then the hook's environment (shown
    as `(hook env)`), else `unknown`, which counts as production; it is `unknown` as well
    when the command sets `AWS_CONFIG_FILE` or access keys, sources a file or exports with
    `set -a` without passing `--profile`.
  - Two or more changes in one command, or one inside a loop (`for`, `while`, zsh `repeat`
    and `{ }` bodies, `xargs`, `parallel`, `watch`, `find -exec`, `fd -x`, a `DEBUG`/`ERR`
    trap, `yes | sh`), a shell function or an alias, are **denied**: run them one at a time.
  - Counted as a change the guard cannot read: an `aws` command written through a `$VAR`,
    `$( )` or brace service or operation, a `$`-command word in a command that names `aws`,
    code piped into a shell through a decoder or rewriter (`sed … | sh`,
    `base64 -d | sh`) or from an `aws` call, and an `aws` call, `amazon/aws-cli` image or SDK name (`boto3`,
    `@aws-sdk/`) inside an interpreter, `ssh` or `docker`. Write it literally instead.
    `aws-vault exec`, `op run`, `doppler run` and other prefixes do not hide the `aws` call.
  - Deployment tools ask the same way, with their profile, region and `[bulk: --all]`:
    `cdk|aws-cdk deploy|destroy|bootstrap|watch|import|rollback|gc`, `sam deploy|delete|sync`,
    `copilot`, `eb`, `serverless|sls`, `cdktf`, `chalice` and `amplify` deploys and deletes
    (also through `npx`, `pnpm`, `yarn`, `uvx`), `awscurl` with a method other than GET,
    and `curl --aws-sigv4`. Script files, `make` or `npm run` targets and `curl -K` config
    files are not read.
  - **Plain reads run without a prompt** (the read fast path). A command whose every stage is
    a plain `aws` read, `awsx`, or a stdin filter (`jq`, `head`, `tail`, `grep`, `sort`,
    `uniq`, `wc`, `cut`, `tr`, `column`) is **allowed**, production and subagents included.
    The plain word `aws` with at most `AWS_PROFILE=` / `AWS_REGION=` in front; no wrapper,
    path, `$VAR`, unquoted glob or `{X..Y}` word, control character, `$( )`, `sh -c`, loop,
    subshell or redirection other than `2>/dev/null` and `2>&1`; filters read stdin only (no
    file operand, `jq -f`, `tail -f`, `sort -o`, …, and no `env`, `ENV` or `$ ` in a `jq`
    filter). Reads that write local files (`s3 cp|sync`, outfile operations such as
    `s3api get-object`, `emr get`, `gamelift get-game-session-log`), `logs start-query`,
    `--dry-run` readings, `--debug`, `file://` arguments, `--endpoint-url`, `--ca-bundle` and
    secret-bearing reads (a list generated from the AWS CLI models) not piped as JSON into
    bare `awsx redact` keep the provider's prompt; piped but not redact-proven, they ask.
    The allow comes last: the shell-hygiene and supply-chain rules, and any ask of this
    section, still win. The skill's `references/read-verbs.md` lists every condition.
  - `aws.read_extra_re` adds your own reads: an operation whose `SERVICE OPERATION` matches
    it counts as a read (and may take the fast path). It never lifts the credential, secret
    or config rules and never widens an operation named by a changing verb (`create-*`,
    `delete-*`, `reboot-*`, `rb`, …); a regex that matches a canary change (`.*`, `ec2 .*`)
    is ignored whole. Set it only in your harness config (rendered to the guard's own
    `guard.env`); environment and repository values are ignored, and so is a relocated
    `HARNESS_GUARD_ENV`.
  - All of the change rules and the fast path yield when the repository owns
    `infrastructure`; the credential rules above do not.
- `awsx classify 'COMMAND' [--subagent] [--cwd DIR] [--json]` asks the installed guard how it
  would decide a command, without running it. It sends a neutral PreToolUse envelope to the
  rendered `guard-bash.sh` (`AWSX_GUARD_BASH`, else the first of `~/.claude/hooks`,
  `~/.copilot/hooks`, `~/.gemini/hooks`) and prints `decision: allow|ask|deny|pass` and the
  reason; `--subagent` adds the `agent_id` a subagent call carries. It keeps no verb list of
  its own: the guard is the single source of truth. It exits 0 whenever the guard answered,
  1 on a usage error and 2 when there is no guard or it failed or timed out
  (`AWSX_TIMEOUT`), and writes no journal line. The answer is the neutral one: on Gemini CLI
  and Copilot CLI an `ask` becomes a deny (`providers.<name>.ask_as`).
- The skill's `references/services.md` holds read recipes per service (EC2, S3, IAM,
  CloudWatch Logs and metrics, ECS, EKS, RDS, Lambda, CloudFormation, CloudTrail, Cost
  Explorer), each written to take the read fast path, and the template for proposing a
  change: one command, its effect and blast radius, a check, the rollback and where the
  lasting fix belongs. Cost Explorer reads are billed per call (USD 0.01 each).
- The `aws-triage` agent (execution model, read-only) investigates a failing AWS resource in
  its own context: `awsx whoami` first, explicit `--profile` and `--region`, bounded reads,
  secret-bearing reads only through `awsx redact`. It returns the root cause and the
  remediation commands for the human, never changes AWS, and on `[PROD]` gives suggestions
  only.

Config:

| Key | What it does |
|---|---|
| `aws.prod_re` | POSIX ERE on the profile name |
| `aws.default_profile` | the profile `awsx` uses without `--profile`; recommended: a `ReadOnlyAccess` role |
| `aws.redact_extra_re` | extra Python regex of token shapes `awsx redact` masks too |
| `aws.read_extra_re` | POSIX ERE over `SERVICE OPERATION`: extra operations that count as reads (harness config only; environment and repository values are ignored) |

Credentials stay where the AWS CLI writes them (`aws configure sso`, `aws sso login`); see the
[rotation runbook](../runbooks/rotate-aws-credentials.md). Make a read-only role your default
profile (manual step `aws-readonly-profile`): IAM then limits the damage if a guard ever
misses something.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `the AWS CLI (aws) is not on PATH` (exit 2) | the AWS CLI v2 is not installed | manual step `aws-cli-install` (`harness steps`) |
| `not logged in: … Token has expired` (exit 2) | the SSO session expired | run `aws sso login --profile P` yourself (manual step `aws-sso-login`) |
| `unknown profile: The config profile (P) could not be found` (exit 2) | a typo, or the profile was never configured | `awsx profiles`; `aws configure sso` for a new one |
| `timed out after 20s` (exit 2) | network, VPN or a slow SSO refresh | retry; raise `AWSX_TIMEOUT` for one run |
| `refused: … is not on awsx's read allow-list` (exit 3) | the call would print a credential or change AWS | nothing to fix: hand the change to the human as one command |
| every profile shows `[PROD]` | `aws.prod_re` matches too much, or the profiles are not listed by `aws configure list-profiles` | narrow `aws.prod_re`; check `awsx profiles` |
| `whoami` without `--profile` shows `profile=(default) … [PROD]` | no `--profile`, `AWS_PROFILE` or `aws.default_profile` | set `aws.default_profile` (manual step `aws-readonly-profile`) and run `harness apply` |
| `awsx redact` prints only `<N bytes redacted: awsx redact needs JSON …>` | the input was text, YAML, a table or `--query` output | rerun with `--output json` and without `--query`; narrow with `jq` after the pipe |
| `aws.redact_extra_re is not a valid Python regex` (exit 1) | invalid regex | fix it in `local/harness.toml` (or `HARNESS_AWS_REDACT_EXTRA_RE`) and run `harness apply` |
| `aws.prod_re does not compile` (exit 1) | invalid regex | fix it in `local/harness.toml` (POSIX ERE: `[0-9]`, not `\d`) and run `harness apply` |
| a plain `aws` read still shows a permission prompt | the command is not fast-path shaped (a wrapper, a path, a redirection, another command, a download or an excluded flag) | write it as `aws SVC OP --profile P --region R \| jq …` on its own; see `references/read-verbs.md` |
| doctor `aws-read-extra-re` fails; your extra reads still ask | `aws.read_extra_re` is not a valid POSIX ERE, or it matches a canary change (`.*`, `ec2 .*`), so the guard ignores it whole | list exact read operations in `local/harness.toml` and run `harness apply` |
| an extra read named `create-…`, `delete-…`, `start-…` (a changing verb) still asks | `aws.read_extra_re` never widens an operation named by a changing verb | approve it as the change it is named as |
| `account_aliases` is empty | the role lacks `iam:ListAccountAliases` | nothing to fix; the identity is still shown |
| the guard denies an `aws` command | it prints a credential, mints a secret, reads a secret value outside `\| awsx redact`, edits local AWS config or a kubeconfig, holds two changes, or comes from a subagent and changes AWS | read the reason, which names the alternative: pipe secret reads as `--output json \| awsx redact`, split changes into one command each, or hand the single change (with `--profile`, `--region`, blast radius and rollback) to the human |
| not sure how a command will be decided | — | `awsx classify 'COMMAND'` (add `--subagent` for a subagent); it never runs the command |
| `awsx classify`: `no rendered guard hook` (exit 2) | no provider with a guard hook was rendered, or `HOME` differs | `harness apply` with claude, copilot or gemini selected, or point `AWSX_GUARD_BASH` at a `guard-bash.sh` |
| `awsx classify`: `did not answer within 20s` (exit 2) | a slow lookup inside the guard (gh, glab) | retry; raise `AWSX_TIMEOUT` for one run |
| `awsx classify` says `allow`, the agent still got a prompt | the agent ran a different command (a wrapper, a `$VAR`, a redirection), or a repository `.harness.toml` applies in its working directory | classify the exact command with `--cwd` set to the agent's working directory |
| a change is allowed without a prompt | `aws.read_extra_re` is too broad and makes it a read | narrow `aws.read_extra_re` to exact `SERVICE OPERATION` reads in `local/harness.toml`, run `harness apply`, and check with `awsx classify` |
| `[PROD]` on a profile that is not production | the profile is unknown (not in `aws configure list-profiles`), empty, or matches `aws.prod_re` | configure the profile (`aws configure sso`), pass `--profile` explicitly, or narrow `aws.prod_re`; an unknown profile stays `[PROD]` on purpose |
| `not logged in: … SSO session … expired` from `awsx` or a read | the SSO session expired | the human runs `aws sso login --profile P` in their own terminal (the guard asks the agent's attempt); then retry |

<!-- generated:begin source=bundles/aws/bundle.toml -->
## Summary

AWS client for agents (awsx CLI + skill): reads free, credential and secret output denied, every AWS change one human-approved command

Ships the stdlib `awsx` CLI, its skill with read recipes per service, and the read-only
`aws-triage` agent (execution model). Every AWS CLI call `awsx` makes goes through one
allow-listed, bounded, read-only chokepoint that never opens a file under ~/.aws. The verbs
are `whoami` (identity, account alias, region and a [PROD] banner), `profiles` (the
configured profiles and their SSO or role settings, never a key), `redact` (a fail-closed
stdin filter that masks secret values in AWS JSON) and `classify` (asks the installed guard
how it would decide a command, without running it; no verb list of its own). Reads are free,
production included; printing a credential or a secret value is denied; every AWS change is
exactly one command a human approves. Guard
section 27 denies credential printing and secret minting, allows secret reads only through
`awsx redact`, denies local AWS config and kubeconfig edits, and classifies every other `aws`
call as a read or a change (one per command, asked with profile, region and [PROD]; denied from
a subagent). A command made only of plain reads, `awsx` and stdin filters (jq, head, grep, …)
is allowed without a prompt (the read fast path); other reads pass to the provider's prompt.

- **Depends on:** `core`
- **Recommends:** `k8s`, `obs`
- **Stability:** experimental
- **Domain / posture:** infrastructure / read-only

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Skills**

- `aws/skills/awsx` — control: guide · function: client · posture: read-only · model: execute · yields: declaration

**Agents**

- `aws/agents/aws-triage` — control: guide · function: investigate · posture: read-only · model: execute · yields: name

**Rules**

- `aws/rules/27-aws` — control: guide · function: govern · yields: text

**Guard sections**

- `aws/guard.d/27-aws` — control: sensor · function: govern · decisions: deny 12 · ask 9 · allow 1 · yields: declaration

**Permission lists**

- `aws/permissions` — control: guide · function: govern · decisions: deny 1 · allow 4 · yields: config

**CLIs**

- `aws/bin/awsx` — function: client · posture: read-only · yields: n/a

**Doctor checks** (function: setup · posture: read-only; table below): `aws/doctor/aws-cli`, `aws/doctor/aws-identity`, `aws/doctor/aws-prod-re`, `aws/doctor/aws-read-extra-re`, `aws/doctor/awsx-cli`

**Manual steps** (function: setup; table below): `aws/steps/aws-cli-install`, `aws/steps/aws-readonly-profile`, `aws/steps/aws-sso-login`

## Requirements

### Binaries

| binary | min version | install | optional | why |
|---|---|---|---|---|
| `aws` | 2.0.0 |  | no | awsx shells out to the AWS CLI v2 (manual step aws-cli-install; the hub does not install it). |
| `python3` | 3.9 |  | no | The awsx CLI is stdlib python. |

### Configuration

| key | type | required | default | description |
|---|---|---|---|---|
| `aws.default_profile` | string | no | `""` | Profile awsx uses without --profile (and with AWS_PROFILE unset). Empty = the AWS CLI's own default. Recommended: a ReadOnlyAccess profile (manual step aws-readonly-profile). HARNESS_AWS_DEFAULT_PROFILE. |
| `aws.prod_re` | string | no | `"(^\|[-_.])(prod\|production)($\|[-_.])"` | Case-insensitive POSIX ERE matched against the AWS profile name; a match marks production ([PROD] banner; remediations become suggestions only). An empty or unknown profile (not in `aws configure list-profiles`) is treated as production too, unless it is aws.default_profile. Use [0-9] and [A-Za-z0-9_], never \d, \w or (?…). HARNESS_AWS_PROD_RE. |
| `aws.read_extra_re` | string | no | `""` | POSIX ERE (grep -E) matched against the whole `SERVICE OPERATION` of a raw aws call (e.g. `sts decode-authorization-message`); a match makes an operation the guard would count as a change a read, so it passes and may take the read fast path, in a subagent too. It never lifts the credential, secret-minting or secret-value rules, the env-carrying ask, the sso/configure rules or the four read-named operations that act, and never widens an operation named by a changing verb (create-, delete-, put-, update-, reboot-, rb, …). Set only in the user's harness config (rendered to the guard's own guard.env as HARNESS_AWS_READ_EXTRA_RE); environment and repository values are ignored, and so is a guard.env relocated by HARNESS_GUARD_ENV. Invalid, or matching a canary change (`.*`, `ec2 .*`) = ignored whole (doctor aws-read-extra-re). Empty = none. |
| `aws.redact_extra_re` | string | no | `""` | Extra Python regex of token shapes awsx output redacts in addition to the built-in list; compiled on its own, so a leading global flag such as (?i) works. Used by `awsx redact`. HARNESS_AWS_REDACT_EXTRA_RE. |

### Secrets (never in harness.toml)

| id | where | written by | mode | rotate |
|---|---|---|---|---|
| `aws_credentials` | `~/.aws/` | aws configure sso / aws sso login | 0600 | docs/runbooks/rotate-aws-credentials.md |

## Manual steps

<a id="aws-cli-install"></a>

### aws-cli-install — Install the AWS CLI v2

*once per machine · needs nothing but a terminal · ~5 min*

**Why:** awsx is a thin, read-only layer over the AWS CLI v2; the hub does not install it.

**How:**

Follow https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html for your
OS (the official installer, or your OS package manager's AWS CLI v2 package). Download the
installer to a file and check its signature as that page describes before running it; never
pipe a download into a shell. Then `aws --version` shows `aws-cli/2.…`.

**Verify:** `aws --version 2>&1 | grep -q '^aws-cli/2\.'` (exit 0)

<a id="aws-sso-login"></a>

### aws-sso-login — Configure an SSO profile and log in

*once per machine · needs browser · ~5 min*

**Why:** awsx reads with the AWS CLI's own credentials; SSO keeps them short-lived and out of files you write by hand.

**How:**

1. `aws configure sso` (once per account and role; name the profile after the account, e.g.
   `example-dev`, so production ones match `aws.prod_re`).
2. `aws sso login --profile example-dev` (repeat when the session expires).
3. `aws sts get-caller-identity --profile example-dev` shows your account (e.g.
   `123456789012`); `awsx whoami --profile example-dev` shows the same with the banner.
Never paste access keys into a chat or a command line.

**Verify:** `aws sts get-caller-identity --no-cli-pager --output json >/dev/null 2>&1` (exit 0)

<a id="aws-readonly-profile"></a>

### aws-readonly-profile — Make a read-only role the default profile

*once per account · needs admin · ~10 min*

**Why:** The guard is a matcher, not a permission system: IAM is what limits the damage if it misses something. Agents then read with a role that cannot change anything.

**How:**

1. In each account, give yourself a permission set or role with the AWS managed
   `ReadOnlyAccess` policy (IAM Identity Center: *Permission sets → Create → ReadOnlyAccess*).
2. `aws configure sso` a profile for it (e.g. `example-dev-ro`) and make it the default in
   `local/harness.toml`, then run `harness apply`:
   ```
   [aws]
   default_profile = "example-dev-ro"
   ```
3. Keep a separate profile (e.g. `example-dev-admin`) for changes; you pass it yourself to
   the one command you approve.

**Verify:** `awsx whoami --json >/dev/null 2>&1` (exit 0)

## Doctor checks

| id | severity | offline | fix |
|---|---|---|---|
| `aws-cli` | fail | runs | [aws-cli-install](#aws-cli-install) |
| `awsx-cli` | fail | runs | `harness apply` |
| `aws-identity` | warn | skipped | [aws-sso-login](#aws-sso-login) |
| `aws-prod-re` | fail | runs | `Edit aws.prod_re in local/harness.toml (POSIX ERE: [0-9], not \d), then harness apply` |
| `aws-read-extra-re` | fail | runs | ``Edit aws.read_extra_re in local/harness.toml: a POSIX ERE over `SERVICE OPERATION` ([0-9], not \d) listing exact read operations (no .* or SERVICE .*), then harness apply`` |

## Guides and sensors

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 4 of 4.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/27-aws.md` | read-only default, explicit --profile and --region, credentials never printed, secret minting for the human, secret values only through `\| awsx redact`, local config and sessions for the human, every AWS change one human-approved command (references/read-verbs.md), plain reads promptless (the read fast path) | `guard.d/27-aws.sh`, `guard.d/tests.sh` |
| guide | skill | `skills/awsx` | the awsx CLI: whoami first, explicit --profile and --region, reads only (references/read-verbs.md, recipes per service in references/services.md); secret values only through `--output json \| awsx redact` (references/secrets.md); `awsx classify` asks the installed guard; a change is proposed as one command with effect, blast radius and rollback | `skills/awsx/scripts/tests/run.sh`, `doctor_checks` |
| guide | agent | `agents/aws-triage.md` | read-only AWS incident triage that hands remediations (one command each, blast radius, rollback) to the human | `guard.d/27-aws.sh`, `agent-tools` |
| guide | permission | `permissions.toml` | awsx, aws sts get-caller-identity and aws configure list\|list-profiles allowed; aws configure export-credentials denied | `permissions-vs-guard` |
| sensor | guard | `guard.d/27-aws.sh` | credential printing, credential files and secret minting denied (never yields), also when hidden in a form the walker cannot read; secret reads denied and env-carrying reads asked unless piped directly into bare awsx redact; a secret-bearing read piped into awsx redact asked unless the redactor is proven to mask it (aws_redok); configure set\|import\|add-model and eks update-kubeconfig denied; sso login\|logout, login, configure sso and logs tail --follow asked; every aws call not a read (references/read-verbs.md), deployment tools (cdk, sam, copilot, eb, serverless, cdktf, chalice, amplify, awscurl) and curl --aws-sigv4 asked with profile, region, [PROD] and bulk flags, denied from a subagent; unreadable aws calls (a $-word, a pipe rewriting code into a shell, an interpreter, ssh or docker string) counted as changes; two changes in one command or one in a loop, xargs, parallel, watch, find -exec, a trap, function or alias denied; a command made only of plain aws reads, awsx and stdin filters allowed (read fast path, emitted after every later section; never for a glob, {X..Y} or control-character word, --endpoint-url, --ca-bundle or a secret-bearing read outside awsx redact or not redact-proven; aws.read_extra_re widens reads, never changing verbs, ignored when too broad) | `rules/27-aws.md`, `agents/aws-triage.md` |
| sensor | test | `guard.d/tests.sh` | guard rows for every decision incl. wrapper, quoting, nesting, heredoc and loop bypasses, data-only heredocs and awsx classify strings, reads across services, one change asked (main) and denied (subagent), [PROD] and profile resolution, bulk flags, two changes and loops denied, the read fast path (allowed shapes, every exclusion, filter options, wrappers, redirections, nesting, mixed commands, aws.read_extra_re incl. its never-yields and secret limits, canary and changing-verb limits, the relocated guard.env and the .harness.toml override bypass, globs, sequences and control characters) and the infrastructure yield | `rules/27-aws.md` |
| sensor | test | `skills/awsx/scripts/tests/run.sh` | awsx against a fake aws: goldens, every logged argv on the allow-list, secret configure keys refused, ~/.aws never opened; awsx redact goldens per AWS secret shape and token shape, fail-closed on non-JSON and on a document it cannot handle, no fixture secret in any output; awsx classify against a stub guard (envelope, every decision, errors, timeout, default hook path) and a real core + aws guard (read allowed, change asked, subagent change denied, credential denied, nothing executed) | `skills/awsx` |
| sensor | test | `tests/run.sh` | this bundle's guard rows against core + aws only, then the redact proof (tools/redact-proof.py --check: the redact-proven list is exactly the reads whose secret leaves awsx redact masks, and the must-mask shapes are masked; no models needed), then the generated lists against the AWS CLI models (tools/gen-read-lists.py --check, when AWSX_BOTOCORE_DATA is set), then the skill suites | — |
| sensor | doctor | `doctor_checks` | the AWS CLI, awsx, the default profile's identity, aws.prod_re and aws.read_extra_re | `skills/awsx` |
| sensor | lint | `agent-tools` | the read-only triage agent sets no permissionMode and lists no write tools | `agents/aws-triage.md` |
| sensor | lint | `permissions-vs-guard` | each Bash allow rule of permissions.toml run through the guard: no allowed command the guard denies or asks | `permissions.toml` |

**Not covered:** Guard section 27 reads raw `aws` commands with a quote-aware walker (wrappers and prefixes such as aws-vault exec, sh -c / bash -c / eval strings, $( ), heredocs and literal echo fed to a shell, loops and { } bodies); a $VAR service or operation, a $-command word, odd quoting, code a pipe rewrites into a shell, and an aws word, aws-cli image or SDK name inside an interpreter, ssh or docker string count as changes (asked). What it cannot see: SDK code (boto3, @aws-sdk) in script files and what SDK code does beyond its name, commands in script files or heredoc files run later, make/npm/just targets, curl -K config files, the AWS console, Terraform and CDK internals (what a cdk app or a terraform apply does beyond the deployment verbs named here; terraform apply|destroy ask only with the k8s bundle's IaC rules), aliases and shell functions defined in an earlier command, and fully obfuscated forms (code assembled at run time from data the walker never reads). The read rule is a name convention (describe|list|get|… prefixes, references/read-verbs.md, widened only by the user's aws.read_extra_re): a future read-named operation that acts would pass, and a new read asks until the list learns it. The read fast path allows a command only when every stage is a plain `aws` read, `awsx` or a stdin filter (jq, head, tail, grep, sort, uniq, wc, cut, tr, column) with no wrapper, redirection (but 2>/dev/null, 2>&1), subshell, nested code or loop; it excludes s3 cp|sync, the operations whose CLI form writes an outfile, emr get|put|ssh|socks and gamelift get-game-session-log, logs start-query, --dry-run readings, file:// arguments, --endpoint-url, --ca-bundle, unquoted globs, {X..Y} sequences and control characters in any word, a positional argument that looks like a local path, and the secret-bearing reads unless piped as JSON into bare awsx redact and on the redact-proven list. awsx redact masks by key name, AWS shape and token shape, not by meaning: a secret-bearing read takes the fast path only when tools/redact-proof.py shows that every text leaf under its sensitive fields in the models is masked or is identity or public data on the reviewed tools/redact-nonsecret.txt (219 of the 480 with the 2.24 models); the others ask even when piped. The proof builds outputs from the models' shapes, so a secret the models do not mark sensitive, or one inside a field the reviewed list calls identity data (a custom user attribute, say), is not proven away, nor is a member marked sensitive whose name is descriptive (a description, name, message or comment, which the generator never counts as a secret hit), and the hand-listed env-carrying reads (references/secrets.md list c) rest on their own shapes (MUST_MASK) instead. The outfile, secret-bearing and leaf lists are generated from the AWS CLI 2.24 models (tools/gen-read-lists.py; --check runs in the bundle suite when AWSX_BOTOCORE_DATA is set): an operation added to the CLI later is unknown until the lists are regenerated, so a future outfile operation given a bare file name (no / . ~) or a future secret-bearing read would still be allowed (an unknown read is not secret-bearing to the guard until it is listed; once listed it is unproven until the proof runs). jq filters are checked for env, ENV, a $ before a blank or #, import and include only. Other reads pass to the provider's own prompt. The backstop for every gap is IAM: a ReadOnlyAccess role as aws.default_profile (manual step aws-readonly-profile) cannot change anything, whatever the guard misses. awsx's own AWS CLI calls are proven read-only by the skill suite's allow-list log against a fake aws; awsx classify holds no verb list and answers with the rendered guard, so it is exactly as good as the guard. The aws-triage agent's read-only stance is enforced for shell commands by the guard; MCP or API access outside the shell is not sensed. Providers: Claude Code enforces every decision and tells a subagent from the main thread (a change asked on the main thread, denied in a subagent); Gemini CLI and Copilot CLI enforce the hook but have no ask, so every ask (each AWS change) becomes a deny by default (providers.<name>.ask_as) and they cannot tell a subagent apart; Codex and OpenCode render no guard hook, so the rules there are advisory (instructions only).

## Uninstall

Kept on uninstall: `~/.aws/**`

~/.aws is the AWS CLI's; uninstall removes only the rendered skill, the awsx link and the permission rules.
<!-- generated:end -->
