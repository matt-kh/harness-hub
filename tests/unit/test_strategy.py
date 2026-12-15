"""Bundle `strategy`: the strategy-config doctor command, templated from the real manifest
against defaults.toml, runs lib/check-config.sh and passes (the bundle's tests/run.sh feeds the
script hand-written equivalent JSON; this test closes the gap to the rendered command)."""
from __future__ import annotations

import copy
import os
import shutil
import subprocess
import unittest

from helpers import REPO  # noqa: E402

from harness import render as R
from harness import toml_compat

BUNDLE = os.path.join(REPO, "bundles", "strategy")


def _check(name: str) -> dict:
    manifest = toml_compat.load_file(os.path.join(BUNDLE, "bundle.toml"))
    for c in manifest.get("doctor_checks", []):
        if c.get("id") == name:
            return c
    raise AssertionError("doctor check %s not in bundles/strategy/bundle.toml" % name)


@unittest.skipUnless(shutil.which("jq") and shutil.which("bash"), "needs jq and bash")
class StrategyConfigDoctorTest(unittest.TestCase):
    def setUp(self):
        self.defaults = toml_compat.load_file(os.path.join(BUNDLE, "defaults.toml"))
        self.cmd = _check("strategy-config")["cmd"]

    def run_cmd(self, ctx):
        t = R.Templater(ctx)
        cmd = t.expand(self.cmd, "strategy-config")
        t.check()
        env = dict(os.environ, HARNESS_HOME=REPO)
        return subprocess.run(["bash", "-c", cmd], env=env, capture_output=True, text=True, timeout=30)

    def test_defaults_pass(self):
        res = self.run_cmd(self.defaults)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertEqual(res.stdout.splitlines()[0],
                         "strategy config valid: maps in ~/.local/state/harness/strategy, up to 3 options per map")

    def test_overrides_pass(self):
        ctx = copy.deepcopy(self.defaults)
        ctx["strategy"]["dir"] = "/home/u/strategy maps"
        ctx["strategy"]["max_options"] = 4
        res = self.run_cmd(ctx)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertIn("maps in /home/u/strategy maps, up to 4 options per map", res.stdout)

    def test_bad_override_names_the_key(self):
        for bad, shown in ((5, "5 is out of range"), (1, "1 is out of range"), ("three", '"three" is not an integer'),
                           (2.5, '"2.5" is not an integer')):
            ctx = copy.deepcopy(self.defaults)
            ctx["strategy"]["max_options"] = bad
            res = self.run_cmd(ctx)
            self.assertEqual(res.returncode, 1, bad)
            self.assertTrue(res.stdout.startswith("strategy.max_options: %s; set strategy.max_options to an integer "
                                                  "from 2 to 4" % shown), res.stdout)

    def test_blank_dir_names_the_key(self):
        ctx = copy.deepcopy(self.defaults)
        ctx["strategy"]["dir"] = " "
        res = self.run_cmd(ctx)
        self.assertEqual(res.returncode, 1)
        self.assertTrue(res.stdout.startswith("strategy.dir: is empty or blank; set strategy.dir = "), res.stdout)


if __name__ == "__main__":
    unittest.main()
