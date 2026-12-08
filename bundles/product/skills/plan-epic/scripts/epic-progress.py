#!/usr/bin/env python3
"""Keep the books of a plan-epic creation run: which item is next, what was created, what was
read back, and exactly what exists when the run stops. It never creates anything itself.

Usage: epic-progress.py next   --dir DIR
       epic-progress.py record --dir DIR --item NN-ID
       epic-progress.py verify --dir DIR --item NN-ID
       epic-progress.py report --dir DIR

DIR is render-epic.py's --out-dir: run.json lists the items in creation order (the epic first),
each items/NN-ID/ holds the create.sh that `render-ticket --check` wrote. The state is
DIR/state.json; the report is DIR/report.md.

The agent runs every create itself, verbatim, so the guard sees each `jira create` /
`gh issue create` with its provenance label:

  next    prints {item, id, kind, run, then}: `run` is the item's create.sh line with its output
          sent to items/NN-ID/create.out and the exit code to create.rc; `then` is the record
          command. Before the first child it re-renders the children with the created epic's
          key (render-epic.py --epic-ref, then render-ticket --check per child; render-ticket on
          PATH) so each child's body mentions the epic. Refuses while an item is created but not
          read back. {"done": true} when every item is created and read back.
  record  reads create.rc / create.out: the key (Jira "OK: created KEY") or the issue URL
          (GitHub); prints {ref, url, run, then} where `run` is the read-back command (output
          to items/NN-ID/readback.json). A failed create (exit code not 0, or no key printed)
          stops the run; a key printed by a failed create is still recorded as existing.
  verify  checks the read-back: the label agent-drafted is there and the type (Jira) or number
          (GitHub) is the one created. A mismatch stops the run: report it, never fix it.
  report  what exists (refs, URLs, read back or not), what was not created, why the run stopped,
          and the fixVersion / milestone commands for the human with the real keys.

A stopped run is never resumed or retried by this script, and nothing is ever deleted: exit 1
and the report, for the user to decide.
"""
import argparse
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


class Run:
    def __init__(self, d):
        self.dir = os.path.abspath(d)
        self.run = load_json(os.path.join(self.dir, "run.json"))
        if not isinstance(self.run, dict) or not self.run.get("items"):
            die("no run.json in %s: render the dry run with render-epic.py first" % self.dir)
        self.state_path = os.path.join(self.dir, "state.json")
        self.state = load_json(self.state_path, {"items": {}, "epic_ref": None, "stopped": None})

    def item(self, name):
        for it in self.run["items"]:
            if it["dir"] == name:
                return it
        die("no item %s in %s (items: %s)" % (name, self.dir, ", ".join(i["dir"] for i in self.run["items"])))
        return None

    def path(self, it, name):
        return os.path.join(self.dir, "items", it["dir"], name)

    def st(self, it):
        return self.state["items"].get(it["dir"], {})

    def save(self):
        save(self.state_path, self.state)

    def stop(self, it, reason):
        self.state["stopped"] = {"item": it["dir"], "reason": reason}
        self.save()
        text = self.report()
        sys.stdout.write(text)
        die("stopped at %s: %s (report: %s)" % (it["dir"], reason, os.path.join(self.dir, "report.md")))

    def readback_cmd(self, it, ref):
        out = shlex.quote(self.path(it, "readback.json"))
        if self.run["provider"] == "jira":
            return "jira get %s > %s" % (ref, out)
        return "gh issue view %s -R %s --json number,url,labels,state > %s" % (
            ref.lstrip("#"), shlex.quote(self.run["project"]), out)

    def report(self):
        p, rows, missing = self.run, [], []
        for n, it in enumerate(p["items"], 1):
            s = self.st(it)
            if s.get("ref"):
                rows.append("| %d | %s | %s | %s | %s |" % (n, it["id"], s["ref"], s.get("url") or "—",
                                                            "yes" if s.get("status") == "verified" else "NO"))
            else:
                missing.append("| %d | %s | %s |" % (n, it["id"], it["summary"].replace("|", "\\|")))
        lines = ["# plan-epic: what exists in %s" % p["project"], ""]
        stopped = self.state.get("stopped")
        if stopped:
            lines += ["**The run stopped at `%s`:** %s" % (stopped["item"], stopped["reason"]), "",
                      "Nothing is retried and nothing is deleted. Decide with the user what happens to the items "
                      "below (a human can delete or fix them; the agent does not).", ""]
        elif not missing:
            lines += ["Every item was created and read back.", ""]
        lines += ["## Created (%d of %d)" % (len(rows), len(p["items"])), ""]
        lines += (["| # | id | ref | url | read back |", "|---|---|---|---|---|"] + rows) if rows else ["_None._"]
        lines.append("")
        if missing:
            lines += ["## Not created (%d)" % len(missing), "", "| # | id | summary |", "|---|---|---|"] + missing + [""]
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
        text = "\n".join(lines)
        with open(os.path.join(self.dir, "report.md"), "w") as fh:
            fh.write(text)
        return text


