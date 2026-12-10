#!/usr/bin/env python3
"""Render release notes (or a status update) deterministically from release facts and a model.

Usage: render-release-notes.py --facts facts.json --model notes.json --out-dir DIR
                               [--check] [--status-update]

facts.json  the output of release-facts.sh (merged MRs/PRs with labels and linked issues)
notes.json  the judgement JSON the model wrote (references/notes-model.md): a title, the range,
            one-line user-facing summaries per fact item, highlights, items left out on purpose
            and, for --status-update, the in-progress and blocked lines

Writes into DIR:
  notes.md     the release notes (Markdown): highlights, then one section per
               product.release_notes.categories entry in config order, then "Other changes"
  preview.md   counts per section, the items left out with their reasons, every closing keyword
               rewritten, the commands that are the human's (release, tag), then notes.md

Placement is deterministic: an item goes under the first category (config order) whose label is
on the MR/PR, on a linked issue, or is a linked Jira issue's type (compared case-insensitively); else under the model's
`category` when that names a configured label; else under "Other changes". Nothing is dropped:
every fact item is either in `items` or in `omitted` with a reason.

Closing keywords (the gitlab guard's set: close/closes/closed/closing, fix/fixes/fixed/fixing,
resolve/resolves/resolved/resolving, implement/implements/implemented/implementing, any case,
an optional colon and "issue(s)" word) + #N, project#N, group/project#N, an issue, MR/PR or work
item URL, or a Jira key in model text are rewritten to the bare reference (repeated until
stable), so the notes only ever mention. @mentions are written as code (`@login`). --check fails instead (the model writes the bare
reference), and also on: a model that does not fit the shape, a range that differs from the
facts, an unknown or repeated ref, a fact item neither listed nor omitted, facts with errors.
--status-update renders Shipped / In progress / Blocked (facts from release-facts.sh
--status-update; the model's `status` is then required).

Config (harness config build/config.json, HARNESS_CONFIG_JSON / HARNESS_HOME):
  product.release_notes.categories   ordered [{label, heading}]; default enhancement -> Added,
                                     bug -> Fixed, documentation -> Documentation
"""
import argparse
import json
import os
import re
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

DEFAULT_CATEGORIES = [{"label": "enhancement", "heading": "Added"}, {"label": "bug", "heading": "Fixed"},
                      {"label": "documentation", "heading": "Documentation"}]
OTHER = "Other changes"
FOOTER = ("Drafted by an agent (write-release-notes) from {n} merged {kind} in {repo}, {since} to {until}; "
          "a draft for review, not a published release.")

ENTRY = {"ref": "line", "summary": "line"}
MODEL_SHAPE = {
    "title": "line",
    "range": {"since": "line", "until": "line"},
    "highlights": ["line"],
    "items": [{"ref": "line", "summary": "line", "category?": "line"}],
    "omitted?": [{"ref": "line", "reason": "line"}],
    "status?": {"in_progress": [ENTRY], "blocked": [ENTRY]},
}
CATEGORIES_SHAPE = [{"label": "str", "heading": "line"}]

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
    print("render-release-notes: " + msg, file=sys.stderr)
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


def categories():
    cats = cfg("product.release_notes.categories", DEFAULT_CATEGORIES)
    problems = shape_errors(cats, CATEGORIES_SHAPE, "product.release_notes.categories")
    labels = [c["label"] for c in cats] if not problems else []
    if not problems and len(set(labels)) != len(labels):
        problems.append("product.release_notes.categories: a label is listed twice")
    if problems:
        die("%s; fix it in harness.toml (harness doctor: product-config names the fix)" % problems[0])
    return cats


