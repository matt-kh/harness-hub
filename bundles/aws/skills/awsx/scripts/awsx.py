#!/usr/bin/env python3
"""Read-only AWS client for agents — stdlib only, python 3.9+.

Canonical invocation: `awsx <cmd>` (symlinked into ~/.local/bin, like `k8s`/`obs`).
Every AWS CLI call goes through one function, run_aws(), which:
  - refuses anything outside an explicit allow-list of (service, operation[, key]) tuples,
    so `aws configure get aws_secret_access_key|aws_access_key_id|aws_session_token` and
    every mutating operation are refused before a process starts (exit 3);
  - accepts no option but --profile and --region, and adds --no-cli-pager and, where the
    command takes it, --output json;
  - bounds the runtime with a timeout (AWSX_TIMEOUT, default 20 s).
awsx never opens a file under ~/.aws: it asks the AWS CLI for named, non-secret settings only.

Commands (run with no args, or -h, to print this text):
  whoami [--profile P] [--region R] [--json|--md]
                        Caller identity (account, ARN, user id), the account alias and the
                        configured region of the profile. Run it first.
  profiles [--json|--md]
                        Configured profiles with region, output, SSO start URL, SSO account
                        and role, role_arn and source_profile; never a key. Each profile is
                        flagged default and prod (rule below). No AWS API call.
  redact [--text]       stdin -> stdout filter, no AWS call. JSON in (an object, or an array
                        of objects) -> the same JSON with secret values masked: the core
                        key-name redactor plus AWS secret shapes (Secrets Manager
                        SecretString/SecretBinary, SSM Value unless Type is String or
                        StringList, KMS Plaintext/PrivateKeyPlaintext, EC2 PasswordData and
                        UserData, CloudFormation ParameterValue/ResolvedValue/OutputValue,
                        environment variable maps and lists, VPN PreSharedKey, CloudFront
                        HeaderValue, Cloud Control Properties, … — the awsx skill's
                        references/secrets.md lists them all), then the token shapes (access
                        key ids, JWTs, PEM keys, URL credentials, presigned-URL signatures) in
                        every string left. Keys and structure stay; text becomes
                        ***REDACTED***, base64 blobs `<N bytes>`. It masks by key and shape,
                        so the guard trusts the pipe only for the reads the redactor is
                        proven to mask (bundles/aws/tools/redact-proof.py).
                        Fails closed: anything else (text, a scalar, an array of scalars,
                        --query or --output text output, a document it cannot handle) prints
                        only `<N bytes redacted: ...>` and exits 0. --text: free-text mode
                        for logs (key=value, access key ids AKIA/ASIA, JWTs, PEM keys, URL
                        credentials); the guard never accepts it as the pipe that makes a
                        secret read safe.
  classify 'COMMAND' [--subagent] [--cwd DIR] [--json]
                        Ask the installed guard how it would decide COMMAND, without running
                        it: a PreToolUse Bash envelope ({cwd, tool_name, tool_input.command};
                        --subagent adds agent_id and agent_type) goes to the rendered guard
                        hook, and the answer prints as `decision: allow|ask|deny|pass` and
                        `reason: …` (pass = the guard has no opinion; the provider's own
                        permission rules decide). awsx holds no verb list of its own: the
                        guard is the single source of truth. The guard is AWSX_GUARD_BASH,
                        else the first rendered hook of ~/.claude/hooks, ~/.copilot/hooks,
                        ~/.gemini/hooks (guard-bash.sh). It answers in the neutral form:
                        on providers without "ask" (gemini, copilot) an ask becomes deny.
                        --cwd (default: the current directory) decides which repository's
                        .harness.toml applies. Text output unless --json. No AWS call, and
                        no guard journal line (HARNESS_LESSONS_JOURNAL=false).

Output: JSON when stdout is not a TTY (or --json), Markdown on a TTY (or --md).
Exit codes: 0 ok · 1 usage error (or a bad aws.prod_re / aws.redact_extra_re) · 2 access error (the AWS CLI is missing, not logged in,
the SSO session expired, an unknown profile, a timeout) · 3 refused by the allow-list.
classify: 0 the guard answered (whatever the decision: read it from the output) · 1 usage
error (an empty command, a missing --cwd directory) · 2 no guard to ask (not rendered, not
readable), or the guard failed, timed out or answered something unreadable. It never exits 3.

Banner on stderr (whoami): `profile=<p> account=<id> [PROD]`. The profile is --profile, else
AWS_PROFILE, else aws.default_profile, else `(default)` (the AWS CLI's own default). It is
[PROD] when
  1. its name matches HARNESS_AWS_PROD_RE (aws.prod_re, case-insensitive), or
  2. it is empty or unknown (not in `aws configure list-profiles`) and is not the configured
     aws.default_profile — awsx cannot tell what an unnamed or unlisted profile reaches.
Reads stay free on [PROD]; every remediation there is a suggestion for the human.

Config (env first, then the compiled harness config via HARNESS_CONFIG_JSON / HARNESS_HOME):
  HARNESS_AWS_PROD_RE [aws.prod_re]   default `(^|[-_.])(prod|production)($|[-_.])`
  HARNESS_AWS_DEFAULT_PROFILE [aws.default_profile]   default "" (the AWS CLI's default)
  HARNESS_AWS_REDACT_EXTRA_RE [aws.redact_extra_re]   extra Python regex of token shapes
                                      `redact` masks too (default "": built-in list only)
  AWSX_TIMEOUT                        seconds per AWS CLI call or guard run (20)
  AWSX_GUARD_BASH                     the guard hook `classify` asks (default: the rendered one)
Test hook: AWSX_AWS=PATH runs PATH instead of `aws` (the suite's fake).

Deliberately NOT implemented here: any AWS change (the human runs it), printing a credential,
reading ~/.aws. Fix a login problem with the manual steps: `harness steps` (aws-cli-install,
aws-sso-login).
"""
import argparse
import base64
import datetime
import json
import os
import re
import subprocess
import sys
from typing import Any, Dict, List, Optional, Tuple

