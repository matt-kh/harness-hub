#!/usr/bin/env python3
"""Render a skill route deterministically from route facts and the model's route JSON.

Usage: render-route.py --facts facts.json --route route.json --out-dir DIR [--check]
(DIR must be under the system temp directory; anything else exits 2 and writes nothing)

facts.json   the output of route-facts.sh ("route_facts": 1): the hub skills and agents with their
             bundles and activity, the repository's skills and collisions, the provider's other
             skills, the strategy bundle
route.json   the route the model wrote (references/route-model.md, "route_model": 1): the goal,
             its clarity, the chain of skills, the gaps, at most three questions and whether to
             map a strategy first

Writes into DIR:
  route.md     the goal and its clarity, the chain as a table (step, skill, why, input, output),
               Gaps, Questions, Strategy and Notes (collision effects, unverified session skills,
               unknown bundle activity, the facts' warnings, closing keywords rewritten)
  route.json   the normalised route: every step resolved against the facts (id, bundle, source,
               effective input), the gaps, questions, strategy and notes

Refused (exit 1, every line prefixed `route:`, nothing written): a route_model other than 1; a
route whose shape is wrong; a skill the facts do not know (hub, repo, provider); a hub skill
whose bundle is not enabled; source session for a name the facts know; the same skill twice
without a repeat_reason; a hub skill the repository owns or replaces (project wins); facts
whose repository owns skill-router/skills/route-task (the skill yields); with --check, a closing
keyword in the model's text; a vague or unknown path without a strategy recommendation; facts
that are not route_facts 1, carry an error, or hold NaN or Infinity (either file).
A closing keyword in the model's text is rewritten to the bare reference without --check and
reported; in facts text (collision effects, warnings) it is always rewritten, never refused.
@mentions are written as code. The renderer reads two files and writes two; it runs no command.
"""
import argparse
import json
import os
import re
import sys
import tempfile
from typing import Any, Dict, List, Optional, Tuple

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


SOURCES = ("hub", "repo", "provider", "session")
CLARITY = ("known", "vague", "unknown")
CONFIDENCE = ("high", "medium", "low")
MAX_QUESTIONS = 3
# a skill as cited in the chain: a catalog id (bundle/skills/name) or a bare name
SKILL_RE = re.compile(r"[A-Za-z0-9:_.-]+(?:/[A-Za-z0-9:_.-]+)*")
SESSION_RE = re.compile(r"[A-Za-z0-9:_.-]+")
NAME_RE = re.compile(r"[A-Za-z0-9:_.-]+")
FOOTER = ("A route is a recommendation drafted by an agent (route-task): the first skill runs only "
          "after your yes, and each skill keeps its own gates.")

ROUTE_SHAPE = {
    "route_model": ("enum", [1]),
    "goal": "line",
    "clarity": {"start": ("enum", list(CLARITY)), "end": ("enum", list(CLARITY)), "path": ("enum", list(CLARITY))},
    "chain": [{"skill": "line", "source?": ("enum", list(SOURCES)), "why": "line", "input?": "line",
               "hands_off": "line", "confidence": ("enum", list(CONFIDENCE)), "repeat_reason?": "line"}],
    "gaps?": [{"what": "line", "suggestion?": "line"}],
    "questions?": ["line"],
    "strategy?": {"recommend": "bool", "why?": "line"},
}
# route-facts.sh output: what the renderer reads is typed, the rest only allowed
HUB_ITEM_SHAPE = {"id": "line", "name": "line", "bundle": "line", "domain?": "any", "function?": "any",
                  "posture?": "any", "summary?": "any", "active": "any", "repo_owned?": "bool"}
FACTS_SHAPE = {
    "route_facts": ("enum", [1]),
    "harness?": "any",
    "repo_owns": "bool",
    "active_bundles": "any",
    "strategy": {"enabled": "bool", "bundle": "line", "skill": "line"},
    "skills": "any",
    "agents": "any",
    "repo": {"root?": "any", "declared?": "any", "owns?": "any", "skills_dir?": "any",
             "skills": [{"name": "line", "description?": "any"}],
             "collisions": [{"kind": "line", "name": "line", "hub": "any", "repo": "any", "effect": "text"}]},
    "other_skills": [{"name": "line", "description?": "any", "source?": "any"}],
    "other_truncated?": "any",
    "lessons?": "any",
    "errors": ["any"],
    "warnings?": ["str"],
}


def die(msg):
    print("route: " + msg, file=sys.stderr)
    sys.exit(1)


def _no_constant(name):
    raise ValueError("%s is not a JSON number; write a finite number" % name)


