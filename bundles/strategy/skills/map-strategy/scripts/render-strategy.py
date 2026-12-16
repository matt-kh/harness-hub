#!/usr/bin/env python3
"""Validate a strategy map deterministically against the strategy facts and render it.

Usage: render-strategy.py --facts facts.json --model map.json [--check] [--date YYYY-MM-DD]
                          [--out-dir DIR] [--save --slug SLUG [--store STORE]]
(DIR must be under the system temp directory; anything else exits 2 and writes nothing)

facts.json   the output of strategy-facts.sh ("schema": "strategy_facts", "version": 1); the
             renderer reads config.max_options and next_skills, the rest is for the skill
map.json     the map the planner wrote (references/strategy-model.md, "schema": "strategy_model",
             "version": 1): goal, current and end state with success criteria, constraints,
             non-goals, assumptions, 2 to max_options options with one recommended, phases of
             steps on the now / next / later horizons, risks, decisions for the human, sources
             and open questions

Writes (into DIR with --out-dir, into STRATEGY_DIR/SLUG/ with --save; --check alone writes nothing):
  strategy.json      the normalised map: keys sorted, defaults filled (a step's horizon is its
                     phase's, missing lists are []), id lists sorted, 2-space indent, plus the
                     renderer's `layout` (the path map: layered nodes on an integer grid, edges and
                     the critical path); it is a valid map again, so rendering it a second time
                     gives the same bytes
  strategy.md        title, goal, current -> end state, success criteria, constraints and
                     non-goals, the options with the recommended one marked, phases and steps,
                     the path map as a Mermaid flowchart with the critical path,
                     risks, assumptions, decisions for the human, open questions, sources and the
                     Hand-off table of now-horizon steps (commands printed, never run)
  strategy.html      the same normalised map as one self-contained offline page: a CSP meta
                     first in <head> (no network, inline style, and only the inlined viewer
                     script by its sha256), the viewer's scripts/viewer/viewer.css and viewer.js
                     inlined, the map in a JSON block with <, >, &, U+2028 and U+2029 escaped; the
                     viewer draws the path map
  strategy.vN.json   --save only: a copy of strategy.json, N one above the highest kept version;
                     a version file is never overwritten
Every file is written through a temporary file and a rename, with mode 0600 (owner-only).

--save writes only below STRATEGY_DIR/SLUG/. STRATEGY_DIR is strategy.dir read by the renderer
itself from the rendered config (HARNESS_CONFIG_JSON, default
${HARNESS_HOME:-~/harness-hub}/build/config.json; the default ~/.local/state/harness/strategy
when the file or the key is missing, as strategy-facts.sh does), ~ expanded, resolved with
realpath; a non-string, blank or relative strategy.dir exits 2. --store, when given, must
resolve to the same directory (else exit 2): the command line cannot move the store. SLUG is
[a-z0-9][a-z0-9-]{0,62} and equals map.slug; a symlinked SLUG directory or a written file that
resolves outside it exits 2. --out-dir refuses a directory owned by another user and a map file
in it that is a symlink (exit 2).
--date is the only way a date reaches the output (a "Drafted" line in strategy.md and in
strategy.html); without it no file carries a date or a timestamp. A viewer file that contains a
closing script or style tag or an HTML comment opener exits 2 and nothing is written.

Refused (exit 1, every line prefixed `strategy:`, nothing written): facts that are not
strategy_facts 1 or whose config.max_options / next_skills are malformed; a map that is not
strategy_model 1, or carries a layout that differs from the one the renderer computes, a Priority, Rank, due, deadline,
milestone or date key at any depth, a date in any text, or the wrong shape; duplicate ids (ids
are unique across the whole map) or an id that is an Object.prototype name (constructor,
toString, ...); an unknown or self dependency, a dependency cycle; a covers, relies_on, test or
risk step that names no such id; a success criterion no step covers; a low-confidence
assumption that a step relies on without a test step that comes before (is a transitive
dependency of) every step relying on it, or whose test step relies on it itself; a next_skill
not in facts.next_skills; not
exactly one recommended option; fewer than 2 or more than config.max_options options; with
--check, a closing keyword in the map's text. Without --check a closing keyword is rewritten to
the bare reference and reported on stderr and in the Notes. @mentions are written as code.
The renderer reads two files, its two viewer files and (with --save) the rendered config, and writes at
most four; it runs no command.
"""
import argparse
import base64
import datetime
import fractions
import hashlib
import html
import json
import os
import re
import sys
import tempfile
from typing import Any, Dict, List, Optional, Set, Tuple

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


SCHEMA = "strategy_model"
VERSION = 1
FACTS_SCHEMA = "strategy_facts"
HORIZONS = ("now", "next", "later")
LEVELS = ("low", "medium", "high")
EFFORTS = ("S", "M", "L", "XL")
MAX_QUESTIONS = 5
MAX_OPTIONS = (2, 4)   # the bounds of strategy.max_options (defaults.toml, check-config.sh)
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,62}$")
ID_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_.-]{0,39}$")
DATE_ARG_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
# strategy.v<N>.json: N from 1 to 999999 without leading zeros, the same rule as strategy-facts.sh
VERSION_FILE_RE = re.compile(r"^strategy\.v([1-9][0-9]{0,5})\.json$")
VERSION_MAX = 999999
MAX_STEPS = 2000   # a bound on the graph work (ancestor sets grow with the square of the steps)
VERSION_RETRIES = 50   # a version file created by a concurrent save: try the next N, this many times
# the default of strategy.dir (defaults.toml), used when the rendered config or the key is missing
DEFAULT_STRATEGY_DIR = "~/.local/state/harness/strategy"
# ids that name an Object.prototype member: the viewer indexes maps by id, so they are refused
PROTO_NAMES = ("__proto__", "__defineGetter__", "__defineSetter__", "__lookupGetter__", "__lookupSetter__",
               "constructor", "hasOwnProperty", "isPrototypeOf", "propertyIsEnumerable", "toLocaleString",
               "toString", "valueOf")
# keys that name a human decision or a calendar (rule 78-strategy), compared lower-case without _ - and spaces
FORBIDDEN_KEYS = ("priority", "rank", "due", "duedate", "deadline", "date", "dates", "milestone",
                  "fixversion", "fixversions", "eta", "targetdate", "startdate", "enddate")
# keys the renderer owns: the planner never writes them; a copy equal to what the renderer computes
# (the normalised strategy.json read back) passes and is recomputed, anything else is refused
RENDERER_KEYS = ("layout",)
RULE78 = ("rule 78-strategy: horizons are now, next and later; dates, Priority and Rank stay human decisions")
# month names in any case, except the lower-case modal verb "may" ("step 1 may fail" is no date)
_MONTH = (r"(?:(?i:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|june?|july?|aug(?:ust)?"
          r"|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)|M(?i:ay))\.?")
