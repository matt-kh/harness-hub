#!/usr/bin/env python3
"""Keep the books of a plan-epic creation run: render and check every item, which item is next,
what was created, what was read back, and exactly what exists when the run stops. It never
creates anything itself.

Usage: epic-progress.py render --dir DIR
       epic-progress.py next   --dir DIR
       epic-progress.py facts  --dir DIR --facts FACTS
       epic-progress.py record --dir DIR --item NN-ID
       epic-progress.py verify --dir DIR --item NN-ID
       epic-progress.py report --dir DIR

DIR is render-epic.py's --out-dir: run.json lists the items in creation order (the epic first)
with the sha256 of each model.json; each items/NN-ID/ holds the model and, once rendered, the
create.sh and body render-ticket wrote. The state is DIR/state.json; the report is DIR/report.md.

The agent runs every create itself, verbatim, so the guard sees each `jira create` /
`gh issue create` with its provenance label:

  render  runs `render-ticket --check` (on PATH; --provider github for GitHub, read from run.json)
          on every item in creation order and stops at the first CHECK FAIL; records the sha256
          of each create.sh and body in run.json and appends the bodies, exactly as they will be
          posted, to dry-run.md ("## Bodies"). With label_pending (GitHub: agent-drafted does not
          exist yet) it renders against DIR/facts-dry-run.json, a copy of the facts with the label
          added and marked dry_run_only; nothing is created with those.
  next    prints {item, id, kind, run, then}: `run` is the item's create.sh line with its output
          sent to items/NN-ID/create.out and the exit code to create.rc; `then` is the record
          command. With label_pending it first prints the `gh label create` line and, as `then`,
          the facts gathering and `facts` verb. Before the first child it re-renders the children
          with the created epic's key (render-epic.py --epic-ref, then render-ticket --check per
          child) so each child's body mentions the epic. Refuses: an item created but not read
          back; an item whose create was run (create.out or create.rc) but not recorded (record it,
          never run the create again); a model, create.sh or body that differs from what was
          rendered and confirmed (sha256) or a create.sh older than its model; a create.sh that is
          not one `jira create <project> ...` / `gh issue create -R <project> ...` line carrying
          agent-drafted. {"done": true} when every item is created and read back.
  facts   after the label exists: checks the re-gathered FACTS (same target, no error, the label
          present), renders every item again against them, requires the same create.sh and bodies
          as the dry run, and makes FACTS the run's facts.
  record  reads create.rc / create.out: the key (Jira "OK: created KEY") or the issue URL
          (GitHub); prints {ref, url, run, then} where `run` is the read-back command (output
          to items/NN-ID/readback.json). A failed create (exit code not 0, or no key printed)
          stops the run; a key printed by a failed create is still recorded as existing.
  verify  checks the read-back: the label agent-drafted is there and the type (Jira) or number
          (GitHub) is the one created. A mismatch stops the run: report it, never fix it.
  report  what exists (refs, URLs, read back or not), what was not created, why the run stopped,
          the open questions, and the commands for the human with the real keys: the fixVersion /
          milestone of each horizon and the links of the children to the epic.

A stopped run is never resumed or retried by this script, and nothing is ever deleted: exit 1
and the report, for the user to decide.
"""
import argparse
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
JIRA_CREATED_RE = re.compile(r"OK: created ([A-Z][A-Z0-9_]*-\d+)")
URL_RE = re.compile(r"https?://\S+")
GH_ISSUE_RE = re.compile(r"(https?://\S+/issues/(\d+))")
# files render-ticket writes into an item directory (render-epic.py RENDERED)
RENDERED = ("create.sh", "description.txt", "problem-description.txt", "body.md", "preview.md")
BODIES = ("description.txt", "problem-description.txt", "body.md")
BODIES_HEAD = "## Bodies"


def die(msg, code=1):
    print("epic-progress: " + msg, file=sys.stderr)
    sys.exit(code)


def load_json(path, default=None):
    try:
        with open(path) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return default


def save(path, value):
    tmp = path + ".tmp"
    with open(tmp, "w") as fh:
        fh.write(json.dumps(value, indent=2, sort_keys=True) + "\n")
    os.replace(tmp, path)


