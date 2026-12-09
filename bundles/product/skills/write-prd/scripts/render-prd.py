#!/usr/bin/env python3
"""Render a product requirement document (PRD) deterministically from the model's judgement JSON.

Usage: render-prd.py --model prd.json --out-dir DIR [--facts facts.json] [--check]
                     [--publish gdoc|file]
       render-prd.py --extract FILE.md       (FILE "-" = stdin)

prd.json    the judgement JSON the model wrote (references/prd-model.md, "prd_model": 1): a
            title, a slug, a summary, the text per configured section, requirements, open
            questions and the sources it was drafted from. This shape is the contract
            /plan-epic reads: stable and versioned by prd_model.
facts.json  optional: the output of prd-facts.sh (the fetched source, the revision target,
            existing docs/prd files, the repository root and branches); with it the source must
            be cited and a revision target must be a write-prd document

Writes into DIR:
  prd.json      the model as validated and published: known sections only, text stripped,
                closing keywords rewritten, @mentions as code, keys sorted (the file target
                commits it as docs/prd/<slug>.json; /plan-epic reads it)
  prd.md        the PRD (Markdown): title, summary, one section per product.prd_sections entry
                in config order, requirements, open questions (under the section with id
                open_questions when configured, else after the requirements), sources, and the
                neutral footer "Drafted by an agent (write-prd) ..."
  prd-gdoc.md   prd.md followed by the appendix "Machine-readable model (write-prd)": prd.json in
                a fenced json block (the Google Doc target; --extract reads it back)
  preview.md    counts, the gaps, sources not fetched, every rewrite, the facts' warnings, the
                publish target with the exact commands, then prd.md

--extract prints the model found in the appendix of a Markdown export (`gdoc export ID --md`),
normalised exactly like prd.json (Markdown backslash escapes a Docs export adds are undone when
the block is not JSON as is); exit 1 when there is no appendix or it is not a valid model.

Checks (--check refuses; without it they are warnings, except a wrong shape and a bad slug):
a model that does not fit the shape (prd_model missing or not 1 included), a section id that
is not configured, a required section that is empty and not named by an open question (never
invent it: ask, or carry it as an open question), an open question naming an unknown section or
open_questions itself, requirement ids not R<n> or repeated or naming an unknown section, a
Markdown heading line inside a text (demoted to bold without --check), a closing keyword in a
source ref, a source url that is not http(s), a slug outside ^[a-z0-9][a-z0-9-]{0,60}$, a
fetched source that is not cited, a revision target that is not a write-prd document carrying
agent_provenance=agent-created, facts with errors.

Closing keywords and @mentions: the core `closing_rewrite` block (the gitlab guard's keyword
set); keyword + reference becomes the bare reference, --check fails instead.

The model shape (the /plan-epic contract) and the --extract reader are the core `prd_extract`
block, inlined here and in /plan-epic's render-epic.py so the two skills cannot drift.

Config (harness config build/config.json, HARNESS_CONFIG_JSON / HARNESS_HOME):
  product.prd_sections   ordered [{id, heading, required}]; default problem, users, goals,
                         non_goals, success_metrics (required) and open_questions (optional);
                         the ids requirements and sources are reserved
"""
import argparse
import json
import os
import re
import shlex
import sys

# >>> harness_config
_HARNESS_CFG = None


def _harness_cfg_path():
    return os.environ.get("HARNESS_CONFIG_JSON") or os.path.join(
        os.environ.get("HARNESS_HOME") or os.path.expanduser("~/harness-hub"), "build", "config.json")


def cfg(key, default=None):
    """Dotted lookup in the compiled harness config, e.g. cfg("jira.url", "")."""
    global _HARNESS_CFG
    if _HARNESS_CFG is None:
        try:
            with open(_harness_cfg_path()) as fh:
                _HARNESS_CFG = json.load(fh)
        except (OSError, ValueError):
            _HARNESS_CFG = {}
        if not isinstance(_HARNESS_CFG, dict):
            _HARNESS_CFG = {}
    cur = _HARNESS_CFG
    for part in key.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return default
        cur = cur[part]
    return cur