_YEAR = r"(?:19|20)\d{2}"   # a plausible year: a bare four-digit number is no year (8000-80, RFC 2119-01)
# a calendar date in text: ISO and numeric forms, a year-month, a month with a day or a year, a quarter
# or half with a year (Q3 2027, Q3 FY27, 2027-Q3, FY2027 Q3), and "by / before / until / end of Q3"
DATE_RE = re.compile(
    r"\b\d{4}-\d{1,2}-\d{1,2}\b|\b\d{4}/\d{1,2}/\d{1,2}\b|\b\d{1,2}[/.-]\d{1,2}[/.-]\d{4}\b"
    r"|\b" + _YEAR + r"-(?:0[1-9]|1[0-2])\b(?!-?\d)"
    r"|\b" + _MONTH + r"\s+\d{1,2}(?:st|nd|rd|th)?\b|\b\d{1,2}(?:st|nd|rd|th)?\s+" + _MONTH + r"(?![A-Za-z])"
    r"|\b" + _MONTH + r",?\s+\d{4}\b"
    r"|\b[QH][1-4]\s*(?:FY\s*(?:\d{2}|" + _YEAR + r")|'\d{2}|" + _YEAR + r")\b"
    r"|\bFY\s*" + _YEAR + r"\s*-?\s*[QH][1-4]\b|\b" + _YEAR + r"-?[QH][1-4]\b"
    r"|\b(?i:by|before|until|end\s+of)\s+(?:the\s+)?(?:(?i:end)\s+of\s+)?Q[1-4]\b")
# strategy.html: the first element of <head>; the page loads nothing (default-src 'none'), runs only the
# inlined viewer script (its sha256, computed by csp()), keeps its inline style, sets no <base> and
# submits no form; cases-render.sh recomputes the hash and pins the rest of this string
CSP_TEMPLATE = ("default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-%s'; base-uri 'none'; "
                "form-action 'none'")
VIEWER_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "viewer")
VIEWER_FILES = ("viewer.css", "viewer.js")
# text that would end the inline <style> or <script> early or switch the HTML parser's script state
VIEWER_FORBIDDEN = re.compile(r"</script|</style|<!--", re.IGNORECASE)
# characters escaped in the JSON block: < > & cannot open a tag or entity, U+2028/9 are line breaks in old JS
JSON_HTML_ESCAPES = (("&", "\\u0026"), ("<", "\\u003c"), (">", "\\u003e"), ("\u2028", "\\u2028"),
                     ("\u2029", "\\u2029"))
FOOTER = ("A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides "
          "priorities, dates and commitments; no hand-off command runs without your yes.")

STEP_SHAPE = {
    "id": "line", "title": "line", "deliverable": "line", "exit_criteria": ["line"], "depends_on?": ["line"],
    "horizon?": ("enum", list(HORIZONS)), "covers?": ["line"], "relies_on?": ["line"], "next_skill": "line",
    "rationale": "line",
}
MODEL_SHAPE = {
    "schema": ("enum", [SCHEMA]),
    "version": ("enum", [VERSION]),
    "slug": "line",
    "goal": "line",
    "current_state": "str",
    "end_state": {"summary": "str", "success_criteria": [{"id": "line", "text": "line", "measure": "line"}]},
    "constraints?": ["line"],
    "non_goals?": ["line"],
    "assumptions?": [{"id": "line", "text": "line", "confidence": ("enum", list(LEVELS)), "test?": "any"}],
    "options": [{"id": "line", "title": "line", "summary": "line",
                 "trade_offs": {"pros": ["line"], "cons": ["line"]},
                 "effort": ("enum", list(EFFORTS)), "risk": ("enum", list(LEVELS)), "recommended": "bool"}],
    "phases": [{"id": "line", "title": "line", "horizon": ("enum", list(HORIZONS)), "steps": [STEP_SHAPE]}],
    "risks?": [{"id": "line", "text": "line", "likelihood": ("enum", list(LEVELS)),
                "impact": ("enum", list(LEVELS)), "mitigation": "line", "step": "line"}],
    "decisions?": [{"id": "line", "question": "line", "owner": ("enum", ["human"]), "options": ["line"]}],
    "sources?": ["line"],
    "questions?": ["line"],
    "layout?": "any",   # renderer output: accepted only when it equals the recomputed layout (check_layout)
}
LIST_KEYS = ("constraints", "non_goals", "assumptions", "risks", "decisions", "sources", "questions")


def die(msg: str) -> None:
    print("strategy: " + msg, file=sys.stderr)
    sys.exit(1)


def usage(msg: str) -> int:
    print("strategy: " + msg, file=sys.stderr)
    return 2


def refuse(problems: List[str]) -> None:
    """Print every problem and exit 1 when there is one."""
    for p in problems:
        print("strategy: " + p, file=sys.stderr)
    if problems:
        sys.exit(1)


def _no_constant(name: str) -> None:
    raise ValueError("%s is not a JSON number; write a finite number" % name)


def load(path: str, what: str) -> Any:
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh, parse_constant=_no_constant)
    except OSError as exc:
        die("cannot read the %s %s: %s" % (what, path, exc.strerror))
    except ValueError as exc:
        die("the %s %s is not JSON: %s" % (what, path, exc))
    except RecursionError:
        die("the %s %s nests too deeply to read; a %s is a flat object of lists" % (what, path, what))
    return None


def check_facts(facts: Any, path: str) -> List[str]:
    """Problems with the facts file; only config.max_options and next_skills are read."""
    hint = "; re-run strategy-facts.sh, never edit the facts"
    if not isinstance(facts, dict):
        return ["the facts %s are not a strategy-facts.sh object%s" % (path, hint)]
    if facts.get("schema") != FACTS_SCHEMA:
        return ["the facts %s: facts.schema %s is not %s%s" % (path, json.dumps(facts.get("schema")),
                                                              json.dumps(FACTS_SCHEMA), hint)]
    v = facts.get("version")
    if v != 1 or isinstance(v, bool):
        return ["the facts %s: facts.version %s is not 1%s" % (path, json.dumps(v), hint)]
    problems = []
    cfg = facts.get("config")
    mo = cfg.get("max_options") if isinstance(cfg, dict) else None
    if not isinstance(mo, int) or isinstance(mo, bool) or not MAX_OPTIONS[0] <= mo <= MAX_OPTIONS[1]:
        problems.append("the facts %s: facts.config.max_options %s is not a whole number from %d to %d; set "
                        "strategy.max_options in the harness config%s" % (path, json.dumps(mo), MAX_OPTIONS[0],
                                                                          MAX_OPTIONS[1], hint))
    ns = facts.get("next_skills")
    if not isinstance(ns, list) or not ns or any(not isinstance(s, str) or not s.strip() for s in ns):
        problems.append("the facts %s: facts.next_skills is not a non-empty list of skill names%s" % (path, hint))
    return problems


def walk_forbidden(value: Any, path: str, out: List[str]) -> None:
    """Rule-78 keys, renderer-owned keys and dates anywhere in the map."""
    if isinstance(value, dict):
        for key in sorted(value, key=str):
            norm = re.sub(r"[\s_-]", "", str(key)).lower()
            where = "%s.%s" % (path, key)
            if path == "map" and key in RENDERER_KEYS:
                continue   # renderer output, compared with the recomputed value in check_layout
            if norm in FORBIDDEN_KEYS:
                out.append("%s: a %s key is a human decision (%s); drop the key, use the step's horizon"
                           % (where, key, RULE78))
                continue
            walk_forbidden(value[key], where, out)
    elif isinstance(value, list):
        for i, item in enumerate(value):
            walk_forbidden(item, "%s[%d]" % (path, i), out)
    elif isinstance(value, str):
        m = DATE_RE.search(value)
        if m:
            out.append("%s: %s is a calendar date (%s); write a horizon (now, next, later) or a dependency instead"
                       % (path, json.dumps(m.group(0)), RULE78))


