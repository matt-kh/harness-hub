"""The shared closing-keyword rewriter (bundles/core/lib/closing_rewrite.py, the `closing_rewrite`
block the product renderers inline): every keyword form of the gitlab guard, the references,
the repeat-until-stable rewrite, @mention escaping, and the keyword set against the guard."""
from __future__ import annotations

import importlib.util
import os
import re
import unittest

from helpers import REPO  # noqa: E402

PATH = os.path.join(REPO, "bundles", "core", "lib", "closing_rewrite.py")
GUARD = os.path.join(REPO, "bundles", "gitlab", "guard.d", "40-gitlab-closing.sh")
_spec = importlib.util.spec_from_file_location("core_closing_rewrite", PATH)
assert _spec is not None and _spec.loader is not None
CR = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(CR)


def rewrite(text):
    rw = CR.Rewriter()
    return rw("t", text), rw.done


class GuardDriftTest(unittest.TestCase):
    def test_keywords_equal_the_gitlab_guard_alternation(self):
        line = next(x for x in open(GUARD) if x.startswith("CLOSE_RE='\\b("))
        guard = line.split("\\b(", 1)[1].split("):?\\s+", 1)[0]
        self.assertTrue(guard)
        self.assertEqual(CR.CLOSING_KEYWORDS, guard)

    def test_every_renderer_copy_is_the_block(self):
        block = re.search(r"(?ms)^# >>> closing_rewrite\n.*?^# <<< closing_rewrite$", open(PATH).read()).group(0)
        for rel in ("bundles/product/skills/write-release-notes/scripts/render-release-notes.py",
                    "bundles/product/skills/write-prd/scripts/render-prd.py"):
            with self.subTest(rel=rel):
                self.assertIn(block, open(os.path.join(REPO, rel)).read())


class RewriteTest(unittest.TestCase):
    def test_every_keyword_form(self):
        for word in ("close", "closes", "closed", "closing", "fix", "fixes", "fixed", "fixing",
                     "resolve", "resolves", "resolved", "resolving", "implement", "implements",
                     "implemented", "implementing"):
            for form in (word, word.capitalize(), word.upper()):
                with self.subTest(form=form):
                    self.assertEqual(rewrite("%s #5" % form)[0], "#5")

    def test_references(self):
        cases = {
            "Fixes #12": "#12",
            "Resolves: owner/repo#6": "owner/repo#6",
            "closes PROJ-123": "PROJ-123",
            "Closes issue #5": "#5",
            "Closes other-proj#9": "other-proj#9",
            "Closes https://gitlab.example.com/g/p/-/work_items/14": "https://gitlab.example.com/g/p/-/work_items/14",
            "Fixes https://github.com/o/r/pull/3": "https://github.com/o/r/pull/3",
        }
        for src, want in cases.items():
            with self.subTest(src=src):
                out, done = rewrite(src)
                self.assertEqual(out, want)
                self.assertEqual(done[0][2], want)

    def test_repeat_until_stable(self):
        self.assertEqual(rewrite("Fix fixes #1 now")[0], "#1 now")

    def test_plain_words_are_left_alone(self):
        for text in ("Fixed the export", "the fix is #3 away", "prefix #4", "Closes the door"):
            with self.subTest(text=text):
                self.assertEqual(rewrite(text), (text, []))

    def test_mentions_become_code(self):
        self.assertEqual(rewrite("thanks @alice and @org/team")[0], "thanks `@alice` and `@org/team`")
        self.assertEqual(rewrite("mail dev@example.com")[0], "mail dev@example.com")
        self.assertEqual(rewrite("already `@bob`")[0], "already `@bob`")


if __name__ == "__main__":
    unittest.main()