# >>> harness_config
_HARNESS_CFG = None


def _harness_cfg_path():
    return os.environ.get("HARNESS_CONFIG_JSON") or os.path.join(
        os.environ.get("HARNESS_HOME") or os.path.expanduser("~/harness-hub"), "build", "config.json")


def cfg(key, default=None):
    """Dotted lookup in the compiled harness config, e.g. cfg("jira.url", "")."""
    global _HARNESS_CFG
    if _HARNESS_CFG is None:
        try:
            with open(_harness_cfg_path()) as fh:
                _HARNESS_CFG = json.load(fh)
        except (OSError, ValueError):
            _HARNESS_CFG = {}
        if not isinstance(_HARNESS_CFG, dict):
            _HARNESS_CFG = {}
    cur = _HARNESS_CFG
    for part in key.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return default
        cur = cur[part]
    return cur
# <<< harness_config


# --------------------------------------------------------------------------- redaction
# >>> redact
KEY_BODY = (r"(pass(word|wd)?|secret|token|api[-_]?key|private[-_]?key|access[-_]?key"
            r"|client[-_]?secret|credential|auth|cert(ificate)?|jwt|dsn"
            r"|connection[-_]?string)")
SECRET_KEY_RE = re.compile(r"(?i)" + KEY_BODY)
REDACTED = "***REDACTED***"
_TEXT_KEY_RE = re.compile(r"^(\s*[\w.-]*" + KEY_BODY + r"[\w.-]*\s*[:=]\s*)(.+)$", re.I)
# the anchored rule above only catches `key: value` lines; logs usually carry a timestamp
# and a level first, so the same key=value shape is redacted anywhere in the line too.
# An HTTP auth scheme word (`Authorization: Bearer X`) is consumed with the token after it,
# so the credential does not survive behind a masked scheme word. Accepted cost: a value
# that merely looks like a scheme word (`token=basic retry`) also masks the word after it.
_AUTH_SCHEME = r"(?:bearer|basic|token|digest|negotiate|api-?key|ssws|oauth)"
_TEXT_KEY_INLINE_RE = re.compile(
    r"(?P<key>[\w.-]*" + KEY_BODY + r"[\w.-]*)(?P<sep>\s*[:=]\s*)"
    r"(?P<val>\"[^\"]*\"|'[^']*'|" + _AUTH_SCHEME + r"\s+\S+|\S+)", re.I)
_AKIA_RE = re.compile(r"(?:AKIA|ASIA)[0-9A-Z]{16}")  # long-term and STS temporary key ids
_JWT_RE = re.compile(r"eyJ[\w-]+\.[\w-]+\.[\w-]+")
_PEM_RE = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----",
                     re.S)
_URLCRED_RE = re.compile(r"://[^/:@\s]+:[^@\s]+@")
# the only value a secret-looking key keeps: a byte size this walk (or the caller) wrote
_SIZE_RE = re.compile(r"<[0-9]+ bytes>")


def _secret_sizes(obj):
    """Replace a Secret's data/stringData values with '<N bytes>' (never the value)."""
    out = dict(obj)
    for field in ("data", "stringData"):
        blob = obj.get(field)
        if not isinstance(blob, dict):
            continue
        sized = {}
        for k, v in blob.items():
            if field == "data":
                try:
                    n = len(base64.b64decode(v or "", validate=False))
                except Exception:
                    n = len(v or "")
            else:
                n = len(v or "")
            sized[k] = "<%d bytes>" % n
        out[field] = sized
    return out


_EXTRA_WARNED: list = []


def _usable_extra(extra_re):
    """extra_re, or None when it is unset or matches the empty string (warned once)."""
    if extra_re is None or not extra_re.match(""):
        return extra_re
    if not _EXTRA_WARNED:
        _EXTRA_WARNED.append(True)
        sys.stderr.write("redact: extra pattern matches the empty string; ignored\n")
    return None