def check_shape(model: Any) -> List[str]:
    """Version first and alone, then renderer-owned and rule-78 keys and dates, then the shape."""
    if not isinstance(model, dict):
        return ["map: expected an object, got %s (references/strategy-model.md)" % _shape_kind(model)]
    for key, want in (("schema", SCHEMA), ("version", VERSION)):
        got = model.get(key)
        if key not in model or type(got) is not type(want) or got != want:
            return ["map.%s: %s is not %s; write \"schema\": \"%s\", \"version\": %d (references/strategy-model.md)"
                    % (key, json.dumps(got) if key in model else "missing", json.dumps(want), SCHEMA, VERSION)]
    problems: List[str] = []
    walk_forbidden(model, "map", problems)
    if problems:
        return problems
    problems = shape_errors(model, MODEL_SHAPE, "map")
    if problems:
        return problems
    if not SLUG_RE.match(model["slug"]):
        problems.append("map.slug: %s is not a slug; write lower-case letters, digits and dashes (at most 63, "
                        "starting with a letter or digit)" % json.dumps(model["slug"]))
    if not model["end_state"]["success_criteria"]:
        problems.append("map.end_state.success_criteria: empty; write at least one measurable criterion, or ask the "
                        "user for one")
    if not model["phases"]:
        problems.append("map.phases: empty; write at least one phase with a step")
    for p, ph in enumerate(model["phases"]):
        if not ph["steps"]:
            problems.append("map.phases[%d].steps: empty; give the phase a step or drop it" % p)
        for s, st in enumerate(ph["steps"]):
            if not st["exit_criteria"]:
                problems.append("map.phases[%d].steps[%d].exit_criteria: empty; say how the step is known to be done"
                                % (p, s))
    total = sum(len(ph["steps"]) for ph in model["phases"])
    if total > MAX_STEPS:
        problems.append("map.phases: %d steps; a map holds at most %d: split the goal into several maps, or merge "
                        "steps into coarser ones" % (total, MAX_STEPS))
    for n, a in enumerate(model.get("assumptions") or []):
        if a.get("test") is not None and not isinstance(a.get("test"), str):
            problems.append("map.assumptions[%d].test: expected a step id or null, got %s" % (n, _shape_kind(a["test"])))
    q = model.get("questions") or []
    if len(q) > MAX_QUESTIONS:
        problems.append("map.questions: %d questions; ask at most %d (move the rest to decisions)" % (len(q), MAX_QUESTIONS))
    return problems


def steps_of(model: Dict[str, Any]) -> List[Tuple[str, Dict[str, Any], Dict[str, Any]]]:
    """(path, step, phase) for every step, in model order."""
    return [("map.phases[%d].steps[%d]" % (p, s), st, ph)
            for p, ph in enumerate(model["phases"]) for s, st in enumerate(ph["steps"])]


def check_ids(model: Dict[str, Any]) -> List[str]:
    """Every id well formed and unique across the whole map; no id twice in a reference list."""
    entries: List[Tuple[str, str]] = []
    entries += [("map.end_state.success_criteria[%d].id" % n, c["id"])
                for n, c in enumerate(model["end_state"]["success_criteria"])]
    for key in ("assumptions", "options", "risks", "decisions"):
        entries += [("map.%s[%d].id" % (key, n), e["id"]) for n, e in enumerate(model.get(key) or [])]
    entries += [("map.phases[%d].id" % p, ph["id"]) for p, ph in enumerate(model["phases"])]
    entries += [(w + ".id", st["id"]) for w, st, _ in steps_of(model)]
    problems = []
    seen: Dict[str, str] = {}
    for where, i in entries:
        if not ID_RE.match(i):
            problems.append("%s: %s is not an id; write a letter then letters, digits or _.- (at most 40)"
                            % (where, json.dumps(i)))
        elif i in PROTO_NAMES:
            problems.append("%s: %s is a reserved name (an Object.prototype member the page's viewer would "
                            "confuse with its own); rename it, e.g. %s1" % (where, json.dumps(i), i[:1].upper()))
        elif i in seen:
            problems.append("%s: duplicate id %s (also %s); ids are unique across the map, rename one"
                            % (where, json.dumps(i), seen[i]))
        else:
            seen[i] = where
    for w, st, _ in steps_of(model):
        for key in ("depends_on", "covers", "relies_on"):
            vals = st.get(key) or []
            for n, v in enumerate(vals):
                if v in vals[:n]:
                    problems.append("%s.%s[%d]: duplicate id %s in the list; name it once" % (w, key, n, json.dumps(v)))
    return problems


def find_cycle(deps: Dict[str, List[str]], order: List[str]) -> Optional[List[str]]:
    """One dependency cycle as a list of ids (first id repeated at the end), or None; deterministic.
    An explicit stack instead of recursion, so a chain of any length never hits the recursion limit."""
    state: Dict[str, int] = {}
    for root in order:
        if root in state:
            continue
        state[root] = 1
        path: List[str] = [root]
        nxt: List[int] = [0]   # per path entry: the index of the next dependency to visit
        while path:
            n = path[-1]
            if nxt[-1] < len(deps[n]):
                d = deps[n][nxt[-1]]
                nxt[-1] += 1
                if state.get(d) == 1:
                    return path[path.index(d):] + [d]
                if d not in state:
                    state[d] = 1
                    path.append(d)
                    nxt.append(0)
            else:
                state[n] = 2
                path.pop()
                nxt.pop()
    return None


def ancestors(deps: Dict[str, List[str]], order: List[str]) -> Dict[str, Set[str]]:
    """Every step's transitive dependencies (the graph is acyclic here), in dependency order: no recursion."""
    memo: Dict[str, Set[str]] = {}
    for n in topo_order(order, deps):
        out: Set[str] = set()
        for d in deps[n]:
            out.add(d)
            out |= memo[d]
        memo[n] = out
    return memo


