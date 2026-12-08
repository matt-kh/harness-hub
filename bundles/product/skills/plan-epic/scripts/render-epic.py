#!/usr/bin/env python3
"""Validate an epic plan against its PRD and render the dry run and one ticket model per item.

Usage: render-epic.py --read-prd PRD
       render-epic.py --plan plan.json --prd PRD --facts facts.json --out-dir DIR
                      [--check] [--date YYYY-MM-DD] [--epic-ref REF | --existing-epic REF]
       render-epic.py --roadmap --facts facts.json --out-dir DIR

PRD         the PRD model ("prd_model": 1, the /write-prd contract): docs/prd/<slug>.json, a .md
            whose sibling .json exists (read instead), or a Markdown export of a write-prd Google
            Doc (`gdoc export ID --md`), whose "Machine-readable model (write-prd)" appendix is
            read with the core prd_extract block. Any other prd_model is refused.
plan.json   the epic plan the Plan agent wrote (references/epic-model.md, "epic_model": 1)
facts.json  the output of epic-facts.sh: provider (jira|github), project, the account, types
            and epic type (Jira), labels and milestones (GitHub); the same file is the --facts
            render-ticket reads

--read-prd prints the PRD model, validated and normalised (keys sorted), or exits 1.

The plan writes into DIR:
  plan.json, prd.json  the plan as validated (closing keywords rewritten, keys sorted) and the PRD
                       model it was checked against: the snapshots every later render reads
                       (run.json inputs point at them, never at the files the agent may edit)
  dry-run.md           the table (id, summary, type, requirements, depends on, size, horizon),
                       the requirement coverage, open questions, rewrites, warnings, what the
                       agent never sets (with the commands for the human) and the creation order;
                       `epic-progress.py render` appends the bodies render-ticket wrote
  items/NN-ID/model.json
                       one render-ticket model per item, the epic first (01-epic), then the
                       children with dependencies before dependents; `epic-progress.py render`
                       runs `render-ticket --check` on each, which writes create.sh and the body.
                       Every item directory written loses its stale create.sh and bodies first.
  run.json             the inputs, the provider, label_pending (GitHub), the ordered items with
                       the sha256 of each model.json (epic-progress.py reads it)
A DIR that holds a creation run (state.json, create.out or create.rc) is refused: render a new
plan into a new DIR instead.
With --epic-ref REF (the created epic's key or #N) only the children not yet created are written
again, each mentioning REF in its body (no native link in v1); the epic's item directory is
untouched, and every child model must be the dry run's but for the epic mention.
With --existing-epic REF (an epic created by an earlier, stopped run) the plan's epic is not
created: the children are rendered mentioning REF from the start, and the requirement coverage
is not checked (the earlier run's children cover the rest); the user confirms this dry run again.

--roadmap writes DIR/roadmap.md: the open epics (Jira) or open issues (GitHub) of the facts'
`roadmap`, grouped into now / next / later by product.roadmap.buckets (fixVersion or milestone
names), the rest listed as unbucketed. Nothing is written to the tracker.

Checks (--check refuses; without it they are warnings, except the always-fatal ones):
always: a plan or PRD that does not fit its shape, a Rank, Priority, fixVersion, milestone or due
date key anywhere in the plan (rule 77-product: human decisions), no children, a child id that
is not C<n> or repeats, a dependency cycle, facts with an error or for an owned repository, no
Epic type (Jira) or no child type the project offers.
--check: the plan's prd slug or title differing from the PRD, a requirement id the PRD does not
have, a section id the PRD does not have, a child tracing to no requirement and no section, a
depends_on naming no child or itself, empty acceptance not carried as an open question naming
the item, an open question naming no item, a summary over 80 characters (or holding a Jira key),
a PRD requirement no child covers and no open question names, a closing keyword in any text.

Closing keywords and @mentions: the core `closing_rewrite` block (the gitlab guard's keyword
set); keyword + reference becomes the bare reference, --check fails instead.

Config (harness config build/config.json, HARNESS_CONFIG_JSON / HARNESS_HOME):
  product.roadmap.buckets   {now, next, later}: fixVersion / milestone names per horizon. The
                            plan's bucket per child is shown with the mapped versions; the agent
                            never sets fixVersion or milestone (the dry run and epic-progress.py
                            print the commands for the human).
"""
import argparse
import hashlib
import json
import os
import re
import shlex
import sys
import time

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


EPIC_MODEL = 1
SUMMARY_MAX = 80
BUCKETS = ("now", "next", "later")
CHILD_ID_RE = re.compile(r"^C[1-9][0-9]*$")
JIRA_KEY_RE = re.compile(r"\b[A-Z][A-Z0-9_]*-\d+\b")
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
# keys that name a human decision (rule 77-product), compared lower-case without _ - and spaces
FORBIDDEN = ("rank", "priority", "fixversion", "fixversions", "milestone", "duedate", "due")
RULE77 = ("is a human decision (rule 77-product: Rank, Priority, due dates and fixVersions or milestones are never "
          "set by the agent); drop the key: the dry run prints the commands for the human")