def redact_obj(obj, extra_re=None):
    """Walk a JSON structure: secret-ish keys -> ***REDACTED***, Secret data -> sizes.
    extra_re (compiled regex or None): its matches inside the remaining string values are
    redacted too, after key masking; Secret `<N bytes>` sizes are never passed to it."""
    return _redact_walk(obj, _usable_extra(extra_re))


def _redact_walk(obj, extra_re):
    if isinstance(obj, dict):
        sized = ()
        if obj.get("kind") == "Secret":
            obj = _secret_sizes(obj)
            sized = ("data", "stringData")
        out = {}
        for k, v in obj.items():
            if k in sized and isinstance(v, dict):
                out[k] = v  # byte sizes only: no value left to mask
            elif isinstance(v, (dict, list)):
                out[k] = _redact_walk(v, extra_re)
            elif SECRET_KEY_RE.search(str(k)) and v is not None and not (
                    isinstance(v, str) and _SIZE_RE.fullmatch(v)):
                out[k] = REDACTED
            else:
                out[k] = _redact_walk(v, extra_re)
        return out
    if isinstance(obj, list):
        return [_redact_walk(x, extra_re) for x in obj]
    if extra_re is not None and isinstance(obj, str):
        return extra_re.sub(REDACTED, obj)
    return obj


def redact_text(text, extra_re=None):
    """Redact free text / logs: key=value lines, AWS keys, JWTs, PEM blocks, URL creds.
    extra_re (compiled regex or None): its matches are redacted too, after the built-in
    rules, so a pattern naming a key or scheme word cannot hide what they would catch."""
    if not text:
        return text
    extra_re = _usable_extra(extra_re)
    text = _PEM_RE.sub(REDACTED, text)
    lines = []
    for line in text.split("\n"):
        m = _TEXT_KEY_RE.match(line)
        if m:
            line = m.group(1) + REDACTED
        else:
            line = _TEXT_KEY_INLINE_RE.sub(
                lambda x: x.group("key") + x.group("sep") + REDACTED, line)
        line = _AKIA_RE.sub(REDACTED, line)
        line = _JWT_RE.sub(REDACTED, line)
        line = _URLCRED_RE.sub("://***:***@", line)
        lines.append(line)
    text = "\n".join(lines)
    if extra_re is not None:
        text = extra_re.sub(REDACTED, text)
    return text
# <<< redact


# AWS structural layer (outside the synced block): AWS secret shapes the core key-name walk
# cannot see because their key names are generic (`Value`, `Plaintext`, `ParameterValue`,
# environment variable names). Applied to the parsed JSON before the core walk; it keeps every
# key and the structure and replaces values with the core placeholders: REDACTED for text,
# `<N bytes>` (decoded size, like a Kubernetes Secret's data) for base64 blobs. After the core
# walk every remaining string value goes through the token shapes (aws_token_shapes).
# references/secrets.md lists each shape; tools/redact-proof.py proves which secret-bearing
# reads they cover (the guard's redact-proven list).
AWS_BLOB_KEYS = frozenset([
    "SecretBinary",          # secretsmanager get-secret-value
    "Plaintext",             # kms decrypt / generate-data-key* / generate-random
    "PrivateKeyPlaintext",   # kms generate-data-key-pair*
    "PasswordData",          # ec2 get-password-data
    "UserData",              # ec2 describe-instance-attribute, launch templates and configurations
    "Base32StringSeed",      # iam virtual MFA device seed
    "QRCodePNG",             # iam virtual MFA device seed as a QR code
])
AWS_TEXT_KEYS = frozenset([
    "SecretString",          # secretsmanager get-secret-value / batch-get-secret-value
    "ParameterValue",        # cloudformation Parameters[] (NoEcho shows ****; the rest do not)
    "ResolvedValue",         # cloudformation Parameters[] resolved from SSM
    "OutputValue",           # cloudformation Outputs[]: stacks export endpoints, and some export secrets
    "PreSharedKey",          # ec2 describe-vpn-connections Options.TunnelOptions[]
    "CustomerGatewayConfiguration",               # ec2 describe-vpn-connections: XML with the tunnel keys
    "VpnConnectionDeviceSampleConfiguration",     # ec2 get-vpn-connection-device-sample-configuration
    "HeaderValue",           # cloudfront Origins.Items[].CustomHeaders.Items[] (origin shared secrets)
    "propertiesFileContent",  # kafkaconnect describe-worker-configuration
    "connectorConfiguration",  # kafkaconnect describe-connector (connector properties, credentials)
    "valueString",           # proton list-*-outputs
    "buildSpec",             # amplify apps and branches (build commands, inline variables)
    "BuildCommand",          # apprunner CodeConfigurationValues
    "StartCommand",          # apprunner code and image configuration
    "UploadPolicySignature",  # ec2 describe-bundle-tasks
    "EmbedUrl",              # quicksight get-*-embed-url (a bearer URL)
    "PreSignedUrl",          # mailmanager import jobs (a bearer URL)
    "attachmentPresignedUrl",  # security-ir case attachments (a bearer URL)
    "uploadUrl",             # auditmanager get-evidence-file-upload-url (a bearer URL)
])
# Text masked whole only when it is a string (elsewhere the same name is a structure)
AWS_STRING_KEYS = frozenset([
    "Properties",            # cloudcontrol ResourceDescription(s).Properties: the resource as JSON text
    "ResourceModel",         # cloudcontrol ProgressEvent.ResourceModel: the same
    "streamKey",             # ivs-realtime ingest configuration
])
# Environment variables. Maps whose every value is masked (the variable names stay):
AWS_ENV_MAPS = frozenset([
    "Variables",                     # lambda Environment.Variables (only under Environment)
    "RuntimeEnvironmentVariables",   # apprunner
    "RuntimeEnvironmentSecrets",     # apprunner
    "environmentVariables",          # amplify apps and branches
])
# Lists of {name, value} whose `value` is masked (an element of another shape is masked whole):
AWS_ENV_LISTS = frozenset([
    "environment",                   # ecs containerDefinitions[] / containerOverrides[], batch
    "environmentVariables",          # codebuild projects / builds
    "exportedEnvironmentVariables",  # codebuild batch-get-builds
    "env",                           # batch eksProperties.podProperties.containers[]
])
# Holders of key/value pairs: elements' `value`/`Value` masked (names stay), a plain map masked
# whole, a string masked whole.
AWS_VALUE_HOLDERS = frozenset([
    "HeaderParameters",       # events describe-connection, events/pipes targets
    "QueryStringParameters",  # the same
    "BodyParameters",         # events describe-connection
    "streamKey",              # ivs get-stream-key {value}
    "streamKeys",             # ivs batch-get-stream-key [{value}]
])
SSM_PLAIN_TYPES = frozenset(["String", "StringList"])
REDACT_NEEDS_JSON = ("<%d bytes redacted: awsx redact needs JSON — rerun with --output json "
                     "and without --query>")
