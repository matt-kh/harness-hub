#!/usr/bin/env python3
"""Score a backlog deterministically from prioritise facts and the model's RICE judgement.

Usage: score.py --facts facts.json --judgement rice.json --out-dir DIR [--check]

facts.json      the output of prioritise-facts.sh (the backlog items, in the tracker's order)
rice.json       the judgement JSON the model wrote (references/rice-model.md, "rice_model": 1):
                reach, impact, confidence, effort and a one-line rationale per item, or the item
                in `skipped` with a reason

Writes into DIR:
  scores.md     the ranked table (every input shown, assumptions marked), the skipped items, the
                closing keywords rewritten, the warnings, and "Commands for the human": the
                Priority, Rank, label and milestone commands, printed for the human, never run
  scores.json   the normalised result: the ranked rows with their inputs and score, the skipped
                items, the source

Score: RICE = reach x impact x confidence / effort. Order: score descending; equal scores keep
the facts' order (the order the tracker returned), so a tie never reorders the backlog.

Refused (exit 1, nothing written): NaN or Infinity in either file; facts that do not fit the
prioritise-facts.sh shape, carry an error or an owned repository, or hold a ref that is not a
Jira key (PROJ-123) or GitHub #N, or a GitHub project that is not owner/repo (the refs and the
repository end up in shell commands, which are shell-quoted as well); a configured
product.prioritisation.model that is not a known model; a judgement whose shape is wrong, whose
model is not the configured one, with an unknown, repeated or missing ref (every fact item is
scored exactly once or skipped with a reason), or with a factor off its scale (impact 0.25, 0.5,
1, 2 or 3; confidence 0.5, 0.8 or 1; effort a number from 0.01 in person-weeks; reach an
integer from 0 to 10**12); a score that is not finite.
A closing keyword in a rationale, skip reason or the period is rewritten to the bare reference
(reported in scores.md); --check refuses it instead (the model writes the bare reference). In
tracker text (titles, the query, priority and milestone names, the facts' warnings) it is always
rewritten and reported, never refused. @mentions are written as code.

Config (harness config build/config.json, HARNESS_CONFIG_JSON / HARNESS_HOME):
  product.prioritisation.model   the scoring model; default rice, the only one
"""
import argparse
import json
import math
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