# <<< harness_config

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

DEFAULT_SECTIONS = [
    {"id": "problem", "heading": "Problem", "required": True},
    {"id": "users", "heading": "Users", "required": True},
    {"id": "goals", "heading": "Goals", "required": True},
    {"id": "non_goals", "heading": "Non-goals", "required": True},
    {"id": "success_metrics", "heading": "Success metrics", "required": True},
    {"id": "open_questions", "heading": "Open questions", "required": False},
]
OPEN_ID = "open_questions"
OPEN_HEADING = "Open questions"
REQ_HEADING = "Requirements"
RESERVED_IDS = ("requirements", "sources")   # rendered headings of their own
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,60}$")
SECTION_ID_RE = re.compile(r"^[a-z][a-z0-9_]*$")
REQ_ID_RE = re.compile(r"^R[0-9]+$")
URL_RE = re.compile(r"^https?://[^\s()<>\[\]]+$")
HEADING_RE = re.compile(r"^\s{0,3}#{1,6}\s")
FOOTER_MARK = "Drafted by an agent (write-prd)"
FOOTER = FOOTER_MARK + " from {n}; a draft for review, not an approved requirement."
APPENDIX = PRD_APPENDIX
GDOC_MIME = "application/vnd.google-apps.document"

MODEL_SHAPE = PRD_MODEL_SHAPE   # the /plan-epic contract: the prd_extract block
SECTION_SHAPE = {"body": "text", "items?": ["line"]}
SECTIONS_SHAPE = [{"id": "line", "heading": "line", "required?": "bool"}]

# >>> closing_rewrite
# The closing keywords, written exactly as the keyword alternation of CLOSE_RE in
# bundles/gitlab/guard.d/40-gitlab-closing.sh (tests/unit/test_closing_rewrite.py compares the
# two texts); matched in any case, then an optional colon and an optional "issue(s)" word.
CLOSING_KEYWORDS = r"[Cc]los(e|es|ed|ing)|[Ff]ix(es|ed|ing)?|[Rr]esolv(e|es|ed|ing)|[Ii]mplement(s|ed|ing)?"
_CLOSING_REF = (r"(?:https?://[^\s)\]>]+/(?:issues|pull|merge_requests|work_items)/\d+"
                r"|[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*#\d+"
                r"|#\d+"
                r"|[A-Z][A-Z0-9_]*-\d+)")
CLOSING_RE = re.compile(r"\b(?i:" + CLOSING_KEYWORDS + r")\b:?\s+(?i:issues?\s+)?(?P<ref>" + _CLOSING_REF + r")(?![\w-])")
# @login / @group/team mentions notify people when the text lands in an issue, a PR/MR, a
# release or a document: written as code (`@login`), never as a live mention. An e-mail
# address is no mention.
MENTION_RE = re.compile(r"(?<![\w.`@/])@([A-Za-z0-9](?:[A-Za-z0-9_.-]*[A-Za-z0-9_])?(?:/[A-Za-z0-9_.-]+)?)(?![\w`@])")


class Rewriter:
    """Rewrite closing keyword + reference to the bare reference, remembering each rewrite."""

    def __init__(self):
        self.done = []

    def __call__(self, where, text):
        def sub(m):
            self.done.append((where, m.group(0), m.group("ref")))
            return m.group("ref")
        # repeat until stable: removing one keyword can bring the next in front of a reference
        # ("Fix fixes #1" -> "Fix #1" -> "#1"); five rounds cover any real text
        for _ in range(5):
            new = CLOSING_RE.sub(sub, text)
            if new == text:
                break
            text = new
        return MENTION_RE.sub(r"`@\1`", text)
# <<< closing_rewrite


def die(msg):
    print("render-prd: " + msg, file=sys.stderr)
    sys.exit(1)