ENHANCEMENT_TYPES = ("Story", "New Feature", "Improvement", "Task")   # create-ticket's type-rules.md order
CHORE_TYPES = ("Task",)
PROVENANCE_LABEL = "agent-drafted"
EPIC_PENDING = "created first by this plan (its key is filled in when it is created)"
EPIC_REF_RE = re.compile(r"^([A-Z][A-Z0-9_]*-\d+|#\d+)$")
# files render-ticket writes into an item directory; removed before the directory is rendered again
RENDERED = ("create.sh", "description.txt", "problem-description.txt", "body.md", "preview.md")
RUN_FILES = ("create.out", "create.rc", "readback.json")

CHILD_SHAPE = {
    "id": "line", "summary": "line", "description": "str", "acceptance": ["line"], "requirements": ["line"],
    "sections?": ["line"], "class?": ("enum", ["enhancement", "chore"]), "depends_on?": ["line"],
    "size?": ("enum", ["S", "M", "L"]), "bucket?": ("enum", list(BUCKETS)),
}
PLAN_SHAPE = {
    "epic_model": ("enum", [EPIC_MODEL]),
    "prd": {"slug": "line", "title": "line"},
    "epic": {"summary": "line", "goal": "str", "acceptance": ["line"], "requirements": ["line"], "out_of_scope?": ["line"]},
    "children": [CHILD_SHAPE],
    "open_questions": [{"question": "line", "requirements?": ["line"], "child?": "line"}],
}


def die(msg):
    print("render-epic: " + msg, file=sys.stderr)
    sys.exit(1)


def load(path, what):
    try:
        with open(path) as fh:
            return json.load(fh)
    except OSError as exc:
        die("cannot read the %s %s: %s" % (what, path, exc.strerror))
    except ValueError as exc:
        die("the %s %s is not JSON: %s" % (what, path, exc))
    return None


def normalise(value):
    return json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def read_prd(path):
    """The PRD model and where it was read from; dies unless it is a prd_model 1 document."""
    src = path
    if path.endswith(".md") and os.path.isfile(path[:-3] + ".json"):
        src = path[:-3] + ".json"
    try:
        with open(src) as fh:
            text = fh.read()
    except OSError as exc:
        die("cannot read the PRD %s: %s" % (src, exc.strerror))
    try:
        model = json.loads(text)
    except ValueError:
        if src.endswith(".json"):
            die("the PRD %s is not JSON" % src)
        try:
            model = extract_model(text)
        except ValueError as exc:
            die("%s in %s; is it docs/prd/<slug>.json or the Markdown export of a write-prd Google Doc?" % (exc, src))
    problems = shape_errors(model, PRD_MODEL_SHAPE, "prd")
    if not problems and not isinstance(model["sections"], dict):
        problems = ["prd.sections: expected an object keyed by section id, got %s" % _shape_kind(model["sections"])]
    if problems:
        die("%s is not a prd_model %d document (%s); /plan-epic reads prd_model %d only: publish the PRD again with "
            "/write-prd" % (src, PRD_MODEL, problems[0], PRD_MODEL))
    return model, src


def forbidden(value, path):
    out = []
    if isinstance(value, dict):
        for k, v in value.items():
            if re.sub(r"[\s_-]", "", str(k).lower()) in FORBIDDEN:
                out.append("%s.%s %s" % (path, k, RULE77))
            out += forbidden(v, "%s.%s" % (path, k))
    elif isinstance(value, list):
        for n, v in enumerate(value):
            out += forbidden(v, "%s[%d]" % (path, n))
    return out


def topo_order(children):
    """Children with every known dependency before its dependents, plan order otherwise; the
    ids that are members of a dependency cycle (not the children merely waiting on one)."""
    ids = [c["id"] for c in children]
    done, order, left = set(), [], list(children)
    while left:
        for c in left:
            if all(d in done or d not in ids or d == c["id"] for d in c.get("depends_on") or []):
                order.append(c)
                done.add(c["id"])
                left.remove(c)
                break
        else:
            return order, cycle_members(left)
    return order, []


def cycle_members(left):
    """The ids of LEFT that sit on a cycle: the strongly connected components (Tarjan) with more
    than one member, in plan order."""
    ids = [c["id"] for c in left]
    edges = {c["id"]: [d for d in c.get("depends_on") or [] if d in ids and d != c["id"]] for c in left}
    index, low, stack, on, members, counter = {}, {}, [], set(), set(), [0]

    def visit(v):
        index[v] = low[v] = counter[0]
        counter[0] += 1
        stack.append(v)
        on.add(v)
        for w in edges[v]:
            if w not in index:
                visit(w)
                low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            comp = []
            while True:
                w = stack.pop()
                on.discard(w)
                comp.append(w)
                if w == v:
                    break
            if len(comp) > 1:
                members.update(comp)
    for v in ids:
        if v not in index:
            visit(v)
    return [i for i in ids if i in members]