def check_graph(model: Dict[str, Any], facts: Dict[str, Any]) -> List[str]:
    """References, the dependency graph and the coverage, assumption, skill and option rules."""
    steps = steps_of(model)
    order = [st["id"] for _, st, _ in steps]
    step_ids = set(order)
    crit = [c["id"] for c in model["end_state"]["success_criteria"]]
    assume = {a["id"]: a for a in model.get("assumptions") or []}
    known = ", ".join(order)
    problems = []
    for w, st, _ in steps:
        for n, d in enumerate(st.get("depends_on") or []):
            if d == st["id"]:
                problems.append("%s.depends_on[%d]: step %s depends on itself; drop the entry" % (w, n, d))
            elif d not in step_ids:
                problems.append("%s.depends_on[%d]: %s is not a step id; depend on one of %s, or drop it"
                                % (w, n, json.dumps(d), known))
        for n, c in enumerate(st.get("covers") or []):
            if c not in crit:
                problems.append("%s.covers[%d]: %s is not a success criterion id; cover one of %s, or drop it"
                                % (w, n, json.dumps(c), ", ".join(crit)))
        for n, a in enumerate(st.get("relies_on") or []):
            if a not in assume:
                problems.append("%s.relies_on[%d]: %s is not an assumption id; add it to map.assumptions, or drop it"
                                % (w, n, json.dumps(a)))
    for n, a in enumerate(model.get("assumptions") or []):
        t = a.get("test")
        if t is not None and t not in step_ids:
            problems.append("map.assumptions[%d].test: %s is not a step id; name the step that tests it (one of %s), "
                            "or null" % (n, json.dumps(t), known))
    for n, r in enumerate(model.get("risks") or []):
        if r["step"] not in step_ids:
            problems.append("map.risks[%d].step: %s is not a step id; link the risk to one of %s"
                            % (n, json.dumps(r["step"]), known))
    if problems:
        return problems
    deps = {st["id"]: list(st.get("depends_on") or []) for _, st, _ in steps}
    cycle = find_cycle(deps, order)
    if cycle:
        return ["map.phases: the dependencies form a cycle (%s); break it by dropping one depends_on entry"
                % " -> ".join(cycle)]
    anc = ancestors(deps, order)
    for n, c in enumerate(crit):
        if not any(c in (st.get("covers") or []) for _, st, _ in steps):
            problems.append("map.end_state.success_criteria[%d]: %s is covered by no step; add it to the covers of the "
                            "step that achieves it, or add a step" % (n, c))
    for n, a in enumerate(model.get("assumptions") or []):
        if a["confidence"] != "low":
            continue
        relying = [st["id"] for _, st, _ in steps if a["id"] in (st.get("relies_on") or [])]
        if not relying:
            continue
        t = a.get("test")
        if t is None:
            problems.append("map.assumptions[%d].test: %s has low confidence and steps %s rely on it, but no step "
                            "tests it; add a spike step, name it in test and make the relying steps depend on it"
                            % (n, a["id"], ", ".join(relying)))
            continue
        if t in relying:
            problems.append("map.assumptions[%d].test: the test step %s relies on %s, the assumption it tests; the "
                            "test step must not rely on the assumption it tests: drop %s from its relies_on, or name "
                            "a separate spike step in test" % (n, t, a["id"], a["id"]))
            relying = [s for s in relying if s != t]
        early = [s for s in relying if t not in anc[s]]
        if early:
            problems.append("map.assumptions[%d].test: the test step %s does not come before %s, which rel%s on the "
                            "low-confidence %s; make %s depend on %s (directly or through another step)"
                            % (n, t, ", ".join(early), "ies" if len(early) == 1 else "y", a["id"],
                               ", ".join(early), t))
    allowed = facts["next_skills"]
    for w, st, _ in steps:
        if st["next_skill"] not in allowed:
            problems.append("%s.next_skill: %s is not in facts.next_skills; use one of %s (manual when no skill fits)"
                            % (w, json.dumps(st["next_skill"]), ", ".join(allowed)))
    opts = model["options"]
    mo = facts["config"]["max_options"]
    if not MAX_OPTIONS[0] <= len(opts) <= mo:
        problems.append("map.options: %d option%s; compare from %d to %d paths (strategy.max_options is %d)"
                        % (len(opts), "" if len(opts) == 1 else "s", MAX_OPTIONS[0], mo, mo))
    rec = [o["id"] for o in opts if o["recommended"]]
    if len(rec) != 1:
        problems.append("map.options: %d recommended (%s); mark exactly one option recommended: true (the human "
                        "chooses, the map recommends)" % (len(rec), ", ".join(rec) or "none"))
    return problems


def build(model: Dict[str, Any], rw: Any) -> Dict[str, Any]:
    """The normalised map: texts stripped and rewritten, defaults filled, id lists sorted."""
    def t(where: str, text: str) -> str:
        return str(rw(where, text.strip()))

    def tl(where: str, items: List[str]) -> List[str]:
        return [t("%s[%d]" % (where, n), s) for n, s in enumerate(items)]

    out: Dict[str, Any] = {"schema": SCHEMA, "version": VERSION, "slug": model["slug"],
                           "goal": t("goal", model["goal"]), "current_state": t("current_state", model["current_state"])}
    es = model["end_state"]
    out["end_state"] = {"summary": t("end_state.summary", es["summary"]), "success_criteria": [
        {"id": c["id"], "text": t("end_state.success_criteria[%d].text" % n, c["text"]),
         "measure": t("end_state.success_criteria[%d].measure" % n, c["measure"])}
        for n, c in enumerate(es["success_criteria"])]}
    for key in ("constraints", "non_goals", "sources", "questions"):
        out[key] = tl(key, model.get(key) or [])
    out["assumptions"] = [{"id": a["id"], "text": t("assumptions[%d].text" % n, a["text"]),
                           "confidence": a["confidence"], "test": a.get("test")}
                          for n, a in enumerate(model.get("assumptions") or [])]
    out["options"] = [{"id": o["id"], "title": t("options[%d].title" % n, o["title"]),
                       "summary": t("options[%d].summary" % n, o["summary"]),
                       "trade_offs": {k: tl("options[%d].trade_offs.%s" % (n, k), o["trade_offs"][k])
                                      for k in ("pros", "cons")},
                       "effort": o["effort"], "risk": o["risk"], "recommended": o["recommended"]}
                      for n, o in enumerate(model["options"])]
    phases = []
    for p, ph in enumerate(model["phases"]):
        steps = []
        for s, st in enumerate(ph["steps"]):
            w = "phases[%d].steps[%d]" % (p, s)
            steps.append({"id": st["id"], "title": t(w + ".title", st["title"]),
                          "deliverable": t(w + ".deliverable", st["deliverable"]),
                          "exit_criteria": tl(w + ".exit_criteria", st["exit_criteria"]),
                          "depends_on": sorted(st.get("depends_on") or []), "horizon": st.get("horizon", ph["horizon"]),
                          "covers": sorted(st.get("covers") or []), "relies_on": sorted(st.get("relies_on") or []),
                          "next_skill": st["next_skill"], "rationale": t(w + ".rationale", st["rationale"])})
        phases.append({"id": ph["id"], "title": t("phases[%d].title" % p, ph["title"]), "horizon": ph["horizon"],
                       "steps": steps})
    out["phases"] = phases
    out["risks"] = [{"id": r["id"], "text": t("risks[%d].text" % n, r["text"]), "likelihood": r["likelihood"],
                     "impact": r["impact"], "mitigation": t("risks[%d].mitigation" % n, r["mitigation"]),
                     "step": r["step"]} for n, r in enumerate(model.get("risks") or [])]
    out["decisions"] = [{"id": d["id"], "question": t("decisions[%d].question" % n, d["question"]), "owner": "human",
                         "options": tl("decisions[%d].options" % n, d["options"])}
                        for n, d in enumerate(model.get("decisions") or [])]
    return out


def cell(text: Any) -> str:
    """One Markdown table cell: one line, backslashes and pipes escaped (so `\\|` cannot end the cell)."""
    return " ".join(str(text).split()).replace("\\", "\\\\").replace("|", "\\|")


def ids(items: List[str]) -> str:
    return ", ".join(items) if items else "-"


def skill_cell(name: str) -> str:
    return "manual" if name == "manual" else "`/%s`" % name


# ------------------------------------------------------------------ path map: layout and critical path
# Pure functions over sorted inputs: every order below comes from id_key, never from a dict or a set.
GOAL_ID = "_goal"   # never a planner id (ids start with a letter), so it cannot clash
KINDS = ("goal", "phase", "step", "criterion")
EDGE_KINDS = ("phase", "depends", "covers")
SWEEPS = 4          # rounds of one down sweep and one up sweep of the barycentre ordering
LABEL_MAX = 60      # characters of text in a Mermaid node label (the tables carry the full text)