def load(path, what):
    try:
        with open(path) as fh:
            return json.load(fh, parse_constant=_no_constant)
    except OSError as exc:
        die("cannot read the %s %s: %s" % (what, path, exc.strerror))
    except ValueError as exc:
        die("the %s %s is not JSON: %s" % (what, path, exc))
    return None


def refuse(problems: List[str]) -> None:
    """Print every problem and exit 1 when there is one."""
    for p in problems:
        print("route: " + p, file=sys.stderr)
    if problems:
        sys.exit(1)


def check_facts(facts: Any, path: str) -> List[str]:
    """Problems with the facts file (refusal 11), before anything is resolved against it."""
    hint = "; re-run route-facts.sh, never edit the facts"
    if not isinstance(facts, dict):
        return ["the facts %s are not a route-facts.sh object%s" % (path, hint)]
    if "route_facts" not in facts or facts["route_facts"] != 1 or isinstance(facts["route_facts"], bool):
        return ["the facts %s: route_facts %s is not one of 1%s"
                % (path, json.dumps(facts.get("route_facts")), hint)]
    problems = ["the facts %s: %s%s" % (path, p, hint) for p in shape_errors(facts, FACTS_SHAPE, "facts")]
    if problems:
        return problems
    for key in ("skills", "agents"):
        if facts[key] is None:
            if not facts["errors"]:
                problems.append("the facts %s: facts.%s is null without an error%s" % (path, key, hint))
            continue
        problems += ["the facts %s: %s%s" % (path, p, hint)
                     for p in shape_errors(facts[key], [HUB_ITEM_SHAPE], "facts." + key)]
        for n, it in enumerate(facts[key] if isinstance(facts[key], list) else []):
            if isinstance(it, dict) and it.get("active") not in (True, False, None):
                problems.append("the facts %s: facts.%s[%d].active is neither true, false nor null%s"
                                % (path, key, n, hint))
    ab = facts["active_bundles"]
    if ab is not None and not (isinstance(ab, list) and all(isinstance(b, str) for b in ab)):
        problems.append("the facts %s: facts.active_bundles is neither a list of names nor null%s" % (path, hint))
    for key in ("bundle", "skill"):
        if not NAME_RE.fullmatch(facts["strategy"][key]):
            problems.append("the facts %s: facts.strategy.%s is not a name%s" % (path, key, hint))
    return problems


def check_route_shape(route: Any) -> List[str]:
    """Problems with the route's shape (refusals 1 and 2)."""
    if not isinstance(route, dict):
        return ["route: expected an object, got %s (references/route-model.md)" % _shape_kind(route)]
    if "route_model" not in route or shape_errors(route["route_model"], ("enum", [1]), "route.route_model"):
        got = json.dumps(route.get("route_model")) if "route_model" in route else "missing"
        return ["route.route_model: %s is not one of 1; write route_model 1 (references/route-model.md)" % got]
    problems = shape_errors(route, ROUTE_SHAPE, "route")
    if problems:
        return problems
    for n, step in enumerate(route["chain"]):
        pattern = SESSION_RE if step.get("source") == "session" else SKILL_RE
        if not pattern.fullmatch(step["skill"]):
            problems.append("route.chain[%d].skill: %s is not a skill name (%s); write the bare name without a slash command"
                            % (n, json.dumps(step["skill"]), "letters, digits and :_.-" if pattern is SESSION_RE
                               else "a name or a catalog id bundle/skills/name"))
    questions = route.get("questions") or []
    if len(questions) > MAX_QUESTIONS:
        problems.append("route.questions: %d questions; ask at most %d" % (len(questions), MAX_QUESTIONS))
    strategy = route.get("strategy") or {}
    if strategy.get("recommend") and "why" not in strategy:
        problems.append("route.strategy: why is missing; say in one line why a strategy comes first")
    if not route["chain"] and not route.get("gaps") and not strategy.get("recommend"):
        problems.append("route.chain: empty, with no gaps and no strategy recommendation; name a skill, list a gap "
                        "or recommend /map-strategy")
    return problems


class Facts:
    """The lookups the resolver needs, built once from checked facts."""

    def __init__(self, facts: Dict[str, Any]):
        self.raw = facts
        self.hub: List[Tuple[str, Dict[str, Any]]] = [("skill", s) for s in facts["skills"]] + [
            ("agent", a) for a in facts["agents"]]
        self.repo = [s["name"] for s in facts["repo"]["skills"]]
        self.provider = [s["name"] for s in facts["other_skills"]]

    def hub_matches(self, skill: str) -> List[Tuple[str, Dict[str, Any]]]:
        by_id = [(k, e) for k, e in self.hub if e["id"] == skill]
        return by_id or [(k, e) for k, e in self.hub if e["name"] == skill]

    def known_as(self, skill: str) -> List[str]:
        """Where the facts know a name from: hub, repo, provider (for source session)."""
        out = []
        if self.hub_matches(skill):
            out.append("hub")
        if skill in self.repo:
            out.append("repo")
        if skill in self.provider:
            out.append("provider")
        return out


