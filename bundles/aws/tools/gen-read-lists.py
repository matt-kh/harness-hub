#!/usr/bin/env python3
"""Regenerate the lists of guard section 27 (bundle aws) that come from the AWS CLI's models.

Dev-only: never rendered, installed or run by the guard. Stdlib only, python 3.9+.

  gen-read-lists.py BOTOCORE_DATA_DIR              print both lists in the form section 27 embeds
  gen-read-lists.py BOTOCORE_DATA_DIR --leaves     print the secret leaves (tools/redact-leaves.txt)
  gen-read-lists.py BOTOCORE_DATA_DIR --check FILE diff both lists against the guard section FILE
                                                   and the leaves against tools/redact-leaves.txt
  gen-read-lists.py --check FILE                   no models given: says so and exits 0 (skipped)

BOTOCORE_DATA_DIR is the AWS CLI v2's model directory, e.g.
/usr/local/aws-cli/v2/<version>/dist/awscli/botocore/data (one <service>/<date>/service-2.json
per service; .json.gz is read too). The method is documented in the awsx skill's
references/read-verbs.md ("Secret-bearing reads" and "The read fast path"):

1. `aws_sensre` (secret-bearing reads): every read-named operation (the guard's read prefixes)
   whose output shape holds a member marked "sensitive" (unless its name is descriptive) or a
   string/blob/map member named like a secret (unless it names a reference or a setting).
   Kept off: operations whose every hit is a tag, or the API-masked
   PendingModifiedValues.MasterUserPassword (rds, docdb, neptune, redshift show ****).
3. Secret leaves (tools/redact-leaves.txt): for every `aws_sensre` operation, the text leaves
   (string, blob, document) at or below each hit, as `SVC:OP PATH` lines; PATH is dotted member
   names with `[]` for a list element and `{}` for a map value. Numbers, booleans and timestamps
   are left out: they cannot carry a credential. tools/redact-proof.py builds each operation's
   output from these paths and proves which ones `awsx redact` masks (the guard's aws_redok).
2. Outfile operations: read-named operations whose output payload is a blob or an event
   stream; the CLI takes an `outfile` positional argument for them and writes the payload there.
   A few services are written as one glob (OUTFILE_GLOBS).

Exit: 0 ok (or --check skipped) · 1 --check found a difference · 2 usage error or unreadable input.
"""
import argparse
import difflib
import fnmatch
import glob
import gzip
import json
import os
import re
import sys
from typing import AbstractSet, Any, Dict, Iterable, List, Tuple

READ_PREFIX = re.compile(r"^(describe|list|get|head|lookup|search|batch-get|scan|query|filter|select|validate"
                         r"|estimate|simulate|preview)(-|$)")
SECRET = re.compile(r"(?i)(pass(word|wd|phrase)|secret|credential|private[-_]?key|api[-_]?key|stream[-_]?key"
                    r"|(session|auth|access|refresh|id|bearer)[-_]?token|^token$|connection[-_]?string|plaintext"
                    r"|^userdata$|key[-_]?material|signing[-_]?key)")
NOTSECRET = re.compile(r"(?i)(arn|ids?$|names?$|types?$|status|count$|expir|time$|date$|version|ur[il]s?$|length$"
                       r"|polic(y|ies)$|config|enabled$|required$|rotation|kms|validity|duration|provider|scopes?$"
                       r"|description|location|fingerprint|param(eter)?s?$|reference|endpoint|secretmanager|lastused"
                       r"|age$|hash$|mode$|reset|strength|complexity|^has|^is|min|max|options?$|settings?$|source$"
                       r"|issuer)")
DESC = re.compile(r"(?i)(description|^tags?$|tags$|tagmap|name$|names$|title|message|comment|summary|^label|note"
                  r"|reason|email|address|phone|displayname|alias|nickname|firstname|lastname|givenname|familyname"
                  r"|city|country|postal|state$|company|organization|jobtitle|^id$|arn$|^next|token$(?<=nexttoken)"
                  r"|pagination|continuation|marker|position|coordinates|^point$|polygon|circle|bias|port$|street"
                  r"|province|region$|directional|suffix$|^bool$|^n$|^s$|thumbnail|createdby|author|owner|keyid$)")