def rerender_children(r):
    """Children re-rendered with the epic's ref: render-epic.py --epic-ref, then render-ticket per child."""
    inp, ref = r.run["inputs"], r.state["epic_ref"]
    cmd = [sys.executable, os.path.join(HERE, "render-epic.py"), "--plan", inp["plan"], "--prd", inp["prd"],
           "--facts", inp["facts"], "--out-dir", r.dir, "--check", "--date", r.run["date"], "--epic-ref", ref]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        return "render-epic.py --epic-ref %s failed: %s" % (ref, (res.stderr.strip().splitlines() or ["?"])[0])
    r.run = load_json(os.path.join(r.dir, "run.json"))
    for it in r.run["items"]:
        if it["kind"] != "child" or r.st(it).get("ref"):
            continue
        d = os.path.join(r.dir, "items", it["dir"])
        for f in ("create.sh", "description.txt", "problem-description.txt", "body.md", "preview.md"):
            if os.path.exists(os.path.join(d, f)):
                os.remove(os.path.join(d, f))
        rt = ["render-ticket", "--model", os.path.join(d, "model.json"), "--facts", inp["facts"], "--out-dir", d, "--check"]
        if r.run["provider"] == "github":
            rt += ["--provider", "github"]
        try:
            res = subprocess.run(rt, capture_output=True, text=True)
        except OSError:
            return "render-ticket is not on PATH (the ticket-workflow bundle); never render a create command another way"
        if res.returncode != 0:
            return "render-ticket --check failed for %s: %s" % (it["dir"], (res.stderr.strip().splitlines() or ["?"])[0])
    return None


def mentions_epic(r, it):
    m = load_json(r.path(it, "model.json"), {})
    return r.state["epic_ref"] in (m.get("related") or [])


def cmd_next(r):
    if r.state.get("stopped"):
        sys.stdout.write(r.report())
        die("the run stopped at %s; it is never resumed or retried here: decide with the user" % r.state["stopped"]["item"])
    for it in r.run["items"]:
        s = r.st(it)
        if s.get("status") == "created":
            die("%s (%s) is created but not read back: run %s, then epic-progress.py verify --dir %s --item %s" % (
                it["dir"], s["ref"], r.readback_cmd(it, s["ref"]), shlex.quote(r.dir), it["dir"]))
        if s.get("status") == "verified":
            continue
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
        try:
            with open(r.path(it, "create.sh")) as fh:
                line = fh.read().strip()
        except OSError:
            die("no create.sh in %s: run render-ticket --check on its model.json first" % r.path(it, ""))
        if "\n" in line or not line:
            die("%s must hold exactly one command line" % r.path(it, "create.sh"))
        out = {"item": it["dir"], "id": it["id"], "kind": it["kind"],
               "run": "%s > %s 2>&1; echo $? > %s" % (line, shlex.quote(r.path(it, "create.out")),
                                                      shlex.quote(r.path(it, "create.rc"))),
               "then": "python3 %s record --dir %s --item %s" % (shlex.quote(os.path.abspath(__file__)),
                                                                 shlex.quote(r.dir), it["dir"])}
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
        die("%s is not the next item (%s is): create in order, the epic first" % (name, nxt["dir"] if nxt else "none"))
    try:
        rc = int(open(r.path(it, "create.rc")).read().strip())
        text = open(r.path(it, "create.out")).read()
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
                      "then": "python3 %s verify --dir %s --item %s" % (shlex.quote(os.path.abspath(__file__)),
                                                                        shlex.quote(r.dir), it["dir"])}, indent=2))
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
                      "then": "python3 %s %s --dir %s" % (shlex.quote(os.path.abspath(__file__)),
                                                          "next" if nxt else "report", shlex.quote(r.dir))}, indent=2))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description="The books of a plan-epic creation run (never creates anything).")
    ap.add_argument("verb", choices=("next", "record", "verify", "report"))
    ap.add_argument("--dir", required=True)
    ap.add_argument("--item")
    a = ap.parse_args(argv)
    r = Run(a.dir)
    if a.verb in ("record", "verify") and not a.item:
        ap.error("%s needs --item NN-ID" % a.verb)
    if a.verb == "next":
        return cmd_next(r)
    if a.verb == "record":
        return cmd_record(r, a.item)
    if a.verb == "verify":
        return cmd_verify(r, a.item)
    sys.stdout.write(r.report())
    return 1 if r.state.get("stopped") else 0


if __name__ == "__main__":
    sys.exit(main())