def project_wins(effect: str) -> bool:
    return "project wins" in effect


def collisions_for(facts: Dict[str, Any], kind: str, entry: Dict[str, Any]) -> List[Dict[str, Any]]:
    return [c for c in facts["repo"]["collisions"]
            if c.get("hub") == entry["id"] or (c["kind"] == kind and c["name"] == entry["name"])]


def resolve(route: Dict[str, Any], f: Facts) -> Tuple[List[Dict[str, Any]], List[str]]:
    """Resolve every step against the facts; the problems are refusals 3 to 7."""
    steps: List[Dict[str, Any]] = []
    problems: List[str] = []
    seen: Dict[Tuple[str, str], int] = {}
    for n, step in enumerate(route["chain"]):
        where = "route.chain[%d] (%s)" % (n, step["skill"])
        source = step.get("source", "hub")
        skill = step["skill"]
        r: Dict[str, Any] = {"step": n + 1, "skill": skill, "source": source, "kind": "skill", "id": None,
                             "bundle": None, "active": None}
        if source == "hub":
            matches = f.hub_matches(skill)
            if not matches:
                problems.append("%s: %s is not a hub skill or agent in the facts; cite one from facts.skills or "
                                "facts.agents, or cite it with source session only if this session lists it"
                                % (where, skill))
            elif len(matches) > 1:
                problems.append("%s: %s names %d hub entries (%s); cite the catalog id" % (
                    where, skill, len(matches), ", ".join(e["id"] for _, e in matches)))
            else:
                kind, e = matches[0]
                r.update(skill=e["name"], kind=kind, id=e["id"], bundle=e["bundle"], active=e["active"])
                if e["active"] is False:
                    problems.append("%s: the %s bundle is not enabled, so %s is not installed; enable the %s bundle "
                                    "(harness.toml, then harness apply) or move the step to gaps naming the bundle"
                                    % (where, e["bundle"], e["name"], e["bundle"]))
                owned = bool(e.get("repo_owned"))
                replaced = [c for c in collisions_for(f.raw, kind, e) if project_wins(c["effect"])]
                if owned or replaced:
                    problems.append("%s: %s; route to the repository's own skill (source repo) or list a gap"
                                    % (where, "the repository owns %s (it yields)" % e["id"] if owned
                                       else "the repository's %s replaces the hub's %s (project wins)"
                                       % (replaced[0]["repo"], e["id"])))
        elif source == "repo" and skill not in f.repo:
            problems.append("%s: %s is not a skill of the repository (facts.repo.skills); cite one from there, or "
                            "cite it with source session only if this session lists it" % (where, skill))
        elif source == "provider" and skill not in f.provider:
            problems.append("%s: %s is not in the provider skills directory (facts.other_skills); cite one from "
                            "there, or cite it with source session only if this session lists it" % (where, skill))
        elif source == "session":
            known = f.known_as(skill)
            if known:
                problems.append("%s: the facts know %s (%s); drop source session and cite it with source %s"
                                % (where, skill, ", ".join(known), known[0]))
        key = (source, r["id"] or r["skill"])
        if key in seen and "repeat_reason" not in step:
            problems.append("route.chain[%d] and route.chain[%d]: steps %d and %d are both %s; give the later step a "
                            "repeat_reason or drop it" % (seen[key], n, seen[key] + 1, n + 1, r["skill"]))
        seen.setdefault(key, n)
        steps.append(r)
    return steps, problems


def cell(text: str) -> str:
    """One Markdown table cell: one line, backslashes and pipes escaped (so `\\|` cannot end the cell)."""
    return " ".join(str(text).split()).replace("\\", "\\\\").replace("|", "\\|")


def skill_label(r: Dict[str, Any]) -> str:
    if r["kind"] == "agent":
        return "`%s` agent (hub, %s)" % (r["skill"], r["bundle"])
    if r["source"] == "hub":
        return "`/%s` (hub, %s)" % (r["skill"], r["bundle"])
    if r["source"] == "session":
        return "`/%s` (session, unverified)" % r["skill"]
    return "`/%s` (%s)" % (r["skill"], r["source"])