def check_model(facts, model, status_update):
    """Problems that --check refuses (shape first: nothing else is read from a wrong shape)."""
    problems = shape_errors(model, MODEL_SHAPE, "model")
    if problems:
        return problems
    rng = facts.get("range") or {}
    want = (rng.get("since"), rng.get("until") or "now")
    got = (model["range"]["since"], model["range"]["until"])
    if got != want:
        problems.append("model.range: since/until %s/%s differ from the facts %s/%s; write the facts' range "
                        "(until \"now\" when the facts have none) or re-run release-facts.sh" % (got + want))
    known = {i["ref"] for i in facts.get("items") or []}
    seen = {}
    for where, entries in (("items", model["items"]), ("omitted", model.get("omitted") or [])):
        for n, e in enumerate(entries):
            ref = e["ref"]
            if ref not in known:
                problems.append("model.%s[%d].ref: %s is not a merged item in the facts; use a ref from facts.items"
                                % (where, n, ref))
            elif ref in seen:
                problems.append("model.%s[%d].ref: %s is listed twice (also in %s); keep one entry" % (where, n, ref, seen[ref]))
            else:
                seen[ref] = where
    missing = [i["ref"] for i in facts.get("items") or [] if i["ref"] not in seen]
    if missing:
        problems.append("model: %s neither in items nor in omitted; add a summary, or omit it with a reason "
                        "(nothing is dropped silently)" % ", ".join(missing))
    if status_update:
        if "open" not in facts:
            problems.append("facts: no open/blocked lists; re-run release-facts.sh with --status-update")
        elif "status" not in model:
            problems.append("model.status is missing; --status-update needs {in_progress: [], blocked: []}")
        else:
            for key, src in (("in_progress", "open"), ("blocked", "blocked")):
                refs = {i["ref"] for i in facts.get(src) or []}
                for n, e in enumerate(model["status"][key]):
                    if e["ref"] not in refs:
                        problems.append("model.status.%s[%d].ref: %s is not in facts.%s" % (key, n, e["ref"], src))
    elif "status" in model:
        problems.append("model.status is set but --status-update was not given; drop it or add the flag")
    return problems


def item_labels(item):
    out = list(item.get("labels") or [])
    for link in item.get("linked") or []:
        out.extend(link.get("labels") or [])
        if link.get("type"):
            out.append(link["type"])
    return out


def place(item, entry, cats):
    """The first configured label (config order) on the item, case-insensitive (a Jira type `Bug`
    matches the label `bug`); then the model's category; then Other."""
    labels = {str(x).lower() for x in item_labels(item)}
    for c in cats:
        if c["label"].lower() in labels:
            return c["heading"]
    want = str(entry.get("category") or "").lower()
    for c in cats:
        if want and c["label"].lower() == want:
            return c["heading"]
    return OTHER


def ref_text(item):
    ref = item["ref"]
    head = "[%s](%s)" % (ref, item["url"]) if item.get("url") else ref
    links = [link["ref"] for link in item.get("linked") or [] if link.get("ref") and link["ref"] != ref]
    return ", ".join([head] + links)


def render(facts, model, cats, status_update, rw):
    by_ref = {i["ref"]: i for i in facts.get("items") or []}
    sections = {c["heading"]: [] for c in cats}
    sections[OTHER] = []
    for n, e in enumerate(model["items"]):
        item = by_ref.get(e["ref"])
        if item is None:
            continue
        line = "- %s (%s)" % (rw("items[%d].summary" % n, e["summary"].strip()), ref_text(item))
        sections.setdefault(place(item, e, cats), []).append(line)
    # without --check an item the model neither listed nor omitted keeps its title: never dropped
    listed = {e["ref"] for e in model["items"]} | {o["ref"] for o in model.get("omitted") or []}
    for item in facts.get("items") or []:
        if item["ref"] not in listed:
            line = "- %s (%s)" % (rw("facts %s title" % item["ref"], " ".join(str(item.get("title") or "").split())),
                                  ref_text(item))
            sections.setdefault(place(item, {}, cats), []).append(line)
    title = rw("title", model["title"].strip())
    rng = model["range"]
    lines = ["# " + title, "", "_%s to %s_" % (rng["since"], rng["until"]), ""]
    if model["highlights"]:
        lines += ["## Highlights", ""]
        lines += ["- " + rw("highlights[%d]" % n, h.strip()) for n, h in enumerate(model["highlights"])]
        lines.append("")
    sub = "###" if status_update else "##"
    if status_update:
        lines += ["## Shipped", ""]
    order = [c["heading"] for c in cats] + [OTHER]
    shipped = False
    for heading in order:
        if sections.get(heading):
            lines += ["%s %s" % (sub, heading), ""] + sections[heading] + [""]
            sections[heading] = []
            shipped = True
    if not shipped:
        lines += ["_No user-facing changes in this range._", ""]
    if status_update:
        idx = {i["ref"]: i for i in (facts.get("open") or []) + (facts.get("blocked") or [])}
        for key, heading in (("in_progress", "In progress"), ("blocked", "Blocked")):
            lines += ["## " + heading, ""]
            entries = model["status"][key]
            for n, e in enumerate(entries):
                lines.append("- %s (%s)" % (rw("status.%s[%d].summary" % (key, n), e["summary"].strip()),
                                            ref_text(idx.get(e["ref"]) or {"ref": e["ref"]})))
            if not entries:
                lines.append("_None._")
            lines.append("")
    kind = "MRs" if facts.get("provider") == "gitlab" else "PRs"
    lines += ["---", "", FOOTER.format(n=len(facts.get("items") or []), kind=kind, repo=facts.get("repo") or "?",
                                       since=rng["since"], until=rng["until"]), ""]
    return "\n".join(lines)