def check_plan(plan, prd, provider, coverage=True):
    """Problems as (fatal_always, text); nothing else is read from a plan with a wrong shape.
    coverage=False (an existing epic) skips the every-requirement-covered check."""
    out = [(True, p) for p in forbidden(plan, "plan")]
    if out:
        return out
    out = [(True, p) for p in shape_errors(plan, PLAN_SHAPE, "plan")]
    if out:
        return out
    kids = plan["children"]
    if not kids:
        return [(True, "plan.children: is empty; an epic plan holds at least one child ticket")]
    ids = [c["id"] for c in kids]
    for n, i in enumerate(ids):
        if not CHILD_ID_RE.match(i):
            out.append((True, "plan.children[%d].id: %s is not C<number>; write C1, C2, ..." % (n, json.dumps(i))))
        elif i in ids[:n]:
            out.append((True, "plan.children[%d].id: %s is listed twice; give every child its own id" % (n, i)))
    if out:
        return out
    _, cycle = topo_order(kids)
    if cycle:
        return [(True, "plan.children: depends_on forms a cycle between %s; break it (a child cannot wait for itself)"
                 % ", ".join(cycle))]
    reqs = [r["id"] for r in prd.get("requirements") or []]
    secs = sorted(prd["sections"])
    known_reqs = "(%s)" % (", ".join(reqs) or "none")
    for key in ("slug", "title"):
        if plan["prd"][key] != prd[key]:
            out.append((False, "plan.prd.%s: %s is not the PRD's %s %s; plan the PRD you read" % (
                key, json.dumps(plan["prd"][key]), key, json.dumps(prd[key]))))
    asked = {q["child"] for q in plan["open_questions"] if "child" in q}

    def req_ids(where, lst):
        for r in lst:
            if r not in reqs:
                out.append((False, "%s: %s is not a requirement of the PRD %s; trace to the PRD's ids, never invent one"
                                   % (where, r, known_reqs)))

    def summary(where, s):
        if len(s) > SUMMARY_MAX:
            out.append((False, "%s: %d characters (max %d); shorten it" % (where, len(s), SUMMARY_MAX)))
        if provider == "jira" and JIRA_KEY_RE.search(s):
            out.append((False, "%s: holds a ticket key (%s); keys go into the description, never the summary"
                               % (where, JIRA_KEY_RE.search(s).group(0))))

    ep = plan["epic"]
    summary("plan.epic.summary", ep["summary"])
    req_ids("plan.epic.requirements", ep["requirements"])
    if not ep["acceptance"] and "epic" not in asked:
        out.append((False, "plan.epic.acceptance: is empty; copy or derive it from the PRD's requirements and goals, or "
                           "add an open question with \"child\": \"epic\" (never invent criteria)"))
    for n, c in enumerate(kids):
        w = "plan.children[%d] (%s)" % (n, c["id"])
        summary(w + ".summary", c["summary"])
        req_ids(w + ".requirements", c["requirements"])
        for s in c.get("sections") or []:
            if s not in secs:
                out.append((False, "%s.sections: %s is not a section of the PRD (%s)" % (w, s, ", ".join(secs))))
        if not c["requirements"] and not c.get("sections"):
            out.append((False, "%s: traces to no requirement and no PRD section; name what it implements (requirements "
                               "or sections), never plan work the PRD does not ask for" % w))
        for d in c.get("depends_on") or []:
            if d == c["id"]:
                out.append((False, "%s.depends_on: %s names the child itself" % (w, d)))
            elif d not in ids:
                out.append((False, "%s.depends_on: %s is not a child of this plan (%s)" % (w, d, ", ".join(ids))))
        if not c["acceptance"] and c["id"] not in asked:
            out.append((False, "%s.acceptance: is empty; copy or derive it from the PRD (the requirement's acceptance), "
                               "or add an open question with \"child\": \"%s\" (never invent criteria)" % (w, c["id"])))
    for n, q in enumerate(plan["open_questions"]):
        req_ids("plan.open_questions[%d].requirements" % n, q.get("requirements") or [])
        if "child" in q and q["child"] not in ids + ["epic"]:
            out.append((False, "plan.open_questions[%d].child: %s is neither epic nor a child (%s)"
                               % (n, q["child"], ", ".join(ids))))
    covered = {r for c in kids for r in c["requirements"]} | {r for q in plan["open_questions"] for r in q.get("requirements") or []}
    for r in prd.get("requirements") or [] if coverage else []:
        if r["id"] not in covered:
            out.append((False, "prd.requirements: %s (%s) is covered by no child and named by no open question; add a "
                               "child that implements it, or an open question with \"requirements\": [\"%s\"]"
                               % (r["id"], r["text"], r["id"])))
    return out


