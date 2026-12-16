# AWS read recipes per service

Read recipes for the services incidents usually touch. Every command is a plain read with an
explicit `--profile` and `--region`, written so the guard's read fast path allows it without a
prompt (`references/read-verbs.md`): the plain word `aws`, nothing in front but
`AWS_PROFILE=`/`AWS_REGION=`, at most a pipe into `jq`, `head`, `grep` and the other stdin
filters, no `$VAR`, `$( )`, redirection or wrapper. Replace `P`, `R` and the resource names;
`example-dev`, `eu-west-1`, `i-0123456789abcdef0` and `123456789012` are placeholders.

Start every session with `awsx whoami --profile P --region R`. When you are unsure how a
command is decided, ask the installed guard without running it:

```bash
# hook: allow
awsx classify 'aws ecs update-service --cluster web --service api --force-new-deployment --profile P --region R'
awsx classify 'aws ecs describe-services --cluster web --services api --profile P --region R' --subagent
```

Rules that apply to every recipe:

- **Bound every read.** `--max-items` on lists (the CLI paginates for you otherwise and
  reads everything), a time window on logs, metrics, events and CloudTrail.
- **Globs are quoted.** An unquoted `*` (`Values=web-*`) is a word the shell would expand:
  quote it (`'Name=tag:Name,Values=web-*'`) to keep the fast path.
- **Times are literals.** `--start-time "$(date …)"` is a `$( )` and loses the fast path:
  compute the time in its own command first (`date -u +%Y-%m-%dT%H:%M:%SZ`, or epoch
  milliseconds for CloudWatch Logs: `date -u +%s000`) and paste the value.
- **Secret-bearing reads** (environment variables, parameters, user data, secret values) only
  as `--output json` without `--query`, piped straight into bare `awsx redact`; narrow with
  `jq` after it. `references/secrets.md` lists them.
- **Narrow with `jq`**, not `--query`, when the output may carry a secret; elsewhere either
  works.

## EC2

```bash
# hook: allow
aws ec2 describe-instances --instance-ids i-0123456789abcdef0 --profile P --region R | jq '.Reservations[].Instances[] | {InstanceId, State, StateReason, StateTransitionReason, InstanceType, LaunchTime}'
aws ec2 describe-instance-status --instance-ids i-0123456789abcdef0 --include-all-instances --profile P --region R | jq '.InstanceStatuses[] | {InstanceStatus, SystemStatus, Events}'
aws ec2 describe-instances --filters 'Name=tag:Name,Values=web-*' Name=instance-state-name,Values=running --max-items 50 --profile P --region R | jq -r '.Reservations[].Instances[] | [.InstanceId, .PrivateIpAddress, .State.Name] | @tsv'
aws ec2 describe-security-groups --group-ids sg-0123456789abcdef0 --profile P --region R | jq '.SecurityGroups[] | {GroupId, IpPermissions}'
aws ec2 describe-volumes --filters Name=attachment.instance-id,Values=i-0123456789abcdef0 --profile P --region R | jq '.Volumes[] | {VolumeId, State, Size, VolumeType}'
aws autoscaling describe-scaling-activities --auto-scaling-group-name web-asg --max-items 20 --profile P --region R | jq '.Activities[] | {StartTime, StatusCode, Description, Cause}'
```

- `StateReason` and `StateTransitionReason` explain a stop or termination; failed status
  checks plus scheduled `Events` point at the host.
- User data is a secret-bearing read, only through the pipe, and it keeps the provider's
  prompt even then:
  `aws ec2 describe-instance-attribute --instance-id i-0123456789abcdef0 --attribute userData --profile P --region R --output json | awsx redact`.
- A change can be checked first with `--dry-run` (EC2 only); the guard still asks for it.

## S3

```bash
# hook: allow
aws s3 ls s3://example-bucket/logs/2026/12/ --profile P --region R
aws s3api list-objects-v2 --bucket example-bucket --prefix logs/ --max-items 50 --profile P --region R | jq -r '.Contents[] | [.LastModified, .Size, .Key] | @tsv'
aws s3api head-object --bucket example-bucket --key logs/app.log --profile P --region R
aws s3api get-bucket-policy-status --bucket example-bucket --profile P --region R
aws s3api get-public-access-block --bucket example-bucket --profile P --region R
aws s3api get-bucket-versioning --bucket example-bucket --profile P --region R
aws s3api get-bucket-lifecycle-configuration --bucket example-bucket --profile P --region R
```