def sha256_file(path):
    try:
        with open(path, "rb") as fh:
            return hashlib.sha256(fh.read()).hexdigest()
    except OSError:
        return None


def me():
    return "python3 %s" % shlex.quote(os.path.abspath(__file__))


class Run:
    def __init__(self, d):
        self.dir = os.path.abspath(d)
        self.run_path = os.path.join(self.dir, "run.json")
        self.run = load_json(self.run_path)
        if not isinstance(self.run, dict) or not self.run.get("items"):
            die("no run.json in %s: render the dry run with render-epic.py first" % self.dir)
        self.state_path = os.path.join(self.dir, "state.json")
        self.state = load_json(self.state_path, {
            "items": {}, "epic_ref": self.run.get("epic_ref") if self.run.get("existing_epic") else None,
            "stopped": None})

    def item(self, name):
        for it in self.run["items"]:
            if it["dir"] == name:
                return it
        die("no item %s in %s (items: %s); record the item whose create you ran (the directory holding its "
            "create.out)" % (name, self.dir, ", ".join(i["dir"] for i in self.run["items"])))
        return None

    def path(self, it, name):
        return os.path.join(self.dir, "items", it["dir"], name)

    def st(self, it):
        return self.state["items"].get(it["dir"], {})

    def attempted(self, it):
        return any(os.path.exists(self.path(it, f)) for f in ("create.out", "create.rc"))

    def save(self):
        save(self.state_path, self.state)

    def save_run(self):
        save(self.run_path, self.run)

    def stop(self, it, reason):
        self.state["stopped"] = {"item": it["dir"], "reason": reason}
        self.save()
        text = self.report()
        sys.stdout.write(text)
        die("stopped at %s: %s (report: %s)" % (it["dir"], reason, os.path.join(self.dir, "report.md")))

    def record_cmd(self, it):
        return "%s record --dir %s --item %s" % (me(), shlex.quote(self.dir), it["dir"])

    def readback_cmd(self, it, ref):
        out = shlex.quote(self.path(it, "readback.json"))
        if self.run["provider"] == "jira":
            return "jira get %s > %s" % (ref, out)
        return "gh issue view %s -R %s --json number,url,labels,state > %s" % (
            ref.lstrip("#"), shlex.quote(self.run["project"]), out)

    def epic_item(self):
        return next((it for it in self.run["items"] if it["kind"] == "epic"), None)

    def link_lines(self):
        """Commands for the human that link each created child to the epic (none were made)."""
        epic = self.state.get("epic_ref")
        if not epic:
            return []
        kids = [(it, self.st(it)["ref"]) for it in self.run["items"] if it["kind"] == "child" and self.st(it).get("ref")]
        if not kids:
            return []
        if self.run["provider"] == "jira":
            return [t.replace("{ref}", ref).replace("{epic}", epic) + "   # Epic Link of %s" % it["id"]
                    for it, ref in kids for t in it.get("link") or []]
        ep = self.epic_item()
        if not ep or not os.path.isfile(self.path(ep, "body.md")):
            return ["# edit the checklist of the epic %s by hand: %s" % (
                epic, ", ".join("%s is %s" % (it["id"], ref) for it, ref in kids))]
        with open(self.path(ep, "body.md")) as fh:
            body = fh.read()
        for it, ref in kids:
            body = re.sub(r"(?m)^- \[ \] %s " % re.escape(it["id"]), "- [ ] %s %s " % (ref, it["id"]), body)
        linked = os.path.join(self.dir, "epic-body-linked.md")
        with open(linked, "w") as fh:
            fh.write(body)
        return ["gh issue edit %s -R %s --body-file %s   # the epic's checklist names its issues" % (
            epic.lstrip("#"), shlex.quote(self.run["project"]), shlex.quote(linked))]

    def report(self):
        p, rows, missing = self.run, [], []
        for n, it in enumerate(p["items"], 1):
            s = self.st(it)
            if s.get("ref"):
                rows.append("| %d | %s | %s | %s | %s |" % (n, it["id"], s["ref"], s.get("url") or "—",
                                                            "yes" if s.get("status") == "verified" else "NO"))
            else:
                missing.append("| %d | %s | %s | %s |" % (n, it["id"], it["summary"].replace("|", "\\|"),
                                                          "create run, not recorded" if self.attempted(it) else "—"))
        lines = ["# plan-epic: what exists in %s" % p["project"], ""]
        if p.get("existing_epic"):
            lines += ["This run continues the epic %s, created by an earlier run." % p.get("epic_ref"), ""]
        stopped = self.state.get("stopped")
        if stopped:
            lines += ["**The run stopped at `%s`:** %s" % (stopped["item"], stopped["reason"]), "",
                      "Nothing is retried and nothing is deleted. Decide with the user what happens to the items "
                      "below (a human can delete or fix them; the agent does not). The only way on: a new plan "
                      "holding just the items not created, rendered into a new directory with "
                      "`render-epic.py --existing-epic <epic key>` and confirmed again.", ""]
        elif not missing:
            lines += ["Every item was created and read back.", ""]
        lines += ["## Created (%d of %d)" % (len(rows), len(p["items"])), ""]
        lines += (["| # | id | ref | url | read back |", "|---|---|---|---|---|"] + rows) if rows else ["_None._"]
        lines.append("")
        if missing:
            lines += ["## Not created (%d)" % len(missing), "", "| # | id | summary | note |", "|---|---|---|---|"] \
                + missing + [""]
        qs = p.get("open_questions") or []
        if qs:
            lines += ["## Open questions to settle", ""]
            for q in qs:
                tag = ", ".join(([q["child"]] if q.get("child") else []) + list(q.get("requirements") or []))
                lines.append("- %s%s" % ("**%s:** " % tag if tag else "", q["question"]))
            lines.append("")
        cmds = []
        for it in p["items"]:
            s = self.st(it)
            if not s.get("ref"):
                continue
            for t in it.get("human") or []:
                cmds.append(t.replace("{ref}", s["ref"]).replace("{num}", s["ref"].lstrip("#"))
                            + ("   # %s, one of: %s" % (it["bucket"], ", ".join(it["versions"])) if len(it["versions"]) > 1
                               else "   # %s" % it["bucket"]))
        lines += ["## Yours to decide (rule 77-product)", "",
                  "Rank, Priority, due dates, %s and assignees were not set. Not starting work on any of them: run "
                  "`/work-ticket <key>` when you want the agent to." % (
                      "fixVersions" if p["provider"] == "jira" else "milestones"), ""]
        if cmds:
            lines += ["The proposed horizons, as commands for you to run (or ask for in the main thread):", "",
                      "```sh"] + cmds + ["```", ""]
        links = self.link_lines()
        if links:
            lines += ["The children mention the epic in their body; no native link was made. To link them, as "
                      "commands for you to run (or ask for in the main thread):", "", "```sh"] + links + ["```", ""]
        text = "\n".join(lines)
        with open(os.path.join(self.dir, "report.md"), "w") as fh:
            fh.write(text)
        return text


