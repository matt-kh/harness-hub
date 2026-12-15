"""Bundle `skill-router`, rendered for claude from the real bundles with the CI fixture config
and bundles core + skill-router: the 05-routing rule block lands after the core conventions,
the route-task skill renders with every template expanded, and the doctor check tests the
claude skills path (the bundle's tests/run.sh and the skill suite cover the sources)."""
from __future__ import annotations

import os

from helpers import REPO, HubTestCase  # noqa: E402

from harness import render as R


class SkillRouterRenderTest(HubTestCase):
    with open(os.path.join(REPO, "tests", "fixtures", "harness.ci.toml"), encoding="utf-8") as _fh:
        config_text = _fh.read()

    def setUp(self) -> None:
        super().setUp()
        os.environ["HARNESS_BUNDLES_ROOT"] = os.path.join(REPO, "bundles")
        self.hub_ = self.hub(bundles=["core", "skill-router"])
        self.targets = {t.path: t for t in R.Renderer(self.hub_).render(self.hub_.filter_providers(["claude"]))}

    def content(self, *parts: str) -> str:
        path = self.h(".claude", *parts)
        self.assertIn(path, self.targets)
        data = R.pure_content(self.targets[path])
        assert data is not None
        return data.decode("utf-8")

    def test_routing_rule_after_conventions(self):
        text = self.content("CLAUDE.md")
        conv = text.index("<!-- harness:begin bundle=core file=rules/00-conventions.md -->")
        routing = text.index("<!-- harness:begin bundle=skill-router file=rules/05-routing.md -->")
        self.assertLess(conv, routing)
        self.assertIn("## Choosing skills", text[routing:])
        self.assertLess(text.index("<!-- harness:end bundle=core file=rules/00-conventions.md -->"), routing)

    def test_skill_renders_without_templates(self):
        text = self.content("skills", "route-task", "SKILL.md")
        self.assertNotIn("{{", text)
        self.assertIn("harness repo owns skill-router/skills/route-task", text)
        # the script lines start with the prefixes permissions.toml allows (claude path only)
        self.assertIn("\nbash ~/.claude/skills/route-task/scripts/route-facts.sh --skills-dir ~/.claude/skills ", text)
        self.assertIn("\npython3 ~/.claude/skills/route-task/scripts/render-route.py --facts ", text)
        self.assertNotIn("{{", self.content("skills", "route-task", "references", "route-model.md"))

    def test_doctor_command_is_the_claude_path(self):
        checks = {c["id"]: c for c in self.hub_.bundle("skill-router").doctor_checks}
        chk = checks["skill-router-skills"]
        tpl = R.Templater(self.hub_.template_context())
        self.assertEqual(tpl.expand(chk["cmd"], "skill-router-skills"), "test -s ~/.claude/skills/route-task/SKILL.md")
        self.assertEqual(chk["providers"], ["claude"])
        self.assertEqual(chk["fix"], "harness apply --provider claude")


if __name__ == "__main__":
    import unittest

    unittest.main()
