"""The dev-only Python lint tools (issue #117) stay pinned, in step and on the 3.9 floor.

CI installs tools/lint/requirements.txt with --require-hashes, and pre-commit installs the
versions named in .pre-commit-config.yaml; this test fails when the two disagree. Both
configs must target the engine's floor, python 3.9. tools/lint/bump.sh (make
bump-lint-tools, and the weekly lint-tools-bump workflow) updates all three files together,
within the upper bounds in tools/lint/bounds.txt.
"""
from __future__ import annotations

import json
import os
import re
import unittest

from helpers import REPO

LINT = os.path.join(REPO, "tools", "lint")


def read(*parts: str) -> str:
    with open(os.path.join(REPO, *parts), encoding="utf-8") as fh:
        return fh.read()


def pins(text: str) -> dict:
    """``name==version`` pins in requirements syntax (comments, hashes and markers ignored)."""
    out = {}
    for m in re.finditer(r"(?m)^([A-Za-z0-9_.-]+)==([^\s;\\]+)", text):
        out[m.group(1).lower()] = m.group(2)
    return out


def release(text: str) -> tuple:
    """A release number as six ints, zero-padded (``1.20`` == ``1.20.0``); stops at a suffix."""
    out = []
    for part in text.split("."):
        m = re.match(r"[0-9]+", part)
        if not m:
            break
        out.append(int(m.group(0)))
    return tuple(out + [0] * (6 - len(out)))


def bounds() -> dict:
    """``name<version`` lines of tools/lint/bounds.txt; any other non-comment line is an error."""
    out = {}
    for n, line in enumerate(read("tools", "lint", "bounds.txt").splitlines(), 1):
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        m = re.fullmatch(r"([A-Za-z0-9_.-]+)\s*<\s*([0-9][0-9.]*)", line)
        if not m:
            raise AssertionError("tools/lint/bounds.txt:%d: write bounds as 'name<version' "
                                 "(optional '# reason'), not %r" % (n, line))
        out[m.group(1).lower()] = m.group(2)
    return out


class LintToolPinsTest(unittest.TestCase):
    def test_requirements_txt_is_hash_pinned_and_matches_the_input(self) -> None:
        wanted = pins(read("tools", "lint", "requirements.in"))
        locked = pins(read("tools", "lint", "requirements.txt"))
        self.assertEqual(set(wanted), {"ruff", "mypy", "zizmor"})
        for name, version in wanted.items():
            self.assertEqual(locked.get(name), version,
                             "%s: requirements.txt has %s, requirements.in %s; regenerate it with the "
                             "command in its header" % (name, locked.get(name), version))
        reqs = read("tools", "lint", "requirements.txt")
        for block in re.split(r"\n(?=[A-Za-z])", reqs):
            if re.match(r"[A-Za-z0-9_.-]+==", block):
                self.assertIn("--hash=sha256:", block, "every pin carries a hash: %s" % block.split()[0])

    def test_lock_resolves_for_the_python_39_floor(self) -> None:
        # compiled for 3.9 with --universal, the lock carries the backports older pythons need
        reqs = read("tools", "lint", "requirements.txt")
        self.assertIn("--python-version 3.9 ", reqs.splitlines()[1],
                      "compile requirements.txt with --python-version 3.9 (the command in its header)")
        self.assertRegex(reqs, r"(?m)^tomli==\S+ ; python_full_version < '3\.11'",
                         "mypy needs tomli below python 3.11; recompile the lock for 3.9")

    def test_pre_commit_hooks_use_the_same_versions(self) -> None:
        wanted = pins(read("tools", "lint", "requirements.in"))
        hooks = dict(re.findall(r'additional_dependencies: \["(ruff|mypy)==([^"]+)"\]', read(".pre-commit-config.yaml")))
        self.assertEqual(hooks, {"ruff": wanted["ruff"], "mypy": wanted["mypy"]},
                         "keep the additional_dependencies in .pre-commit-config.yaml equal to "
                         "tools/lint/requirements.in")

    def test_pins_stay_below_the_bounds(self) -> None:
        # bounds may also cap a dependency of the tools; then every locked version must obey it
        wanted = pins(read("tools", "lint", "requirements.in"))
        locked = re.findall(r"(?m)^([A-Za-z0-9_.-]+)==([^\s;\\]+)", read("tools", "lint", "requirements.txt"))
        for name, below in bounds().items():
            have = [wanted[name]] if name in wanted else [v for n, v in locked if n.lower() == name]
            self.assertTrue(have, "tools/lint/bounds.txt bounds %s, which neither requirements.in "
                                  "nor the lock contains; remove the bound" % name)
            for v in have:
                self.assertLess(release(v), release(below),
                                "%s %s: tools/lint/bounds.txt keeps it below %s" % (name, v, below))

    def test_mypy_stays_below_1_20_for_the_python_39_floor(self) -> None:
        # mypy 1.20 needs python >= 3.10 to run; the bound may only go once the floor moves
        self.assertEqual(bounds().get("mypy"), "1.20")
        self.assertLess(release(pins(read("tools", "lint", "requirements.in"))["mypy"]), release("1.20"),
                        "mypy 1.20 and newer cannot run on python 3.9, the engine's floor")


class PythonFloorTest(unittest.TestCase):
    def test_ruff_targets_python_39(self) -> None:
        self.assertRegex(read("ruff.toml"), r'(?m)^target-version = "py39"$')

    def test_mypy_targets_python_39(self) -> None:
        self.assertRegex(read("mypy.ini"), r"(?m)^python_version = 3\.9$")


class RuffBaselineTest(unittest.TestCase):
    def test_baseline_lists_only_existing_files_with_positive_counts(self) -> None:
        with open(os.path.join(LINT, "ruff-baseline.json"), encoding="utf-8") as fh:
            files = json.load(fh)["files"]
        for path, codes in files.items():
            self.assertTrue(os.path.isfile(os.path.join(REPO, path)),
                            "%s is gone; run tools/lint/ruff_ratchet.py --update" % path)
            for code, n in codes.items():
                self.assertGreater(n, 0, "%s %s" % (path, code))


if __name__ == "__main__":
    unittest.main()
