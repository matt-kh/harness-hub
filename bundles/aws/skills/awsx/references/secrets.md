# AWS commands that print credentials or secret values

The single list the `aws` bundle's guard section (`27-aws`, a later part of this bundle) quotes.
Each entry is `<service> <operation>`; `*` is a glob over the rest of the operation name.
**Verify against `aws <svc> help`** (and `aws <svc> <op> help`) before relying on an entry:
the AWS CLI adds operations with every release, so a missing entry is a gap to report, not
permission.

Four classes, by what the guard does with them:

| class | guard decision | why |
|---|---|---|
| (a) credential printing | **deny**, always (never-yields: it protects the developer's own credentials) | the output is a credential; no redaction can make it useful and safe |
| (b) secret-value reads | **deny** unless the whole output is piped into bare `awsx redact` | the output is a secret value; the structure around it is useful |
| (c) env / parameter-carrying reads | **ask** unless piped into bare `awsx redact` | ordinary describe calls whose output often embeds secrets |
| (d) secret-minting mutations | **deny**: the human runs them in their own terminal | they create a credential and print it once |

## (a) Credential printing — always denied

| command | prints |
|---|---|
| `configure export-credentials` | the profile's resolved access key, secret and session token |
| `configure get aws_access_key_id\|aws_secret_access_key\|aws_session_token` (also `profile.<p>.<key>` and `<p>.<key>` forms) | a stored key |
| `sts get-session-token` | temporary credentials |
| `sts assume-role*` (`assume-role`, `assume-role-with-saml`, `assume-role-with-web-identity`, `assume-root`) | temporary credentials |
| `sts get-federation-token` | temporary credentials |
| `sts get-web-identity-token` | a web identity token |
| `sso get-role-credentials` | temporary credentials for an SSO role |
| `eks get-token` | a bearer token for the cluster API |
| `ecr get-login-password`, `ecr get-authorization-token` | a registry password / token |
| `ecr-public get-login-password`, `ecr-public get-authorization-token` | a registry password / token |
| `rds generate-db-auth-token` | an IAM database auth token |
| `codeartifact get-authorization-token` | a repository token |
| `redshift get-cluster-credentials*` (`get-cluster-credentials`, `get-cluster-credentials-with-iam`) | a database user and password |
| `redshift-serverless get-credentials` | a database user and password |
| `dsql generate-db-connect*auth-token` (`generate-db-connect-auth-token`, `generate-db-connect-admin-auth-token`) | a database auth token |
| `cognito-identity get-credentials-for-identity` | temporary credentials |
| `cognito-identity get-open-id-token*` (`get-open-id-token`, `get-open-id-token-for-developer-identity`) | an OpenID token |
| `lightsail get-instance-access-details` | SSH key material or a password |
| `lightsail download-default-key-pair` | a private key |
| `lightsail get-relational-database-master-user-password` | the master password |
| `connect get-federation-token` | a federation token |
| `gamelift get-instance-access` | instance credentials |
| `gamelift get-compute-access` | temporary credentials |
| `gamelift get-compute-auth-token` | an auth token |
| `emr get-cluster-session-credentials` | session credentials |
| `finspace get-programmatic-access-credentials` | temporary credentials |
| `datazone get-environment-credentials` | temporary credentials |
| `codecommit credential-helper` | git credentials |
| `history show` | past commands with their full output, credentials included |

## (b) Secret-value reads — denied unless piped into bare `awsx redact`

| command | secret field (masked by `awsx redact`) |
|---|---|
| `secretsmanager get-secret-value` | `SecretString`, `SecretBinary` |
| `secretsmanager batch-get-secret-value` | `SecretValues[].SecretString`, `SecretValues[].SecretBinary` |
| `ssm get-parameter` | `Parameter.Value` (masked unless `Type` is `String`/`StringList`; a missing `Type` is masked) |
| `ssm get-parameters` | `Parameters[].Value` (same rule) |
| `ssm get-parameters-by-path` | `Parameters[].Value` (same rule) |
| `ssm get-parameter-history` | `Parameters[].Value` (same rule) |
| `kms decrypt` | `Plaintext` (base64; `<N bytes>`) |
| `kms generate-random` | `Plaintext` (base64; `<N bytes>`) |
| `ec2 get-password-data` | `PasswordData` (base64; shown as `<N bytes>`) |
| `secretsmanager get-random-password` | `RandomPassword` (no AWS change, but a fresh secret; masked by the core key-name rule) |

The guard's gate for these, and for class (c), is the pipe `| awsx redact` with no
argument; it also requires `--output json` (or no `--output`) and no `--query`:

- `--query` can rename or unwrap keys (`--query 'Parameter.Value'`, `--query '{v: SecretString}'`),
  and `awsx redact` masks by key and structure. A bare string or an array of strings is
  refused (`<N bytes redacted: …>`), but a renamed key inside an object cannot be recognised.
- `--output text|table|yaml|yaml-stream` drops the keys; `awsx redact` refuses non-JSON input,
  so the command would print nothing useful anyway.
- **`awsx redact --text` never satisfies the gate.** It is the core free-text redactor for
  logs (`key=value`, access key ids, JWTs, PEM blocks, URL credentials); on `--output text` it
  has no key to go by and lets a SecureString value through (the skill suite asserts this).

## (c) Env / parameter-carrying reads — ask unless piped into bare `awsx redact`

| command | field (masked by `awsx redact`) |
|---|---|
| `lambda get-function`, `lambda get-function-configuration`, `lambda list-functions` | `Environment.Variables.*` |
| `ecs describe-task-definition` | `containerDefinitions[].environment[].value` |
| `ecs describe-tasks` | `overrides.containerOverrides[].environment[].value` |
| `batch describe-job-definitions`, `batch describe-jobs` | `environment[].value` |
| `apprunner describe-service` | `RuntimeEnvironmentVariables.*`, `RuntimeEnvironmentSecrets.*` |
| `codebuild batch-get-projects`, `codebuild batch-get-builds` | `environmentVariables[].value` |
| `cloudformation describe-stacks`, `cloudformation describe-change-set`, `cloudformation describe-stack-instance` | `Parameters[].ParameterValue`, `Parameters[].ResolvedValue` (NoEcho shows `****`; every other value is shown, and template parameters often carry secrets) |
| `ec2 describe-instance-attribute --attribute userData` | `UserData.Value` (base64; shown as `<N bytes>`) |
| `ec2 describe-launch-template-versions` | `LaunchTemplateData.UserData` (base64; `<N bytes>`) |
| `autoscaling describe-launch-configurations` | `UserData` (base64; `<N bytes>`) |

Other values under secret-looking key names (`password`, `token`, `secret`, `api_key`,
`credential`, `auth`, `cert`, `dsn`, `connection_string`, …) are masked anywhere by the core
redactor, and `aws.redact_extra_re` adds token shapes of your own.

## (d) Secret-minting mutations — denied: the human runs them in their own terminal

| command | mints |
|---|---|
| `iam create-access-key` | a long-lived access key pair |
| `iam create-service-specific-credential` | a service password (CodeCommit, Keyspaces, Bedrock) |
| `ec2 create-key-pair` | an SSH private key |
| `kms generate-data-key*` (`generate-data-key`, `generate-data-key-pair`, `generate-data-key-pair-without-plaintext`, `generate-data-key-without-plaintext`) | a data key (plaintext half printed) |
| `sso-oidc create-token*` (`create-token`, `create-token-with-iam`) | an SSO access token |
| `lightsail create-key-pair` | an SSH private key |

The guard section, not this page, is the sensor; its test rows quote these entries. When an
entry here and a row there disagree, the row is what runs: fix the page or the row in the
same change.
