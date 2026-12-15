# AWS commands that print credentials or secret values

The single list the `aws` bundle's guard section (`guard.d/27-aws.sh`) quotes.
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
| `configure get aws_access_key_id\|aws_secret_access_key\|aws_session_token\|aws_security_token` (any case; also `profile.<p>.<key>` and `<p>.<key>` forms) | a stored key |
| `sts get-session-token` | temporary credentials |
| `sts assume-role*` (`assume-role`, `assume-role-with-saml`, `assume-role-with-web-identity`, `assume-root`) | temporary credentials |
| `sts get-federation-token` | temporary credentials |
| `sts get-web-identity-token` | a web identity token |
| `sso get-role-credentials` | temporary credentials for an SSO role |
| `eks get-token` | a bearer token for the cluster API |
| `eks-auth assume-role-for-pod-identity` | temporary credentials for a pod identity |
| `ecr get-login-password`, `ecr get-authorization-token` | a registry password / token |
| `ecr-public get-login-password`, `ecr-public get-authorization-token` | a registry password / token |
| `rds generate-db-auth-token` | an IAM database auth token |
| `codeartifact get-authorization-token` | a repository token |
| `codeartifact login` | writes a repository token into pip / npm / twine / … config (`--dry-run` prints it) |
| `s3 presign` | a pre-signed URL: a bearer credential for the object until it expires |
| `s3api create-session` | S3 Express session credentials |
| `s3control get-data-access` | S3 Access Grants temporary credentials |
| `redshift get-cluster-credentials*` (`get-cluster-credentials`, `get-cluster-credentials-with-iam`) | a database user and password |
| `redshift-serverless get-credentials` | a database user and password |
| `dsql generate-db-connect*auth-token` (`generate-db-connect-auth-token`, `generate-db-connect-admin-auth-token`) | a database auth token |
| `cognito-identity get-credentials-for-identity` | temporary credentials |
| `cognito-identity get-open-id-token*` (`get-open-id-token`, `get-open-id-token-for-developer-identity`) | an OpenID token |
| `cognito-idp initiate-auth`, `admin-initiate-auth`, `respond-to-auth-challenge`, `admin-respond-to-auth-challenge` | user pool ID, access and refresh tokens |
| `lightsail get-instance-access-details` | SSH key material or a password |
| `lightsail download-default-key-pair` | a private key |
| `lightsail get-relational-database-master-user-password` | the master password |
| `lightsail get-bucket-access-keys` | bucket access keys |
| `lightsail create-gui-session-access-details` | browser session URLs with credentials |
| `connect get-federation-token` | a federation token |
| `gamelift get-instance-access` | instance credentials |
| `gamelift get-compute-access` | temporary credentials |
| `gamelift get-compute-auth-token` | an auth token |
| `emr get-cluster-session-credentials` | session credentials |
| `emr-containers get-managed-endpoint-session-credentials` | session credentials |
| `finspace-data get-programmatic-access-credentials` | temporary credentials (the service is `finspace-data`, not `finspace`) |
| `finspace-data get-external-data-view-access-details` | temporary credentials |
| `datazone get-environment-credentials` | temporary credentials |
| `deadline assume-fleet-role-for-*`, `deadline assume-queue-role-for-*` | temporary credentials |
| `mwaa create-cli-token`, `mwaa create-web-login-token` | Airflow CLI / web tokens |
| `quicksight get-dashboard-embed-url`, `get-session-embed-url`, `generate-embed-url-for-registered-user`, `generate-embed-url-for-anonymous-user` | an embed URL carrying a bearer session (anyone holding it is signed in) |
| `emr-serverless get-dashboard-for-job-run` | a pre-signed dashboard URL (also creates it) |
| `acm export-certificate` | a certificate's private key |
| `apigateway get-api-key --include-value`, `apigateway get-api-keys --include-values` | API key values (the key `value` is not a secret-looking name, so `awsx redact` cannot mask it) |
| `appsync list-api-keys` | API keys (the key id is the key) |
| `pca-connector-scep get-challenge-password` | a SCEP challenge password |
| `codecommit credential-helper` | git credentials |
| `ecr get-login` (AWS CLI v1) | a `docker login -p <password>` command line |
| `location describe-key` | an Amazon Location API key (`Key`: a generic name `awsx redact` cannot mask) |
| `ivs get-stream-key`, `ivs batch-get-stream-key` | stream keys (`streamKey.value`) |
| `ivs-realtime get-ingest-configuration` | an ingest stream key (`streamKey`) |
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
| `glue get-connection`, `glue get-connections` (without `--hide-password`) | `ConnectionProperties.PASSWORD` (masked by the core key-name rule) |
| `cognito-idp describe-user-pool-client` | `UserPoolClient.ClientSecret` (masked by the core key-name rule) |
| `cognito-idp describe-identity-provider` | `IdentityProvider.ProviderDetails.client_secret` (core key-name rule) |
| `codepipeline get-job-details`, `codepipeline get-third-party-job-details` | `jobDetails.data.artifactCredentials` (temporary keys; core key-name rule) |
| `datazone get-connection --with-secret` (any prefix of the option; without it no secret is returned) | `connectionCredentials`, connection passwords (core key-name rule) |
| `storagegateway describe-chap-credentials` | `ChapCredentials[].SecretToAuthenticate*` (core key-name rule) |
| `mediapackage describe-channel`, `mediapackage list-channels` | `HlsIngest.IngestEndpoints[].Password` (core key-name rule) |
| `amplify get-app`, `list-apps`, `get-branch`, `list-branches` | `basicAuthCredentials` (base64 user:password; core key-name rule) |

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
- **Only the real redactor counts:** bare `awsx` or the link the bundle installs
  (`~/.local/bin/awsx`), not `./awsx` or another path, and not in a command that defines an
  `awsx` function or alias, assigns `PATH`, `BASH_ENV` or `ENV`, or sources a file.