# a presigned URL's signing parameters (S3, CloudFront signed URLs): the URL works for anyone
_PRESIGNED_RE = re.compile(r"(?i)([?&](?:X-Amz-(?:Signature|Credential|Security-Token)|Signature|Key-Pair-Id"
                           r"|AWSAccessKeyId|Policy)=)[^&\s\"'<>]+")


def _blob_size(v: Any) -> Any:
    if v is None:
        return None
    s = v if isinstance(v, str) else json.dumps(v)
    try:
        n = len(base64.b64decode(s, validate=False))
    except Exception:
        n = len(s.encode("utf-8"))
    return "<%d bytes>" % n


def _mask_all(v: Any) -> Any:
    """Every leaf value masked, keys and structure kept."""
    if isinstance(v, dict):
        return {k: _mask_all(x) for k, x in v.items()}
    if isinstance(v, list):
        return [_mask_all(x) for x in v]
    return None if v is None else REDACTED


def _mask_pairs(v: Any, field: str) -> Any:
    """A list of {name, value}-style records: `field` masked in each dict, anything else whole."""
    if not isinstance(v, list):
        return _mask_all(v)
    out: List[Any] = []
    for e in v:
        if isinstance(e, dict):
            e = aws_redact(e, "")
            out.append(dict(e, **{field: _mask_all(e[field])}) if field in e else e)
        else:
            out.append(_mask_all(e))
    return out


def _mask_holder(v: Any) -> Any:
    """AWS_VALUE_HOLDERS: {value}/[{Value}] records keep their other keys; a plain map or text is masked whole."""
    if isinstance(v, list):
        return [_mask_holder(e) for e in v]
    if isinstance(v, dict):
        hit = [f for f in ("value", "Value") if f in v]
        return dict(v, **{f: _mask_all(v[f]) for f in hit}) if hit else _mask_all(v)
    return _mask_all(v)


def _ssm_param(d: Dict[str, Any]) -> Dict[str, Any]:
    """An SSM parameter: Value masked unless Type says String/StringList (a missing or odd Type fails safe)."""
    t = d.get("Type")
    if "Value" in d and not (isinstance(t, str) and t in SSM_PLAIN_TYPES):
        d = dict(d)
        d["Value"] = _mask_all(d["Value"])
    return d


def aws_redact(obj: Any, parent: Optional[str] = None) -> Any:
    """Mask the AWS secret shapes in a parsed JSON document. `parent` is the key holding obj;
    None means the document root, where a --query-unwrapped Parameter or Environment may sit."""
    if isinstance(obj, list):
        return [aws_redact(x, parent) for x in obj]
    if not isinstance(obj, dict):
        return obj
    if parent in ("Parameter", "Parameters", None) or obj.get("Type") == "SecureString":
        obj = _ssm_param(obj)
    out: Dict[str, Any] = {}
    for k, v in obj.items():
        if k in AWS_BLOB_KEYS:
            if isinstance(v, dict) and "Value" in v:   # describe-instance-attribute: {"Value": b64}
                out[k] = dict(v, Value=_blob_size(v["Value"]))
            elif isinstance(v, (dict, list)):
                out[k] = _mask_all(v)
            else:
                out[k] = _blob_size(v)
        elif k in AWS_TEXT_KEYS or (k in AWS_STRING_KEYS and isinstance(v, str)):
            out[k] = _mask_all(v)
        elif k in AWS_VALUE_HOLDERS:
            out[k] = _mask_holder(v)
        elif k in AWS_ENV_MAPS and isinstance(v, dict) and (
                k != "Variables" or parent in ("Environment", None)):
            out[k] = _mask_all(v)
        elif k in AWS_ENV_LISTS and isinstance(v, list):
            out[k] = _mask_pairs(v, "value")
        else:
            out[k] = aws_redact(v, k)
    return out