# false positives kept off the secret-bearing list (references/read-verbs.md step 4)
TAG_HIT = re.compile(r"(?i)^tags\.")
MASKED_HIT = re.compile(r"(^|\.)PendingModifiedValues\.MasterUserPassword$")
# outfile operations written as one glob in the guard's case pattern: (service, operation prefix)
OUTFILE_GLOBS = (("geo-maps", "get-"), ("location", "get-map-"), ("tnb", "get-sol-"))
# the model names the CLI renames
CLI_SERVICE = {"s3": "s3api"}
WRAP = 98   # the aws_sensre block: tokens filled greedily, each line starting with one space
MAX_DEPTH = 14

Shapes = Dict[str, Dict[str, Any]]


def cli_name(op: str) -> str:
    """CamelCase operation name -> the CLI's dashed lower-case name."""
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])", "-", op).lower()


def load_models(data_dir: str) -> Iterable[Tuple[str, Dict[str, Any]]]:
    """(cli service name, newest service-2 model) for every service under data_dir."""
    for svc in sorted(os.listdir(data_dir)):
        files = sorted(glob.glob(os.path.join(data_dir, svc, "*", "service-2.json*")))
        if not files:
            continue
        f = files[-1]
        opener: Any = gzip.open if f.endswith(".gz") else open
        with opener(f, "rt", encoding="utf-8") as fh:
            yield CLI_SERVICE.get(svc, svc), json.load(fh)


def secret_hits(shapes: Shapes, root: str) -> List[str]:
    """Dotted member paths of the output shape `root` that may carry a secret."""
    hits: List[str] = []

    def walk(name: str, path: str, seen: AbstractSet[str], depth: int) -> None:
        if name in seen or depth > MAX_DEPTH:
            return
        s = shapes[name]
        seen = seen | {name}
        t = s.get("type")
        if s.get("sensitive"):
            last = path.rsplit(".", 2)[-2] if path.count(".") >= 1 else path
            if not DESC.search(last):
                hits.append(path.rstrip(".") or name)
                return
        if t == "structure":
            for k, v in s.get("members", {}).items():
                sh = shapes[v["shape"]]
                if v.get("sensitive") and not DESC.search(k):
                    hits.append(path + k)
                    continue
                if sh.get("type") in ("string", "blob", "map") and SECRET.search(k) and not NOTSECRET.search(k):
                    hits.append(path + k)
                    continue
                walk(v["shape"], path + k + ".", seen, depth + 1)
        elif t == "list":
            walk(s["member"]["shape"], path, seen, depth + 1)
        elif t == "map":
            walk(s["value"]["shape"], path, seen, depth + 1)

    walk(root, "", frozenset(), 0)
    return hits


def kept_off(hits: List[str]) -> bool:
    return all(TAG_HIT.search(h) or MASKED_HIT.search(h) for h in hits)


TEXT_TYPES = ("string", "blob")


def _text_leaves(shapes: Shapes, name: str, path: str, plain: str, depth: int,
                 seen: AbstractSet[str], out: List[Tuple[str, str]]) -> None:
    """Every text leaf (string, blob, document) at or below shape `name`: (path, plain dotted path)."""
    if name in seen or depth > MAX_DEPTH:
        return
    s = shapes[name]
    t = s.get("type")
    seen = seen | {name}
    if t in TEXT_TYPES or s.get("document") or (t == "structure" and not s.get("members")):
        out.append((path, plain))
    elif t == "structure":
        for k, v in s.get("members", {}).items():
            _text_leaves(shapes, v["shape"], path + "." + k if path else k, plain + "." + k if plain else k,
                         depth + 1, seen, out)
    elif t == "list":
        _text_leaves(shapes, s["member"]["shape"], path + "[]", plain, depth + 1, seen, out)
    elif t == "map":
        _text_leaves(shapes, s["value"]["shape"], path + "{}", plain, depth + 1, seen, out)