def preview(facts, model, notes, rw, out_dir):
    repo = facts.get("repo") or "OWNER/REPO"
    host = facts.get("host") or ""
    notes_path = os.path.join(out_dir, "notes.md")
    title = rw("title", model["title"].strip())
    reasons = [(o["ref"], rw("omitted[%d].reason" % n, o["reason"].strip()))
               for n, o in enumerate(model.get("omitted") or [])]
    lines = ["# Preview: %s" % title, "",
             "Range: %s to %s; %d merged item(s) in the facts, %d in the notes, %d left out." % (
                 model["range"]["since"], model["range"]["until"], len(facts.get("items") or []),
                 len(model["items"]), len(model.get("omitted") or [])), ""]
    if model.get("omitted"):
        lines += ["## Left out (on purpose)", ""]
        lines += ["- %s: %s" % (ref, reason) for ref, reason in reasons]
        lines.append("")
    if rw.done:
        lines += ["## Closing keywords rewritten to mentions", ""]
        lines += ["- %s: `%s` -> `%s`" % (w, old, new) for w, old, new in rw.done]
        lines.append("")
    if facts.get("warnings"):
        lines += ["## Warnings from the facts", ""] + ["- " + w for w in facts["warnings"]] + [""]
    lines += ["## The human's decisions (never run by the agent)", "",
              "Publishing is yours: tag and release when you are ready, for example", "", "```sh"]
    if facts.get("provider") == "gitlab":
        target = "https://%s/%s" % (host, repo) if host and host != "gitlab.com" else repo
        lines.append("glab release create <TAG> -R %s --notes-file %s" % (target, notes_path))
    else:
        target = "%s/%s" % (host, repo) if host and host != "github.com" else repo
        lines.append("gh release create <TAG> -R %s --notes-file %s --draft" % (target, notes_path))
    lines += ["```", "", "## Notes", "", notes]
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Render release notes from release facts and a model.")
    ap.add_argument("--facts", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--status-update", action="store_true")
    a = ap.parse_args(argv)
    facts = load(a.facts, "facts")
    model = load(a.model, "model")
    if not isinstance(facts, dict):
        die("the facts are not one JSON object; re-run release-facts.sh")
    cats = categories()
    if facts.get("errors"):
        first = facts["errors"][0]
        die("the facts carry an error (%s): %s" % (first.get("code"), first.get("message")))
    problems = check_model(facts, model, a.status_update)
    # a wrong shape (or a status update without its lists) cannot be rendered at all; the other
    # problems are warnings without --check (unknown refs are skipped, unlisted items kept)
    fatal = a.check or bool(shape_errors(model, MODEL_SHAPE, "model")) or any(
        p.startswith(("facts:", "model.status is missing")) for p in problems)
    for p in problems:
        print("render-release-notes: " + ("" if fatal else "warning: ") + p, file=sys.stderr)
    if problems and fatal:
        sys.exit(1)
    rw = Rewriter()
    notes = render(facts, model, cats, a.status_update, rw)
    prev = preview(facts, model, notes, rw, a.out_dir)   # rewrites the preview-only text too
    left = CLOSING_RE.search(notes)
    if left:
        die("a closing keyword survived the rewrite (%s); report this as a renderer bug" % left.group(0))
    if rw.done:
        msgs = ["%s: closing keyword %r; write the bare %s" % (w, old, new) for w, old, new in rw.done]
        if a.check:
            for m in msgs:
                print("render-release-notes: " + m, file=sys.stderr)
            sys.exit(1)
        for m in msgs:
            print("render-release-notes: rewritten: " + m, file=sys.stderr)
    os.makedirs(a.out_dir, exist_ok=True)
    with open(os.path.join(a.out_dir, "notes.md"), "w") as fh:
        fh.write(notes)
    with open(os.path.join(a.out_dir, "preview.md"), "w") as fh:
        fh.write(prev)
    print(os.path.join(a.out_dir, "notes.md"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