def map_texts(plan, fn):
    """A copy of PLAN with fn(where, text) applied to every text."""
    ep = plan["epic"]
    out = {"epic_model": plan["epic_model"], "prd": {"slug": plan["prd"]["slug"], "title": fn("prd.title", plan["prd"]["title"])},
           "epic": {"summary": fn("epic.summary", ep["summary"]), "goal": fn("epic.goal", ep["goal"]),
                    "acceptance": [fn("epic.acceptance[%d]" % n, a) for n, a in enumerate(ep["acceptance"])],
                    "requirements": list(ep["requirements"])}}
    if "out_of_scope" in ep:
        out["epic"]["out_of_scope"] = [fn("epic.out_of_scope[%d]" % n, a) for n, a in enumerate(ep["out_of_scope"])]
    kids = []
    for n, c in enumerate(plan["children"]):
        w = "children[%d]" % n
        new = dict(c)
        new.update({"summary": fn(w + ".summary", c["summary"]), "description": fn(w + ".description", c["description"]),
                    "acceptance": [fn("%s.acceptance[%d]" % (w, k), a) for k, a in enumerate(c["acceptance"])]})
        kids.append(new)
    out["children"] = kids
    qs = []
    for n, q in enumerate(plan["open_questions"]):
        new = dict(q)
        new["question"] = fn("open_questions[%d]" % n, q["question"])
        qs.append(new)
    out["open_questions"] = qs
    return out


def texts_of(value):
    if isinstance(value, str):
        return [value]
    if isinstance(value, list):
        return [t for v in value for t in texts_of(v)]
    if isinstance(value, dict):
        return [t for v in value.values() for t in texts_of(v)]
    return []


def buckets_config():
    b = cfg("product.roadmap.buckets", {"now": [], "next": [], "later": []})
    ok = isinstance(b, dict) and set(b) == set(BUCKETS) and all(
        isinstance(b[k], list) and all(isinstance(v, str) and v.strip() for v in b[k]) for k in BUCKETS)
    if not ok:
        die("product.roadmap.buckets is not {now, next, later} lists of version names; fix it in harness.toml "
            "(harness doctor: product-config names the fix)")
    return b


def facts_ok(facts):
    if not isinstance(facts, dict):
        die("the facts are not one JSON object; re-run epic-facts.sh")
    if facts.get("repo_owns"):
        die("the repository owns plan-epic (repo_owns in the facts): hand over to its own skill")
    if facts.get("errors"):
        first = facts["errors"][0]
        die("the facts carry an error (%s): %s" % (first.get("code"), first.get("message")))
    if facts.get("provider") not in ("jira", "github") or not facts.get("project"):
        die("the facts name no provider and project; re-run epic-facts.sh with --project KEY or --repo owner/repo")
    if facts.get("creatable") is False:
        die("the facts say %s cannot be created in; pick another target" % facts["project"])


def jira_types(facts, kids):
    usable = [t.get("name") for t in facts.get("types") or [] if isinstance(t, dict) and not t.get("subtask")]
    epic = facts.get("epic_type")
    if not epic or epic not in usable:
        die("%s has no Epic issue type (types: %s); plan the epic in a project that has one"
            % (facts["project"], ", ".join(usable) or "none read"))
    found = {}
    for cls, prefs in (("enhancement", ENHANCEMENT_TYPES), ("chore", CHORE_TYPES + ENHANCEMENT_TYPES)):
        found[cls] = next((p for p in prefs if p in usable), None)
    for c in kids:
        cls = c.get("class", "enhancement")
        if not found[cls]:
            die("%s offers none of %s for a %s child (types: %s); never invent a type" % (
                facts["project"], ", ".join(ENHANCEMENT_TYPES), cls, ", ".join(usable)))
    return epic, found


def cell(text):
    return str(text).replace("\n", " ").replace("|", "\\|")


def human_templates(provider, project, versions):
    """Commands for the human, one per mapped version, with {ref} / {num} for the created item."""
    q = shlex.quote
    if provider == "jira":
        return ["jira set {ref} fixVersions %s" % q(json.dumps([{"name": v}], separators=(",", ":"))) for v in versions]
    return ["gh issue edit {num} -R %s --milestone %s" % (q(project), q(v)) for v in versions]


def item(d, cid, kind, typ, summary, bucket, versions, model):
    return {"dir": d, "id": cid, "kind": kind, "type": typ, "summary": summary, "bucket": bucket,
            "versions": versions, "model": model}


def questions_block(provider, qs):
    """An "Open questions" section appended to a body's context text: Jira wiki or Markdown."""
    if not qs:
        return ""
    rows = []
    for q in qs:
        tag = ", ".join(([q["child"]] if q.get("child") else []) + list(q.get("requirements") or []))
        rows.append(q["question"] + (" (%s)" % tag if tag else ""))
    if provider == "jira":
        return "\n\n*Open questions:*\n" + "\n".join(" # " + r for r in rows)
    return "\n\n**Open questions**\n" + "\n".join("- " + r for r in rows)


def epic_link_field(facts, typ):
    """The Epic Link field id of the child type (else of any type) in the facts, else the
    friendly name `jira set` resolves through jira.fields."""
    types = [t for t in facts.get("types") or [] if isinstance(t, dict)]
    for t in sorted(types, key=lambda t: t.get("name") != typ):
        fid = (t.get("field_ids") or {}).get("Epic Link")
        if fid:
            return fid
    return "'Epic Link'"


def link_templates(provider, project, kind, field):
    """Commands for the human to link a created child to the epic ({ref}, {num}, {epic})."""
    if kind != "child":
        return []
    if provider == "jira":
        return ["jira set {ref} %s {epic}" % field]
    return []   # GitHub: the epic's checklist names the issues (report: gh issue edit --body-file)


