# Bundle: aws

A read-only AWS client for agents: the `awsx` CLI and its skill. Each AWS CLI call `awsx`
makes passes one allow-listed, time-bounded chokepoint. A `profile=<p> account=<id> [PROD]`
banner shows which account a read reaches. `awsx` never opens a file under `~/.aws`.

- `awsx whoami [--profile P] [--region R]` shows the caller identity, account alias and
  region. Run it first.
- `awsx profiles` lists the configured profiles with their region, SSO and role settings, and
  flags the default and `[PROD]` ones. It never shows a key.
- `… --output json | awsx redact` masks secret values in AWS JSON (Secrets Manager, SSM
  SecureString, KMS plaintext, EC2 password data and user data, CloudFormation parameters,
  Lambda/ECS/App Runner/CodeBuild environment variables) and keeps keys and structure. It
  fails closed: input that is not a JSON object or an array of objects prints only
  `<N bytes redacted: …>`. `--text` redacts logs; the guard will never accept it as the pipe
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
  - All of the change rules yield when the repository owns `infrastructure`; the
    credential rules above do not.
- Planned in a later part of this bundle: `awsx classify`, the `aws-triage` agent and a read
  fast path (an allow for plain reads instead of passing them to the provider).

Config:

| Key | What it does |
|---|---|
| `aws.prod_re` | POSIX ERE on the profile name |
| `aws.default_profile` | the profile `awsx` uses without `--profile`; recommended: a `ReadOnlyAccess` role |
| `aws.redact_extra_re` | extra Python regex of token shapes `awsx redact` masks too |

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
| `account_aliases` is empty | the role lacks `iam:ListAccountAliases` | nothing to fix; the identity is still shown |

<!-- generated:begin source=bundles/aws/bundle.toml -->
## Summary

AWS client for agents (awsx CLI + skill): reads free, credential and secret output denied, every AWS change one human-approved command

Ships the stdlib `awsx` CLI and its skill. Every AWS CLI call `awsx` makes goes through one
allow-listed, bounded, read-only chokepoint that never opens a file under ~/.aws. The verbs
are `whoami` (identity, account alias, region and a [PROD] banner), `profiles` (the
configured profiles and their SSO or role settings, never a key) and `redact` (a fail-closed
stdin filter that masks secret values in AWS JSON). The bundle's intent, built
up over its later parts: reads are free, production included; printing a credential or a
secret value is denied; every AWS change is exactly one command a human approves. Guard
section 27 denies credential printing and secret minting, allows secret reads only through
`awsx redact`, denies local AWS config and kubeconfig edits, and classifies every other `aws`
call as a read (passes) or a change (one per command, asked with profile, region and [PROD];
denied from a subagent). `awsx classify` and a read fast path follow in a later part.

- **Depends on:** `core`
- **Recommends:** `k8s`, `obs`
- **Stability:** experimental
- **Domain / posture:** infrastructure / read-only

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Skills**

- `aws/skills/awsx` — control: guide · function: client · posture: read-only · model: execute · yields: declaration

**Rules**

- `aws/rules/27-aws` — control: guide · function: govern · yields: text

**Guard sections**

- `aws/guard.d/27-aws` — control: sensor · function: govern · decisions: deny 12 · ask 7 · yields: declaration

**Permission lists**

- `aws/permissions` — control: guide · function: govern · decisions: allow 1 · yields: config

**CLIs**

- `aws/bin/awsx` — function: client · posture: read-only · yields: n/a

**Doctor checks** (function: setup · posture: read-only; table below): `aws/doctor/aws-cli`, `aws/doctor/aws-identity`, `aws/doctor/aws-prod-re`, `aws/doctor/awsx-cli`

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

## Guides and sensors

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 3 of 3.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/27-aws.md` | read-only default, explicit --profile and --region, credentials never printed, secret minting for the human, secret values only through `\| awsx redact`, local config and sessions for the human, every AWS change one human-approved command (references/read-verbs.md) | `guard.d/27-aws.sh`, `guard.d/tests.sh` |
| guide | skill | `skills/awsx` | the awsx CLI: whoami first, explicit --profile and --region, reads only (references/read-verbs.md); secret values only through `--output json \| awsx redact` (references/secrets.md) | `skills/awsx/scripts/tests/run.sh`, `doctor_checks` |
| guide | permission | `permissions.toml` | awsx allowed | `permissions-vs-guard` |
| sensor | guard | `guard.d/27-aws.sh` | credential printing, credential files and secret minting denied (never yields), also when hidden in a form the walker cannot read; secret reads denied and env-carrying reads asked unless piped directly into bare awsx redact; configure set\|import\|add-model and eks update-kubeconfig denied; sso login\|logout, login, configure sso and logs tail --follow asked; every aws call not a read (references/read-verbs.md), deployment tools (cdk, sam, copilot, eb, serverless, cdktf, chalice, amplify, awscurl) and curl --aws-sigv4 asked with profile, region, [PROD] and bulk flags, denied from a subagent; unreadable aws calls (a $-word, a pipe rewriting code into a shell, an interpreter, ssh or docker string) counted as changes; two changes in one command or one in a loop, xargs, parallel, watch, find -exec, a trap, function or alias denied | `rules/27-aws.md` |
| sensor | test | `guard.d/tests.sh` | guard rows for every decision incl. wrapper, quoting, nesting, heredoc and loop bypasses, data-only heredocs and awsx classify strings, reads across services, one change asked (main) and denied (subagent), [PROD] and profile resolution, bulk flags, two changes and loops denied, and the infrastructure yield | `rules/27-aws.md` |
| sensor | test | `skills/awsx/scripts/tests/run.sh` | awsx against a fake aws: goldens, every logged argv on the allow-list, secret configure keys refused, ~/.aws never opened; awsx redact goldens per AWS secret shape, fail-closed on non-JSON, no fixture secret in any output | `skills/awsx` |
| sensor | test | `tests/run.sh` | this bundle's guard rows against core + aws only, then the skill suites | — |
| sensor | doctor | `doctor_checks` | the AWS CLI, awsx, the default profile's identity and aws.prod_re | `skills/awsx` |
| sensor | lint | `permissions-vs-guard` | each Bash allow rule of permissions.toml run through the guard: no allowed command the guard denies or asks | `permissions.toml` |

**Not covered:** Guard section 27 reads raw `aws` commands with a quote-aware walker (wrappers and prefixes such as aws-vault exec, sh -c / bash -c / eval strings, $( ), heredocs and literal echo fed to a shell, loops and { } bodies); a $VAR service or operation, a $-command word, odd quoting, code a pipe rewrites into a shell, and an aws word, aws-cli image or SDK name inside an interpreter, ssh or docker string count as changes (asked). It does not see commands in script files or heredoc files run later, make/npm/just targets, curl -K config files, what SDK code does beyond its name, or aliases and shell functions defined in an earlier command; IAM (a ReadOnlyAccess default profile) limits those. The read rule is a name convention (describe|list|get|… prefixes, references/read-verbs.md): a future read-named operation that acts would pass, and a new read asks until the list learns it. Reads pass to the provider (no allow) until the read fast path of a later part. awsx's own AWS CLI calls are proven read-only by the skill suite's allow-list log against a fake aws.

## Uninstall

Kept on uninstall: `~/.aws/**`

~/.aws is the AWS CLI's; uninstall removes only the rendered skill, the awsx link and the permission rules.
<!-- generated:end -->