def redact_leaf_paths(shapes: Shapes, root: str) -> List[str]:
    """The text leaf paths at or below every secret hit of `root` (the walk of secret_hits, with
    `[]`/`{}` marking list elements and map values), kept-off hits (tags, the masked pending
    password) left out."""
    found: List[Tuple[str, str]] = []

    def walk(name: str, path: str, plain: str, seen: AbstractSet[str], depth: int) -> None:
        if name in seen or depth > MAX_DEPTH:
            return
        s = shapes[name]
        seen = seen | {name}
        t = s.get("type")
        if s.get("sensitive") and not DESC.search(plain.rsplit(".", 1)[-1]):
            _text_leaves(shapes, name, path, plain, depth, frozenset(), found)
            return
        if t == "structure":
            for k, v in s.get("members", {}).items():
                sh = shapes[v["shape"]]
                p, pl = (path + "." + k if path else k), (plain + "." + k if plain else k)
                if (v.get("sensitive") and not DESC.search(k)) or (
                        sh.get("type") in ("string", "blob", "map") and SECRET.search(k) and not NOTSECRET.search(k)):
                    _text_leaves(shapes, v["shape"], p, pl, depth + 1, frozenset(), found)
                    continue
                walk(v["shape"], p, pl, seen, depth + 1)
        elif t == "list":
            walk(s["member"]["shape"], path + "[]", plain, seen, depth + 1)
        elif t == "map":
            walk(s["value"]["shape"], path + "{}", plain, seen, depth + 1)

    walk(root, "", "", frozenset(), 0)
    return sorted({p for p, pl in found if not (TAG_HIT.search(pl) or MASKED_HIT.search(pl))})


def outfile_payload(shapes: Shapes, root: str) -> bool:
    out = shapes[root]
    payload = out.get("payload")
    if not payload:
        return False
    sh = shapes[out["members"][payload]["shape"]]
    return sh.get("type") == "blob" or bool(sh.get("eventstream"))


def generate(data_dir: str) -> Tuple[List[str], List[Tuple[str, str]], List[str]]:
    """(sorted SVC:OP secret-bearing reads, outfile (service, operation) pairs, `SVC:OP PATH` leaves)."""
    sens: List[str] = []
    outfile: List[Tuple[str, str]] = []
    leaves: List[str] = []
    for svc, model in load_models(data_dir):
        shapes = model["shapes"]
        for op, d in model["operations"].items():
            name = cli_name(op)
            if not READ_PREFIX.match(name) or "output" not in d:
                continue
            root = d["output"]["shape"]
            hits = secret_hits(shapes, root)
            if hits and not kept_off(hits):
                sens.append("%s:%s" % (svc, name))
                leaves.append("%s:%s" % (svc, name))
                leaves.extend("%s:%s %s" % (svc, name, p) for p in redact_leaf_paths(shapes, root))
            if outfile_payload(shapes, root):
                outfile.append((svc, name))
    return sorted(sens), outfile, sorted(leaves)


def sensre_block(tokens: List[str]) -> str:
    """The `local aws_sensre='…'` assignment exactly as section 27 embeds it."""
    lines: List[str] = []
    cur = ""
    for t in tokens:
        if cur and len(cur) + 1 + len(t) > WRAP:
            lines.append(cur)
            cur = ""
        cur += " " + t
    if cur:
        lines.append(cur)
    return "local aws_sensre='\n" + "\n".join(lines) + "\n'\n"


def outfile_alternatives(pairs: List[Tuple[str, str]]) -> List[str]:
    """The case-pattern alternatives (`"svc op"` or `"svc prefix"*`), s3api first like the guard."""
    alts: List[str] = []
    for svc, op in pairs:
        g = [p for s, p in OUTFILE_GLOBS if s == svc and op.startswith(p)]
        alt = '"%s %s"*' % (svc, g[0]) if g else '"%s %s"' % (svc, op)
        if alt not in alts:
            alts.append(alt)
    return sorted(alts, key=lambda a: (not a.startswith('"s3api '), a))


def outfile_block(alts: List[str]) -> str:
    return "    " + "\\\n    |".join(
        "|".join(alts[i:i + 4]) for i in range(0, len(alts), 4)) + ") return 1 ;;\n"


def guard_sensre(text: str) -> str:
    m = re.search(r"^local aws_sensre='\n.*?^'\n", text, re.M | re.S)
    if not m:
        raise SystemExit("gen-read-lists: no `local aws_sensre='` block in the guard file")
    return m.group(0)


