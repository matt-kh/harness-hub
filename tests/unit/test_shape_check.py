"""The shared JSON-shape validator (bundles/core/lib/shape_check.py, the `shape_check` block the
renderers inline): every shape form, the error paths and messages, malformed shapes and the CLI."""
from __future__ import annotations

import importlib.util
import json
import os
import subprocess
import sys
import unittest

from helpers import REPO  # noqa: E402

PATH = os.path.join(REPO, "bundles", "core", "lib", "shape_check.py")
_spec = importlib.util.spec_from_file_location("core_shape_check", PATH)
assert _spec is not None and _spec.loader is not None
SC = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(SC)
errors = SC.shape_errors


class ScalarTest(unittest.TestCase):
    def test_str_needs_a_non_blank_character(self):
        self.assertEqual(errors("x", "str"), [])
        self.assertEqual(errors("", "str"), ["$: is empty or blank; write the text"])
        self.assertEqual(errors(" \t", "str"), ["$: is empty or blank; write the text"])
        self.assertEqual(errors(3, "str"), ["$: expected a string, got number"])
        self.assertEqual(errors(None, "str"), ["$: expected a string, got null"])

    def test_line_is_one_line(self):
        self.assertEqual(errors("one line", "line"), [])
        self.assertEqual(errors("two\nlines", "line"), ["$: has a line break; write one line"])
        self.assertEqual(errors("cr\rhere", "line"), ["$: has a line break; write one line"])
        self.assertEqual(errors("", "line"), ["$: is empty or blank; write the text"])

    def test_text_allows_empty(self):
        self.assertEqual(errors("", "text"), [])
        self.assertEqual(errors([], "text"), ["$: expected a string, got list"])

    def test_int_bool_any(self):
        self.assertEqual(errors(3, "int"), [])
        self.assertEqual(errors(True, "int"), ["$: expected an integer, got boolean"])
        self.assertEqual(errors(1.5, "int"), ["$: expected an integer, got number"])
        self.assertEqual(errors(False, "bool"), [])
        self.assertEqual(errors(0, "bool"), ["$: expected true or false, got number"])
        self.assertEqual(errors({"a": [1]}, "any"), [])

    def test_enum(self):
        shape = ("enum", ["a", "b"])
        self.assertEqual(errors("a", shape), [])
        self.assertEqual(errors("c", shape), ['$: "c" is not one of "a", "b"'])
        self.assertEqual(errors(True, ("enum", [1])), ['$: true is not one of 1'])

    def test_enum_is_type_strict(self):
        self.assertEqual(errors(1, ("enum", [1, 2])), [])
        self.assertEqual(errors(1.0, ("enum", [1, 2])), ["$: 1.0 is not one of 1, 2"])
        self.assertEqual(errors(1, ("enum", [1.0])), ["$: 1 is not one of 1.0"])
        self.assertEqual(errors("1", ("enum", [1])), ['$: "1" is not one of 1'])


class CompositeTest(unittest.TestCase):
    SHAPE = {"title": "str", "items": [{"ref": "str", "summary": "line", "category?": "str"}],
             "note?": "text"}

    def test_valid(self):
        v = {"title": "T", "items": [{"ref": "#1", "summary": "s"}, {"ref": "#2", "summary": "t", "category": "bug"}]}
        self.assertEqual(errors(v, self.SHAPE), [])
        self.assertEqual(errors({"title": "T", "items": []}, self.SHAPE), [])

    def test_paths_name_the_element(self):
        v = {"title": "T", "items": [{"ref": "#1", "summary": "ok"}, {"ref": "", "summary": " "}]}
        self.assertEqual(errors(v, self.SHAPE), ["$.items[1].ref: is empty or blank; write the text",
                                                 "$.items[1].summary: is empty or blank; write the text"])

    def test_missing_and_unknown_keys(self):
        v = {"items": [{"ref": "#1", "summary": "s", "colour": "red"}], "extra": 1, "zeta": 2}
        self.assertEqual(errors(v, self.SHAPE), [
            "$: title is missing",
            "$.items[0]: unknown key(s) colour; keep only category, ref, summary",
            "$: unknown key(s) extra, zeta; keep only items, note, title",
        ])

    def test_wrong_container_types(self):
        self.assertEqual(errors([], self.SHAPE), ["$: expected an object, got list"])
        self.assertEqual(errors({"title": "T", "items": {}}, self.SHAPE), ["$.items: expected a list, got object"])
        self.assertEqual(errors({"title": "T", "items": ["x"]}, self.SHAPE),
                         ["$.items[0]: expected an object, got string"])

    def test_custom_root_path(self):
        self.assertEqual(errors(1, "str", "model.title"), ["model.title: expected a string, got number"])


class MalformedShapeTest(unittest.TestCase):
    def test_bad_shapes_raise(self):
        for shape in ("string", ("enum",), ("one_of", ["a"]), ["str", "int"], 3, ("enum", [True]),
                      ("enum", ["a", None]), {"x": "str", "x?": "str"}):
            with self.assertRaises(ValueError, msg=repr(shape)):
                errors("x", shape)


class CliTest(unittest.TestCase):
    def run_cli(self, shape, value):
        return subprocess.run([sys.executable, PATH, json.dumps(shape)], input=json.dumps(value),
                              capture_output=True, text=True, timeout=30)

    def test_ok_and_problem(self):
        res = self.run_cli({"a": ["enum", ["x"]]}, {"a": "x"})
        self.assertEqual((res.returncode, res.stdout), (0, ""))
        res = self.run_cli({"a": ["enum", ["x"]], "b?": ["str"]}, {"a": "y", "b": [""]})
        self.assertEqual(res.returncode, 1)
        self.assertEqual(res.stdout.splitlines(), ['$.a: "y" is not one of "x"', "$.b[0]: is empty or blank; write the text"])

    def test_malformed_shape_is_exit_2(self):
        res = self.run_cli({"a": "str", "a?": "str"}, {"a": "x"})
        self.assertEqual(res.returncode, 2)
        self.assertIn("both required and optional", res.stderr)
        res = self.run_cli(["enum", [True]], True)
        self.assertEqual(res.returncode, 2)

    def test_bad_input(self):
        res = subprocess.run([sys.executable, PATH, "{"], input="{}", capture_output=True, text=True, timeout=30)
        self.assertEqual(res.returncode, 2)
        self.assertIn("not JSON", res.stderr)


if __name__ == "__main__":
    unittest.main()
