#!/usr/bin/env python3
"""Run ruff and hold its legacy findings to a ratchet that only goes down.

tools/lint/ruff-baseline.json counts today's findings per file and rule. The check fails when:
  * a file has more findings of a rule than the baseline allows, which includes a new file
    with any finding at all (new files get no exemption), or
  * the baseline allows more than the code still has. Something was fixed, which is good, so
    record the lower count with --update in the same change and keep the ratchet tight.

    tools/lint/ruff_ratchet.py            # check (CI, pre-commit, make lint)
    tools/lint/ruff_ratchet.py --update   # rewrite the baseline after fixing findings

--update only ever lowers counts. It never raises a count or adds a file: fix the new
finding instead. If ruff.toml changes the rules, regenerate with --update --reset and
explain the new baseline in the pull request. A renamed legacy file counts as new: move
its entry in ruff-baseline.json to the new path by hand, in the same change.
Run it from anywhere; ruff checks the tracked .py files (git ls-files) with ruff.toml.
"""
import argparse
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
BASELINE = os.path.join(ROOT, "tools", "lint", "ruff-baseline.json")
README = ("Legacy ruff findings per file and rule, written by tools/lint/ruff_ratchet.py --update. "
          "Counts only go down: fix findings, never add entries.")


def tracked_python_files():
    """Tracked .py files, so untracked scratch files never count as new files."""
    proc = subprocess.run(["git", "ls-files", "-z", "--", "*.py"], cwd=ROOT, capture_output=True,
                          check=False)
    if proc.returncode != 0:
        raise SystemExit("ruff_ratchet: git ls-files failed: %s" % proc.stderr.decode(errors="replace").strip())
    return [p for p in proc.stdout.decode().split("\0") if p]


def run_ruff(ruff):
    """Return the list of findings (dicts with path, code, row, message) for the strict config."""
    try:
        proc = subprocess.run(
            [ruff, "check", "--config", os.path.join(ROOT, "ruff.toml"), "--output-format", "json",
             "--exit-zero", "--no-cache", "--force-exclude", "--"] + tracked_python_files(),
            cwd=ROOT, capture_output=True, text=True, check=False)
    except FileNotFoundError:
        raise SystemExit("ruff_ratchet: %r not found; run `make lint-tools` (installs the pinned tools "
                         "into .venv-lint) or put ruff on PATH" % ruff) from None
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr)
        raise SystemExit("ruff_ratchet: ruff failed (exit %d)" % proc.returncode)
    out = []
    for item in json.loads(proc.stdout or "[]"):
        out.append({"path": os.path.relpath(item["filename"], ROOT).replace(os.sep, "/"),
                    "code": item["code"] or "syntax", "row": (item.get("location") or {}).get("row", 0),
                    "message": item["message"]})
    return out


def count(findings):
    table = {}
    for f in findings:
        per_file = table.setdefault(f["path"], {})
        per_file[f["code"]] = per_file.get(f["code"], 0) + 1
    return table


def load_baseline():
    try:
        with open(BASELINE, encoding="utf-8") as fh:
            return json.load(fh).get("files", {})
    except FileNotFoundError:
        return {}


def write_baseline(table):
    data = {"_readme": README,
            "files": {p: dict(sorted(table[p].items())) for p in sorted(table) if table[p]}}
    with open(BASELINE, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=1, sort_keys=False)
        fh.write("\n")


def compare(current, baseline):
    """Return (grown, shrunk): lists of (path, code, have, allowed)."""
    grown, shrunk = [], []
    for path in sorted(set(current) | set(baseline)):
        have_codes, allowed_codes = current.get(path, {}), baseline.get(path, {})
        for code in sorted(set(have_codes) | set(allowed_codes)):
            have, allowed = have_codes.get(code, 0), allowed_codes.get(code, 0)
            if have > allowed:
                grown.append((path, code, have, allowed))
            elif have < allowed:
                shrunk.append((path, code, have, allowed))
    return grown, shrunk


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--update", action="store_true", help="lower the baseline to the current counts")
    ap.add_argument("--reset", action="store_true",
                    help="with --update: rewrite the baseline from scratch (only after a rule change)")
    ap.add_argument("--ruff", default=os.environ.get("RUFF", "ruff"), help="ruff executable (default: ruff)")
    args = ap.parse_args(argv)
    if args.reset and not args.update:
        ap.error("--reset needs --update")

    findings = run_ruff(args.ruff)
    current, baseline = count(findings), load_baseline()
    grown, shrunk = compare(current, baseline)

    if args.update:
        if args.reset:
            write_baseline(current)
            print("ruff_ratchet: baseline reset to %d finding(s)" % len(findings))
            return 0
        if grown:
            sys.stderr.write("ruff_ratchet: --update never raises a count; fix these first:\n")
        else:
            lowered = {p: {c: min(n, baseline.get(p, {}).get(c, 0)) for c, n in codes.items()}
                       for p, codes in current.items()}
            write_baseline(lowered)
            print("ruff_ratchet: baseline lowered (%d entr%s fixed)" % (len(shrunk), "y" if len(shrunk) == 1 else "ies"))
            return 0

    if grown:
        bad = {(p, c) for p, c, _h, _a in grown}
        for f in findings:
            if (f["path"], f["code"]) in bad:
                print("%s:%d: %s %s" % (f["path"], f["row"], f["code"], f["message"]))
        for path, code, have, allowed in grown:
            what = "a new file" if path not in baseline else "allowed %d" % allowed
            sys.stderr.write("ruff_ratchet: %s has %d %s finding(s) (%s)\n" % (path, have, code, what))
        sys.stderr.write("ruff_ratchet: fix the findings above. New files get no exemption, and changed files\n"
                         "may not add findings. To look at one file: ruff check --config ruff.toml FILE\n")
        return 1
    if shrunk and not args.update:
        for path, code, have, allowed in shrunk:
            sys.stderr.write("ruff_ratchet: %s %s now %d (baseline %d)\n" % (path, code, have, allowed))
        sys.stderr.write("ruff_ratchet: findings were fixed (good). Lock it in: "
                         "tools/lint/ruff_ratchet.py --update, then commit tools/lint/ruff-baseline.json\n")
        return 1
    print("ruff_ratchet: ok (%d legacy finding(s) in the baseline, none new)" % len(findings))
    return 0


if __name__ == "__main__":
    sys.exit(main())