def _token_shapes(s: str) -> str:
    """The core token shapes (PEM private keys, AKIA/ASIA key ids, JWTs, URL userinfo) plus
    presigned-URL signatures, applied to one string value."""
    s = _PEM_RE.sub(REDACTED, s)
    s = _AKIA_RE.sub(REDACTED, s)
    s = _JWT_RE.sub(REDACTED, s)
    s = _URLCRED_RE.sub("://***:***@", s)
    return _PRESIGNED_RE.sub(lambda m: m.group(1) + REDACTED, s)


def aws_token_shapes(obj: Any) -> Any:
    """Every string value (never a key) of a redacted document through _token_shapes."""
    if isinstance(obj, dict):
        return {k: aws_token_shapes(v) for k, v in obj.items()}
    if isinstance(obj, list):
        return [aws_token_shapes(x) for x in obj]
    return _token_shapes(obj) if isinstance(obj, str) else obj


def _redact_extra_re() -> "Optional[re.Pattern[str]]":
    src = os.environ.get("HARNESS_AWS_REDACT_EXTRA_RE") or cfg("aws.redact_extra_re") or ""
    try:
        return re.compile(str(src)) if src else None
    except re.error as e:
        raise AwsxError("aws.redact_extra_re is not a valid Python regex: %s "
                        "(HARNESS_AWS_REDACT_EXTRA_RE / aws.redact_extra_re; fix it in "
                        "local/harness.toml and run `harness apply`, or unset it)" % e, 1) from None


def redact_document(raw: str, extra: "Optional[re.Pattern[str]]") -> str:
    """JSON in -> redacted JSON out. Fails closed: anything that is not a JSON object, or a JSON
    array of objects, or that the walk cannot handle, becomes one line with its byte count and
    none of its content."""
    failed = REDACT_NEEDS_JSON % len(raw.encode("utf-8", "replace")) + "\n"
    try:
        obj = json.loads(raw)
        ok = isinstance(obj, dict) or (isinstance(obj, list) and all(isinstance(x, dict) for x in obj))
        if not ok:
            return failed
        return json.dumps(aws_token_shapes(redact_obj(aws_redact(obj), extra)), indent=2) + "\n"
    except Exception:  # bad JSON, too deep, an odd shape: fail closed, never a partial document
        return failed


DEFAULT_PROD_RE = r"(^|[-_.])(prod|production)($|[-_.])"
PROFILE_KEYS = ("region", "output", "sso_start_url", "sso_account_id", "sso_role_name",
                "role_arn", "source_profile")

# The allow-list: (service, operation) or, for `configure get`, (service, operation, key).
# Nothing else ever reaches the AWS CLI. Credential keys are absent on purpose.
ALLOWED = frozenset(
    [("sts", "get-caller-identity"), ("iam", "list-account-aliases"), ("configure", "list-profiles")]
    + [("configure", "get", k) for k in PROFILE_KEYS]
)
# Commands that print JSON and take --output; configure prints plain values.
JSON_SERVICES = frozenset(["sts", "iam"])
# The only options run_aws passes through, each with one value.
VALUE_OPTIONS = frozenset(["--profile", "--region"])
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.@+=,-]*$")

MANUAL_INSTALL = "manual step aws-cli-install (`harness steps`)"
MANUAL_LOGIN = "manual step aws-sso-login (`aws sso login --profile P`, run by you)"
LOGIN_RE = re.compile(
    r"Unable to locate credentials|Token has expired|token .*expired|SSO session .*expired|"
    r"ExpiredToken|InvalidClientTokenId|UnrecognizedClientException|Error loading SSO Token|"
    r"The SSO session associated with this profile|sso login", re.I)
PROFILE_RE = re.compile(r"config profile \(.*\) could not be found", re.I)


class AwsxError(Exception):
    """An error with its exit code: 1 usage, 2 access, 3 refused."""

    def __init__(self, msg: str, code: int) -> None:
        super().__init__(msg)
        self.code = code


class Refused(AwsxError):
    def __init__(self, msg: str) -> None:
        super().__init__(msg, 3)


def aws_bin() -> str:
    return os.environ.get("AWSX_AWS") or "aws"


def timeout_s() -> int:
    try:
        return max(1, int(os.environ.get("AWSX_TIMEOUT") or "20"))
    except ValueError:
        return 20


def prod_re() -> "re.Pattern[str]":
    pat = os.environ.get("HARNESS_AWS_PROD_RE") or cfg("aws.prod_re") or DEFAULT_PROD_RE
    try:
        return re.compile(pat, re.I)
    except re.error as e:
        raise AwsxError("aws.prod_re does not compile (%s): fix it in local/harness.toml and run "
                        "`harness apply`" % e, 1) from None