def build(plan, prd, facts, date, epic_ref, buckets):
    """The ordered items: {dir, id, kind, type, summary, bucket, versions, model}."""
    provider, project = facts["provider"], facts["project"]
    qs = plan["open_questions"]
    order, _ = topo_order(plan["children"])
    epic_type, ctypes = jira_types(facts, order) if provider == "jira" else (None, {})
    meta = {"drafted_by": facts.get("me") or "?", "date": date, "sources": {}}
    title, slug = plan["prd"]["title"], plan["prd"]["slug"]
    ep = plan["epic"]
    reqs = ", ".join(ep["requirements"])
    em = {"project": project, "class": "epic", "summary": ep["summary"], "problem": ep["goal"],
          "motivation": "Breaks down the PRD \"%s\" (%s)%s." % (title, slug, "; requirements " + reqs if reqs else ""),
          "acceptance": ep["acceptance"], "children": ["%s %s" % (c["id"], c["summary"]) for c in order],
          "labels": [], "meta": meta}
    em["motivation"] += questions_block(provider, qs)
    if ep.get("out_of_scope"):
        em["out_of_scope"] = ep["out_of_scope"]
    if provider == "jira":
        em["type"] = epic_type
        em["epic_name"] = title
    items = [item("01-epic", "epic", "epic", epic_type, ep["summary"], None, [], em)]
    by_id = {c["id"]: c for c in order}
    version_word = "fixVersion" if provider == "jira" else "milestone"
    for n, c in enumerate(order, 2):
        cls = c.get("class", "enhancement")
        trace = []
        if c["requirements"]:
            trace.append("requirements " + ", ".join(c["requirements"]))
        if c.get("sections"):
            trace.append("sections " + ", ".join(c["sections"]))
        parts = ["Part of the epic %s for the PRD \"%s\" (%s); implements %s." % (
            epic_ref or EPIC_PENDING, title, slug, "; ".join(trace))]
        deps = [d for d in c.get("depends_on") or [] if d in by_id]
        if deps:
            parts.append("Depends on %s." % "; ".join("%s (%s)" % (d, by_id[d]["summary"]) for d in deps))
        if c.get("size"):
            parts.append("Draft size: %s." % c["size"])
        if c.get("bucket"):
            parts.append("Proposed horizon: %s (the %s is the human's decision)." % (c["bucket"], version_word))
        m = {"project": project, "class": cls, "summary": c["summary"], "problem": c["description"],
             "motivation": " ".join(parts) + questions_block(provider, [q for q in qs if q.get("child") == c["id"]]),
             "acceptance": c["acceptance"], "labels": [], "meta": meta}
        if epic_ref:
            m["related"] = [epic_ref]
        if provider == "jira":
            m["type"] = ctypes[cls]
        versions = list(buckets[c["bucket"]]) if c.get("bucket") else []
        items.append(item("%02d-%s" % (n, c["id"]), c["id"], "child", m.get("type"), c["summary"], c.get("bucket"),
                          versions, m))
    return items


def type_label(provider, kind, typ, cls, facts):
    if provider == "jira":
        return typ
    if kind == "epic":
        return "issue (epic checklist)"
    return "issue, label enhancement" if cls == "enhancement" and "enhancement" in (facts.get("labels") or []) else "issue"