KNOWN_MODELS = ("rice",)
IMPACT = (0.25, 0.5, 1, 2, 3)
CONFIDENCE = (0.5, 0.8, 1)
FACTORS = ("reach", "impact", "confidence", "effort")
MAX_RATIONALE = 160
MAX_REACH = 10 ** 12
MIN_EFFORT = 0.01
REF_RE = {"jira": re.compile(r"[A-Z][A-Z0-9_]*-[0-9]+"), "github": re.compile(r"#[0-9]+")}
REPO_RE = re.compile(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+")
FOOTER = ("Drafted by an agent (prioritise) from {n} backlog item(s) of {source}; the scores are a draft "
          "for the human, not a ranking: Rank, Priority and milestones stay the human's decision.")

JUDGEMENT_SHAPE = {
    "rice_model": ("enum", [1]),
    "model": "line",
    "period": "line",
    "items": [{"ref": "line", "reach": "int", "impact": "any", "confidence": "any", "effort": "any",
               "rationale": "line", "assumed?": [("enum", list(FACTORS))]}],
    "skipped?": [{"ref": "line", "reason": "line"}],
}
# prioritise-facts.sh output: what the scorer reads is typed, the rest only allowed
FACTS_ITEM_SHAPE = {"ref": "line", "title": "text", "url?": "any", "type?": "any", "status?": "any",
                    "priority?": "any", "rank?": "any", "labels?": "any", "milestone?": "any"}
FACTS_SHAPE = {
    "items": [FACTS_ITEM_SHAPE], "errors": ["any"], "warnings?": ["str"], "provider?": "any", "project?": "any",
    "query?": "any", "repo_root?": "any", "repo_owns?": "bool", "repo_declaration?": "any", "tracker?": "any",
    "provider_source?": "any", "me?": "any", "clis?": "any", "truncated?": "any",
}


def die(msg):
    print("score: " + msg, file=sys.stderr)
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


def configured_model():
    model = cfg("product.prioritisation.model", "rice")
    if model not in KNOWN_MODELS:
        die("product.prioritisation.model is %s, not a known model (%s); fix it in harness.toml "
            "(harness doctor: product-config names the fix)" % (json.dumps(model), ", ".join(KNOWN_MODELS)))
    return model


def is_number(v):
    """A finite JSON number (never a boolean; an integer too large for a float is no number)."""
    if isinstance(v, bool):
        return False
    if isinstance(v, int):
        return abs(v) <= 10 ** 15
    return isinstance(v, float) and math.isfinite(v)


def check_facts(facts):
    """Problems with the facts: the shape, then refs and the repository the commands name."""
    problems = shape_errors(facts, FACTS_SHAPE, "facts")
    if problems or facts.get("errors") or facts.get("repo_owns"):
        return problems
    provider = facts.get("provider")
    if provider not in REF_RE:
        return ["facts.provider: %s is neither jira nor github; re-run prioritise-facts.sh" % json.dumps(provider)]
    for n, it in enumerate(facts["items"]):
        if not REF_RE[provider].fullmatch(it["ref"]):
            problems.append("facts.items[%d].ref: %s is not a %s ref (%s); re-run prioritise-facts.sh, never edit the facts"
                            % (n, json.dumps(it["ref"]), provider, "PROJ-123" if provider == "jira" else "#12"))
    if provider == "github":
        repo = facts.get("project")
        if not isinstance(repo, str) or not REPO_RE.fullmatch(repo) or any(x in (".", "..") for x in repo.split("/")):
            problems.append("facts.project: %s is not owner/repo; re-run prioritise-facts.sh" % json.dumps(repo))
    return problems


def fmt(v):
    """A factor as written: 2, 0.5, 0.25 (never 2.0)."""
    return ("%d" % v) if float(v).is_integer() else ("%g" % v)


def check_judgement(facts, j, model):
    """Every problem with the judgement; [] when it can be scored."""
    problems = shape_errors(j, JUDGEMENT_SHAPE, "judgement")
    if problems:
        return problems
    if j["model"] != model:
        problems.append("judgement.model: %s is not the configured product.prioritisation.model %s; score with %s "
                        "(references/rice-model.md)" % (json.dumps(j["model"]), json.dumps(model), model))
    for n, it in enumerate(j["items"]):
        where = "judgement.items[%d] (%s)" % (n, it["ref"])
        if it["reach"] < 0:
            problems.append("%s.reach: %d is negative; reach counts people or events per period (0 or more)"
                            % (where, it["reach"]))
        elif it["reach"] > MAX_REACH:
            problems.append("%s.reach: more than %d; count people or events per period, not a product of them"
                            % (where, MAX_REACH))
        if not is_number(it["impact"]) or not any(it["impact"] == v for v in IMPACT):
            problems.append("%s.impact: %s is not on the scale %s (3 massive, 2 high, 1 medium, 0.5 low, 0.25 minimal)"
                            % (where, json.dumps(it["impact"]), ", ".join(fmt(v) for v in IMPACT)))
        if not is_number(it["confidence"]) or not any(it["confidence"] == v for v in CONFIDENCE):
            problems.append("%s.confidence: %s is not on the scale %s (1 high, 0.8 medium, 0.5 low; below 0.5 is a "
                            "guess: skip the item with a reason instead)"
                            % (where, json.dumps(it["confidence"]), ", ".join(fmt(v) for v in CONFIDENCE)))
        if not is_number(it["effort"]) or it["effort"] <= 0:
            problems.append("%s.effort: %s is not a number greater than 0 (person-weeks, e.g. 0.5 or 3)"
                            % (where, json.dumps(it["effort"])))
        elif it["effort"] < MIN_EFFORT:
            problems.append("%s.effort: %s is below %s person-weeks; round small work up to %s"
                            % (where, json.dumps(it["effort"]), MIN_EFFORT, MIN_EFFORT))
        if len(it["rationale"].strip()) > MAX_RATIONALE:
            problems.append("%s.rationale: %d characters; write one line of at most %d"
                            % (where, len(it["rationale"].strip()), MAX_RATIONALE))
        if len(set(it.get("assumed") or [])) != len(it.get("assumed") or []):
            problems.append("%s.assumed: a factor is listed twice" % where)
    known = [i.get("ref") for i in facts.get("items") or []]
    seen = {}
    for where, entries in (("items", j["items"]), ("skipped", j.get("skipped") or [])):
        for n, e in enumerate(entries):
            ref = e["ref"]
            if ref not in known:
                problems.append("judgement.%s[%d].ref: %s is not a backlog item in the facts; use a ref from facts.items"
                                % (where, n, ref))
            elif ref in seen:
                problems.append("judgement.%s[%d].ref: %s is listed twice (also in %s); score it once or skip it"
                                % (where, n, ref, seen[ref]))
            else:
                seen[ref] = where
    missing = [r for r in known if r not in seen]
    if missing:
        problems.append("judgement: %s neither scored nor skipped; score each, or skip it with a reason "
                        "(nothing is dropped silently)" % ", ".join(missing))
    return problems


def rice(it):
    return it["reach"] * it["impact"] * it["confidence"] / it["effort"]


def cell(text):
    """One Markdown table cell: one line, pipes escaped."""
    return " ".join(str(text).split()).replace("|", "\\|")


def ranked_rows(facts, j, rw):
    order = {i["ref"]: n for n, i in enumerate(facts.get("items") or [])}
    by_ref = {i["ref"]: i for i in facts.get("items") or []}
    scored = []
    for n, it in enumerate(j["items"]):
        f = by_ref[it["ref"]]
        scored.append({
            "ref": it["ref"], "title": rw("facts %s title" % it["ref"], " ".join(str(f.get("title") or "").split())),
            "url": f.get("url"), "status": f.get("status"),
            "priority": rw("facts %s priority" % it["ref"], str(f["priority"])) if f.get("priority") else None,
            "milestone": rw("facts %s milestone" % it["ref"], str(f["milestone"])) if f.get("milestone") else None,
            "reach": it["reach"], "impact": it["impact"], "confidence": it["confidence"], "effort": it["effort"],
            "assumed": [x for x in FACTORS if x in (it.get("assumed") or [])],
            "rationale": rw("items[%d].rationale" % n, it["rationale"].strip()),
            "score": round(rice(it), 6), "_order": order[it["ref"]]})
    # score descending; a tie keeps the tracker's order (stable, deterministic)
    scored.sort(key=lambda r: (-r["score"], r["_order"]))
    for n, r in enumerate(scored, 1):
        r["rank"] = n
        del r["_order"]
    return scored


def source_text(facts, rw):
    """Where the backlog came from, one line; tracker text is rewritten (never refused), backticks dropped."""
    q = facts.get("query") if isinstance(facts.get("query"), dict) else {}
    if facts.get("provider") == "jira":
        text = "Jira (`%s`)" % rw("facts query", " ".join(str(q.get("jql") or "?").replace("`", "").split()))
        return text
    sel = []
    if q.get("milestone"):
        sel.append("milestone %s" % q["milestone"])
    sel += ["label %s" % x for x in q.get("labels") or []]
    text = "%s open issues%s" % (facts.get("project") or "?", (" (" + ", ".join(sel) + ")") if sel else "")
    return rw("facts query", " ".join(text.replace("`", "").split()))


def commands(facts, rows):
    """The human's commands, every value shell-quoted (refs and the repository are checked first)."""
    q = shlex.quote
    lines = ["```sh"]
    if facts.get("provider") == "jira":
        lines.append("# Priority: pick each name yourself; the score does not decide it")
        lines += ["jira set %s priority %s" % (q(r["ref"]), q('{"name":"<Priority>"}')) for r in rows]
        if rows:
            lines += ["# Rank: the jira CLI has no rank verb; drag the board backlog into the order above,",
                      "# then compare (a read):",
                      "jira search %s %d" % (q("key in (%s) ORDER BY Rank ASC" % ", ".join(r["ref"] for r in rows)), len(rows))]
    else:
        repo = q(facts["project"])
        lines.append("# Priority labels: pick or create the label yourself; the score does not decide it")
        lines += ["gh issue edit %s -R %s --add-label %s" % (q(r["ref"].lstrip("#")), repo, q("<priority label>")) for r in rows]
        lines.append("# Milestones are a release decision")
        lines += ["gh issue edit %s -R %s --milestone %s" % (q(r["ref"].lstrip("#")), repo, q("<milestone>")) for r in rows]
    lines.append("```")
    return lines


def skipped_entries(j, rw):
    return [(s["ref"], rw("skipped[%d].reason" % n, s["reason"].strip())) for n, s in enumerate(j.get("skipped") or [])]


def marked(row, factor, text):
    """TEXT with a * when the model marked FACTOR as an assumption."""
    return text + "*" if factor in row["assumed"] else text


def render(facts, j, rows, skipped, period, rw):
    jira = facts.get("provider") == "jira"
    now = "Priority now" if jira else "Milestone now"
    source = source_text(facts, rw)
    warnings = [rw("facts warnings[%d]" % n, w) for n, w in enumerate(facts.get("warnings") or [])]
    lines = ["# Backlog scores (%s)" % j["model"].upper(), "",
             "Source: %s. Reach per %s; effort in person-weeks; RICE = reach x impact x confidence / effort." % (
                 source, period),
             "%d item(s) in the facts, %d scored, %d skipped. Equal scores keep the tracker's order." % (
                 len(facts.get("items") or []), len(rows), len(skipped)), "",
             "| # | Item | Title | Reach | Impact | Confidence | Effort | RICE | %s | Rationale |" % now,
             "|---|---|---|---|---|---|---|---|---|---|"]
    for r in rows:
        ref = "[%s](%s)" % (r["ref"], r["url"]) if r.get("url") else r["ref"]
        lines.append("| %d | %s | %s | %s | %s | %s | %s | %.2f | %s | %s |" % (
            r["rank"], ref, cell(r["title"]), marked(r, "reach", "%d" % r["reach"]), marked(r, "impact", fmt(r["impact"])),
            marked(r, "confidence", "%d%%" % round(r["confidence"] * 100)), marked(r, "effort", fmt(r["effort"])), r["score"],
            cell((r["priority"] if jira else r["milestone"]) or "-"), cell(r["rationale"])))
    if not rows:
        lines.append("| - | - | _nothing scored_ | | | | | | | |")
    lines.append("")
    if any(r["assumed"] for r in rows):
        lines += ["\\* an assumption: no source for this input. Change it in the judgement and score again to re-rank.", ""]
    if skipped:
        lines += ["## Skipped", ""] + ["- %s: %s" % s for s in skipped] + [""]
    # the rewrite list quotes the keywords it removed: it is the one part not checked for them
    plain = list(lines)
    if rw.done:
        lines += ["## Closing keywords rewritten to mentions", ""]
        lines += ["- %s: `%s` -> `%s`" % (w, old, new) for w, old, new in rw.done]
        lines.append("")
    tail = []
    if warnings:
        tail += ["## Warnings from the facts", ""] + ["- " + cell(w) for w in warnings] + [""]
    tail += ["## Commands for the human", "",
              "Rank, Priority, labels and milestones are your decisions (rule 77-product). The agent prints these and "
              "never runs them on its own initiative.", ""]
    tail += commands(facts, rows)
    tail += ["", "---", "", FOOTER.format(n=len(facts.get("items") or []), source=source), ""]
    return "\n".join(lines + tail), "\n".join(plain + tail)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Score a backlog from prioritise facts and a RICE judgement.")
    ap.add_argument("--facts", required=True)
    ap.add_argument("--judgement", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args(argv)
    facts = load(a.facts, "facts")
    j = load(a.judgement, "judgement")
    if not isinstance(facts, dict):
        die("the facts are not a prioritise-facts.sh object; re-run prioritise-facts.sh")
    model = configured_model()
    problems = check_facts(facts)
    for p in problems:
        print("score: " + p, file=sys.stderr)
    if problems:
        sys.exit(1)
    if facts.get("repo_owns"):
        die("the repository owns product/skills/prioritise (facts.repo_owns): the skill yields; use the repository's own workflow")
    if facts.get("errors"):
        first = facts["errors"][0]
        die("the facts carry an error (%s): %s" % (first.get("code"), first.get("message")))
    problems = check_judgement(facts, j, model)
    for p in problems:
        print("score: " + p, file=sys.stderr)
    if problems:
        sys.exit(1)
    rw = Rewriter()
    period = rw("period", j["period"].strip())
    rows = ranked_rows(facts, j, rw)
    bad = [r["ref"] for r in rows if not math.isfinite(r["score"])]
    if bad:
        die("the score of %s is not a finite number; check its inputs" % ", ".join(bad))
    skipped = skipped_entries(j, rw)
    md, checked = render(facts, j, rows, skipped, period, rw)
    left = CLOSING_RE.search(checked)
    if left:
        die("a closing keyword survived the rewrite (%s); report this as a scorer bug" % left.group(0))
    model_done = [d for d in rw.done if not d[0].startswith("facts ")]
    if model_done and a.check:
        for w, old, new in model_done:
            print("score: %s: closing keyword %r; write the bare %s" % (w, old, new), file=sys.stderr)
        sys.exit(1)
    for w, old, new in rw.done:
        print("score: rewritten: %s: closing keyword %r -> %s" % (w, old, new), file=sys.stderr)
    result = {"rice_model": 1, "model": j["model"], "period": period,
              "source": {"provider": facts.get("provider"), "project": facts.get("project"), "query": facts.get("query")},
              "ranked": [dict(r, score=round(r["score"], 2)) for r in rows],
              "skipped": [{"ref": ref, "reason": reason} for ref, reason in skipped]}
    os.makedirs(a.out_dir, exist_ok=True)
    with open(os.path.join(a.out_dir, "scores.md"), "w") as fh:
        fh.write(md)
    with open(os.path.join(a.out_dir, "scores.json"), "w") as fh:
        json.dump(result, fh, indent=1, sort_keys=True, allow_nan=False)
        fh.write("\n")
    print(os.path.join(a.out_dir, "scores.md"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