def default_profile() -> str:
    v = os.environ.get("HARNESS_AWS_DEFAULT_PROFILE")
    if v is None:
        v = cfg("aws.default_profile", "") or ""
    return str(v)


def check_argv(argv: List[str]) -> None:
    """Raise Refused unless argv is an allow-listed call with only --profile/--region options."""
    pos: List[str] = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a.startswith("-"):
            if a not in VALUE_OPTIONS:
                raise Refused("refused: option %s is not on awsx's allow-list (only --profile and --region)" % a)
            if i + 1 >= len(argv) or not NAME_RE.match(argv[i + 1]):
                raise Refused("refused: %s needs a plain name" % a)
            i += 2
            continue
        pos.append(a)
        i += 1
    if tuple(pos) not in ALLOWED:
        raise Refused("refused: `aws %s` is not on awsx's read allow-list; awsx never prints a "
                      "credential and never changes AWS (hand a change to the human as one command)"
                      % " ".join(pos))


def run_aws(argv: List[str], soft: bool = False) -> Tuple[int, str, str]:
    """The one chokepoint for every AWS CLI call. Returns (rc, stdout, stderr).

    Refuses (exit 3) anything off the allow-list; adds --no-cli-pager and --output json where
    valid; bounds the runtime. With soft=False a non-zero exit raises AwsxError.
    """
    argv = [str(a) for a in argv]
    check_argv(argv)
    cmd = [aws_bin()] + argv + ["--no-cli-pager"]
    if argv[0] in JSON_SERVICES:
        cmd += ["--output", "json"]
    env = dict(os.environ)
    env["AWS_PAGER"] = ""
    env["AWS_CLI_AUTO_PROMPT"] = "off"
    t = timeout_s()
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=t, env=env, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        raise AwsxError("aws %s timed out after %ds (AWSX_TIMEOUT)" % (" ".join(argv[:2]), t), 2) from None
    except FileNotFoundError:
        raise AwsxError("the AWS CLI (`%s`) is not on PATH: see %s" % (aws_bin(), MANUAL_INSTALL), 2) from None
    except OSError as e:
        raise AwsxError("cannot run the AWS CLI: %s; see %s" % (e, MANUAL_INSTALL), 2) from None
    if p.returncode != 0 and not soft:
        err = (p.stderr or "").strip()
        line = err.splitlines()[-1].strip() if err else "aws exited %d" % p.returncode
        if PROFILE_RE.search(err):
            raise AwsxError("unknown profile: %s — `awsx profiles` lists the configured ones" % line, 2)
        if LOGIN_RE.search(err):
            raise AwsxError("not logged in: %s — see %s" % (line, MANUAL_LOGIN), 2)
        raise AwsxError("aws %s failed: %s" % (" ".join(argv[:2]), line), 2)
    return p.returncode, p.stdout, p.stderr


def aws_json(argv: List[str], soft: bool = False) -> Dict[str, Any]:
    rc, out, _err = run_aws(argv, soft=soft)
    if rc != 0:
        return {}
    try:
        data = json.loads(out) if out.strip() else {}
    except ValueError:
        raise AwsxError("aws %s returned non-JSON output" % " ".join(argv[:2]), 2) from None
    return data if isinstance(data, dict) else {}


def configure_get(key: str, profile: str) -> str:
    args = ["configure", "get", key]
    if profile:
        args += ["--profile", profile]
    rc, out, _err = run_aws(args, soft=True)
    return out.strip() if rc == 0 else ""


def list_profiles() -> List[str]:
    _rc, out, _err = run_aws(["configure", "list-profiles"])
    return [ln.strip() for ln in out.splitlines() if ln.strip()]


def is_prod(profile: str, known: Optional[List[str]], default: str) -> bool:
    """The [PROD] rule: the name matches aws.prod_re, or it is empty/unknown and not the default."""
    if profile and prod_re().search(profile):
        return True
    if profile and default and profile == default:
        return False
    if not profile:
        return True
    return known is not None and profile not in known


def now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def emit(data: Dict[str, Any], md_lines: List[str], want_json: bool) -> None:
    if want_json:
        print(json.dumps(data, indent=2, sort_keys=True))
    else:
        print("\n".join(md_lines))


def resolve_profile(arg: Optional[str]) -> Tuple[str, str]:
    """(profile, source): --profile, else AWS_PROFILE, else aws.default_profile, else ''."""
    if arg:
        return arg, "flag"
    env = os.environ.get("AWS_PROFILE", "")
    if env:
        return env, "AWS_PROFILE"
    d = default_profile()
    if d:
        return d, "aws.default_profile"
    return "", "aws-cli-default"