# ------------------------------------------------------------------ rendering
def dry_run_facts(r):
    """The facts render-ticket checks against: the run's facts, or with label_pending a copy that
    holds the label agent-drafted (it does not exist yet), marked dry_run_only."""
    path = r.run["inputs"]["facts"]
    if not r.run.get("label_pending"):
        return path
    facts = load_json(path)
    if not isinstance(facts, dict):
        die("the facts %s are not one JSON object; gather them again with epic-facts.sh" % path)
    facts["labels"] = sorted(set(facts.get("labels") or []) | {r.run["label"]})
    facts["dry_run_only"] = ("the label %s does not exist in %s yet and was added here for the dry run only; nothing "
                             "is created with these facts" % (r.run["label"], r.run["project"]))
    out = os.path.join(r.dir, "facts-dry-run.json")
    save(out, facts)
    return out


def render_items(r, items, facts):
    """render-ticket --check per item (models must be the ones render-epic wrote); stale outputs
    removed first; the sha256 of each create.sh and body recorded in run.json. Returns None or why."""
    for it in items:
        d = os.path.join(r.dir, "items", it["dir"])
        if sha256_file(os.path.join(d, "model.json")) != it.get("model_sha256"):
            return ("%s/model.json is not the model render-epic.py wrote (sha256 differs): never edit a model; render "
                    "the dry run again" % it["dir"])
        for f in RENDERED:
            if os.path.exists(os.path.join(d, f)):
                os.remove(os.path.join(d, f))
        it.pop("files_sha256", None)
        rt = ["render-ticket", "--model", os.path.join(d, "model.json"), "--facts", facts, "--out-dir", d, "--check"]
        if r.run["provider"] == "github":
            rt += ["--provider", "github"]
        try:
            res = subprocess.run(rt, capture_output=True, text=True)
        except OSError:
            r.save_run()
            return "render-ticket is not on PATH (the ticket-workflow bundle); never render a create command another way"
        if res.returncode != 0:
            r.save_run()
            sys.stderr.write(res.stderr)
            return "render-ticket --check failed for %s: %s" % (it["dir"], (res.stderr.strip().splitlines() or ["?"])[0])
        it["files_sha256"] = {f: sha256_file(os.path.join(d, f)) for f in RENDERED
                              if f != "preview.md" and os.path.exists(os.path.join(d, f))}
    r.save_run()
    return None