def strategy_sentence(facts: Dict[str, Any]) -> str:
    s = facts["strategy"]
    if s["enabled"]:
        return "run `/%s` first and route again from its result." % s["skill"]
    if facts["active_bundles"] is None:
        return ("`/%s` ships in the `%s` bundle; whether it is enabled is unknown (no rendered config): "
                "enable the `%s` bundle if `/%s` is missing." % (s["skill"], s["bundle"], s["bundle"], s["skill"]))
    return ("`/%s` ships in the `%s` bundle, which is not enabled: enable the `%s` bundle to map the strategy "
            "first, or agree the path with the user before the first step." % (s["skill"], s["bundle"], s["bundle"],))


def build(route: Dict[str, Any], facts: Dict[str, Any], steps: List[Dict[str, Any]], rw: Any) -> Dict[str, Any]:
    """The normalised route: model text rewritten, inputs filled, notes gathered."""
    goal = rw("goal", route["goal"].strip())
    prev = "the goal"
    for n, (step, r) in enumerate(zip(route["chain"], steps)):
        r["why"] = rw("chain[%d].why" % n, step["why"].strip())
        r["hands_off"] = rw("chain[%d].hands_off" % n, step["hands_off"].strip())
        r["confidence"] = step["confidence"]
        if "input" in step:
            r["input"] = rw("chain[%d].input" % n, step["input"].strip())
            r["input_from"] = "route"
        else:
            r["input"] = prev
            r["input_from"] = "goal" if n == 0 else "previous step"
        if "repeat_reason" in step:
            r["repeat_reason"] = rw("chain[%d].repeat_reason" % n, step["repeat_reason"].strip())
        prev = r["hands_off"]
    gaps = []
    for n, g in enumerate(route.get("gaps") or []):
        gap = {"what": rw("gaps[%d].what" % n, g["what"].strip())}
        if "suggestion" in g:
            gap["suggestion"] = rw("gaps[%d].suggestion" % n, g["suggestion"].strip())
        gaps.append(gap)
    questions = [rw("questions[%d]" % n, q.strip()) for n, q in enumerate(route.get("questions") or [])]
    strategy = route.get("strategy") or {"recommend": False}
    out_strategy = {"recommend": strategy["recommend"], "enabled": facts["strategy"]["enabled"],
                    "bundle": facts["strategy"]["bundle"], "skill": facts["strategy"]["skill"]}
    if "why" in strategy:
        out_strategy["why"] = rw("strategy.why", strategy["why"].strip())
    return {"route_model": 1, "goal": goal, "clarity": dict(route["clarity"]),
            "chain": steps, "gaps": gaps, "questions": questions, "strategy": out_strategy,
            "notes": notes(facts, steps, rw)}


def notes(facts: Dict[str, Any], steps: List[Dict[str, Any]], rw: Any) -> List[str]:
    out = []
    unknown = sorted({r["bundle"] for r in steps if r["source"] == "hub" and r["id"] and r.get("active") is None})
    for b in unknown:
        names = ", ".join("`%s`" % r["skill"] for r in steps if r["bundle"] == b and r["source"] == "hub")
        out.append("Whether the `%s` bundle is enabled is unknown (no rendered config): %s may not be installed; "
                   "run `harness apply` to render the config, then route again." % (b, names))
    for name in sorted({r["skill"] for r in steps if r["source"] == "session"}):
        out.append("`/%s` is a session skill, unverified: not in the hub catalog, the repository or the provider "
                   "skills directory; check that this session lists it before the step runs." % name)
    ids = {r["id"] for r in steps if r["id"]}
    for n, c in enumerate(facts["repo"]["collisions"]):
        if (c.get("hub") in ids or any(c["name"] == r["skill"] for r in steps if r["source"] == "hub")) \
                and not project_wins(c["effect"]):
            out.append("`%s` collides with the repository's %s: %s." % (
                c["name"], cell(str(c.get("repo") or "?")), rw("facts repo.collisions[%d].effect" % n,
                                                              cell(c["effect"]).rstrip("."))))
    if facts.get("other_truncated"):
        out.append("The provider skills list was cut (route-facts.sh --max-other); a skill may be missing from it.")
    for n, w in enumerate(facts.get("warnings") or []):
        out.append("From the facts: %s" % rw("facts warnings[%d]" % n, cell(w)))
    return out


