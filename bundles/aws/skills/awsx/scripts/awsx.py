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

Output: JSON when stdout is not a TTY (or --json), Markdown on a TTY (or --md).
Exit codes: 0 ok · 1 usage error · 2 access error (the AWS CLI is missing, not logged in,
the SSO session expired, an unknown profile, a timeout) · 3 refused by the allow-list.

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
  AWSX_TIMEOUT                        seconds per AWS CLI call (20)
Test hook: AWSX_AWS=PATH runs PATH instead of `aws` (the suite's fake).

Deliberately NOT implemented here: any AWS change (the human runs it), printing a credential,
reading ~/.aws. Fix a login problem with the manual steps: `harness steps` (aws-cli-install,
aws-sso-login).
"""
import argparse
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
    if a.json is None:
        a.json = not sys.stdout.isatty()
    try:
        return int(a.func(a))
    except AwsxError as e:
        print("awsx: %s" % e, file=sys.stderr)
        return e.code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