def fence_for(text):
    longest = max([len(m) for m in re.findall(r"`+", text)] + [2])
    return "`" * (longest + 1)


def append_bodies(r):
    path = os.path.join(r.dir, "dry-run.md")
    try:
        with open(path) as fh:
            text = fh.read()
    except OSError:
        die("no dry-run.md in %s: render the dry run with render-epic.py first" % r.dir)
    cut = text.find("\n" + BODIES_HEAD + "\n")
    if cut >= 0:
        text = text[:cut + 1]
    lang = "text" if r.run["provider"] == "jira" else "markdown"
    lines = [BODIES_HEAD, "", "Exactly the text each create posts (render-ticket's output). Before the children are "
             "created their mention of the epic is filled in with its key; nothing else changes.", ""]
    for n, it in enumerate(r.run["items"], 1):
        body = next((f for f in BODIES if os.path.exists(r.path(it, f))), None)
        lines += ["### %d. `%s` %s" % (n, it["id"], it["summary"]), ""]
        if not body:
            lines += ["_No body rendered._", ""]
            continue
        with open(r.path(it, body)) as fh:
            content = fh.read().rstrip("\n")
        fence = fence_for(content)
        lines += ["%s%s" % (fence, lang), content, fence, ""]
    with open(path, "w") as fh:
        fh.write(text.rstrip("\n") + "\n\n" + "\n".join(lines))


def cmd_render(r):
    if r.state.get("stopped") or any(s.get("ref") for s in r.state["items"].values()) or \
            any(r.attempted(it) for it in r.run["items"]):
        die("%s holds a creation run: never render over it; show it with %s report --dir %s" % (
            r.dir, me(), shlex.quote(r.dir)))
    why = render_items(r, r.run["items"], dry_run_facts(r))
    if why:
        die(why + "; fix the plan (never a model or create.sh), render-epic.py again, then render again")
    r.run["rendered_with"] = "dry-run-facts" if r.run.get("label_pending") else "facts"
    r.save_run()
    append_bodies(r)
    print(json.dumps({"rendered": len(r.run["items"]), "dry_run": os.path.join(r.dir, "dry-run.md"),
                      "label_pending": bool(r.run.get("label_pending"))}, indent=2))
    return 0


def rerender_children(r):
    """Children re-rendered with the epic's ref: render-epic.py --epic-ref, then render-ticket per child."""
    inp, ref = r.run["inputs"], r.state["epic_ref"]
    cmd = [sys.executable, os.path.join(HERE, "render-epic.py"), "--plan", inp["plan"], "--prd", inp["prd"],
           "--facts", inp["facts"], "--out-dir", r.dir, "--check", "--date", r.run["date"], "--epic-ref", ref]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        return "render-epic.py --epic-ref %s failed: %s" % (ref, (res.stderr.strip().splitlines() or ["?"])[0])
    r.run = load_json(r.run_path)
    todo = [it for it in r.run["items"] if it["kind"] == "child" and not r.st(it).get("ref") and not r.attempted(it)]
    return render_items(r, todo, inp["facts"])