def render(result: Dict[str, Any], facts: Dict[str, Any], rw: Any) -> Tuple[str, str]:
    c = result["clarity"]
    lines = ["# Route: %s" % cell(result["goal"]), "",
             "Clarity: start %s, end %s, path %s." % (c["start"], c["end"], c["path"]), ""]
    if result["chain"]:
        lines += ["| step | skill | why | input | output |", "|---|---|---|---|---|"]
        for r in result["chain"]:
            label = skill_label(r)
            if "repeat_reason" in r:
                label += " again: %s" % r["repeat_reason"]
            why = r["why"] if r["confidence"] == "high" else "%s (%s confidence)" % (r["why"], r["confidence"])
            lines.append("| %d | %s | %s | %s | %s |" % (r["step"], cell(label), cell(why), cell(r["input"]),
                                                          cell(r["hands_off"])))
    else:
        lines.append("No skill fits yet: see the gaps and the strategy below.")
    lines.append("")
    if result["gaps"]:
        lines += ["## Gaps", ""]
        lines += ["- %s%s" % (cell(g["what"]), (" Suggestion: " + cell(g["suggestion"])) if "suggestion" in g else "")
                  for g in result["gaps"]]
        lines.append("")
    if result["questions"]:
        lines += ["## Questions", ""] + ["%d. %s" % (n, cell(q)) for n, q in enumerate(result["questions"], 1)] + [""]
    s = result["strategy"]
    if s["recommend"]:
        lines += ["## Strategy", "", "%s Recommended: %s" % (cell(s["why"]).rstrip(".") + ".", strategy_sentence(facts)),
                  ""]
    note_lines = ["- " + n for n in result["notes"]]
    # the rewrite list quotes the keywords it removed: it is the one part not checked for them
    plain = lines + (["## Notes", ""] + note_lines + [""] if note_lines else [])
    rewrites = ["- Closing keyword rewritten in %s: `%s` -> `%s`." % (w, old, new) for w, old, new in rw.done]
    if note_lines or rewrites:
        lines += ["## Notes", ""] + note_lines + rewrites + [""]
    tail = ["---", "", FOOTER, ""]
    return "\n".join(lines + tail), "\n".join(plain + tail)


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Render a skill route from route facts and the model's route JSON.")
    ap.add_argument("--facts", required=True)
    ap.add_argument("--route", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--check", action="store_true",
                    help="refuse a closing keyword in the route's text instead of rewriting it")
    a = ap.parse_args(argv)
    tmp_root = os.path.realpath(tempfile.gettempdir())
    out_real = os.path.realpath(a.out_dir)
    if os.path.commonpath([tmp_root, out_real]) != tmp_root or out_real == tmp_root:
        print("route: --out-dir %s is not under the system temp directory %s; pass a scratch directory "
              "(SCRATCH=$(mktemp -d), then --out-dir \"$SCRATCH/out\")" % (a.out_dir, tmp_root), file=sys.stderr)
        return 2
    facts = load(a.facts, "facts")
    route = load(a.route, "route")
    refuse(check_facts(facts, a.facts))
    if facts["repo_owns"]:
        die("the repository owns skill-router/skills/route-task (facts.repo_owns): the skill yields; use the "
            "repository's own instructions for choosing skills")
    if facts["errors"]:
        first = facts["errors"][0]
        first = first if isinstance(first, dict) else {}
        die("the facts %s carry an error (%s, %s): %s; fix it and re-run route-facts.sh" % (
            a.facts, first.get("source"), first.get("code"), first.get("message")))
    refuse(check_route_shape(route))
    f = Facts(facts)
    steps, problems = resolve(route, f)
    if route["clarity"]["path"] in ("vague", "unknown") and not (route.get("strategy") or {}).get("recommend"):
        problems.append("route.strategy.recommend: clarity.path is %s; recommend /%s (strategy.recommend true with a "
                        "why)" % (route["clarity"]["path"], facts["strategy"]["skill"]))
    refuse(problems)
    rw = Rewriter()
    result = build(route, facts, steps, rw)
    md, checked = render(result, facts, rw)
    left = CLOSING_RE.search(checked)
    if left:
        die("a closing keyword survived the rewrite (%s); report this as a renderer bug" % left.group(0))
    model_done = [d for d in rw.done if not d[0].startswith("facts ")]
    if model_done and a.check:
        for w, old, new in model_done:
            print("route: %s: closing keyword %r; write the bare %s" % (w, old, new), file=sys.stderr)
        sys.exit(1)
    for w, old, new in rw.done:
        print("route: rewritten: %s: closing keyword %r -> %s" % (w, old, new), file=sys.stderr)
    os.makedirs(a.out_dir, exist_ok=True)
    with open(os.path.join(a.out_dir, "route.md"), "w") as fh:
        fh.write(md)
    with open(os.path.join(a.out_dir, "route.json"), "w") as fh:
        json.dump(result, fh, indent=1, sort_keys=True, allow_nan=False)
        fh.write("\n")
    print(os.path.join(a.out_dir, "route.md"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
