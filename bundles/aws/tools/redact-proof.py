#!/usr/bin/env python3
"""Prove which secret-bearing reads `awsx redact` masks: the guard's redact-proven list.

Dev-only and test-only: never rendered, installed or run by the guard. Stdlib only, python 3.9+.
Needs no AWS CLI and no models: it reads the generated tools/redact-leaves.txt.

  redact-proof.py                 print the `local aws_redok='…'` block section 27 embeds, and
                                  on stderr every unproven operation with its surviving secret leaves
  redact-proof.py --check FILE    exit 1 unless FILE's aws_redok is exactly the proven set, every
                                  operation of FILE's aws_sensre has its leaves in redact-leaves.txt,
                                  and every MUST_MASK shape is masked

The proof, per operation of redact-leaves.txt (the text leaves under each secret hit the AWS CLI
models mark, see gen-read-lists.py):
1. build a JSON document holding every leaf path, each with its own marker string (a list holds
   one element, a map one key);
2. run it through awsx's JSON redactor (redact_document, the code `awsx redact` runs);
3. every marker still in the output is a surviving leaf. It is a SECRET leaf unless
   tools/redact-nonsecret.txt (reviewed by hand) names it as identity or descriptive data.
An operation with no surviving secret leaf is proven; only proven operations take the guard's
redact fast path. Every other secret-bearing read asks even when piped into `awsx redact`, and a
read the models add later is unproven until this proof runs: the list fails closed.
The markers carry no token shape, so only the key- and structure-based rules count as proof.

Exit: 0 ok · 1 --check found a difference or a leak · 2 usage error or unreadable input.
"""
import argparse
import difflib
import importlib.util
import json
import os
import re
import sys
from typing import Any, Dict, List, Set, Tuple

HERE = os.path.dirname(os.path.abspath(__file__))
LEAVES = os.path.join(HERE, "redact-leaves.txt")
NONSECRET = os.path.join(HERE, "redact-nonsecret.txt")
AWSX = os.path.join(HERE, "..", "skills", "awsx", "scripts", "awsx.py")
WRAP = 98
TOK = re.compile(r"\[\]|\{\}|[^.\[\]{}]+")
MARK = "LEAF-MARK-%05d"
# Shapes the guard's hand-written secret gates rely on (references/secrets.md), proven on every
# run whether or not the models mark them: one (label, path) per shape; each must be masked.
MUST_MASK = (
    ("secretsmanager get-secret-value", "SecretString"),
    ("secretsmanager get-secret-value", "SecretBinary"),
    ("ssm get-parameter (no Type)", "Parameter.Value"),
    ("ssm get-parameters", "Parameters[].Value"),
    ("kms decrypt", "Plaintext"),
    ("ec2 get-password-data", "PasswordData"),
    ("ec2 describe-instance-attribute", "UserData.Value"),
    ("lambda get-function-configuration", "Environment.Variables{}"),
    ("lambda get-function", "Configuration.Environment.Variables{}"),
    ("ecs describe-task-definition", "taskDefinition.containerDefinitions[].environment[].value"),
    ("ecs describe-tasks", "tasks[].overrides.containerOverrides[].environment[].value"),
    ("batch describe-job-definitions", "jobDefinitions[].containerProperties.environment[].value"),
    ("batch describe-jobs (eks)", "jobs[].eksProperties.podProperties.containers[].env[].value"),
    ("codebuild batch-get-projects", "projects[].environment.environmentVariables[].value"),
    ("codebuild batch-get-builds", "builds[].exportedEnvironmentVariables[].value"),
    ("apprunner describe-service", "Service.SourceConfiguration.ImageRepository.ImageConfiguration"
                                   ".RuntimeEnvironmentVariables{}"),
    ("amplify get-app", "app.environmentVariables{}"),
    ("cloudformation describe-stacks", "Stacks[].Parameters[].ParameterValue"),
    ("cloudformation describe-stacks", "Stacks[].Outputs[].OutputValue"),
    ("ec2 describe-vpn-connections", "VpnConnections[].Options.TunnelOptions[].PreSharedKey"),
    ("ec2 describe-vpn-connections", "VpnConnections[].CustomerGatewayConfiguration"),
    ("cloudfront get-distribution-config", "DistributionConfig.Origins.Items[].CustomHeaders.Items[].HeaderValue"),
    ("cloudcontrol get-resource", "ResourceDescription.Properties"),
    ("kafkaconnect describe-worker-configuration", "latestRevision.propertiesFileContent"),
    ("events describe-connection", "AuthParameters.InvocationHttpParameters.HeaderParameters[].Value"),
    ("proton list-environment-outputs", "outputs[].valueString"),
)


def load_awsx() -> Any:
    os.environ.setdefault("HARNESS_CONFIG_JSON", os.devnull)
    spec = importlib.util.spec_from_file_location("awsx_proof", AWSX)
    if spec is None or spec.loader is None:
        raise SystemExit("redact-proof: cannot load %s" % AWSX)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def read_leaves(path: str = LEAVES) -> Dict[str, List[str]]:
    """SVC:OP -> its leaf paths (redact-leaves.txt: an operation line, then indented paths)."""
    ops: Dict[str, List[str]] = {}
    cur = None
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("#") or not line.strip():
                continue
            if line.startswith(" "):
                if cur is None:
                    raise SystemExit("redact-proof: %s: a path before any operation" % path)
                ops[cur].append(line.strip())
            else:
                cur = line.strip()
                ops[cur] = []
    return ops