def mentions_epic(r, it):
    m = load_json(r.path(it, "model.json"), {})
    return r.state["epic_ref"] in (m.get("related") or [])


def drift(r, it):
    """Why ITEM is not what was rendered (and confirmed), or None."""
    d = os.path.join(r.dir, "items", it["dir"])
    if sha256_file(os.path.join(d, "model.json")) != it.get("model_sha256"):
        return "its model.json differs from the one render-epic.py wrote"
    files = it.get("files_sha256")
    if not files or "create.sh" not in files:
        return "it was never rendered with epic-progress.py render (no create.sh checksum in run.json)"
    for f, h in sorted(files.items()):
        if sha256_file(os.path.join(d, f)) != h:
            return "its %s differs from the one render-ticket wrote" % f
    try:
        if os.path.getmtime(os.path.join(d, "create.sh")) < os.path.getmtime(os.path.join(d, "model.json")):
            return "its create.sh is older than its model.json"
    except OSError:
        return "its create.sh or model.json is missing"
    return None


def check_line(r, line):
    """Why LINE is not a create this run may print, or None."""
    if "\n" in line or not line:
        return "it must hold exactly one command line"
    want = ("jira create %s " % r.run["project"]) if r.run["provider"] == "jira" else (
        "gh issue create -R %s " % shlex.quote(r.run["project"]))
    if not line.startswith(want):
        return "it does not start with `%s`" % want.strip()
    if r.run["label"] not in line:
        return "it does not carry the label %s" % r.run["label"]
    return None


def label_step(r):
    """With label_pending: the label create, then the facts gathered again and adopted."""
    if any(s.get("ref") for s in r.state["items"].values()) or any(r.attempted(it) for it in r.run["items"]):
        die("label_pending with items already created: the run's books are inconsistent; report it with "
            "%s report --dir %s" % (me(), shlex.quote(r.dir)))
    if r.run.get("rendered_with") != "dry-run-facts":
        die("the items were never rendered: run %s render --dir %s and show the dry run first" % (me(), shlex.quote(r.dir)))
    proj = shlex.quote(r.run["project"])
    facts = shlex.quote(os.path.join(r.dir, "facts-labelled.json"))
    print(json.dumps({
        "step": "label",
        "run": "gh label create %s -R %s -c 5319e7 -d %s" % (
            r.run["label"], proj, shlex.quote("Drafted by an agent (plan-epic)")),
        "then": "bash %s --repo %s > %s; %s facts --dir %s --facts %s" % (
            shlex.quote(os.path.join(HERE, "epic-facts.sh")), proj, facts, me(), shlex.quote(r.dir), facts)},
        indent=2))
    return 0


def cmd_facts(r, path):
    if not r.run.get("label_pending"):
        die("this run's facts are final already (no label_pending); go on with %s next --dir %s" % (me(), shlex.quote(r.dir)))
    if any(s.get("ref") for s in r.state["items"].values()) or any(r.attempted(it) for it in r.run["items"]):
        die("items were created already; the facts of a run are never replaced after its first create")
    f = load_json(path)
    if not isinstance(f, dict):
        die("%s is not one JSON object: gather the facts again with epic-facts.sh --repo %s" % (path, r.run["project"]))
    if f.get("errors"):
        die("the facts carry an error (%s): %s" % (f["errors"][0].get("code"), f["errors"][0].get("message")))
    if f.get("provider") != r.run["provider"] or (f.get("project") or "").lower() != r.run["project"].lower():
        die("the facts are for %s %s, the run for %s %s" % (f.get("provider"), f.get("project"), r.run["provider"],
                                                            r.run["project"]))
    if f.get("label_pending") or r.run["label"] not in (f.get("labels") or []):
        die("the label %s still does not exist in %s: run the gh label create line %s next printed, then gather "
            "the facts again" % (r.run["label"], r.run["project"], me()))
    before = {it["dir"]: dict(it.get("files_sha256") or {}) for it in r.run["items"]}
    why = render_items(r, r.run["items"], os.path.abspath(path))
    if why:
        die(why)
    changed = [it["dir"] for it in r.run["items"] if it.get("files_sha256") != before[it["dir"]]]
    if changed:
        die("rendered against the real facts, %s differ from the dry run the user confirmed: render the dry run "
            "again (render-epic.py, %s render) and ask the user again" % (", ".join(changed), me()))
    r.run["inputs"]["facts"] = os.path.abspath(path)
    r.run["label_pending"] = False
    r.run["rendered_with"] = "facts"
    r.save_run()
    print(json.dumps({"ok": True, "label": r.run["label"], "then": "%s next --dir %s" % (me(), shlex.quote(r.dir))},
                     indent=2))
    return 0