- `s3 cp|sync` downloads and `s3api get-object` write local files: they keep the provider's
  prompt. Read metadata (`head-object`) instead; ask the user before downloading an object.
- `--max-items` on `list-objects-v2`; never list a large bucket unbounded.

## IAM and access errors

```bash
# hook: allow
aws iam get-role --role-name app-task-role --profile P --region R | jq '.Role | {Arn, CreateDate, MaxSessionDuration, PermissionsBoundary, AssumeRolePolicyDocument}'
aws iam list-attached-role-policies --role-name app-task-role --profile P --region R
aws iam list-role-policies --role-name app-task-role --profile P --region R
aws iam get-role-policy --role-name app-task-role --policy-name inline-s3 --profile P --region R
aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::123456789012:role/app-task-role --action-names s3:GetObject --resource-arns arn:aws:s3:::example-bucket/data/x --profile P --region R | jq '.EvaluationResults[] | {EvalActionName, EvalDecision, MatchedStatements}'
```

- `simulate-principal-policy` answers "would this role be allowed": `explicitDeny` names a
  deny statement, `implicitDeny` means no statement allows it. It does not see SCPs of
  AWS Organizations or resource policies of other accounts: check those separately.
- An encoded authorization failure message is decoded with `sts decode-authorization-message`,
  which the guard counts as a change unless the user lists it in `aws.read_extra_re`.
- Access keys: `iam list-access-keys` shows key ids and their state, never secrets; creating
  or rotating keys is a secret-minting change the human runs in their own terminal.

## CloudWatch Logs (bounded)

```bash
# hook: allow
aws logs describe-log-groups --log-group-name-prefix /aws/lambda/api --max-items 20 --profile P --region R | jq -r '.logGroups[] | [.logGroupName, .retentionInDays, .storedBytes] | @tsv'
aws logs tail /aws/lambda/api --since 30m --format short --profile P --region R | awsx redact --text | tail -n 100
aws logs filter-log-events --log-group-name /aws/ecs/web --start-time 1765267200000 --end-time 1765270800000 --filter-pattern ERROR --max-items 100 --profile P --region R | jq -r '.events[].message' | awsx redact --text
```

- Always a window: `--since` for `logs tail` (never `--follow`, which asks), `--start-time`
  and `--end-time` (epoch milliseconds) plus `--max-items` for `filter-log-events`.
- Logs Insights (`logs start-query`) is billed by the data it scans and keeps the provider's
  prompt; prefer `filter-log-events` with a pattern. Results of a query the user started:
  `aws logs get-query-results --query-id ID --profile P --region R`.
- Log lines are free text: pipe them through `awsx redact --text` before they reach the reply.

## CloudWatch metrics and alarms

```bash
# hook: allow
aws cloudwatch describe-alarms --state-value ALARM --max-items 50 --profile P --region R | jq -r '.MetricAlarms[] | [.AlarmName, .StateUpdatedTimestamp, .StateReason] | @tsv'
aws cloudwatch describe-alarm-history --alarm-name api-5xx --history-item-type StateUpdate --max-items 20 --profile P --region R | jq -r '.AlarmHistoryItems[] | [.Timestamp, .HistorySummary] | @tsv'
aws cloudwatch get-metric-statistics --namespace AWS/Lambda --metric-name Errors --dimensions Name=FunctionName,Value=api --start-time 2026-12-09T08:00:00Z --end-time 2026-12-09T09:00:00Z --period 300 --statistics Sum --profile P --region R | jq -r '.Datapoints | sort_by(.Timestamp)[] | [.Timestamp, .Sum] | @tsv'
```

- A period of 60-300 s over the incident window; `get-metric-data` for several metrics at once.
  Metric API calls are billed per request beyond the free tier: a handful per investigation.

## ECS