def cmd_whoami(a: argparse.Namespace) -> int:
    profile, source = resolve_profile(a.profile)
    if profile and not NAME_RE.match(profile):
        raise AwsxError("invalid profile name: %r" % profile, 1)
    if a.region and not NAME_RE.match(a.region):
        raise AwsxError("invalid region: %r" % a.region, 1)
    prod_re()  # fail on a bad aws.prod_re before any call
    known = list_profiles()
    common: List[str] = []
    if profile:
        common += ["--profile", profile]
    if a.region:
        common += ["--region", a.region]
    ident = aws_json(["sts", "get-caller-identity"] + common)
    # The alias is a nicety: a role without iam:ListAccountAliases still gets its identity.
    aliases_doc = aws_json(["iam", "list-account-aliases"] + common, soft=True) if ident else {}
    aliases = aliases_doc.get("AccountAliases") or []
    configured_region = configure_get("region", profile)
    account = str(ident.get("Account") or "")
    prod = is_prod(profile, known, default_profile())
    shown = profile or "(default)"
    print("profile=%s account=%s%s" % (shown, account or "?", " [PROD]" if prod else ""), file=sys.stderr)
    data = {
        "command": "whoami",
        "generated_at": now(),
        "profile": shown,
        "profile_source": source,
        "known_profile": bool(profile) and profile in known,
        "prod": prod,
        "account": account,
        "arn": ident.get("Arn", ""),
        "user_id": ident.get("UserId", ""),
        "account_aliases": aliases,
        "region": a.region or configured_region,
        "configured_region": configured_region,
    }
    md = ["# awsx whoami — %s%s" % (shown, " [PROD]" if prod else ""), "",
          "| field | value |", "|---|---|"]
    for k in ("profile_source", "account", "account_aliases", "arn", "user_id", "region", "configured_region"):
        v = data[k]
        md.append("| %s | %s |" % (k, (", ".join(v) if isinstance(v, list) else v) or "-"))
    if prod:
        md += ["", "[PROD]: reads are free; every remediation is a suggestion for the human."]
    emit(data, md, a.json)
    return 0


def cmd_profiles(a: argparse.Namespace) -> int:
    names = list_profiles()
    default = default_profile()
    rows = []
    for n in names:
        if not NAME_RE.match(n):
            continue
        row: Dict[str, Any] = {"name": n}
        for k in PROFILE_KEYS:
            row[k] = configure_get(k, n)
        row["default"] = n == default
        row["prod"] = is_prod(n, names, default)
        rows.append(row)
    data = {"command": "profiles", "generated_at": now(), "default_profile": default, "profiles": rows}
    md = ["# awsx profiles (%d)" % len(rows), "",
          "| profile | region | sso account | sso role | role_arn | source | flags |",
          "|---|---|---|---|---|---|---|"]
    for r in rows:
        flags = " ".join(f for f, on in (("default", r["default"]), ("[PROD]", r["prod"])) if on)
        md.append("| %s | %s | %s | %s | %s | %s | %s |" % (
            r["name"], r["region"] or "-", r["sso_account_id"] or "-", r["sso_role_name"] or "-",
            r["role_arn"] or "-", r["source_profile"] or "-", flags or "-"))
    if default and default not in names:
        md += ["", "warning: aws.default_profile %r is not a configured profile" % default]
    emit(data, md, a.json)
    return 0


def cmd_redact(a: argparse.Namespace) -> int:
    extra = _redact_extra_re()  # fail on a bad aws.redact_extra_re before reading anything
    raw = sys.stdin.read()
    if a.text:
        out = redact_text(raw, extra)
        sys.stdout.write(out + ("\n" if out and not out.endswith("\n") else ""))
        return 0
    sys.stdout.write(redact_document(raw, extra))
    return 0


# classify: the rendered guard hooks, in the order they are looked for (claude, copilot, gemini;
# providers/<name>/provider.toml [targets.hooks] path). codex and opencode render no guard.
GUARD_HOOKS = ("~/.claude/hooks/guard-bash.sh", "~/.copilot/hooks/guard-bash.sh",
               "~/.gemini/hooks/guard-bash.sh")
DECISIONS = ("allow", "ask", "deny")
CLASSIFY_AGENT_ID = "awsx-classify"


def guard_path() -> str:
    """AWSX_GUARD_BASH, else the first rendered guard hook; AwsxError(2) when there is none."""
    env = os.environ.get("AWSX_GUARD_BASH")
    if env:
        if not os.path.isfile(env):
            raise AwsxError("AWSX_GUARD_BASH=%s is not a file; point it at a rendered guard-bash.sh "
                            "or unset it" % env, 2)
        return env
    for cand in GUARD_HOOKS:
        p = os.path.expanduser(cand)
        if os.path.isfile(p):
            return p
    raise AwsxError("no rendered guard hook (%s): run `harness apply` with a provider that has a "
                    "guard hook (claude, copilot, gemini), or set AWSX_GUARD_BASH" % ", ".join(GUARD_HOOKS), 2)


def guard_envelope(command: str, cwd: str, subagent: bool) -> Dict[str, Any]:
    """The neutral PreToolUse Bash input the guard reads (core/guard/tests/lib.sh t_input)."""
    env: Dict[str, Any] = {"hook_event_name": "PreToolUse", "tool_name": "Bash", "cwd": cwd,
                           "tool_input": {"command": command}}
    if subagent:
        env["agent_id"] = CLASSIFY_AGENT_ID
        env["agent_type"] = "general-purpose"
    return env