def id_key(i: str) -> Tuple[Tuple[Tuple[int, Any], ...], str]:
    """Natural order of ids (digit runs compare as numbers: S2 < S10), then the id itself: a total order."""
    return tuple((0, int(c)) if c.isdigit() else (1, c) for c in re.findall(r"\d+|\D+", i)), i


def critical_path(steps: List[Tuple[str, List[str]]]) -> List[str]:
    """The longest depends_on chain (most steps), first step first; among equally long chains the one
    whose ids are smallest, compared id by id from the first step in id_key order."""
    deps = dict(steps)
    best: Dict[str, List[str]] = {}
    for sid in topo_order([s for s, _ in steps], deps):
        chain = [sid]
        for d in sorted(deps[sid], key=id_key):
            cand = best[d] + [sid]
            if len(cand) > len(chain) or (len(cand) == len(chain) and seq_key(cand) < seq_key(chain)):
                chain = cand
        best[sid] = chain
    out: List[str] = []
    for sid in sorted(best, key=id_key):
        c = best[sid]
        if len(c) > len(out) or (len(c) == len(out) and seq_key(c) < seq_key(out)):
            out = c
    return out


def seq_key(seq: List[str]) -> List[Tuple[Tuple[Tuple[int, Any], ...], str]]:
    return [id_key(i) for i in seq]


def topo_order(ids_: List[str], deps: Dict[str, List[str]]) -> List[str]:
    """Kahn's order of an acyclic graph, the smallest ready id first (no recursion, deterministic)."""
    users: Dict[str, List[str]] = {i: [] for i in ids_}
    left = {i: len(deps[i]) for i in ids_}
    for i in ids_:
        for d in deps[i]:
            users[d].append(i)
    ready = sorted((i for i in ids_ if not left[i]), key=id_key)
    out: List[str] = []
    while ready:
        n = ready.pop(0)
        out.append(n)
        for u in users[n]:
            left[u] -= 1
            if not left[u]:
                ready.append(u)
        ready.sort(key=id_key)
    return out


