#!/usr/bin/env python3
"""Fixture-routed stand-in for gh, glab, jira and gdoc (product skill suites). No network.

    stub.py gh|glab|jira|gdoc ARGS...      (reached through bin/<tool> on PATH)

Routes come from two layers, looked up in this order:
  1. the scenario: section "<tool>" of $PRODUCT_FIXTURE (one JSON file per scenario, optional)
  2. the base:     $PRODUCT_FIXTURES/_<tool>.json (the suite's defaults)
A route key is the argument list joined by spaces with the shape modifiers dropped
(`--json V`, `--jq V`, `--limit V`, `--per-page V`), e.g. `pr list -R owner/repo --state open`.
Each layer is tried for an exact key, then for glob keys (fnmatch, longest first). A scenario
value of null removes the route.

A response is printed as JSON and a string verbatim. An object whose keys are a subset of
{out, rc, err} and that holds rc or err is the raw form: `out` on stdout, `err` on stderr,
exit `rc`. `--json a,b` keeps only those fields of each object, like gh.

Every call is appended to $STUB_LOG as `<tool> <args>`. A call with no route prints
`stub: no route for ...`, is appended to $STUB_MISS and exits 1, so the runner fails the case.
"""
import fnmatch
import json
import os
import sys

DROP = {"--json", "--jq", "--limit", "--per-page"}
RAW = {"out", "rc", "err"}


def is_raw(v):
    return isinstance(v, dict) and bool(v) and set(v) <= RAW and ("rc" in v or "err" in v)


def load(path, tool=None):
    if not path or not os.path.isfile(path):
        return {}
    with open(path) as fh:
        data = json.load(fh)
    return (data.get(tool) or {}) if tool else data


def route_key(args):
    key, i = [], 0
    while i < len(args):
        if args[i] in DROP:
            i += 2
            continue
        key.append(args[i])
        i += 1
    return " ".join(key)


def lookup(tool, key):
    scen = load(os.environ.get("PRODUCT_FIXTURE", ""), tool)
    base = load(os.path.join(os.environ.get("PRODUCT_FIXTURES", ""), "_%s.json" % tool))
    for layer in (scen, base):
        if key in layer:
            return layer[key] is not None, layer[key]
        for pat in sorted((k for k in layer if any(c in k for c in "*?[")), key=lambda k: (-len(k), k)):
            if fnmatch.fnmatchcase(key, pat):
                return layer[pat] is not None, layer[pat]
    return False, None


def keep_fields(value, wanted):
    if isinstance(value, list):
        return [keep_fields(v, wanted) for v in value]
    if isinstance(value, dict):
        missing = [f for f in wanted if f not in value]
        if missing:
            sys.stderr.write('Unknown JSON field: "%s"\n' % missing[0])
            sys.exit(1)
        return {f: value[f] for f in wanted}
    return value


def main():
    tool, args = sys.argv[1], sys.argv[2:]
    log = os.environ.get("STUB_LOG")
    if log:
        with open(log, "a") as fh:
            fh.write("%s %s\n" % (tool, " ".join(args)))
    key = route_key(args)
    found, value = lookup(tool, key)
    if not found:
        miss = os.environ.get("STUB_MISS")
        if miss:
            with open(miss, "a") as fh:
                fh.write("%s %s\n" % (tool, key))
        sys.stderr.write("stub: no route for %s %s\n" % (tool, key))
        sys.exit(1)
    if is_raw(value):
        out = value.get("out", "")
        if out is not None:
            sys.stdout.write(out if isinstance(out, str) else json.dumps(out))
        if value.get("err"):
            sys.stderr.write(value["err"] + "\n")
        sys.exit(int(value.get("rc", 0)))
    if isinstance(value, str):
        sys.stdout.write(value)
        sys.exit(0)
    if "--json" in args and args.index("--json") + 1 < len(args):
        value = keep_fields(value, [f for f in args[args.index("--json") + 1].split(",") if f])
    sys.stdout.write(json.dumps(value) + "\n")
    sys.exit(0)


if __name__ == "__main__":
    main()