def ask_guard(guard: str, envelope: Dict[str, Any]) -> Tuple[str, str, str]:
    """Pipe the envelope into the guard; (decision, reason, stderr notes). Never runs the command:
    it reaches the guard as JSON data on stdin only."""
    env = dict(os.environ)
    env["HARNESS_LESSONS_JOURNAL"] = "false"   # a dry run is not an ask or deny to learn from
    t = timeout_s()
    try:
        p = subprocess.run(["bash", guard], input=json.dumps(envelope), capture_output=True,
                           text=True, timeout=t, env=env, cwd=envelope["cwd"])
    except subprocess.TimeoutExpired:
        raise AwsxError("the guard (%s) did not answer within %ds (AWSX_TIMEOUT)" % (guard, t), 2) from None
    except OSError as e:
        raise AwsxError("cannot run the guard %s: %s" % (guard, e), 2) from None
    notes = (p.stderr or "").strip()
    if p.returncode != 0:
        raise AwsxError("the guard (%s) exited %d: %s" % (guard, p.returncode,
                                                         notes.splitlines()[-1] if notes else "no message"), 2)
    out = (p.stdout or "").strip()
    if not out:
        return "pass", "", notes
    try:
        hso = json.loads(out).get("hookSpecificOutput") or {}
        decision = str(hso.get("permissionDecision") or "")
        reason = str(hso.get("permissionDecisionReason") or "")
    except (ValueError, AttributeError):
        raise AwsxError("the guard (%s) answered something that is not its JSON decision" % guard, 2) from None
    if decision not in DECISIONS:
        raise AwsxError("the guard (%s) answered an unknown decision %r" % (guard, decision), 2)
    return decision, reason, notes


def cmd_classify(a: argparse.Namespace) -> int:
    command = a.command
    if not command.strip():
        raise AwsxError("classify needs a non-empty command (quote it as one argument)", 1)
    cwd = os.path.abspath(a.cwd or os.getcwd())
    if not os.path.isdir(cwd):
        raise AwsxError("--cwd %s is not a directory" % a.cwd, 1)
    guard = guard_path()
    decision, reason, notes = ask_guard(guard, guard_envelope(command, cwd, a.subagent))
    caller = "subagent" if a.subagent else "main"
    if a.json:
        print(json.dumps({"command": "classify", "classified": command, "caller": caller, "cwd": cwd,
                          "guard": guard, "decision": decision, "reason": reason, "notes": notes},
                         indent=2, sort_keys=True))
        return 0
    print("decision: %s" % decision)
    if decision == "pass":
        reason = reason or "(none: the guard has no opinion; the provider's own permission rules decide)"
    print("reason: %s" % (reason or "-"))
    print("caller: %s" % caller)
    print("guard: %s" % guard)
    for ln in notes.splitlines():
        print("note: %s" % ln)
    return 0


def parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="awsx", description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", metavar="COMMAND")

    def fmt(sp: argparse.ArgumentParser) -> None:
        g = sp.add_mutually_exclusive_group()
        g.add_argument("--json", dest="json", action="store_true", default=None, help="JSON output")
        g.add_argument("--md", dest="json", action="store_false", help="Markdown output")

    w = sub.add_parser("whoami", help="caller identity, account alias, region and the [PROD] banner")
    w.add_argument("--profile", help="AWS profile (default: AWS_PROFILE, else aws.default_profile)")
    w.add_argument("--region", help="AWS region for the calls")
    fmt(w)
    w.set_defaults(func=cmd_whoami)
    pr = sub.add_parser("profiles", help="configured profiles and their non-secret settings")
    fmt(pr)
    pr.set_defaults(func=cmd_profiles)
    rd = sub.add_parser("redact", help="stdin -> stdout filter: AWS JSON with secrets masked (fails closed)")
    rd.add_argument("--text", action="store_true",
                    help="free-text mode (logs): the core text redactor; never accepted by the guard")
    rd.set_defaults(func=cmd_redact, json=True)
    cl = sub.add_parser("classify", help="how the installed guard would decide a command (never runs it)")
    cl.add_argument("command", help="the shell command, quoted as one argument")
    cl.add_argument("--subagent", action="store_true", help="classify it as a subagent call (agent_id set)")
    cl.add_argument("--cwd", help="the directory the command would run in (default: the current one)")
    cl.add_argument("--json", action="store_true", help="JSON output (default: text)")
    cl.set_defaults(func=cmd_classify)
    return p


def main(argv: List[str]) -> int:
    p = parser()
    if not argv:
        p.print_help()
        return 1
    a = p.parse_args(argv)
    if not getattr(a, "func", None):
        p.print_help()
        return 1
    if getattr(a, "json", None) is None:
        a.json = not sys.stdout.isatty()
    try:
        return int(a.func(a))
    except AwsxError as e:
        print("awsx: %s" % e, file=sys.stderr)
        return e.code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
