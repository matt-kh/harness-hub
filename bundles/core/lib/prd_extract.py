#!/usr/bin/env python3
"""The PRD model contract and its reader: the shape of "prd_model": 1 and the extraction of the
model from a write-prd Markdown export. Stdlib only, 3.9+.

/write-prd publishes a PRD with its machine-readable model (prd.json) either as a file or as the
last section of a Google Doc: the heading "Machine-readable model (write-prd)" and a fenced json
block. /plan-epic reads that model back to break the PRD into tickets. Both skills carry an
inlined copy of the block between the `>>> prd_extract` / `<<< prd_extract` markers below
(principle 10: no skill calls another skill's script by path); bundles/core/tests/run.sh
(sync_inline.py --check) fails when a copy drifts from this file. The block imports nothing: the
renderer imports `json` and `re` before it, and validates the shape with the `shape_check` block.

API (inside the block):
    PRD_MODEL        the contract version, 1; a model with another prd_model is refused
    PRD_APPENDIX     the heading of the appendix that holds the model in a Markdown export
    PRD_MODEL_SHAPE  the shape of a "prd_model": 1 document for shape_check's shape_errors()
                     (sections is checked by the caller: an object keyed by section id)
    extract_model(markdown) -> the model (any JSON) found in the last appendix of MARKDOWN, or
                     raise ValueError naming what is missing. A Docs export may backslash-escape
                     Markdown characters; they are undone when the block is not JSON as it stands
                     (JSON's own escapes, \\\\ and \\", are never touched). The fence may be longer
                     than three backticks (the renderer lengthens it past any backtick run).
"""
import json
import re

# >>> prd_extract
# The "prd_model": 1 contract between /write-prd (writes it) and /plan-epic (reads it); a change
# that removes or renames a key, or changes its meaning, is prd_model 2 and both skills change.
PRD_MODEL = 1
PRD_APPENDIX = "Machine-readable model (write-prd)"
PRD_MODEL_SHAPE = {
    "prd_model": ("enum", [PRD_MODEL]),
    "title": "line",
    "slug": "line",
    "summary": "str",
    "sections": "any",   # an object keyed by section id: checked by the caller
    "requirements?": [{"id": "line", "text": "line", "acceptance?": ["line"], "section?": "line"}],
    "open_questions": [{"question": "line", "section?": "line"}],
    "sources": [{"ref": "line", "title?": "line", "url?": "line"}],
}
_MD_ESCAPE_RE = re.compile(r"\\([!#()*+.<>\[\]_`{}|~-])")


def extract_model(markdown):
    """The model in the appendix of a write-prd Markdown export, or raise ValueError. A Docs
    export may backslash-escape Markdown characters; they are undone when the block is not JSON
    as it stands (JSON's own escapes, \\\\ and \\", are never touched)."""
    lines = markdown.splitlines()
    heads = [i for i, ln in enumerate(lines)
             if ln.startswith("#") and _MD_ESCAPE_RE.sub(r"\1", ln).lstrip("#").strip() == PRD_APPENDIX]
    if not heads:
        raise ValueError("no \"%s\" appendix" % PRD_APPENDIX)
    j = heads[-1] + 1
    while j < len(lines) and not lines[j].strip():
        j += 1
    m = re.match(r"^(`{3,})\s*json\s*$", lines[j].strip()) if j < len(lines) else None
    if not m:
        raise ValueError("the appendix holds no fenced json block")
    fence, body = m.group(1), []
    for ln in lines[j + 1:]:
        if ln.strip() == fence:
            break
        body.append(ln)
    else:
        raise ValueError("the appendix's json block is not closed")
    raw = "\n".join(body)
    try:
        return json.loads(raw)
    except ValueError:
        return json.loads(_MD_ESCAPE_RE.sub(r"\1", raw))
# <<< prd_extract


if __name__ == "__main__":
    import sys
    try:
        print(json.dumps(extract_model(sys.stdin.read()), indent=2, sort_keys=True, ensure_ascii=False))
    except ValueError as exc:
        print("prd_extract: %s" % exc, file=sys.stderr)
        sys.exit(1)
