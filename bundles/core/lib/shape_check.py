#!/usr/bin/env python3
"""Check a JSON value against a small, fixed shape. Stdlib only, 3.9+.

The skills' renderers read a judgement JSON the model wrote (release notes, PRDs, scores) and
refuse it when its shape is wrong, before rendering anything (principle 9: deterministic by
construction). One validator serves them all (principle 10): each renderer carries an inlined
copy of the block between the `>>> shape_check` / `<<< shape_check` markers below;
bundles/core/tests/run.sh (sync_inline.py --check) fails when a copy drifts from this file.
The block imports nothing, like the other core blocks.

A shape is plain data, written in the renderer:
    "str"                 a string with at least one non-blank character
    "line"                like "str", on one line (no line break)
    "text"                any string, empty allowed
    "int"                 an integer (a boolean is not an integer)
    "bool"                true or false
    "any"                 anything
    ("enum", [A, B, ...]) one of the listed strings or numbers, type-strict: 1.0 does not match
                          1 and true matches nothing (booleans are not enum members)
    [SHAPE]               a list (empty allowed) whose every element matches SHAPE
    {"k": SHAPE, "o?": SHAPE}
                          an object with exactly these keys: "k" is required, a key written
                          with a trailing "?" is optional, any other key is an error ("x" and
                          "x?" together are a malformed shape)

API (inside the block):
    shape_errors(value, shape, path="$") -> list of "PATH: problem" strings, [] when it fits
A malformed shape raises ValueError (a bug in the renderer, never in the input).

CLI:  shape_check.py SHAPE_JSON < value.json   (a JSON shape: tuples written as lists whose
      first element is "enum"); prints one problem per line, exit 1 when there is any,
      2 when the shape or the value cannot be read.
"""
import json
import sys

# >>> shape_check
_SHAPE_SCALARS = ("str", "line", "text", "int", "bool", "any")


def _shape_kind(value: object) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "boolean"
    if isinstance(value, (int, float)):
        return "number"
    if isinstance(value, str):
        return "string"
    if isinstance(value, list):
        return "list"
    if isinstance(value, dict):
        return "object"
    return type(value).__name__


def shape_errors(value: object, shape: object, path: str = "$") -> list:
    """Problems of VALUE against SHAPE, one "PATH: problem" string each; [] when it fits."""
    if isinstance(shape, str):
        if shape not in _SHAPE_SCALARS:
            raise ValueError("shape_check: unknown scalar shape %r at %s" % (shape, path))
        if shape == "any":
            return []
        if shape == "int":
            ok = isinstance(value, int) and not isinstance(value, bool)
            return [] if ok else ["%s: expected an integer, got %s" % (path, _shape_kind(value))]
        if shape == "bool":
            return [] if isinstance(value, bool) else ["%s: expected true or false, got %s" % (path, _shape_kind(value))]
        if not isinstance(value, str):
            return ["%s: expected a string, got %s" % (path, _shape_kind(value))]
        if shape != "text" and not value.strip():
            return ["%s: is empty or blank; write the text" % path]
        if shape == "line" and ("\n" in value or "\r" in value):
            return ["%s: has a line break; write one line" % path]
        return []
    if isinstance(shape, tuple):
        if len(shape) != 2 or shape[0] != "enum" or not isinstance(shape[1], (list, tuple)) or any(
                isinstance(m, bool) or not isinstance(m, (str, int, float)) for m in shape[1]):
            raise ValueError("shape_check: malformed enum shape at %s (members are strings or numbers)" % path)
        if any(type(value) is type(m) and value == m for m in shape[1]):
            return []
        return ["%s: %s is not one of %s" % (path, json.dumps(value), ", ".join(json.dumps(x) for x in shape[1]))]
    if isinstance(shape, list):
        if len(shape) != 1:
            raise ValueError("shape_check: a list shape holds exactly one element shape at %s" % path)
        if not isinstance(value, list):
            return ["%s: expected a list, got %s" % (path, _shape_kind(value))]
        out = []
        for i, item in enumerate(value):
            out.extend(shape_errors(item, shape[0], "%s[%d]" % (path, i)))
        return out
    if isinstance(shape, dict):
        known = set()
        for key in shape:
            name = key[:-1] if key.endswith("?") else key
            if name in known:
                raise ValueError("shape_check: key %r is both required and optional at %s" % (name, path))
            known.add(name)
        if not isinstance(value, dict):
            return ["%s: expected an object, got %s" % (path, _shape_kind(value))]
        out = []
        for key in shape:
            name = key[:-1] if key.endswith("?") else key
            if name in value:
                out.extend(shape_errors(value[name], shape[key], "%s.%s" % (path, name)))
            elif not key.endswith("?"):
                out.append("%s: %s is missing" % (path, name))
        extra = sorted(str(k) for k in value if k not in known)
        if extra:
            out.append("%s: unknown key(s) %s; keep only %s" % (path, ", ".join(extra), ", ".join(sorted(known))))
        return out
    raise ValueError("shape_check: unsupported shape %r at %s" % (shape, path))
# <<< shape_check


def _from_json(shape: object) -> object:
    """A JSON-written shape: ["enum", [..]] becomes the enum tuple."""
    if isinstance(shape, list):
        if len(shape) == 2 and shape[0] == "enum" and isinstance(shape[1], list):
            return ("enum", shape[1])
        return [_from_json(s) for s in shape]
    if isinstance(shape, dict):
        return {k: _from_json(v) for k, v in shape.items()}
    return shape


def main(argv: list) -> int:
    if len(argv) != 2:
        print("usage: shape_check.py SHAPE_JSON < value.json", file=sys.stderr)
        return 2
    try:
        shape = _from_json(json.loads(argv[1]))
        value = json.load(sys.stdin)
    except ValueError as exc:
        print("shape_check: not JSON: %s" % exc, file=sys.stderr)
        return 2
    try:
        problems = shape_errors(value, shape)
    except ValueError as exc:
        print("%s" % exc, file=sys.stderr)
        return 2
    for p in problems:
        print(p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