def compute_layout(m: Dict[str, Any]) -> Dict[str, Any]:
    """The path map of a validated map: goal -> phases -> steps -> success criteria, layered and ordered."""
    phases = sorted(m["phases"], key=lambda ph: id_key(ph["id"]))
    steps = sorted(((st, ph["id"]) for ph in phases for st in ph["steps"]), key=lambda x: id_key(x[0]["id"]))
    crits = sorted((c["id"] for c in m["end_state"]["success_criteria"]), key=id_key)
    deps = {st["id"]: sorted(st.get("depends_on") or [], key=id_key) for st, _ in steps}
    kind: Dict[str, str] = {GOAL_ID: "goal"}
    edges: List[Tuple[str, str, str]] = []
    for ph in phases:
        kind[ph["id"]] = "phase"
        edges.append((GOAL_ID, ph["id"], "phase"))
    for st, pid in steps:
        kind[st["id"]] = "step"
        if not deps[st["id"]]:
            edges.append((pid, st["id"], "phase"))
        edges += [(d, st["id"], "depends") for d in deps[st["id"]]]
        edges += [(st["id"], c, "covers") for c in sorted(st.get("covers") or [], key=id_key)]
    for c in crits:
        kind[c] = "criterion"
    # layers: longest path from the goal; the criteria share the last layer (the end state)
    layer: Dict[str, int] = {GOAL_ID: 0}
    for ph in phases:
        layer[ph["id"]] = 1
    phase_of = {st["id"]: pid for st, pid in steps}
    for sid in topo_order(sorted(deps, key=id_key), deps):
        layer[sid] = max([layer[d] + 1 for d in deps[sid]] or [layer[phase_of[sid]] + 1])
    last = max(layer.values()) + 1
    for c in crits:
        layer[c] = last
    edges.sort(key=lambda e: (layer[e[0]], EDGE_KINDS.index(e[2]), id_key(e[0]), id_key(e[1])))
    preds: Dict[str, List[str]] = {n: [] for n in kind}
    succs: Dict[str, List[str]] = {n: [] for n in kind}
    for a, b, _ in edges:
        succs[a].append(b)
        preds[b].append(a)
    layers: List[List[str]] = [sorted((n for n in kind if layer[n] == L), key=id_key) for L in range(last + 1)]
    order = {n: i for row in layers for i, n in enumerate(row)}

    def sweep(rows: List[int], nbrs: Dict[str, List[str]]) -> None:
        for L in rows:
            def bary(n: str) -> fractions.Fraction:
                near = [order[x] for x in nbrs[n]]
                return fractions.Fraction(sum(near), len(near)) if near else fractions.Fraction(order[n])
            keyed = sorted(((bary(n), id_key(n), n) for n in layers[L]), key=lambda t: (t[0], t[1]))
            layers[L] = [n for _, _, n in keyed]
            for i, n in enumerate(layers[L]):
                order[n] = i

    for _ in range(SWEEPS):
        sweep(list(range(1, last + 1)), preds)
        sweep(list(range(last - 1, -1, -1)), succs)
    height = max(len(row) for row in layers)
    crit = critical_path([(st["id"], deps[st["id"]]) for st, _ in steps])
    on_path = set(zip(crit, crit[1:]))
    nodes = [{"id": n, "kind": kind[n], "layer": L, "order": i, "x": L, "y": (height - len(row)) // 2 + i}
             for L, row in enumerate(layers) for i, n in enumerate(row)]
    return {"nodes": nodes,
            "edges": [{"from": a, "to": b, "kind": k, "critical": k == "depends" and (a, b) in on_path}
                      for a, b, k in edges],
            "critical_path": crit, "width": last + 1, "height": height}


def check_layout(model: Dict[str, Any], layout: Dict[str, Any]) -> List[str]:
    """A layout in the input is renderer output read back: it passes only when it equals the recomputed one."""
    if "layout" not in model or dump(model["layout"]) == dump(layout):
        return []
    return ["map.layout: differs from the layout the renderer computes; the layout is renderer output, never "
            "planner input: drop the key (the renderer writes it)"]


def mermaid_id(i: str) -> str:
    """The node id as a Mermaid id: n_ then the id with letters and digits kept and any other character as
    _XX (hex). The prefix keeps every id clear of Mermaid keywords (end, class, style, click, subgraph,
    classDef, graph, ...); injective, since an _ in the output always starts an escape (the goal's _goal
    becomes n__5Fgoal)."""
    return "n_" + "".join(c if c.isascii() and c.isalnum() else "_%02X" % ord(c) for c in i)


def mermaid_label(text: str) -> str:
    """One quoted Mermaid label: shortened to LABEL_MAX characters, then every character that could end
    the label or start markup written as a #NN; entity code (quotes, #, backticks, <, >, &)."""
    text = " ".join(text.split())
    if len(text) > LABEL_MAX:
        text = text[:LABEL_MAX - 3].rstrip() + "..."
    return '"%s"' % "".join("#%d;" % ord(c) if c in '"#`<>&' else c for c in text)


def path_map_section(result: Dict[str, Any]) -> List[str]:
    """The path map as a Mermaid flowchart from the layout (critical edges thick), and the critical path."""
    lay = result["layout"]
    text: Dict[str, str] = {GOAL_ID: "Goal: " + result["goal"]}
    for ph in result["phases"]:
        text[ph["id"]] = "%s %s (%s)" % (ph["id"], ph["title"], ph["horizon"])
        for st in ph["steps"]:
            text[st["id"]] = "%s %s" % (st["id"], st["title"])
    for c in result["end_state"]["success_criteria"]:
        text[c["id"]] = "%s %s" % (c["id"], c["text"])
    lines = ["## Path map", "", "Layers run left to right: goal, phases, steps by dependency, success criteria. "
             "Thick links are the critical path; dotted links show which criteria a step covers.", "",
             "```mermaid", "flowchart LR"]
    for n in lay["nodes"]:
        lines.append("  %s[%s]" % (mermaid_id(n["id"]), mermaid_label(text[n["id"]])))
    arrow = {"phase": "-->", "depends": "-->", "covers": "-.->"}
    for e in lay["edges"]:
        lines.append("  %s %s %s" % (mermaid_id(e["from"]), "==>" if e["critical"] else arrow[e["kind"]],
                                     mermaid_id(e["to"])))
    lines += ["  classDef critical stroke-width:3px",
              "  class %s critical" % ",".join(mermaid_id(i) for i in lay["critical_path"]), "```", "",
              "Critical path: %s" % " → ".join(lay["critical_path"]), ""]
    return lines


def render_md(m: Dict[str, Any], date: Optional[str], rewrites: List[Tuple[str, str, str]]) -> Tuple[str, str]:
    """strategy.md, and the same text without the rewrite list (the part checked for closing keywords)."""
    steps = [(st, ph) for ph in m["phases"] for st in ph["steps"]]
    lines = ["# Strategy map: %s" % m["slug"], ""]
    lines += ["A draft: the human chooses the option and decides priorities, dates and commitments."]
    if date:
        lines += ["Drafted %s." % date]
    lines += ["", "## Goal", "", m["goal"], "", "## Current state", "", m["current_state"], "",
              "## End state", "", m["end_state"]["summary"], "", "### Success criteria", "",
              "| id | criterion | measure | covered by |", "|---|---|---|---|"]
    for c in m["end_state"]["success_criteria"]:
        cov = [st["id"] for st, _ in steps if c["id"] in st["covers"]]
        lines.append("| %s | %s | %s | %s |" % (c["id"], cell(c["text"]), cell(c["measure"]), ids(cov)))
    lines.append("")
    for key, head in (("constraints", "Constraints"), ("non_goals", "Non-goals")):
        if m[key]:
            lines += ["## %s" % head, ""] + ["- %s" % cell(x) for x in m[key]] + [""]
    rec = [o for o in m["options"] if o["recommended"]][0]
    lines += ["## Options", "", "| option | summary | effort | risk | pros | cons |", "|---|---|---|---|---|---|"]
    for o in m["options"]:
        name = "%s %s%s" % (o["id"], o["title"], " (recommended)" if o["recommended"] else "")
        lines.append("| %s | %s | %s | %s | %s | %s |" % (
            "**%s**" % cell(name) if o["recommended"] else cell(name), cell(o["summary"]), o["effort"], o["risk"],
            cell("; ".join(o["trade_offs"]["pros"]) or "-"), cell("; ".join(o["trade_offs"]["cons"]) or "-")))
    lines += ["", "Recommended: %s %s. The recommendation is the agent's; the choice is yours." % (
        rec["id"], cell(rec["title"])), "", "## Phases and steps", ""]
    for ph in m["phases"]:
        lines += ["### %s %s (%s)" % (ph["id"], cell(ph["title"]), ph["horizon"]), "",
                  "| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill "
                  "| rationale |", "|---|---|---|---|---|---|---|---|---|---|"]
        for st in ph["steps"]:
            lines.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
                st["id"], cell(st["title"]), cell(st["deliverable"]), st["horizon"], ids(st["depends_on"]),
                ids(st["covers"]), ids(st["relies_on"]), cell("; ".join(st["exit_criteria"])),
                skill_cell(st["next_skill"]), cell(st["rationale"])))
        lines.append("")
    lines += path_map_section(m)
    if m["risks"]:
        lines += ["## Risks", "", "| id | risk | likelihood | impact | mitigation | step |", "|---|---|---|---|---|---|"]
        lines += ["| %s | %s | %s | %s | %s | %s |" % (r["id"], cell(r["text"]), r["likelihood"], r["impact"],
                                                       cell(r["mitigation"]), r["step"]) for r in m["risks"]]
        lines.append("")
    if m["assumptions"]:
        lines += ["## Assumptions", "", "| id | assumption | confidence | test step | relied on by |",
                  "|---|---|---|---|---|"]
        for a in m["assumptions"]:
            by = [st["id"] for st, _ in steps if a["id"] in st["relies_on"]]
            lines.append("| %s | %s | %s | %s | %s |" % (a["id"], cell(a["text"]), a["confidence"],
                                                         a["test"] or "-", ids(by)))
        lines.append("")
    if m["decisions"]:
        lines += ["## Decisions for the human", "", "| id | question | options | owner |", "|---|---|---|---|"]
        lines += ["| %s | %s | %s | human |" % (d["id"], cell(d["question"]), cell("; ".join(d["options"]) or "-"))
                  for d in m["decisions"]]
        lines.append("")
    if m["questions"]:
        lines += ["## Open questions", ""] + ["%d. %s" % (n, cell(q)) for n, q in enumerate(m["questions"], 1)] + [""]
    if m["sources"]:
        lines += ["## Sources", ""] + ["- %s" % cell(s) for s in m["sources"]] + [""]
    now = [st for st, _ in steps if st["horizon"] == "now"]
    lines += ["## Hand-off", ""]
    if now:
        lines += ["| step | deliverable | next skill |", "|---|---|---|"]
        lines += ["| %s %s | %s | %s |" % (st["id"], cell(st["title"]), cell(st["deliverable"]),
                                          skill_cell(st["next_skill"])) for st in now]
        lines += ["", "These commands are printed, not run: each starts only after your yes, and each skill keeps "
                  "its own gates.", ""]
    else:
        lines += ["No step is on the now horizon yet.", ""]
    plain = list(lines)
    if rewrites:
        lines += ["## Notes", ""] + ["- Closing keyword rewritten in %s: `%s` -> `%s`." % r for r in rewrites] + [""]
    tail = ["---", "", FOOTER, ""]
    return "\n".join(lines + tail), "\n".join(plain + tail)


def dump(result: Dict[str, Any]) -> str:
    return json.dumps(result, indent=2, sort_keys=True, ensure_ascii=False, allow_nan=False) + "\n"


def load_viewer(directory: str = VIEWER_DIR) -> Tuple[Optional[str], Dict[str, str]]:
    """(error, {name: text}) for the viewer files inlined into strategy.html; read before anything is written."""
    out: Dict[str, str] = {}
    for name in VIEWER_FILES:
        path = os.path.join(directory, name)
        try:
            with open(path, encoding="utf-8") as fh:
                text = fh.read()
        except (OSError, ValueError) as exc:
            return ("cannot read the viewer file %s (%s); restore it from the hub checkout"
                    % (path, getattr(exc, "strerror", None) or exc)), {}
        m = VIEWER_FORBIDDEN.search(text)
        if m:
            return ("the viewer file %s contains %s, which would end its inline element in strategy.html; remove "
                    "it (build such strings from parts, e.g. \"<\" + \"/script\")" % (path, json.dumps(m.group(0)))), {}
        out[name] = text
    return None, out