def guard_outfile(text: str) -> List[str]:
    m = re.search(r'case "\$1 \$2" in +# the CLI writes the output payload to an outfile argument\n(.*?)\) return 1 ;;',
                  text, re.S)
    if not m:
        raise SystemExit("gen-read-lists: no outfile case block in the guard file")
    body = m.group(1).replace("\\\n", "")
    return sorted(a.strip() for a in body.split("|") if a.strip())


LEAVES_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "redact-leaves.txt")
LEAVES_HEAD = ("# generated by tools/gen-read-lists.py --leaves from the AWS CLI 2.24 service models: do not edit\n"
               "# SVC:OP on its own line, then one indented PATH per text leaf at or below a secret hit\n"
               "# of that secret-bearing read (aws_sensre); an operation without text leaves has no PATH\n")


def leaves_text(leaves: List[str]) -> str:
    out, cur = [LEAVES_HEAD], ""
    for x in leaves:
        op, _, path = x.partition(" ")
        if op != cur:
            out.append(op + "\n")
            cur = op
        if path:
            out.append(" " + path + "\n")
    return "".join(out)


def check(path: str, sens: List[str], pairs: List[Tuple[str, str]], leaves: List[str]) -> int:
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except OSError as e:
        print("gen-read-lists: cannot read %s: %s" % (path, e), file=sys.stderr)
        return 2
    rc = 0
    want, have = sensre_block(sens), guard_sensre(text)
    if want != have:
        rc = 1
        sys.stdout.writelines(difflib.unified_diff(have.splitlines(True), want.splitlines(True),
                                                   "%s (aws_sensre)" % path, "generated (aws_sensre)"))
    got_alts = guard_outfile(text)
    gen_alts = sorted(outfile_alternatives(pairs))
    if got_alts != gen_alts:
        rc = 1
        sys.stdout.writelines(difflib.unified_diff([a + "\n" for a in got_alts], [a + "\n" for a in gen_alts],
                                                   "%s (outfile operations)" % path, "generated (outfile operations)"))
    # every generated operation must be caught by the guard's patterns (a glob may cover more)
    pats = [a.replace('"', "") for a in got_alts]
    missed = ["%s %s" % p for p in pairs if not any(fnmatch.fnmatchcase("%s %s" % p, x) for x in pats)]
    if missed:
        rc = 1
        print("outfile operations no guard pattern matches: %s" % ", ".join(missed))
    try:
        with open(LEAVES_FILE, encoding="utf-8") as fh:
            have_leaves = fh.read()
    except OSError:
        have_leaves = ""
    if have_leaves != leaves_text(leaves):
        rc = 1
        sys.stdout.writelines(difflib.unified_diff(have_leaves.splitlines(True), leaves_text(leaves).splitlines(True),
                                                   LEAVES_FILE, "generated (--leaves)"))
    print("%s: aws_sensre %d entries, outfile %d operations (%d alternatives), %d secret leaves: %s"
          % (path, len(sens), len(pairs), len(gen_alts), sum(" " in x for x in leaves),
             "in sync" if rc == 0 else "DIFFERENT"))
    return rc


def main(argv: List[str]) -> int:
    p = argparse.ArgumentParser(prog="gen-read-lists.py", description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("data_dir", nargs="?", help="the AWS CLI's botocore data directory")
    p.add_argument("--check", metavar="FILE", help="diff the lists against this guard section (27-aws.sh)")
    p.add_argument("--leaves", action="store_true", help="print the secret leaves (tools/redact-leaves.txt)")
    a = p.parse_args(argv)
    if not a.data_dir:
        if a.check:
            print("gen-read-lists: skipped: no botocore data directory given")
            return 0
        p.print_usage(sys.stderr)
        return 2
    if not os.path.isdir(a.data_dir):
        print("gen-read-lists: %s is not a directory" % a.data_dir, file=sys.stderr)
        return 2
    sens, pairs, leaves = generate(a.data_dir)
    if a.check:
        return check(a.check, sens, pairs, leaves)
    if a.leaves:
        sys.stdout.write(leaves_text(leaves))
        return 0
    sys.stdout.write(sensre_block(sens))
    sys.stdout.write('\ncase "$1 $2" in  # the CLI writes the output payload to an outfile argument\n')
    sys.stdout.write(outfile_block(outfile_alternatives(pairs)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
