"""Bundle `product`: the product-config doctor command, templated from the real manifest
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

BUNDLE = os.path.join(REPO, "bundles", "product")


def _check(name: str) -> dict:
    manifest = toml_compat.load_file(os.path.join(BUNDLE, "bundle.toml"))
    for c in manifest.get("doctor_checks", []):
        if c.get("id") == name:
            return c
    raise AssertionError("doctor check %s not in bundles/product/bundle.toml" % name)


@unittest.skipUnless(shutil.which("jq") and shutil.which("bash"), "needs jq and bash")
class ProductConfigDoctorTest(unittest.TestCase):
    def setUp(self):
        self.defaults = toml_compat.load_file(os.path.join(BUNDLE, "defaults.toml"))
        self.cmd = _check("product-config")["cmd"]

    def run_cmd(self, ctx):
        t = R.Templater(ctx)
        cmd = t.expand(self.cmd, "product-config")
        t.check()
        env = dict(os.environ, HARNESS_HOME=REPO)
        return subprocess.run(["bash", "-c", cmd], env=env, capture_output=True, text=True, timeout=30)

    def test_defaults_pass(self):
        res = self.run_cmd(self.defaults)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertRegex(res.stdout.splitlines()[0],
                         r"^product config valid: 6 PRD section\(s\), 3 release-note label\(s\), model rice, "
                         r"0 roadmap version\(s\)")

    def test_overrides_render_as_json(self):
        # arrays of tables (with a quote and a backslash in a heading), an empty category list
        # and filled buckets all survive the templating as valid JSON
        ctx = copy.deepcopy(self.defaults)
        ctx["product"]["prd_sections"] = [{"id": "problem", "heading": 'The "why" \\ context'}]
        ctx["product"]["release_notes"]["categories"] = []
        ctx["product"]["roadmap"]["buckets"] = {"now": ["1.4.0"], "next": ["1.5.0", "1.6.0"], "later": []}
        res = self.run_cmd(ctx)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertIn("1 PRD section(s), 0 release-note label(s), model rice, 3 roadmap version(s)", res.stdout)

    def test_bad_override_names_the_key(self):
        ctx = copy.deepcopy(self.defaults)
        ctx["product"]["release_notes"]["categories"] = [{"label": "bug", "heading": "Fixed"},
                                                         {"label": "bug", "heading": "Bugs"}]
        res = self.run_cmd(ctx)
        self.assertEqual(res.returncode, 1)
        self.assertTrue(res.stdout.startswith("product.release_notes.categories: duplicate label(s) bug"), res.stdout)


if __name__ == "__main__":
    unittest.main()