def json_for_html(text: str) -> str:
    """JSON text safe inside <script type="application/json">: no character that can end the element."""
    for raw, esc in JSON_HTML_ESCAPES:
        text = text.replace(raw, esc)
    return text


def script_text(viewer: Dict[str, str]) -> str:
    """The exact text content of the page's inline viewer script (what the browser hashes for the CSP)."""
    return "\n" + viewer["viewer.js"].rstrip("\n") + "\n"


def csp(viewer: Dict[str, str]) -> str:
    """The page's CSP: CSP_TEMPLATE with the base64 sha256 of the inline viewer script (byte-stable)."""
    digest = hashlib.sha256(script_text(viewer).encode("utf-8")).digest()
    return CSP_TEMPLATE % base64.b64encode(digest).decode("ascii")


def render_html(result: Dict[str, Any], data: str, date: Optional[str], viewer: Dict[str, str]) -> str:
    """strategy.html: CSP first, the viewer inlined, the normalised map (DATA, strategy.json's text) as JSON."""
    lines = ["<!DOCTYPE html>", '<html lang="en">', "<head>",
             '<meta http-equiv="Content-Security-Policy" content="%s">' % csp(viewer),   # no " < > & in it: verbatim
             '<meta charset="utf-8">', '<meta name="viewport" content="width=device-width, initial-scale=1">',
             '<meta name="referrer" content="no-referrer">',
             "<title>%s</title>" % html.escape("Strategy map: %s" % result["slug"]),
             "<style>", viewer["viewer.css"].rstrip("\n"), "</style>", "</head>", "<body>",
             '<header class="sm-header" id="sm-header">',
             '<p class="sm-kicker">%s</p>' % html.escape("Strategy map: %s. A draft: the human chooses the option "
                                                         "and decides priorities, dates and commitments."
                                                         % result["slug"])]
    if date:
        lines.append('<p class="sm-drafted">Drafted %s.</p>' % html.escape(date))
    lines += ["</header>", '<nav class="sm-nav" id="sm-nav" aria-label="Views"></nav>',
              '<main class="sm-main" id="sm-main">',
              '<noscript><p class="sm-noscript">This page draws the map with its inline script; strategy.md beside it '
              "carries the same map as text.</p></noscript>", "</main>",
              '<aside class="sm-panel" id="sm-panel" aria-label="Details" hidden></aside>',
              '<script type="application/json" id="strategy-data">', json_for_html(data).rstrip("\n"), "</script>",
              "<script>" + script_text(viewer) + "</script>", "</body>", "</html>", ""]
    return "\n".join(lines)


def write_file(path: str, text: str) -> None:
    """Write through a temporary file and a rename, so a symlink at PATH is replaced, never followed."""
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".strategy-")   # 0600: maps stay the owner's
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def expand_home(path: str) -> str:
    """A leading ~ or ~/ expanded from $HOME, as strategy-facts.sh does (no ~user form)."""
    home = os.environ.get("HOME", "")
    if path == "~":
        return home
    if path.startswith("~/"):
        return home + "/" + path[2:]
    return path


def config_path() -> str:
    """The rendered config the facts script reads: HARNESS_CONFIG_JSON, else <HARNESS_HOME>/build/config.json."""
    hub = os.environ.get("HARNESS_HOME") or os.path.join(os.environ.get("HOME", ""), "harness-hub")
    return os.environ.get("HARNESS_CONFIG_JSON") or os.path.join(hub, "build", "config.json")


def strategy_dir() -> Tuple[Optional[str], str]:
    """(error, realpath of strategy.dir) from the rendered config, read by the renderer itself so the command
    line cannot point --save elsewhere. A missing or unreadable config or key gives the default, as in
    strategy-facts.sh (the facts' config.dir is then the same directory)."""
    cfg = config_path()
    value: Any = None
    try:
        with open(cfg, encoding="utf-8") as fh:
            conf = json.load(fh, parse_constant=_no_constant)
        sect = conf.get("strategy") if isinstance(conf, dict) else None
        value = sect.get("dir") if isinstance(sect, dict) else None
    except (OSError, ValueError, RecursionError):
        value = None
    fix = "set strategy.dir in harness.toml to an absolute path or one starting with ~/, then harness apply and " \
          "harness doctor"
    if value is None or value is False or value == "":
        value = DEFAULT_STRATEGY_DIR
    if not isinstance(value, str) or not value.strip():
        return "strategy.dir in %s is %s, not a directory path; %s" % (cfg, json.dumps(value), fix), ""
    path = expand_home(value)
    if not os.path.isabs(path):
        return ("strategy.dir in %s is %s, a relative path (it would resolve against the current directory, a "
                "checkout perhaps); %s" % (cfg, json.dumps(value), fix)), ""
    return None, os.path.realpath(path)


def plan_save(root: str, store: Optional[str], slug: str, names: List[str]) -> Tuple[Optional[str], str]:
    """(error, target directory) for --save below ROOT (the resolved strategy.dir); nothing is created here."""
    if store is not None and os.path.realpath(expand_home(store)) != root:
        return ("--store %s is not strategy.dir %s (from %s); --save writes only into strategy.dir: drop --store, "
                "or change strategy.dir in harness.toml and run harness apply" % (store, root, config_path())), ""
    if not SLUG_RE.match(slug):
        return ("--slug %s is not a slug; pass lower-case letters, digits and dashes (at most 63, starting with a "
                "letter or digit)" % json.dumps(slug)), ""
    target = os.path.join(root, slug)
    if os.path.islink(target):
        return ("%s is a symlink; the map directory must be a real directory under strategy.dir %s: remove the "
                "link" % (target, root)), ""
    if os.path.exists(target) and not os.path.isdir(target):
        return "%s exists and is not a directory; move it away or pass another --slug" % target, ""
    if os.path.commonpath([root, os.path.realpath(target)]) != root:
        return "%s resolves outside strategy.dir %s; remove what redirects it" % (target, root), ""
    for name in names:
        p = os.path.join(target, name)
        if os.path.islink(p) or (os.path.exists(p) and os.path.dirname(os.path.realpath(p)) != target):
            return ("%s is a symlink, so the write would leave strategy.dir %s; remove the link (the map files are "
                    "regular files)" % (p, root)), ""
        if os.path.exists(p) and not os.path.isfile(p):
            return "%s exists and is not a file; move it away" % p, ""
    return None, target


def foreign_parent(tmp_root: str, out_real: str) -> Optional[str]:
    """The first existing directory between TMP_ROOT (excluded) and OUT_REAL (included) that is not the user's,
    or that others may write to: such a directory could swap a component for a symlink before the write."""
    getuid = getattr(os, "getuid", None)
    if getuid is None:
        return None
    rel = os.path.relpath(out_real, tmp_root).split(os.sep)
    cur = tmp_root
    for part in rel:
        cur = os.path.join(cur, part)
        try:
            st = os.lstat(cur)
        except FileNotFoundError:
            return None
        if st.st_uid != getuid() or st.st_mode & 0o022:
            return cur
    return None