```bash
# hook: allow
aws ecs describe-services --cluster web --services api --profile P --region R | jq '.services[] | {status, desiredCount, runningCount, pendingCount, deployments: [.deployments[] | {status, rolloutState, rolloutStateReason, taskDefinition}], events: .events[:10]}'
aws ecs list-tasks --cluster web --service-name api --desired-status STOPPED --max-items 10 --profile P --region R
aws ecs describe-tasks --cluster web --tasks arn:aws:ecs:eu-west-1:123456789012:task/web/0123456789abcdef --profile P --region R --output json | awsx redact | jq '.tasks[] | {lastStatus, stopCode, stoppedReason, containers: [.containers[] | {name, exitCode, reason}]}'
aws ecs describe-task-definition --task-definition api:42 --profile P --region R --output json | awsx redact | jq '.taskDefinition | {cpu, memory, containerDefinitions: [.containerDefinitions[] | {name, image, memory, essential}]}'
```

- The service `events` and the stopped task's `stoppedReason`, `stopCode` and container
  `exitCode` usually name the cause (an essential container exited, a failed health check,
  `CannotPullContainerError`, out of memory).
- Task definitions and tasks carry environment variables: always through `awsx redact`.

## EKS (describe only)

```bash
# hook: allow
aws eks describe-cluster --name platform --profile P --region R | jq '.cluster | {status, version, platformVersion, health, endpoint}'
aws eks list-nodegroups --cluster-name platform --profile P --region R
aws eks describe-nodegroup --cluster-name platform --nodegroup-name default --profile P --region R | jq '.nodegroup | {status, scalingConfig, health, releaseVersion}'
aws eks list-addons --cluster-name platform --profile P --region R
aws eks describe-addon --cluster-name platform --addon-name vpc-cni --profile P --region R | jq '.addon | {status, addonVersion, health}'
```

- These read the EKS control-plane API. Pods, events and logs inside the cluster are the
  `k8s` skill's (and the `k8s-triage` agent's), with an explicit `--context`.