def cmd_next(r):
    if r.state.get("stopped"):
        sys.stdout.write(r.report())
        die("the run stopped at %s; it is never resumed or retried here: decide with the user" % r.state["stopped"]["item"])
    if r.run.get("label_pending"):
        return label_step(r)
    for it in r.run["items"]:
        s = r.st(it)
        if s.get("status") == "created":
            die("%s (%s) is created but not read back: run %s, then %s verify --dir %s --item %s" % (
                it["dir"], s["ref"], r.readback_cmd(it, s["ref"]), me(), shlex.quote(r.dir), it["dir"]))
        if s.get("status") == "verified":
            continue
        if r.attempted(it):
            die("the create of %s was run (create.out or create.rc exists) but not recorded: run %s now and never "
                "run its create again (it may exist in the tracker)" % (it["dir"], r.record_cmd(it)))
        if it["kind"] == "child":
            if not r.state.get("epic_ref"):
                die("%s is a child but the epic was not created and read back first" % it["dir"])
            if not mentions_epic(r, it):
                why = rerender_children(r)
                if why:
                    r.stop(it, why)
                it = r.item(it["dir"])
                if not mentions_epic(r, it):
                    r.stop(it, "the re-rendered model of %s does not mention the epic %s" % (it["dir"], r.state["epic_ref"]))
        why = drift(r, it)
        if why:
            die("%s is not what was rendered and confirmed: %s. Never edit a model, create.sh or body; with nothing "
                "created yet, render the dry run again and ask the user again; else report and stop" % (it["dir"], why))
        try:
            with open(r.path(it, "create.sh")) as fh:
                line = fh.read().strip()
        except OSError:
            die("no create.sh in %s: run %s render --dir %s first" % (r.path(it, ""), me(), shlex.quote(r.dir)))
        why = check_line(r, line)
        if why:
            die("%s is refused: %s" % (r.path(it, "create.sh"), why))
        out = {"item": it["dir"], "id": it["id"], "kind": it["kind"],
               "run": "%s > %s 2>&1; echo $? > %s" % (line, shlex.quote(r.path(it, "create.out")),
                                                      shlex.quote(r.path(it, "create.rc"))),
               "then": r.record_cmd(it)}
        print(json.dumps(out, indent=2))
        return 0
    sys.stdout.write(r.report())
    print(json.dumps({"done": True, "report": os.path.join(r.dir, "report.md")}))
    return 0


def next_pending(r):
    for it in r.run["items"]:
        if r.st(it).get("status") != "verified":
            return it
    return None