def dry_run(plan, prd, prd_src, facts, items, rw, warnings, out_dir, existing=None):
    provider, project = facts["provider"], facts["project"]
    noun = "ticket" if provider == "jira" else "issue"
    kids = {c["id"]: c for c in plan["children"]}
    open_versions = ([v.get("name") for v in facts.get("versions_unreleased") or [] if isinstance(v, dict)]
                     if provider == "jira" else list(facts.get("milestones") or []))
    lines = ["# Dry run: %s" % plan["epic"]["summary"], "",
             "PRD `%s` (\"%s\", read from `%s`): %d requirement(s). Plan: 1 epic and %d child %s(s) in %s (%s)." % (
                 prd["slug"], prd["title"], prd_src, len(prd.get("requirements") or []), len(items) - 1, noun, project,
                 "Jira" if provider == "jira" else "GitHub"),
             "",
             "**Nothing has been created.** After your \"Create all\" they are created one at a time, the epic first, "
             "each carrying the label `%s` and read back before the next; the first failure stops the run." % PROVENANCE_LABEL,
             ""]
    if existing:
        lines[2] = ("PRD `%s` (\"%s\", read from `%s`): a continuation. The epic %s exists already and is not created "
                    "again; %d child %s(s) in %s, each mentioning %s. The requirement coverage is not checked: the "
                    "children of the earlier run cover the rest." % (prd["slug"], prd["title"], prd_src, existing,
                                                                      len(items), noun, project, existing))
        lines[4] = ("**Nothing has been created by this plan.** After your \"Create all\" its children are created one at "
                    "a time, each carrying the label `%s` and read back before the next; the first failure stops the "
                    "run." % PROVENANCE_LABEL)
    if facts.get("label_pending"):
        lines += ["**The label `%s` does not exist in %s yet.** The first action after your \"Create all\" creates it "
                  "(`gh label create %s -R %s`); the facts are then gathered again and every item checked again "
                  "before the first issue is created." % (PROVENANCE_LABEL, project, PROVENANCE_LABEL, project), ""]
    lines += [
             "| # | id | summary | type | requirements | depends on | size | horizon |",
             "|---|---|---|---|---|---|---|---|"]
    for n, it in enumerate(items, 1):
        cid, kind, bucket, versions = it["id"], it["kind"], it["bucket"], it["versions"]
        c = kids.get(cid, {})
        reqs = plan["epic"]["requirements"] if kind == "epic" else c.get("requirements") or []
        secs = [] if kind == "epic" else ["section " + s for s in c.get("sections") or []]
        hz = "—"
        if bucket:
            hz = bucket + (" → " + ", ".join(v if v in open_versions else v + " (not open in %s)" % project for v in versions)
                           if versions else " (no version mapped)")
        lines.append("| %d | %s | %s | %s | %s | %s | %s | %s |" % (
            n, cid, cell(it["summary"]), cell(type_label(provider, kind, it["type"], it["model"]["class"], facts)),
            cell(", ".join(list(reqs) + secs) or "—"), cell(", ".join(c.get("depends_on") or []) or "—"),
            c.get("size") or "—", cell(hz)))
    lines.append("")
    if prd.get("requirements"):
        lines += ["## Requirement coverage", "", "| requirement | covered by |", "|---|---|"]
        for r in prd["requirements"]:
            by = [c["id"] for c in plan["children"] if r["id"] in c["requirements"]]
            qs = [q for q in plan["open_questions"] if r["id"] in (q.get("requirements") or [])]
            what = ", ".join(by) + ("; " if by and qs else "") + ("open question" if qs else "")
            lines.append("| %s %s | %s |" % (r["id"], cell(r["text"]), cell(what or "NOT COVERED")))
        lines.append("")
    if plan["open_questions"]:
        lines += ["## Open questions", ""]
        for q in plan["open_questions"]:
            tag = ", ".join(([q["child"]] if q.get("child") else []) + list(q.get("requirements") or []))
            lines.append("- %s%s" % ("**%s:** " % tag if tag else "", q["question"]))
        lines.append("")
    if rw.done:
        lines += ["## Closing keywords rewritten to mentions", ""]
        lines += ["- %s: `%s` -> `%s`" % (w, old, new) for w, old, new in rw.done]
        lines.append("")
    if warnings:
        lines += ["## Warnings", ""] + ["- " + w for w in warnings] + [""]
    lines += ["## Not set by the agent (your decisions, rule 77-product)", "",
              "Every %s is created without Rank, Priority, due date and %s, and unassigned; the agent never sets them "
              "and never starts work on them (`/work-ticket` is your call). Children mention the epic in their body; "
              "there are no native links in v1." % (noun, "fixVersion" if provider == "jira" else "milestone"), ""]
    cmds = []
    for it in items:
        cid, versions = it["id"], it["versions"]
        for tpl in human_templates(provider, project, versions):
            cmds.append(tpl.replace("{ref}", "<%s key>" % cid).replace("{num}", "<%s number>" % cid)
                        + ("   # one of: %s" % ", ".join(versions) if len(versions) > 1 else ""))
    if cmds:
        lines += ["The horizons map to versions in `product.roadmap.buckets`. When you decide, after the creation "
                  "(the report prints them again with the real %s):" % ("keys" if provider == "jira" else "numbers"), "",
                  "```sh"] + cmds + ["```", ""]
    lines += ["## Creation order", ""]
    for n, it in enumerate(items, 1):
        lines.append("%d. `%s` %s — `%s`" % (n, it["id"], cell(it["summary"]), os.path.join(out_dir, "items", it["dir"])))
    lines += ["", "`epic-progress.py render` writes each directory's `create.sh` and body with `render-ticket --check` "
              "(the bodies follow below); the skill runs them one at a time with `epic-progress.py` (next, record, "
              "verify).", ""]
    return "\n".join(lines)