- Writing a kubeconfig entry for a cluster and minting a cluster token are the human's: the
  guard denies both; the kubeconfig is human-managed (the `k8s` bundle's manual step).

## RDS

```bash
# hook: allow
aws rds describe-db-instances --db-instance-identifier app-db --profile P --region R | jq '.DBInstances[] | {DBInstanceStatus, Engine, EngineVersion, DBInstanceClass, MultiAZ, PendingModifiedValues, StorageType, AllocatedStorage}'
aws rds describe-events --source-type db-instance --source-identifier app-db --duration 1440 --max-items 50 --profile P --region R | jq -r '.Events[] | [.Date, .Message] | @tsv'
aws rds describe-pending-maintenance-actions --profile P --region R
aws cloudwatch get-metric-statistics --namespace AWS/RDS --metric-name FreeStorageSpace --dimensions Name=DBInstanceIdentifier,Value=app-db --start-time 2026-12-08T09:00:00Z --end-time 2026-12-09T09:00:00Z --period 3600 --statistics Minimum --profile P --region R
```

- `describe-events --duration` is in minutes (at most 14 days). Downloading a log file
  (`download-db-log-file-portion`) is not a read-named operation and asks.

## Lambda

```bash
# hook: allow
aws lambda get-function-configuration --function-name api --profile P --region R --output json | awsx redact | jq '{State, StateReason, LastUpdateStatus, LastUpdateStatusReason, Runtime, MemorySize, Timeout, LastModified}'
aws lambda list-versions-by-function --function-name api --max-items 10 --profile P --region R --output json | awsx redact | jq -r '.Versions[] | [.Version, .LastModified] | @tsv'
aws lambda get-alias --function-name api --name live --profile P --region R
aws lambda get-function-concurrency --function-name api --profile P --region R
aws logs tail /aws/lambda/api --since 30m --format short --profile P --region R | awsx redact --text | grep -E 'ERROR|Task timed out|Runtime.' | tail -n 50
```

- The configuration and the version list carry environment variables: always through
  `awsx redact`.
- `Errors`, `Throttles` and `Duration` in `AWS/Lambda` (see CloudWatch above) show when it
  started; `Task timed out` and `Runtime.` lines in the logs show why.
- `lambda invoke` is a change (it runs the function): the human decides.

## CloudFormation

```bash
# hook: allow
aws cloudformation describe-stack-events --stack-name app --max-items 30 --profile P --region R | jq -r '.StackEvents[] | [.Timestamp, .LogicalResourceId, .ResourceStatus, .ResourceStatusReason] | @tsv'
aws cloudformation describe-stacks --stack-name app --profile P --region R --output json | awsx redact | jq '.Stacks[] | {StackStatus, StackStatusReason, LastUpdatedTime, DriftInformation}'
aws cloudformation describe-stack-resources --stack-name app --profile P --region R | jq -r '.StackResources[] | [.LogicalResourceId, .ResourceType, .ResourceStatus] | @tsv'
aws cloudformation describe-stack-resource-drifts --stack-name app --stack-resource-drift-status-filters MODIFIED DELETED --profile P --region R
```

- The first `*_FAILED` event (oldest first) with its `ResourceStatusReason` is the cause;
  later failures are usually the rollback's consequences.
- `describe-stacks` carries the parameters: through `awsx redact`.
- `detect-stack-drift` starts a drift detection (not a read): the human runs it, you read the
  result with `describe-stack-resource-drifts`.

## CloudTrail (what changed)

```bash
# hook: allow
aws cloudtrail lookup-events --lookup-attributes AttributeKey=ResourceName,AttributeValue=app-db --start-time 2026-12-09T06:00:00Z --end-time 2026-12-09T09:00:00Z --max-items 50 --profile P --region R | jq -r '.Events[] | [.EventTime, .EventName, .Username] | @tsv'
aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=UpdateService --start-time 2026-12-09T06:00:00Z --max-items 20 --profile P --region R | jq -r '.Events[] | [.EventTime, .Username, (.Resources // [] | map(.ResourceName) | join(","))] | @tsv'
```

- `lookup-events` covers 90 days of management events in one region and is rate limited
  (about 2 requests per second): one attribute, one window, `--max-items`.

## Cost Explorer (billed per call)

```bash
# hook: allow
aws ce get-cost-and-usage --time-period Start=2026-11-01,End=2026-12-01 --granularity MONTHLY --metrics UnblendedCost --group-by Type=DIMENSION,Key=SERVICE --profile P --region us-east-1 | jq -r '[.ResultsByTime[].Groups[] | {k: .Keys[0], v: (.Metrics.UnblendedCost.Amount | tonumber)}] | sort_by(-.v)[:20][] | [.k, .v] | @tsv'
aws ce get-cost-and-usage --time-period Start=2026-12-01,End=2026-12-09 --granularity DAILY --metrics UnblendedCost --filter '{"Dimensions":{"Key":"SERVICE","Values":["Amazon Elastic Compute Cloud - Compute"]}}' --profile P --region us-east-1
```

- **Every Cost Explorer API request is billed** (USD 0.01 per request at the time of
  writing), unlike most reads. Make one or two calls with a monthly or daily granularity and
  a grouping; never call it in a loop or page through it. The Cost Explorer endpoint is in
  `us-east-1`.
- Costs lag by up to a day; say so when the window ends today.

## Proposing a change

The human decides every AWS change. Write it as **one** command (the guard denies two in one
line and any change in a loop) and hand it over with:

1. the exact command with `--profile` and `--region` (and `[PROD]` when the banner says so);
2. the expected effect and its blast radius: what restarts, is replaced, goes down, is deleted
   or costs money;
3. how to check it first, where the service has a way: EC2 `--dry-run`, `aws s3 … --dryrun`,
   a CloudFormation change set the human reviews, `--generate-cli-skeleton` to show the input;
4. the rollback command (the previous task definition revision, the previous Lambda alias
   version, the old desired count, the snapshot to restore);
5. where the lasting fix belongs: the stack, CDK app, Terraform module or service repository
   that owns the resource, so the next deploy does not undo the live change.

Example (the guard asks the human for this one command; from a subagent it is denied and
handed back):

```text
aws ecs update-service --cluster web --service api --task-definition api:41 --profile example-prod --region eu-west-1
  effect: rolls the service back to revision 41 (rolling deployment, minimumHealthyPercent 100: no downtime)
  [PROD] blast radius: every api task is replaced over ~5 minutes
  rollback: the same command with --task-definition api:42
  lasting fix: pin revision 41 in the service's CDK stack until 42 is fixed
```