def cmd_record(r, name):
    it = r.item(name)
    if r.state.get("stopped"):
        die("the run stopped at %s; nothing more is recorded" % r.state["stopped"]["item"])
    if r.st(it).get("ref"):
        die("%s is already recorded as %s; never create it twice" % (name, r.st(it)["ref"]))
    nxt = next_pending(r)
    if nxt is None or nxt["dir"] != name:
        hint = ""
        if nxt is not None and r.attempted(nxt):
            hint = "; the create of %s was run: record it with %s" % (nxt["dir"], r.record_cmd(nxt))
        die("%s is not the next item (%s is): create in order, the epic first%s" % (
            name, nxt["dir"] if nxt else "none", hint))
    try:
        with open(r.path(it, "create.rc")) as fh:
            rc = int(fh.read().strip())
        with open(r.path(it, "create.out")) as fh:
            text = fh.read()
    except (OSError, ValueError):
        r.stop(it, "no exit code or output of the create in %s: whether it was created is unknown; check the tracker "
                   "for \"%s\" before anything else" % (r.path(it, ""), it["summary"]))
        return 1
    ref = url = None
    if r.run["provider"] == "jira":
        m = JIRA_CREATED_RE.search(text)
        if m:
            ref = m.group(1)
            u = [x for x in URL_RE.findall(text) if x.rstrip("/").endswith("/browse/" + ref)]
            url = u[0] if u else None
    else:
        m = GH_ISSUE_RE.search(text)
        if m:
            ref, url = "#" + m.group(2), m.group(1)
    first = (text.strip().splitlines() or ["(no output)"])[0]
    if ref:
        r.state["items"][it["dir"]] = {"status": "created", "ref": ref, "url": url}
        if it["kind"] == "epic":
            r.state["epic_ref"] = ref
        r.save()
    if rc != 0:
        r.stop(it, "the create of %s exited %d (%s)%s" % (
            it["dir"], rc, first, "; it printed %s, so that item exists" % ref if ref else ""))
    if not ref:
        r.stop(it, "the create of %s printed no %s (%s): whether it was created is unknown; check the tracker for "
                   "\"%s\" before anything else" % (it["dir"], "key" if r.run["provider"] == "jira" else "issue URL",
                                                     first, it["summary"]))
    print(json.dumps({"ref": ref, "url": url, "run": r.readback_cmd(it, ref),
                      "then": "%s verify --dir %s --item %s" % (me(), shlex.quote(r.dir), it["dir"])}, indent=2))
    return 0


def cmd_verify(r, name):
    it = r.item(name)
    s = r.st(it)
    if s.get("status") != "created":
        die("%s is %s, not created and waiting for its read-back" % (name, s.get("status") or "not created"))
    rb = load_json(r.path(it, "readback.json"))
    if not isinstance(rb, dict):
        r.stop(it, "the read-back of %s (%s) is not a JSON object: it exists, but its labels are unchecked" % (
            it["dir"], s["ref"]))
    labels = [x.get("name") if isinstance(x, dict) else x for x in rb.get("labels") or []]
    bad = []
    if r.run["label"] not in labels:
        bad.append("labels %s lack %s" % (json.dumps(labels), r.run["label"]))
    if r.run["provider"] == "jira":
        if rb.get("key") != s["ref"]:
            bad.append("the read-back is %s, not %s" % (rb.get("key"), s["ref"]))
        if it.get("type") and rb.get("type") != it["type"]:
            bad.append("type %s, not %s" % (rb.get("type"), it["type"]))
    elif str(rb.get("number")) != s["ref"].lstrip("#"):
        bad.append("the read-back is #%s, not %s" % (rb.get("number"), s["ref"]))
    if bad:
        r.stop(it, "the read-back of %s (%s) does not match: %s; report it, never fix it" % (
            it["dir"], s["ref"], "; ".join(bad)))
    s["status"] = "verified"
    r.save()
    nxt = next_pending(r)
    print(json.dumps({"ok": True, "ref": s["ref"],
                      "then": "%s %s --dir %s" % (me(), "next" if nxt else "report", shlex.quote(r.dir))}, indent=2))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description="The books of a plan-epic creation run (never creates anything).")
    ap.add_argument("verb", choices=("render", "next", "facts", "record", "verify", "report"))
    ap.add_argument("--dir", required=True)
    ap.add_argument("--item")
    ap.add_argument("--facts")
    a = ap.parse_args(argv)
    r = Run(a.dir)
    if a.verb in ("record", "verify") and not a.item:
        die("%s needs --item NN-ID: the item whose create.out you are recording (%s next names it; never run a "
            "create again to find out)" % (a.verb, me()), code=2)
    if a.verb == "facts" and not a.facts:
        die("facts needs --facts FILE: the facts gathered again after the label was created", code=2)
    if a.verb == "render":
        return cmd_render(r)
    if a.verb == "next":
        return cmd_next(r)
    if a.verb == "facts":
        return cmd_facts(r, a.facts)
    if a.verb == "record":
        return cmd_record(r, a.item)
    if a.verb == "verify":
        return cmd_verify(r, a.item)
    sys.stdout.write(r.report())
    return 1 if r.state.get("stopped") else 0


if __name__ == "__main__":
    sys.exit(main())
