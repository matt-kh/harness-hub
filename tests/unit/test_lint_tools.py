"""The dev-only Python lint tools (issue #117) stay pinned, in step and on the 3.9 floor.

CI installs tools/lint/requirements.txt with --require-hashes, and pre-commit installs the
versions named in .pre-commit-config.yaml. Dependabot bumps only the first, so this test
fails when the two disagree. Both configs must target the engine's floor, python 3.9.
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

    def test_mypy_stays_below_2_for_the_python_39_target(self) -> None:
        major = int(pins(read("tools", "lint", "requirements.in"))["mypy"].split(".")[0])
        self.assertLess(major, 2, "mypy 2.x cannot target python 3.9, the engine's floor")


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