def roadmap(facts, buckets):
    rm = facts.get("roadmap")
    if not isinstance(rm, dict) or not isinstance(rm.get("items"), list):
        die("the facts carry no roadmap: run epic-facts.sh with --roadmap")
    provider, project = facts["provider"], facts["project"]
    where = {}
    for b in BUCKETS:
        for v in buckets[b]:
            where.setdefault(v, b)
    groups = {b: [] for b in BUCKETS}
    loose, multi = [], []
    for it in rm["items"]:
        bs = sorted({where[v] for v in it.get("versions") or [] if v in where}, key=BUCKETS.index)
        if bs:
            groups[bs[0]].append(it)
            if len(bs) > 1:
                multi.append("%s is in %s: listed under %s" % (it["ref"], " and ".join(bs), bs[0]))
        else:
            loose.append(it)
    what = "open epics" if provider == "jira" else "open issues"
    lines = ["# Roadmap: %s" % project, "",
             "The %s of %s, grouped by the %s names in `product.roadmap.buckets`. Read only: nothing was written to "
             "the tracker; horizons, dates and %ss stay your decisions." % (
                 what, project, "fixVersion" if provider == "jira" else "milestone",
                 "fixVersion" if provider == "jira" else "milestone"), ""]
    if not any(buckets[b] for b in BUCKETS):
        lines += ["`product.roadmap.buckets` maps no version to a horizon: every item is unbucketed. Set "
                  "`[product.roadmap] buckets = { now = [...], next = [...], later = [...] }` in harness.toml.", ""]
    head = ["| item | title | %s |" % ("fixVersion" if provider == "jira" else "milestone"), "|---|---|---|"]

    def rows(lst):
        if not lst:
            return ["_None._", ""]
        out = list(head)
        for it in lst:
            ref = "[%s](%s)" % (it["ref"], it["url"]) if it.get("url") else it["ref"]
            out.append("| %s | %s | %s |" % (ref, cell(it.get("title") or ""), cell(", ".join(it.get("versions") or []) or "—")))
        return out + [""]
    for b in BUCKETS:
        lines += ["## %s (%s)" % (b.capitalize(), ", ".join(buckets[b]) or "no version mapped"), ""] + rows(groups[b])
    lines += ["## Unbucketed", ""] + rows(loose)
    if multi:
        lines += ["## Notes", ""] + ["- " + m for m in multi] + [""]
    if rm.get("truncated"):
        lines += ["Only the first %d %s were read; the list is cut." % (len(rm["items"]), what), ""]
    return "\n".join(lines)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(text)