def load(path, what):
    try:
        if path == "-":
            return json.load(sys.stdin)
        with open(path) as fh:
            return json.load(fh)
    except OSError as exc:
        die("cannot read the %s %s: %s" % (what, path, exc.strerror))
    except ValueError as exc:
        die("the %s %s is not JSON: %s" % (what, path, exc))
    return None


def sections_config():
    secs = cfg("product.prd_sections", DEFAULT_SECTIONS)
    problems = shape_errors(secs, SECTIONS_SHAPE, "product.prd_sections")
    if not problems:
        ids = [s["id"] for s in secs]
        if not secs:
            problems.append("product.prd_sections: is empty")
        elif len(set(ids)) != len(ids):
            problems.append("product.prd_sections: an id is listed twice")
        else:
            problems += ["product.prd_sections: id %s is not lower-case snake_case" % json.dumps(i)
                         for i in ids if not SECTION_ID_RE.match(i)]
            problems += ["product.prd_sections: id %s is reserved (the renderer writes its own %s heading); "
                         "choose another id" % (json.dumps(i), i) for i in ids if i in RESERVED_IDS]
            problems += ["product.prd_sections: heading %s holds a closing keyword (%s); write the bare reference"
                         % (json.dumps(s["heading"]), CLOSING_RE.search(s["heading"]).group(0))
                         for s in secs if CLOSING_RE.search(s["heading"])]
    if problems:
        die("%s; fix it in harness.toml (harness doctor: product-config names the fix)" % problems[0])
    return [{"id": s["id"], "heading": s["heading"], "required": s.get("required", True)} for s in secs]


def map_texts(model, ids, fn):
    """A copy of MODEL with fn(where, text) applied to every text field; sections in config
    order, unknown sections dropped (they are warned about, never rendered)."""
    out = {"prd_model": model["prd_model"], "title": fn("title", model["title"]), "slug": model["slug"],
           "summary": fn("summary", model["summary"]), "sections": {}}
    for sid in ids:
        sec = model["sections"].get(sid)
        if sec is None:
            continue
        new = {"body": fn("sections.%s.body" % sid, sec["body"])}
        if "items" in sec:
            new["items"] = [fn("sections.%s.items[%d]" % (sid, n), i) for n, i in enumerate(sec["items"])]
        out["sections"][sid] = new
    if "requirements" in model:
        reqs = []
        for n, r in enumerate(model["requirements"]):
            new = {"id": r["id"], "text": fn("requirements[%d].text" % n, r["text"])}
            if "acceptance" in r:
                new["acceptance"] = [fn("requirements[%d].acceptance[%d]" % (n, k), a) for k, a in enumerate(r["acceptance"])]
            if "section" in r:
                new["section"] = r["section"]
            reqs.append(new)
        out["requirements"] = reqs
    qs = []
    for n, q in enumerate(model["open_questions"]):
        new = {"question": fn("open_questions[%d]" % n, q["question"])}
        if "section" in q:
            new["section"] = q["section"]
        qs.append(new)
    out["open_questions"] = qs
    srcs = []
    for n, s in enumerate(model["sources"]):
        new = {"ref": s["ref"]}
        if "title" in s:
            new["title"] = fn("sources[%d].title" % n, s["title"])
        if "url" in s:
            new["url"] = s["url"]
        srcs.append(new)
    out["sources"] = srcs
    return out


def demote(text):
    """Markdown heading lines inside a text become bold: the renderer owns the headings."""
    return "\n".join("**%s**" % re.sub(r"^\s{0,3}#{1,6}\s+", "", ln).rstrip(" #") if HEADING_RE.match(ln) else ln
                     for ln in text.split("\n"))