- **Nothing may leave by another way:** a stdout redirection on the read (`> f`, `>&2`, `&> f`)
  and `--debug` (which logs the response on stderr) deny, unless stderr is discarded
  (`2>/dev/null`) or piped into the redactor too (`2>&1 | awsx redact`, `|& awsx redact`).
- The guard treats an argparse abbreviation of 4+ characters as the option (`--quer`, `--outp`,
  `--deb`, `--foll`, `--attr`). This is defensive: whether the CLI accepts a given
  abbreviation depends on its version, so the guard assumes it does.

## (c) Env / parameter-carrying reads — ask unless piped into bare `awsx redact`

| command | field (masked by `awsx redact`) |
|---|---|
| `lambda get-function`, `lambda get-function-configuration`, `lambda list-functions` | `Environment.Variables.*` |
| `ecs describe-task-definition` | `containerDefinitions[].environment[].value` |
| `ecs describe-tasks` | `overrides.containerOverrides[].environment[].value` |
| `batch describe-job-definitions`, `batch describe-jobs` | `environment[].value`, `eksProperties.podProperties.containers[].env[].value` |
| `apprunner describe-service` | `RuntimeEnvironmentVariables.*`, `RuntimeEnvironmentSecrets.*` |
| `codebuild batch-get-projects`, `codebuild batch-get-builds` | `environmentVariables[].value`, `exportedEnvironmentVariables[].value` |
| `cloudformation describe-stacks`, `cloudformation describe-change-set`, `cloudformation describe-stack-instance` | `Parameters[].ParameterValue`, `Parameters[].ResolvedValue` (NoEcho shows `****`; every other value is shown, and template parameters often carry secrets), `Outputs[].OutputValue` (masked too: most outputs are endpoints and ids, but nothing stops a stack exporting a secret, and the redactor cannot tell which; the `OutputKey` names stay, read one value with the human's approval) |
| `ec2 describe-instance-attribute --attribute userData` | `UserData.Value` (base64; shown as `<N bytes>`) |
| `ec2 describe-launch-template-versions` | `LaunchTemplateData.UserData` (base64; `<N bytes>`) |
| `autoscaling describe-launch-configurations` | `UserData` (base64; `<N bytes>`) |
| `lambda list-versions-by-function` | `Versions[].Environment.Variables.*` |
| `ec2 get-launch-template-data` | `LaunchTemplateData.UserData` (base64; `<N bytes>`) |
| `ec2 describe-spot-instance-requests`, `ec2 describe-spot-fleet-requests` | `LaunchSpecification(s).UserData` (base64; `<N bytes>`) |

These carry secrets in fields `awsx redact` does not mask yet, so the guard **always asks**
for them, piped into the redactor or not: the user approves each such read (a `--query` that
selects only fields without secrets keeps them out of the transcript):

| command | field (not masked) |
|---|---|
| `sagemaker describe-model`, `describe-training-job`, `describe-processing-job`, `describe-transform-job` | `Environment` maps |
| `glue get-job`, `glue get-jobs` | `DefaultArguments` |
| `emr describe-cluster` | `Configurations[].Properties` |
| `elasticbeanstalk describe-configuration-settings` | `OptionSettings[].Value` |
| `mwaa get-environment` | `AirflowConfigurationOptions` |
| `cloudfront-keyvaluestore get-key`, `list-keys` | the store's values (`Value`) |

Other values under secret-looking key names (`password`, `token`, `secret`, `api_key`,
`credential`, `auth`, `cert`, `dsn`, `connection_string`, …) are masked anywhere by the core
redactor, and `aws.redact_extra_re` adds token shapes of your own.

## What `awsx redact` masks

By key name (the core redactor), anywhere: values under secret-looking keys, as above.

By AWS shape (the AWS layer of `awsx.py`), keys and structure kept:

| shape | where it comes from |
|---|---|
| `SecretString`, `SecretBinary`; SSM `Value` unless `Type` is `String` or `StringList` | Secrets Manager, SSM (a missing or odd `Type` masks) <!-- pragma: allowlist secret --> |
| `Plaintext`, `PrivateKeyPlaintext`, `PasswordData`, `UserData`, `Base32StringSeed`, `QRCodePNG` (blobs shown as `<N bytes>`) | KMS, EC2, launch templates, IAM virtual MFA devices |
| `ParameterValue`, `ResolvedValue`, `OutputValue` | CloudFormation |
| `PreSharedKey`, `CustomerGatewayConfiguration`, `VpnConnectionDeviceSampleConfiguration` (whole) | EC2 Site-to-Site VPN |
| `HeaderValue` | CloudFront origin custom headers (origin shared secrets) |
| maps `Variables` (under `Environment`), `RuntimeEnvironmentVariables`, `RuntimeEnvironmentSecrets`, `environmentVariables` | Lambda, App Runner, Amplify |
| lists `environment[]`, `environmentVariables[]`, `exportedEnvironmentVariables[]`, `env[]` (each `value`) | ECS, Batch, CodeBuild, Batch on EKS |
| `value` / `Value` under `HeaderParameters`, `QueryStringParameters`, `BodyParameters`, `streamKey`, `streamKeys` | EventBridge connections and targets, IVS stream keys |
| `Properties` and `ResourceModel` when text (the resource as JSON), `streamKey` when text | Cloud Control, IVS real-time |
| `propertiesFileContent`, `connectorConfiguration`, `valueString`, `buildSpec`, `BuildCommand`, `StartCommand`, `UploadPolicySignature` | MSK Connect, Proton outputs, Amplify, App Runner, EC2 bundle tasks |
| `EmbedUrl`, `PreSignedUrl`, `attachmentPresignedUrl`, `uploadUrl` (whole) | bearer URLs: QuickSight, Mail Manager, Security Incident Response, Audit Manager |

By token shape, in every string value left after both: AWS access key ids (`AKIA…`, and the
temporary `ASIA…`), JWTs, PEM private-key blocks, URL userinfo (`scheme://user:pw@host`) and <!-- pragma: allowlist secret -->
the signing parameters of presigned URLs (`X-Amz-Signature`, `X-Amz-Credential`,
`X-Amz-Security-Token`, `Signature`, `Policy`, `Key-Pair-Id`, `AWSAccessKeyId`). A value under
a secret-looking key keeps only an exact `<N bytes>` size; any other text there is masked.
Anything the redactor cannot handle (not JSON, too deeply nested, an odd shape) prints only
`<N bytes redacted: …>`.

## Which reads the redactor proves

Beyond these lists, the read fast path keeps a generated list of secret-bearing reads
(`aws_sensre`: every read-named operation whose output has a member marked sensitive in the AWS
CLI's service models or named like a secret; `references/read-verbs.md` "Secret-bearing
reads"). The redactor masks by key and shape, so piping one of them into it is only safe when
it masks that operation's secrets. The guard therefore keeps a second, proven list
(`aws_redok`): a secret-bearing read runs without a prompt only as JSON piped straight into
bare `awsx redact` **and** when it is on that list. Piped into the redactor but not proven, it
**asks**; not piped, it passes to the provider's prompt as before.

The proof (`bundles/aws/tools/redact-proof.py`, run by the bundle's tests without the AWS CLI):
for every secret-bearing read it builds a JSON document from the text leaves under each secret
field of the models (`tools/redact-leaves.txt`, generated with the lists), each leaf its own
marker, runs it through the redactor and looks for surviving markers. Markers carry no token
shape, so only the key and shape rules above count. A surviving leaf is a **secret leaf**
unless the reviewed list `tools/redact-nonsecret.txt` names it as one of two kinds:

- **identity** — personal or organisation data: user and player names and ids, e-mail
  addresses, phone numbers, postal and network addresses, coordinates, locale, web sites, tax
  registration numbers. Sensitive, but it grants no access, and reading an account's users or
  contacts is what the agent was asked to do;
- **public** — identifiers and public material: account and OAuth client ids (the client
  secret is masked separately), key and team ids, issuers, public keys and fingerprints,
  algorithm names, enumerated codes and units.

Never on that list, whatever the field is called: free text (descriptions, comments, messages,
prompts, instructions, metadata), content and configuration (files, specs, schemas, templates,
code, queries, expressions, payloads, parameters), values of key-value data and URLs other than
a public web or profile page. One limit comes before the proof: the leaves it checks are the
secret hits of `tools/gen-read-lists.py` ([read-verbs.md](read-verbs.md#secret-bearing-reads)),
which never counts a member marked sensitive whose name is descriptive (a description, name,
title, message, comment, summary, label, note, reason, e-mail, address, phone). Such a member,
for example an Identity Store group's `Description` or a Lambda environment error `Message`,
stays visible after `awsx redact` even on a proven read: a secret someone typed into a
description is not caught. An operation with no surviving secret leaf is proven. With the
AWS CLI 2.24 models: 480 secret-bearing reads, 219 proven, 261 unproven (for example
`stepfunctions describe-execution` input and output, `opsworkscm describe-servers` engine
attributes, `appconfig` configuration content, `bedrock-agent` prompts). The list fails closed:
a read the models add later is unproven until the proof runs, and the test fails when the guard
grants a read whose secret leaf survives or when the list is not exactly the proven set.

## (d) Secret-minting mutations — denied: the human runs them in their own terminal

| command | mints |
|---|---|
| `iam create-access-key` | a long-lived access key pair |
| `iam create-service-specific-credential`, `iam reset-service-specific-credential` | a service password (CodeCommit, Keyspaces, Bedrock) |
| `iam create-virtual-mfa-device` | the MFA seed (and its QR code) |
| `ec2 create-key-pair` | an SSH private key |
| `kms generate-data-key*` (`generate-data-key`, `generate-data-key-pair`, `generate-data-key-pair-without-plaintext`, `generate-data-key-without-plaintext`) | a data key (plaintext half printed) |
| `sso-oidc create-token*` (`create-token`, `create-token-with-iam`) | an SSO access token |
| `lightsail create-key-pair` | an SSH private key |
| `lightsail create-bucket-access-key` | a bucket access key pair |
| `kms derive-shared-secret` | an ECDH shared secret |
| `sso-oidc register-client` | an OIDC client secret |
| `iot create-keys-and-certificate`, `iot create-provisioning-claim` | a device private key |
| `apigateway create-api-key`, `appsync create-api-key` | an API key |
| `cognito-idp create-user-pool-client --generate-secret` | an app client secret |
| `codecatalyst create-access-token` | a personal access token |
| `grafana create-workspace-api-key`, `grafana create-workspace-service-account-token` | a Grafana API key or token |
| `finspace-data reset-user-password` | a temporary password |
| `iotsecuretunneling open-tunnel`, `iotsecuretunneling rotate-tunnel-access-token` | tunnel access tokens |
| `ivschat create-chat-token`, `ivs-realtime create-participant-token` | a chat or stage token |

## Unreadable commands fail closed

The guard reads `aws` calls with a quote-aware walker, not a shell. When part of a command is
out of its sight — a `$VAR`, `$( )` or `{a,b}` service or operation, a `$`-command word
(`$c`, `${AWS:-aws}`), an interpreter or runner (`python3 -c`, `perl -e`, `node -e`, `awk`,
`.`/`source`, `make`, `docker run`, `uv run`, `su -c`, `script`, `ssh`, …), a shell running a
script file or stdin (`bash x.sh`, `echo '…' | bash`), `xargs`/`parallel` feeding the
operation, unbalanced quotes or deep nesting — it searches the command's code text for the
operation names of lists (a) and (d) and denies on a match, even when the repository owns
`infrastructure`; a list (b) name inside such a stage's own text denies after the repository
check. Text the engine proves is only written (a quoted heredoc to `cat > notes.md`, a
single-quoted `echo` argument) is not searched, and commands without such a stage
(`grep -rn get-session-token docs/`) are not either.

`s3 presign` makes no AWS call: a later change classification would treat it as a local read.
It is denied here all the same, because the URL it prints is a bearer credential; the list (a)
deny runs first and wins.

The guard section, not this page, is the sensor; its test rows quote these entries. When an
entry here and a row there disagree, the row is what runs: fix the page or the row in the
same change.