def plan_out_dir(out_dir: str, names: List[str]) -> Optional[str]:
    """An error for an --out-dir owned by another user or holding a map file that is a symlink; None if fine."""
    if os.path.lexists(out_dir):
        if not os.path.isdir(out_dir):
            return "--out-dir %s exists and is not a directory; pass a fresh scratch directory" % out_dir
        getuid = getattr(os, "getuid", None)
        if getuid is not None and os.stat(out_dir).st_uid != getuid():
            return ("--out-dir %s is owned by another user; pass a scratch directory you made "
                    "(SCRATCH=$(mktemp -d), then --out-dir \"$SCRATCH/out\")" % out_dir)
        for name in names:
            p = os.path.join(out_dir, name)
            if os.path.islink(p):
                return ("%s is a symlink; the renderer never writes through one: remove it or pass a fresh scratch "
                        "directory" % p)
            if os.path.exists(p) and not os.path.isfile(p):
                return "%s exists and is not a file; pass a fresh scratch directory" % p
    return None


def save(target: str, files: Dict[str, str]) -> str:
    """Write the files into TARGET and keep the JSON as strategy.v<N>.json; returns the version file's path.
    A version file that appears meanwhile (a concurrent save) moves N up, VERSION_RETRIES times at most."""
    # owner-only, like the files: slugs can name projects (makedirs gives the mode to the last directory only)
    os.makedirs(os.path.dirname(target), mode=0o700, exist_ok=True)
    os.makedirs(target, mode=0o700, exist_ok=True)
    os.chmod(target, 0o700)
    for name, text in files.items():
        write_file(os.path.join(target, name), text)
    have = [int(m.group(1)) for m in (VERSION_FILE_RE.match(f) for f in os.listdir(target)) if m]
    n = max(have) + 1 if have else 1
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    for _ in range(VERSION_RETRIES):
        if n > VERSION_MAX:
            break
        vpath = os.path.join(target, "strategy.v%d.json" % n)
        try:
            fd = os.open(vpath, flags, 0o600)   # O_EXCL: a version file is never overwritten; owner-only
        except FileExistsError:
            n += 1
            continue
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(files["strategy.json"])
        except BaseException:
            os.unlink(vpath)   # never leave a half-written version file behind
            raise
        return vpath
    print("strategy: no free strategy.v<N>.json in %s (N up to %d, %d tries); strategy.json, strategy.md and "
          "strategy.html are saved, the version file is not: move old version files away and save again"
          % (target, VERSION_MAX, VERSION_RETRIES), file=sys.stderr)
    sys.exit(2)


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Validate a strategy map against the strategy facts and render it.")
    ap.add_argument("--facts", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--out-dir", help="write strategy.json, strategy.md and strategy.html here (under the system temp "
                    "directory)")
    ap.add_argument("--check", action="store_true",
                    help="refuse a closing keyword in the map's text instead of rewriting it; alone, write nothing")
    ap.add_argument("--date", help="YYYY-MM-DD: the only way a date reaches the output")
    ap.add_argument("--save", action="store_true", help="write into strategy.dir/SLUG/ and keep strategy.v<N>.json "
                    "(strategy.dir is read from the rendered config, never from the command line)")
    ap.add_argument("--store", help="optional, for --save: must resolve to strategy.dir, else exit 2")
    ap.add_argument("--slug", help="the map's slug for --save (equals map.slug)")
    a = ap.parse_args(argv)
    if not (a.check or a.out_dir or a.save):
        return usage("nothing to do; pass --check, --out-dir DIR or --save --slug SLUG")
    if a.date is not None:
        try:
            ok = bool(DATE_ARG_RE.match(a.date)) and bool(datetime.date.fromisoformat(a.date))
        except ValueError:
            ok = False
        if not ok:
            return usage("--date %s is not a calendar date YYYY-MM-DD" % json.dumps(a.date))
    if a.out_dir:
        tmp_root = os.path.realpath(tempfile.gettempdir())
        out_real = os.path.realpath(a.out_dir)
        if os.path.commonpath([tmp_root, out_real]) != tmp_root or out_real == tmp_root:
            return usage("--out-dir %s is not under the system temp directory %s; pass a scratch directory "
                         "(SCRATCH=$(mktemp -d), then --out-dir \"$SCRATCH/out\")" % (a.out_dir, tmp_root))
        bad = foreign_parent(tmp_root, out_real)
        if bad:
            return usage("--out-dir %s: %s is another user's or writable by others; pass a scratch directory you "
                         "made (SCRATCH=$(mktemp -d), then --out-dir \"$SCRATCH/out\")" % (a.out_dir, bad))
    names = ["strategy.json", "strategy.md", "strategy.html"]
    if a.out_dir:
        err = plan_out_dir(a.out_dir, names)
        if err:
            return usage(err)
    viewer: Dict[str, str] = {}
    if a.out_dir or a.save:
        err, viewer = load_viewer()
        if err:
            return usage(err)
    target = ""
    if a.save:
        if not a.slug:
            return usage("--save needs --slug SLUG (map.slug)")
        err, root = strategy_dir()
        if err:
            return usage(err)
        err, target = plan_save(root, a.store, a.slug, names)
        if err:
            return usage(err)
    elif a.store or a.slug:
        return usage("--store and --slug go with --save")
    facts = load(a.facts, "facts")
    model = load(a.model, "map")
    refuse(check_facts(facts, a.facts))
    try:
        shape = check_shape(model)
    except RecursionError:
        shape = ["map: nests too deeply to check; a map is a flat object of lists (references/strategy-model.md)"]
    refuse(shape)
    refuse(check_ids(model))
    refuse(check_graph(model, facts))
    if a.save and a.slug != model["slug"]:
        return usage("--slug %s is not map.slug %s; pass --slug %s" % (a.slug, model["slug"], model["slug"]))
    rw = Rewriter()
    result = build(model, rw)
    result["layout"] = compute_layout(result)
    refuse(check_layout(model, result["layout"]))
    md, checked = render_md(result, a.date, rw.done)
    left = CLOSING_RE.search(checked) or CLOSING_RE.search(json.dumps(result))
    if left:
        die("a closing keyword survived the rewrite (%s); report this as a renderer bug" % left.group(0))
    if rw.done and a.check:
        refuse(["%s: closing keyword %r; write the bare %s" % (w, old, new) for w, old, new in rw.done])
    for w, old, new in rw.done:
        print("strategy: rewritten: %s: closing keyword %r -> %s" % (w, old, new), file=sys.stderr)
    # the files the renderer writes (names); strategy.html embeds the same text as strategy.json
    data = dump(result)
    files = {"strategy.json": data, "strategy.md": md}
    if viewer:
        files["strategy.html"] = render_html(result, data, a.date, viewer)
    if a.out_dir:
        os.makedirs(a.out_dir, mode=0o700, exist_ok=True)
        for name, text in files.items():
            write_file(os.path.join(a.out_dir, name), text)
        print(os.path.join(a.out_dir, "strategy.md"))
        print(os.path.join(a.out_dir, "strategy.html"))
    if a.save:
        vpath = save(target, files)
        print(os.path.join(target, "strategy.md"))
        print(os.path.join(target, "strategy.html"))
        print(vpath)
    if not (a.out_dir or a.save):
        print("strategy: %s passes the checks (nothing written)" % model["slug"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