def normalise(model):
    return json.dumps(model, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def filled(model, sid):
    sec = model["sections"].get(sid) or {}
    if sec.get("body", "").strip() or sec.get("items"):
        return True
    return sid == OPEN_ID and bool(model["open_questions"])


def asked(model, sid):
    return [q for q in model["open_questions"] if q.get("section") == sid]


def target_ok(target):
    return (isinstance(target, dict) and target.get("mimeType") == GDOC_MIME
            and target.get("provenance") == "agent-created" and target.get("is_write_prd") is True)


def check_model(model, secs, facts):
    """Problems as (fatal_always, text); shape first: nothing else is read from a wrong shape."""
    problems = shape_errors(model, MODEL_SHAPE, "model")
    if problems:
        return [(True, p) for p in problems]
    out = []
    if not isinstance(model["sections"], dict):
        return [(True, "model.sections: expected an object keyed by section id, got %s" % _shape_kind(model["sections"]))]
    ids = [s["id"] for s in secs]
    known = "(%s)" % ", ".join(ids)
    for sid, sec in model["sections"].items():
        if sid not in ids:
            out.append((False, "model.sections.%s: not a section of product.prd_sections %s; move the text into a "
                               "configured section, or add the section to the config" % (sid, known)))
            continue
        out += [(True, p) for p in shape_errors(sec, SECTION_SHAPE, "model.sections.%s" % sid)]
    if any(fatal for fatal, _ in out):
        return out
    if not SLUG_RE.match(model["slug"]):
        out.append((True, "model.slug: %s is not a slug; write lower-case letters, digits and hyphens, starting with a "
                          "letter or digit, at most 61 characters (e.g. \"csv-export\")" % json.dumps(model["slug"])))
    for n, q in enumerate(model["open_questions"]):
        if q.get("section") == OPEN_ID:
            out.append((False, "model.open_questions[%d].section: open_questions is where the questions are listed; "
                               "name the section the question stands for, or leave section out" % n))
        elif "section" in q and q["section"] not in ids:
            out.append((False, "model.open_questions[%d].section: %s is not a section of product.prd_sections %s"
                               % (n, q["section"], known)))
    for s in secs:
        if s["required"] and not filled(model, s["id"]) and not asked(model, s["id"]):
            out.append((False, "model.sections.%s: the required section %s is empty; fill it from the input, or ask "
                               "the user and carry it as an open question with \"section\": \"%s\" (never invent it)"
                               % (s["id"], json.dumps(s["heading"]), s["id"])))
    seen = set()
    for n, r in enumerate(model.get("requirements") or []):
        if not REQ_ID_RE.match(r["id"]):
            out.append((False, "model.requirements[%d].id: %s is not R<number>; write R1, R2, ..." % (n, json.dumps(r["id"]))))
        elif r["id"] in seen:
            out.append((False, "model.requirements[%d].id: %s is listed twice; give every requirement its own id" % (n, r["id"])))
        seen.add(r["id"])
        if "section" in r and r["section"] not in ids:
            out.append((False, "model.requirements[%d].section: %s is not a section of product.prd_sections %s"
                               % (n, r["section"], known)))
    for n, src in enumerate(model["sources"]):
        if "url" in src and not URL_RE.match(src["url"]):
            out.append((False, "model.sources[%d].url: not an http(s) URL; drop it or write the link" % n))
        m = CLOSING_RE.search(src["ref"])
        if m:
            out.append((False, "model.sources[%d].ref: closing keyword %r; write the bare %s" % (n, m.group(0), m.group("ref"))))

    def heading(where, text):
        for k, ln in enumerate(text.split("\n")):
            if HEADING_RE.match(ln):
                out.append((False, "model.%s: line %d is a Markdown heading (%s); the renderer owns the headings: "
                                   "write it as plain text or **bold**" % (where, k + 1, json.dumps(ln.strip()))))
        return text
    map_texts(model, ids, heading)
    fsrc = (facts or {}).get("source")
    if isinstance(fsrc, dict) and fsrc.get("ref") and fsrc["ref"] not in [s["ref"] for s in model["sources"]]:
        out.append((False, "model.sources: the source the facts fetched (%s) is not cited; add {\"ref\": \"%s\"} "
                           "with its title and url" % (fsrc["ref"], fsrc["ref"])))
    tgt = (facts or {}).get("target")
    if isinstance(tgt, dict) and not target_ok(tgt):
        out.append((False, "facts.target: %s is not a write-prd document carrying agent_provenance=agent-created "
                           "(mimeType %s, provenance %s, write-prd footer %s); never import into it: drop --target "
                           "and publish a new document" % (tgt.get("id"), tgt.get("mimeType"), tgt.get("provenance"),
                                                           "yes" if tgt.get("is_write_prd") else "no")))
    return out


def section_lines(model, secs, s):
    sid = s["id"]
    sec = model["sections"].get(sid) or {}
    lines = []
    if sec.get("body"):
        lines += [sec["body"], ""]
    if sec.get("items"):
        lines += ["- " + i for i in sec["items"]] + [""]
    if sid == OPEN_ID:
        lines += question_lines(model, secs)
    if not lines:
        if asked(model, sid):
            lines = ["_Open: see the open questions._", ""]
        elif s["required"]:
            lines = ["_Missing: a required section with no input yet._", ""]
        else:
            lines = ["_Not covered yet._", ""]
    return lines


def question_lines(model, secs):
    heads = {s["id"]: s["heading"] for s in secs}
    out = []
    for q in model["open_questions"]:
        sid = q.get("section")
        out.append("- **%s:** %s" % (heads.get(sid, sid), q["question"]) if sid else "- " + q["question"])
    return out + [""] if out else []


def requirement_lines(model, secs):
    heads = {s["id"]: s["heading"] for s in secs}
    out = []
    for r in model.get("requirements") or []:
        sec = " _(%s)_" % heads.get(r["section"], r["section"]) if r.get("section") else ""
        out.append("- **%s** %s%s" % (r["id"], r["text"], sec))
        out += ["  - Acceptance: " + a for a in r.get("acceptance") or []]
    return out + [""] if out else []


def render(model, secs):
    lines = ["# " + model["title"], "", model["summary"], ""]
    for s in secs:
        lines += ["## " + s["heading"], ""] + section_lines(model, secs, s)
    if model.get("requirements"):
        lines += ["## " + REQ_HEADING, ""] + requirement_lines(model, secs)
    if OPEN_ID not in [s["id"] for s in secs] and model["open_questions"]:
        lines += ["## " + OPEN_HEADING, ""] + question_lines(model, secs)
    lines += ["## Sources", ""]
    if model["sources"]:
        for s in model["sources"]:
            head = "[%s](%s)" % (s["ref"], s["url"]) if s.get("url") else s["ref"]
            lines.append("- %s%s" % (head, ": " + s["title"] if s.get("title") else ""))
        lines.append("")
    else:
        lines += ["_Notes given in the conversation._", ""]
    n = len(model["sources"])
    what = "notes given in the conversation" if not n else "%d source%s" % (n, "" if n == 1 else "s")
    lines += ["---", "", FOOTER.format(n=what), ""]
    return "\n".join(lines)


def with_appendix(prd, model_json):
    """prd.md + the appendix holding prd.json in a fence longer than any backtick run inside it."""
    run = max([len(m) for m in re.findall(r"`+", model_json)] + [2])
    fence = "`" * (run + 1)
    return prd + "\n## %s\n\n%sjson\n%s%s\n" % (APPENDIX, fence, model_json, fence)


def extract_main(path):
    try:
        text = sys.stdin.read() if path == "-" else open(path).read()
    except OSError as exc:
        die("cannot read %s: %s" % (path, exc.strerror))
    try:
        model = extract_model(text)
    except ValueError as exc:
        die("%s in %s; is it a write-prd document?" % (exc, path))
    problems = shape_errors(model, MODEL_SHAPE, "model")
    if problems:
        die("the extracted model does not fit prd_model %d: %s" % (PRD_MODEL, problems[0]))
    sys.stdout.write(normalise(model))
    return 0


def code(lines):
    return ["```sh"] + lines + ["```", ""]


def publish_lines(model, facts, publish, out_dir):
    q = shlex.quote
    md, gmd, pj = (os.path.join(out_dir, f) for f in ("prd.md", "prd-gdoc.md", "prd.json"))
    lines = ["## Publish (only after the user's yes)", ""]
    facts = facts or {}
    if publish in (None, "gdoc"):
        tgt = facts.get("target")
        if target_ok(tgt):
            lines += ["**Google Doc**: revise %s (agent-created, written by write-prd); read the marker back first:" % tgt["id"], ""]
            lines += code(["gdoc meta %s | jq -r .properties.agent_provenance   # must print agent-created" % q(tgt["id"]),
                           "gdoc import %s %s" % (q(tgt["id"]), q(gmd))])
            lines += ["Never `--force`. If the import refuses because of open comments, stop and ask the user."
                      + (" It has %d open comment(s) now: ask before importing." % tgt["open_comments"]
                         if tgt.get("open_comments") else ""), ""]
        else:
            if isinstance(tgt, dict):
                lines += ["The target %s is not a write-prd document carrying `agent-created`: never write to it." % tgt.get("id"), ""]
            lines += ["**Google Doc** (a new document, stamped `agent_provenance=agent-created` by the create):", ""]
            lines += code(["gdoc create %s --from %s" % (q(model["title"]), q(gmd))])
            lines += ["A later revision: gather the facts with `prd-facts.sh --target '<ID>'` and render again; the "
                      "import is offered only into a write-prd document carrying `agent-created`.", ""]
        src = facts.get("source")
        if isinstance(src, dict) and src.get("kind") == "gdoc" and not (isinstance(tgt, dict) and tgt.get("id") == src.get("ref")):
            lines += ["The source document %s is input only: never write to it." % src["ref"], ""]
    if publish in (None, "file"):
        rel = "docs/prd/%s" % model["slug"]
        root = facts.get("repo_root")
        lines += ["**File** `%s.md` and `%s.json` on a new non-default branch, delivered through a PR/MR labelled "
                  "`agent-worked`:" % (rel, rel), ""]
        if facts and not root:
            lines += ["Not available: the facts were gathered outside a git checkout.", ""]
        else:
            existing = {e.get("slug"): e for e in facts.get("existing") or []}
            if not facts:
                lines += ["Not checked whether it exists: render with --facts to see.", ""]
            elif model["slug"] in existing:
                t = existing[model["slug"]].get("title") or "untitled"
                lines += ["It already exists (%s): replace it only after the user agrees; else choose another slug." % t, ""]
            else:
                lines += ["A new path.", ""]
            if facts.get("branch") and facts.get("branch") == facts.get("default_branch"):
                lines += ["You are on the default branch (%s): create the branch first; never commit to %s."
                          % (facts["branch"], facts["branch"]), ""]
            dest = os.path.join(root, rel) if root else rel
            sw = "git -C %s switch -c %s" % (q(root), q("prd-" + model["slug"])) if root else "git switch -c %s" % q("prd-" + model["slug"])
            lines += code([sw, "mkdir -p %s && cp %s %s && cp %s %s" % (
                q(os.path.dirname(dest)), q(md), q(dest + ".md"), q(pj), q(dest + ".json"))])
            lines += ["Commit both files (imperative subject, no ticket key, no closing keyword) and deliver them the way "
                      "the repository delivers changes.", ""]
    return lines


def preview(model, secs, facts, prd, rw, publish, out_dir):
    nfill = sum(1 for s in secs if filled(model, s["id"]))
    lines = ["# Preview: %s" % model["title"], "",
             "Slug `%s`; %d of %d section(s) filled; %d requirement(s); %d open question(s); %d source(s)." % (
                 model["slug"], nfill, len(secs), len(model.get("requirements") or []), len(model["open_questions"]),
                 len(model["sources"])), ""]
    gaps = []
    for s in secs:
        if filled(model, s["id"]):
            continue
        if asked(model, s["id"]):
            gaps.append("- %s: carried as %d open question(s)" % (s["heading"], len(asked(model, s["id"]))))
        elif s["required"]:
            gaps.append("- %s: required and empty (ask the user)" % s["heading"])
        else:
            gaps.append("- %s: optional, left empty" % s["heading"])
    if gaps:
        lines += ["## Gaps", ""] + gaps + [""]
    fetched = ((facts or {}).get("source") or {}).get("ref")
    unfetched = [s["ref"] for s in model["sources"] if s["ref"] != fetched]
    if unfetched:
        lines += ["## Not fetched: confirm with the user", "",
                  "Cited but not read by prd-facts.sh; make sure the PRD says only what the user told you about them:",
                  ""] + ["- " + r for r in unfetched] + [""]
    if rw.done:
        lines += ["## Closing keywords rewritten to mentions", ""]
        lines += ["- %s: `%s` -> `%s`" % (w, old, new) for w, old, new in rw.done]
        lines.append("")
    if facts and facts.get("warnings"):
        lines += ["## Warnings from the facts", ""] + ["- " + w for w in facts["warnings"]] + [""]
    lines += publish_lines(model, facts, publish, out_dir)
    lines += ["## PRD", "", prd]
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Render a PRD from the model's judgement JSON.")
    ap.add_argument("--model")
    ap.add_argument("--out-dir")
    ap.add_argument("--facts")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--publish", choices=("gdoc", "file"))
    ap.add_argument("--extract", metavar="FILE")
    a = ap.parse_args(argv)
    if a.extract:
        return extract_main(a.extract)
    if not a.model or not a.out_dir:
        ap.error("--model and --out-dir are required (or --extract FILE)")
    model = load(a.model, "model")
    facts = load(a.facts, "facts") if a.facts else None
    if a.facts and not isinstance(facts, dict):
        die("the facts are not one JSON object; re-run prd-facts.sh")
    secs = sections_config()
    if facts:
        if facts.get("repo_owns"):
            die("the repository owns write-prd (repo_owns in the facts): hand over to its own skill")
        if facts.get("errors"):
            first = facts["errors"][0]
            die("the facts carry an error (%s): %s" % (first.get("code"), first.get("message")))
    problems = check_model(model, secs, facts)
    fatal = a.check or any(f for f, _ in problems)
    for _, p in problems:
        print("render-prd: " + ("" if fatal else "warning: ") + p, file=sys.stderr)
    if problems and fatal:
        sys.exit(1)
    rw = Rewriter()
    clean = map_texts(model, [s["id"] for s in secs], lambda w, t: demote(rw(w, t.strip())))
    model_json = normalise(clean)
    prd = render(clean, secs)
    gdoc_md = with_appendix(prd, model_json)
    prev = preview(clean, secs, facts, prd, rw, a.publish, a.out_dir)
    left = CLOSING_RE.search(gdoc_md)
    if left:
        die("a closing keyword survived the rewrite (%s); report this as a renderer bug" % left.group(0))
    if rw.done:
        msgs = ["%s: closing keyword %r; write the bare %s" % (w, old, new) for w, old, new in rw.done]
        if a.check:
            for m in msgs:
                print("render-prd: " + m, file=sys.stderr)
            sys.exit(1)
        for m in msgs:
            print("render-prd: rewritten: " + m, file=sys.stderr)
    os.makedirs(a.out_dir, exist_ok=True)
    for name, text in (("prd.json", model_json), ("prd.md", prd), ("prd-gdoc.md", gdoc_md), ("preview.md", prev)):
        with open(os.path.join(a.out_dir, name), "w") as fh:
            fh.write(text)
    print(os.path.join(a.out_dir, "prd.md"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