def read_nonsecret(path: str = NONSECRET) -> Tuple[Set[str], Set[Tuple[str, str]]]:
    """(leaf names allowed anywhere, (SVC:OP, PATH) leaves allowed in one operation)."""
    names: Set[str] = set()
    leaves: Set[Tuple[str, str]] = set()
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.split("#", 1)[0].strip()
            if not line:
                continue
            parts = line.split()
            if len(parts) == 1:
                names.add(parts[0])
            elif len(parts) == 2 and ":" in parts[0]:
                leaves.add((parts[0], parts[1]))
            else:
                raise SystemExit("redact-proof: %s: cannot read the line %r" % (path, line))
    return names, leaves


def leaf_name(path: str) -> str:
    names = [t for t in TOK.findall(path) if t not in ("[]", "{}")]
    return names[-1] if names else ""


def build(paths: List[str]) -> Tuple[Any, Dict[str, str]]:
    """One JSON document holding every path, each leaf its own marker -> (document, marker -> path)."""
    root: Dict[str, Any] = {}
    marks: Dict[str, str] = {}
    for i, path in enumerate(paths):
        mark = MARK % i
        marks[mark] = path
        toks = TOK.findall(path)
        cur: Any = root
        for j, tok in enumerate(toks):
            last = j == len(toks) - 1
            fresh: Any = mark if last else ([] if toks[j + 1] == "[]" else {})
            if tok == "[]":
                if last:
                    cur.append(mark)
                    break
                if not cur:
                    cur.append(fresh)
                cur = cur[0]
            else:
                key = "k" if tok == "{}" else tok
                if last or key not in cur:
                    cur[key] = fresh
                cur = cur[key]
    return root, marks


def survivors(awsx: Any, paths: List[str]) -> List[str]:
    """The paths whose marker is still in `awsx redact`'s output."""
    if not paths:
        return []
    doc, marks = build(paths)
    out = awsx.redact_document(json.dumps(doc), None)
    return sorted({marks[m] for m in re.findall(r"LEAF-MARK-\d{5}", out)})


def prove(awsx: Any, ops: Dict[str, List[str]], names: Set[str],
          allowed: Set[Tuple[str, str]]) -> Tuple[List[str], Dict[str, List[str]]]:
    """(proven SVC:OP list, unproven SVC:OP -> its surviving secret leaves)."""
    proven: List[str] = []
    leaks: Dict[str, List[str]] = {}
    for op in sorted(ops):
        bad = [p for p in survivors(awsx, ops[op]) if leaf_name(p) not in names and (op, p) not in allowed]
        if bad:
            leaks[op] = bad
        else:
            proven.append(op)
    return proven, leaks


def redok_block(tokens: List[str]) -> str:
    """The `local aws_redok='…'` assignment exactly as section 27 embeds it."""
    lines: List[str] = []
    cur = ""
    for t in tokens:
        if cur and len(cur) + 1 + len(t) > WRAP:
            lines.append(cur)
            cur = ""
        cur += " " + t
    if cur:
        lines.append(cur)
    return "local aws_redok='\n" + "\n".join(lines) + "\n'\n"


def guard_list(text: str, name: str) -> str:
    m = re.search(r"^local %s='\n.*?^'\n" % name, text, re.M | re.S)
    if not m:
        raise SystemExit("redact-proof: no `local %s='` block in the guard file" % name)
    return m.group(0)


def check(path: str, awsx: Any, ops: Dict[str, List[str]], proven: List[str],
          leaks: Dict[str, List[str]]) -> int:
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except OSError as e:
        print("redact-proof: cannot read %s: %s" % (path, e), file=sys.stderr)
        return 2
    rc = 0
    have = guard_list(text, "aws_redok")
    granted = set(have.split("'")[1].split())
    for op in sorted(granted & set(leaks)):
        rc = 1
        print("LEAK %s is in aws_redok but awsx redact leaves secret leaves: %s" % (op, ", ".join(leaks[op])))
    want = redok_block(proven)
    if have != want:
        rc = 1
        sys.stdout.writelines(difflib.unified_diff(have.splitlines(True), want.splitlines(True),
                                                   "%s (aws_redok)" % path, "proven (aws_redok)"))
    sens = set(guard_list(text, "aws_sensre").split("'")[1].split())
    if sens != set(ops):
        rc = 1
        print("aws_sensre and redact-leaves.txt differ: only in the guard: %s; only in the leaves: %s — "
              "regenerate both with tools/gen-read-lists.py"
              % (" ".join(sorted(sens - set(ops))) or "-", " ".join(sorted(set(ops) - sens)) or "-"))
    for label, p in MUST_MASK:
        if survivors(awsx, [p]):
            rc = 1
            print("LEAK %s: awsx redact leaves %s unmasked (MUST_MASK)" % (label, p))
    print("%s: %d secret-bearing reads, %d proven (aws_redok), %d unproven (ask even when piped "
          "into awsx redact), %d must-mask shapes: %s"
          % (path, len(ops), len(proven), len(leaks), len(MUST_MASK), "ok" if rc == 0 else "FAILED"))
    return rc


def main(argv: List[str]) -> int:
    p = argparse.ArgumentParser(prog="redact-proof.py", description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--check", metavar="FILE", help="check aws_redok in this guard section (27-aws.sh)")
    a = p.parse_args(argv)
    try:
        ops = read_leaves()
        names, allowed = read_nonsecret()
    except OSError as e:
        print("redact-proof: %s" % e, file=sys.stderr)
        return 2
    awsx = load_awsx()
    proven, leaks = prove(awsx, ops, names, allowed)
    if a.check:
        return check(a.check, awsx, ops, proven, leaks)
    sys.stdout.write(redok_block(proven))
    for op in sorted(leaks):
        print("unproven %s: %s" % (op, " ".join(leaks[op])), file=sys.stderr)
    print("%d secret-bearing reads: %d proven, %d unproven" % (len(ops), len(proven), len(leaks)), file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