def sha256_text(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def creation_run(out_dir):
    """What a creation run left in OUT_DIR: (state or None, {dir: ref}, [dirs with create.out/rc])."""
    state = None
    try:
        with open(os.path.join(out_dir, "state.json")) as fh:
            state = json.load(fh)
    except OSError:
        pass
    except ValueError:
        state = {"unreadable": True}
    if not isinstance(state, (dict, type(None))):
        state = {"unreadable": True}
    refs = {d: s["ref"] for d, s in ((state or {}).get("items") or {}).items() if isinstance(s, dict) and s.get("ref")}
    root, tried = os.path.join(out_dir, "items"), []
    if os.path.isdir(root):
        for d in sorted(os.listdir(root)):
            if any(os.path.exists(os.path.join(root, d, f)) for f in ("create.out", "create.rc")):
                tried.append(d)
    return state, refs, tried


def clear_rendered(d):
    for f in RENDERED:
        if os.path.exists(os.path.join(d, f)):
            os.remove(os.path.join(d, f))


def main(argv=None):
    ap = argparse.ArgumentParser(description="Validate an epic plan and render its dry run and ticket models.")
    ap.add_argument("--read-prd", metavar="PRD")
    ap.add_argument("--plan")
    ap.add_argument("--prd")
    ap.add_argument("--facts")
    ap.add_argument("--out-dir")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--date")
    ap.add_argument("--epic-ref")
    ap.add_argument("--existing-epic")
    ap.add_argument("--roadmap", action="store_true")
    a = ap.parse_args(argv)
    if a.read_prd:
        model, _ = read_prd(a.read_prd)
        sys.stdout.write(normalise(model))
        return 0
    if a.roadmap:
        if not a.facts or not a.out_dir:
            ap.error("--roadmap needs --facts and --out-dir")
        facts = load(a.facts, "facts")
        facts_ok(facts)
        text = roadmap(facts, buckets_config())
        write(os.path.join(a.out_dir, "roadmap.md"), text)
        print(os.path.join(a.out_dir, "roadmap.md"))
        return 0
    if not (a.plan and a.prd and a.facts and a.out_dir):
        ap.error("--plan, --prd, --facts and --out-dir are required (or --read-prd PRD, or --roadmap)")
    date = a.date or time.strftime("%Y-%m-%d", time.gmtime())
    if not DATE_RE.match(date):
        ap.error("--date is YYYY-MM-DD")
    if a.epic_ref is not None and a.existing_epic is not None:
        die("--epic-ref (children of this dry run) and --existing-epic (a new plan continuing an epic created earlier) "
            "exclude each other")
    flag, ref = ("--epic-ref", a.epic_ref) if a.epic_ref is not None else ("--existing-epic", a.existing_epic)
    if ref is not None and not EPIC_REF_RE.match(ref):
        die("%s %s is neither a Jira key nor #N" % (flag, json.dumps(ref)))
    plan = load(a.plan, "plan")
    prd, prd_src = read_prd(a.prd)
    facts = load(a.facts, "facts")
    facts_ok(facts)
    provider = facts["provider"]
    if ref and (ref.startswith("#") != (provider == "github")):
        die("%s %s does not fit the provider %s" % (flag, ref, provider))
    state, refs, tried = creation_run(a.out_dir)
    if a.epic_ref is None and (refs or tried or (state or {}).get("stopped") or (state or {}).get("unreadable")):
        what = ", ".join(["%s created as %s" % (d, r) for d, r in sorted(refs.items())]
                         + ["%s attempted (create.out or create.rc)" % d for d in tried if d not in refs]) or "a stopped run"
        die("%s holds a creation run (%s); never render over it (it would drop what exists). Show it with "
            "epic-progress.py report --dir %s. The only continuation: a new plan holding just the items not created, "
            "rendered into a NEW --out-dir with --existing-epic KEY (the epic created) and confirmed by the user again"
            % (a.out_dir, what, shlex.quote(a.out_dir)))
    buckets = buckets_config()
    problems = check_plan(plan, prd, provider, coverage=a.existing_epic is None)
    fatal = a.check or any(f for f, _ in problems)
    for _, p in problems:
        print("render-epic: " + ("" if fatal else "warning: ") + p, file=sys.stderr)
    if problems and fatal:
        sys.exit(1)
    rw = Rewriter()
    clean = map_texts(plan, lambda w, t: rw(w, t.strip()))
    if rw.done:
        msgs = ["%s: closing keyword %r; write the bare %s" % (w, old, new) for w, old, new in rw.done]
        for m in msgs:
            print("render-epic: " + ("" if a.check else "rewritten: ") + m, file=sys.stderr)
        if a.check:
            sys.exit(1)
    items = build(clean, prd, facts, date, ref, buckets)
    if a.existing_epic:
        items = items[1:]
        for n, it in enumerate(items, 1):
            it["dir"] = "%02d-%s" % (n, it["id"])
    for it in items:
        left = [x for x in texts_of(it["model"]) if CLOSING_RE.search(x)]
        if left:
            die("a closing keyword survived the rewrite in %s (%s); report this as a renderer bug" % (it["dir"], left[0]))
    # the dry-run form of every model (no epic mention unless the epic exists already): what the user confirmed
    base = build(clean, prd, facts, date, None, buckets) if a.epic_ref else items
    dry_hash = {it["dir"]: sha256_text(normalise(it["model"])) for it in base}
    run_path = os.path.join(a.out_dir, "run.json")
    listed = []
    for it in items:
        entry = {k: v for k, v in it.items() if k != "model"}
        entry.update(human=human_templates(provider, facts["project"], it["versions"]),
                     link=link_templates(provider, facts["project"], it["kind"],
                                         epic_link_field(facts, it["type"]) if provider == "jira" else None),
                     model_sha256=sha256_text(normalise(it["model"])), plan_sha256=dry_hash[it["dir"]])
        listed.append(entry)
    keep = set()
    if a.epic_ref:
        try:
            with open(run_path) as fh:
                before = json.load(fh)
        except (OSError, ValueError):
            die("--epic-ref re-renders the children of a dry run: no readable %s; render the dry run first" % run_path)
        if before.get("existing_epic"):
            die("%s continues the existing epic %s: its children mention it already, nothing to re-render"
                % (a.out_dir, before.get("epic_ref")))
        if [(x.get("dir"), x.get("summary"), x.get("plan_sha256")) for x in before.get("items") or []] != \
                [(x["dir"], x["summary"], x["plan_sha256"]) for x in listed]:
            die("the plan changed since the dry run in %s (an item's model differs from the one the user confirmed); "
                "render the dry run again and ask the user again" % a.out_dir)
        old = {x["dir"]: x for x in before["items"]}
        keep = {x["dir"] for x in listed if x["kind"] == "epic" or x["dir"] in refs or x["dir"] in tried}
        listed = [old[x["dir"]] if x["dir"] in keep else x for x in listed]
    else:
        if state is not None:
            os.remove(os.path.join(a.out_dir, "state.json"))   # an empty book: no ref, no stop
        warnings = [p for _, p in problems] + list(facts.get("warnings") or [])
        write(os.path.join(a.out_dir, "dry-run.md"),
              dry_run(clean, prd, prd_src, facts, items, rw, warnings, a.out_dir, a.existing_epic))
    write(os.path.join(a.out_dir, "plan.json"), normalise(clean))
    write(os.path.join(a.out_dir, "prd.json"), normalise(prd))
    for it in items:
        if it["dir"] in keep:
            continue
        d = os.path.join(a.out_dir, "items", it["dir"])
        if os.path.isdir(d):
            clear_rendered(d)
        write(os.path.join(d, "model.json"), normalise(it["model"]))
    run = {"run_model": 1, "provider": provider, "project": facts["project"], "date": date,
           "epic_ref": ref, "existing_epic": a.existing_epic is not None, "label": PROVENANCE_LABEL,
           "label_pending": bool(facts.get("label_pending")) if provider == "github" else False,
           "inputs": {"plan": os.path.abspath(os.path.join(a.out_dir, "plan.json")),
                      "prd": os.path.abspath(os.path.join(a.out_dir, "prd.json")),
                      "facts": os.path.abspath(a.facts)},
           "sources": {"plan": os.path.abspath(a.plan), "prd": os.path.abspath(prd_src)},
           "open_questions": clean["open_questions"],
           "items": listed}
    if a.epic_ref:
        run["sources"] = before.get("sources", run["sources"])
    write(run_path, normalise(run))
    print(os.path.join(a.out_dir, "dry-run.md"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
