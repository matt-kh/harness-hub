"""Bundle `strategy`: the strategy-config doctor command, templated from the real manifest
against defaults.toml, runs lib/check-config.sh and passes (the bundle's tests/run.sh feeds the
script hand-written equivalent JSON; this test closes the gap to the rendered command). Then the
bundle rendered for claude from the real bundles with the CI fixture config and bundles core +
strategy: the 78-strategy rule block lands, the map-strategy skill and both references render
with every template expanded and script lines the permissions allow, the strategy-planner agent
takes the plan model, and the strategy-skills doctor check tests the claude paths."""
from __future__ import annotations

import copy
import os
import shutil
import subprocess
import unittest

from helpers import REPO, HubTestCase  # noqa: E402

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


class StrategyRenderTest(HubTestCase):
    with open(os.path.join(REPO, "tests", "fixtures", "harness.ci.toml"), encoding="utf-8") as _fh:
        config_text = _fh.read()

    def setUp(self) -> None:
        super().setUp()
        os.environ["HARNESS_BUNDLES_ROOT"] = os.path.join(REPO, "bundles")
        self.hub_ = self.hub(bundles=["core", "strategy"])
        self.targets = {t.path: t for t in R.Renderer(self.hub_).render(self.hub_.filter_providers(["claude"]))}

    def content(self, *parts: str) -> str:
        path = self.h(".claude", *parts)
        self.assertIn(path, self.targets)
        data = R.pure_content(self.targets[path])
        assert data is not None
        return data.decode("utf-8")

    def test_rule_renders(self):
        text = self.content("CLAUDE.md")
        begin = text.index("<!-- harness:begin bundle=strategy file=rules/78-strategy.md -->")
        self.assertIn("## Strategy maps", text[begin:])
        self.assertLess(text.index("<!-- harness:end bundle=core file=rules/00-conventions.md -->"), begin)

    def test_skill_and_references_render_without_templates(self):
        text = self.content("skills", "map-strategy", "SKILL.md")
        self.assertNotIn("{{", text)
        self.assertIn("harness repo owns strategy/skills/map-strategy", text)
        self.assertIn("~/.local/state/harness/strategy", text)
        # the script lines start with the prefixes permissions.toml allows (claude path only)
        self.assertIn("\nbash ~/.claude/skills/map-strategy/scripts/strategy-facts.sh --artifacts-mcp ", text)
        self.assertIn("\npython3 ~/.claude/skills/map-strategy/scripts/render-strategy.py --facts ", text)
        allowed = toml_compat.load_file(os.path.join(BUNDLE, "permissions.toml"))["permissions"]["allow"]
        prefixes = [a[len("Bash("):-len(":*)")] for a in allowed]
        for line in text.splitlines():
            if "/map-strategy/scripts/" in line and line.startswith(("bash ", "python3 ")):
                self.assertTrue(any(line.startswith(p + " ") for p in prefixes), line)
        for ref in ("strategy-model.md", "planner-brief.md"):
            self.assertNotIn("{{", self.content("skills", "map-strategy", "references", ref))

    def test_agent_renders_with_the_plan_model(self):
        text = self.content("agents", "strategy-planner.md")
        self.assertNotIn("{{", text)
        tpl = R.Templater(self.hub_.template_context())
        self.assertIn("\nmodel: %s\n" % tpl.expand("{{ core.model_policy.plan }}", "test"), text)
        self.assertIn("\ntools: Read, Grep, Glob, Bash\n", text)

    def test_doctor_command_is_the_claude_path(self):
        checks = {c["id"]: c for c in self.hub_.bundle("strategy").doctor_checks}
        chk = checks["strategy-skills"]
        tpl = R.Templater(self.hub_.template_context())
        self.assertEqual(tpl.expand(chk["cmd"], "strategy-skills"),
                         "test -s ~/.claude/skills/map-strategy/SKILL.md && test -s ~/.claude/agents/strategy-planner.md")
        self.assertEqual(chk["providers"], ["claude"])
        self.assertEqual(chk["fix"], "harness apply --provider claude")


if __name__ == "__main__":
    unittest.main()
