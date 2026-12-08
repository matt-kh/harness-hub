# Epic plan (the judgement JSON), `"epic_model": 1`

The Plan agent writes this file; `render-epic.py` validates it against the PRD it was planned
from (the shared `shape_check` validator, then the checks below) and is the only way the dry run
and the ticket models are produced. Everything a rule can decide is decided by the scripts: the
creation order, the issue types, the labels, the bodies, the epic mention, the commands. The
plan holds only words and traces.

The PRD is the `/write-prd` contract, `"prd_model": 1` (its shape and the Markdown-appendix
reader are the core `prd_extract` block, inlined here and in write-prd's renderer). Any other
version is refused; the suite pins write-prd's canonical model as its input fixture.

```json
{
  "epic_model": 1,
  "prd": {"slug": "csv-export", "title": "CSV export for reports"},
  "epic": {
    "summary": "CSV export for reports",
    "goal": "Report users export any report as a CSV file instead of copying tables by hand.",
    "acceptance": ["Every report offers an export as a CSV file"],
    "requirements": ["R1", "R2"],
    "out_of_scope": ["Excel (.xlsx) files"]
  },
  "children": [
    {"id": "C1", "summary": "Add a CSV export action to every report",
     "description": "Each report gets an Export CSV action that downloads what the report shows.",
     "acceptance": ["The CSV holds the rows and columns the report shows"],
     "requirements": ["R1"], "size": "M", "bucket": "now"},
    {"id": "C2", "summary": "Keep the report's number and date formats in the CSV",
     "description": "The export writes numbers and dates the way the report shows them.",
     "acceptance": ["Numbers and dates in the CSV keep the formats the report shows"],
     "requirements": ["R2"], "depends_on": ["C1"], "size": "S", "bucket": "next"}
  ],
  "open_questions": [
    {"question": "Must an export respect row-level permissions?", "requirements": ["R1"]}
  ]
}
```

| key | shape | rule |
|---|---|---|
| `epic_model` | the number `1` | required; anything else is refused |
| `prd.slug`, `prd.title` | one line each | the PRD's own slug and title (a mismatch is refused under `--check`) |
| `epic.summary` | one line, at most 80 characters | the epic's title; no ticket key (Jira) |
| `epic.goal` | text | why the epic exists, from the PRD's summary, problem and goals |
| `epic.acceptance` | list of one-line strings | copied or derived from the PRD; empty only with an open question whose `child` is `epic` |
| `epic.requirements` | list of PRD requirement ids | the requirements the epic delivers |
| `epic.out_of_scope` | optional list of one-line strings | from the PRD's non-goals |
| `children[].id` | `C1`, `C2`, … unique | the plan-local id; the item directory is `NN-C<n>` |
| `children[].summary` | one line, at most 80 characters | the ticket title; no ticket key (Jira) |
| `children[].description` | text | what to build, in the PRD's words |
| `children[].acceptance` | list of one-line strings | copied or derived from the requirement's acceptance; empty only with an open question whose `child` is this id |
| `children[].requirements` | list of PRD requirement ids | what the child implements |
| `children[].sections` | optional list of PRD section ids | for work that serves a section rather than a requirement (e.g. `users` for documentation) |
| `children[].class` | optional `enhancement` (default) or `chore` | picks the issue type (below) |
| `children[].depends_on` | optional list of child ids | creation order and a "Depends on" line in the body; no native links |
| `children[].size` | optional `S`, `M` or `L` | a draft size, written in the body; never Story Points |
| `children[].bucket` | optional `now`, `next` or `later` | a proposed horizon; its versions (`product.roadmap.buckets`) are shown, never set |
| `open_questions[]` | `{question, requirements?, child?}` | what the PRD does not settle; `requirements` names the requirement ids it stands for, `child` an item (`epic` or a child id) whose acceptance it stands for; written into the epic's body, the named child's body and the final report |

No other keys are accepted.

## Refused always (even without `--check`)

- A **Rank, Priority, fixVersion(s), milestone or due-date key** anywhere in the plan (compared
  without case, `_`, `-` or spaces: `priority`, `Rank`, `fixVersions`, `fix_version`,
  `Milestone`, `due_date`, `dueDate`, …). These are human decisions (rule `77-product`); the dry
  run prints the commands for the human instead.
- A shape mismatch: a missing or unknown key, a wrong type, a blank or multi-line summary, an
  enum value outside its list, `epic_model` other than `1`.
- No children; a child id that is not `C<number>` or repeats; a `depends_on` cycle (the message
  names the members of the cycle only, not the children waiting on it).
- An `--out-dir` that holds a creation run (`state.json` with a recorded ref or a stop, or an
  item's `create.out` / `create.rc`): never rendered over (see "Continuing" below).
- A PRD that is not `prd_model` 1; facts with an error or for an owned repository; a Jira
  project with no Epic type, or with none of the child types below.

## Refused by `--check` (warnings without it)

- `prd.slug` or `prd.title` not the PRD's;
- a requirement id the PRD does not have (epic, children, open questions); a section id the PRD
  does not have;
- a child tracing to no requirement and no section ("never plan work the PRD does not ask for");
- a `depends_on` naming the child itself or no child of the plan;
- empty acceptance (epic or child) not carried by an open question naming the item;
- an open question whose `child` is neither `epic` nor a child id;
- a summary over 80 characters, or holding a Jira key (Jira);
- **coverage**: a PRD requirement that no child lists and no open question names (not checked
  with `--existing-epic`);
- a **closing keyword** in any text (the core `closing_rewrite` block, the gitlab guard's set):
  without `--check` it is rewritten to the bare reference and listed in the dry run. `@login` is
  written as code.

## What the renderer makes of it

| item | Jira (`render-ticket`) | GitHub (`render-ticket --provider github`) |
|---|---|---|
| epic | type `Epic` (the facts' `epic_type`), class `epic`, Epic Name = the PRD title, body: goal + "Breaks down the PRD …", scope (acceptance), child work (`C1 summary`, …), out of scope | an issue, class `epic`: goal, scope and child work as `- [ ]` checklists |
| child `enhancement` | the first of `Story`, `New Feature`, `Improvement`, `Task` the project offers (create-ticket's `type-rules.md` order) | an issue labelled `enhancement` when the repository has that label |
| child `chore` | `Task` (else the enhancement order) | an issue without a class label |
| every child | body: the description, "Part of the epic KEY for the PRD …; implements requirements …", "Depends on …", draft size, proposed horizon; acceptance criteria; Related: the epic | the same in Markdown |
| open questions | the epic's body lists every open question ("Open questions", after the goal); a child's body lists those whose `child` is its id | the same in Markdown |
| every item | labels `["agent-drafted"]`, no priority, assignee, fixVersion, due date | `-l agent-drafted[,enhancement]`, no assignee, no milestone |

Order: the epic first (`01-epic`), then the children with every dependency before its
dependents and plan order otherwise (`02-C1`, …). Before the epic exists the children say "the
epic created first by this plan"; `epic-progress.py next` re-renders them with
`render-epic.py --epic-ref KEY` (or `#N`) once the epic is created and read back, so every child
body names it. `--epic-ref` refuses a plan whose items changed since the dry run: every model,
built without the epic mention, must hash to the `plan_sha256` the dry run recorded. Children
already created (or whose create was run) are never rendered again.

No native links in v1: the final report prints, for the human, `jira set KEY <Epic Link> EPIC`
per child (the field id from the facts' `field_ids["Epic Link"]` of the child's type, else of
any type, else the friendly name `jira.fields` may configure) or, on GitHub,
`gh issue edit EPIC --body-file out/epic-body-linked.md` (the epic's body with each checklist
line naming its issue).

## What makes the dry run binding

- `render-epic.py` writes `out/plan.json` and `out/prd.json`, the validated snapshots;
  `run.json` `inputs` point at them (the agent's own `plan.json` is only `sources.plan`), so a
  later re-render reads what the user saw. Every item directory it writes loses its stale
  `create.sh`, `description.txt`, `problem-description.txt`, `body.md` and `preview.md` first.
- `run.json` records per item `model_sha256` (the model written) and `plan_sha256` (the model
  without the epic mention); `epic-progress.py render` adds `files_sha256` (`create.sh` and the
  body, which the Jira create reads with `$(cat …)`) and appends the bodies to `dry-run.md`
  ("## Bodies"), so the user's "Create all" covers the text posted.
- `epic-progress.py next` refuses an item whose model, `create.sh` or body differs from those
  checksums, whose `create.sh` is older than its model, or whose `create.sh` is not one line
  starting `jira create <project> ` / `gh issue create -R <project> ` and carrying
  `agent-drafted`; and an item whose create was run (`create.out` / `create.rc`) without a
  recorded ref: it names the `record` command instead, so a create never runs twice.

## A missing `agent-drafted` label (GitHub, `label_pending`)

`epic-facts.sh` sets `label_pending: true` when the repository lacks the label and the account
may create it (WRITE or above; below TRIAGE, or TRIAGE without the label, is the error
`no-label-permission`). render-ticket refuses an issue without the label, so
`epic-progress.py render` checks against `out/facts-dry-run.json`: the facts with the label
added and `dry_run_only` saying so; nothing is created with it. After "Create all" the first
`next` prints `gh label create agent-drafted -R owner/repo …` and, as `then`, the facts gathered
again and `epic-progress.py facts --dir out --facts out/facts-labelled.json`, which requires the
same target, no error and the label, renders every item again against the real facts, refuses
unless every `create.sh` and body is unchanged, and makes them the run's facts.

## Continuing a stopped run (`--existing-epic REF`)

A stopped run is never resumed or rendered over. The continuation is a new plan holding only the
items not created, rendered into a new `--out-dir` with `--existing-epic KEY` (or `#N`): the
plan's `epic` block stays (shape) but no epic item is made, the children are numbered from
`01-`, mention REF from the start, and the coverage check is skipped. The user confirms its dry
run again. `--epic-ref` and `--existing-epic` exclude each other.

## Facts (`--facts`)

`epic-facts.sh` prints one object that is also the `--facts` file `render-ticket` reads (it
ignores the extra keys): Jira `project`, `types[]` (name, subtask, required fields with their
allowed values, `has_description`, `field_ids` by field name, where render-ticket finds the
Epic Name id) and `versions_unreleased[]`; GitHub `provider`, `project`, `creatable`, `labels[]`,
`label_pending`, `milestones[]`, `can_assign`. It never carries `priorities` or `components`: plan-epic sets
neither, and render-ticket checks a priority whenever the facts list priorities.

## Horizons (`product.roadmap.buckets`)

`{now, next, later}`, each a list of fixVersion (Jira) or milestone (GitHub) names. A child's
`bucket` is shown as `now → 1.4.0` (a version that is not open in the target is marked); the
dry run and the final report print `jira set KEY fixVersions '[{"name":"1.4.0"}]'` or
`gh issue edit N -R owner/repo --milestone v1.4` for the human, one line per mapped version.
v1 never sets them: render-ticket would accept a `fix_versions` or `milestone` in the model,
but leaving them unset keeps every version decision with the human and the create commands
free of anything the user did not choose.

`--roadmap` groups the facts' open epics (Jira) or open issues (GitHub) by the same names: an
item under the earliest horizon one of its versions maps to (noted when it maps to two), the
rest unbucketed. It writes nothing to the tracker.
