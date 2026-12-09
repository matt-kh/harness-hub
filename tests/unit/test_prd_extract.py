"""The PRD model contract and its reader (bundles/core/lib/prd_extract.py, the `prd_extract` block
render-prd.py and render-epic.py inline): the appendix lookup, fences, Docs escapes, the errors,
the contract shape against the canonical fixture, and that every copy is the block."""
from __future__ import annotations

import importlib.util
import json
import os
import re
import subprocess
import sys
import unittest

from helpers import REPO  # noqa: E402

PATH = os.path.join(REPO, "bundles", "core", "lib", "prd_extract.py")
SHAPE = os.path.join(REPO, "bundles", "core", "lib", "shape_check.py")
FIXTURE = os.path.join(REPO, "bundles", "product", "skills", "write-prd", "scripts", "tests", "fixtures",
                       "prd-model-v1.json")
COPIES = ("bundles/product/skills/write-prd/scripts/render-prd.py",
          "bundles/product/skills/plan-epic/scripts/render-epic.py")


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


PE = _load("core_prd_extract", PATH)
SC = _load("core_shape_check_for_prd", SHAPE)
MODEL = {"prd_model": 1, "title": "T", "slug": "t", "summary": "S", "sections": {}, "open_questions": [],
         "sources": []}


def doc(body, fence="```", head="## Machine-readable model (write-prd)"):
    return "# T\n\nText.\n\n%s\n\n%sjson\n%s\n%s\n" % (head, fence, body, fence)


class ExtractTest(unittest.TestCase):
    def test_reads_the_fenced_json_after_the_heading(self):
        self.assertEqual(PE.extract_model(doc(json.dumps(MODEL, indent=2))), MODEL)

    def test_the_last_appendix_wins(self):
        first = doc(json.dumps({"prd_model": 0}))
        self.assertEqual(PE.extract_model(first + "\n" + doc(json.dumps(MODEL)))["prd_model"], 1)

    def test_a_longer_fence_holds_backtick_runs(self):
        m = dict(MODEL, summary="Use ``` fences")
        self.assertEqual(PE.extract_model(doc(json.dumps(m), fence="````")), m)

    def test_docs_escapes_are_undone_only_when_needed(self):
        m = dict(MODEL, title="A (b)_c", summary='quote \\" and backslash \\\\')
        raw = json.dumps(m)
        escaped = raw.replace("_", "\\_").replace("(", "\\(").replace(")", "\\)")
        head = "## Machine\\-readable model \\(write\\-prd\\)"
        self.assertEqual(PE.extract_model(doc(escaped, head=head)), m)
        self.assertEqual(PE.extract_model(doc(raw)), m)

    def test_errors_name_what_is_missing(self):
        for text, want in (("# T\n\nno appendix\n", "no \"Machine-readable model (write-prd)\" appendix"),
                           ("## Machine-readable model (write-prd)\n\nplain text\n", "no fenced json block"),
                           ("## Machine-readable model (write-prd)\n\n```json\n{}\n", "is not closed")):
            with self.subTest(want=want):
                with self.assertRaises(ValueError) as cm:
                    PE.extract_model(text)
                self.assertIn(want, str(cm.exception))

    def test_not_json_is_a_value_error(self):
        with self.assertRaises(ValueError):
            PE.extract_model(doc("{not json"))

    def test_cli_prints_the_model_or_exits_1(self):
        ok = subprocess.run([sys.executable, PATH], input=doc(json.dumps(MODEL)), capture_output=True, text=True)
        self.assertEqual(ok.returncode, 0)
        self.assertEqual(json.loads(ok.stdout), MODEL)
        bad = subprocess.run([sys.executable, PATH], input="# nothing\n", capture_output=True, text=True)
        self.assertEqual(bad.returncode, 1)
        self.assertIn("prd_extract: no", bad.stderr)


class ContractTest(unittest.TestCase):
    def test_the_canonical_fixture_fits_the_shape(self):
        with open(FIXTURE) as fh:
            self.assertEqual(SC.shape_errors(json.load(fh), PE.PRD_MODEL_SHAPE, "model"), [])

    def test_other_versions_are_refused(self):
        for v in (2, "1", 1.5, None):
            with self.subTest(v=v):
                self.assertTrue(SC.shape_errors(dict(MODEL, prd_model=v), PE.PRD_MODEL_SHAPE, "model"))

    def test_every_copy_is_the_block(self):
        block = re.search(r"(?ms)^# >>> prd_extract\n.*?^# <<< prd_extract$", open(PATH).read()).group(0)
        for rel in COPIES:
            with self.subTest(rel=rel):
                self.assertIn(block, open(os.path.join(REPO, rel)).read())


if __name__ == "__main__":
    unittest.main()
