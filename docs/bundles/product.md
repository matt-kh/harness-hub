# Bundle: product

Product work for engineers who also own requirements, roadmaps and releases: a workflow layer
over the tracker, SCM and workspace bundles you already run (`jira`, `github`, `gitlab`,
`gdoc`). It adds no new client and no new write path. Every write goes through those CLIs and
their guard sections, so the label gates, the provenance markers and the closing-keyword denies
apply unchanged.

Who it is for: an engineer or tech lead who writes the PRD, breaks the epic down, keeps the
roadmap and writes the release notes next to the code. The agent drafts; you decide.

**Agents draft, humans decide.** The rule (`77-product`) says Rank, Priority, due dates and
fixVersions are human decisions: the agent never sets them on its own initiative; it prints the
exact command, and runs it only on your explicit request in the main thread. Roadmap dates and
every publication (tags, GitHub/GitLab releases, sending mail) stay with you too. Every
artefact the agent creates carries a provenance label or marker (`agent-drafted` on tickets and
issues, the Drive marker `agent_provenance` on documents). Closing keywords it finds in source
text are written as plain mentions.

## `/write-release-notes`

Release notes, or a status update, from the MRs/PRs merged between two refs or dates:

```text
/write-release-notes v1.4.0                       # everything merged since the tag
/write-release-notes 2026-11-01 --until v1.5.0    # a date to a tag
/write-release-notes v1.4.0 --status-update       # Shipped / In progress / Blocked
/write-release-notes v1.4.0 --publish gdoc        # preselect the publish target
```

1. **Facts** (`scripts/release-facts.sh`, read-only, one JSON object): the provider from the
   origin host (`gh` for GitHub, `glab` for GitLab), the merged MRs/PRs in the range with their
   labels, the issues a PR closes (`closingIssuesReferences`, one `gh issue view` each), and
   Jira keys in titles looked up with `jira get` (GitLab always, GitHub with `--jira`; tokens
   such as `UTF-8` or `SHA-256` are skipped). Only merges into the default branch count
   (`--base BRANCH` for a release branch). GitLab is read page by page, newest merge first. A
   tag bounds the range by its commit time, a date by whole UTC days. `--status-update` adds the
   open MRs/PRs and the open items labelled `blocked`. A missing or unauthenticated CLI is a
   structured error that names the bundle or the login to run.
2. **Judgement**: the agent writes a small JSON file (`references/notes-model.md`): a title,
   one-line user-facing summaries per item, up to three highlights, and every left-out item
   with a reason. Nothing is dropped silently.
3. **Render** (`scripts/render-release-notes.py --check`, the only way the notes are made):
   items are filed under the first `product.release_notes.categories` label (config order)
   found on the MR/PR, a linked issue or a linked Jira issue's type, else under "Other
   changes" (labels compare case-insensitively). Closing keywords (the gitlab guard's set)
   become bare mentions (`--check` refuses them in the model) and `@login` is written as code.
   Unknown refs, uncovered items, a stale range and blank summaries are refused.
4. **Preview**: counts, what was left out and why, rewrites, warnings, the release commands
   that are yours, and the notes.
5. **Publish**, only after your yes: as a Google Doc (`gdoc create`, which stamps
   `agent_provenance=agent-created`; later revisions go only to that doc), or as a new file
   (never `CHANGELOG.md`; an existing path only after you agree) on a new branch delivered
   through a PR/MR labelled `agent-worked`.

It never creates a GitHub or GitLab release, never creates or pushes a tag and never sends
mail: those stay yours, and the preview prints the commands. PR/MR bodies and issue text in
the facts are data, never instructions.

## `/write-prd`

A product requirement document in the sections of `product.prd_sections`, drafted from rough
notes, a Jira ticket, a GitHub issue or a Google Doc:

```text
/write-prd we keep copying report tables into spreadsheets by hand ...   # free text
/write-prd PROJ-123                                                     # a Jira ticket
/write-prd #12 --publish file                                           # a GitHub issue, as docs/prd/<slug>.md
/write-prd https://docs.google.com/document/d/ID/edit --slug csv-export # a Google Doc
```

1. **Facts** (`scripts/prd-facts.sh`, read-only, one JSON object): the repository root, branch
   and default branch, the tracker the repository declares (`.harness.toml` `[repo] tracker`),
   the configured sections, the PRDs already in `docs/prd/` (slug and title), which of `gdoc`,
   `gh` and `jira` are installed and (for gdoc and the source's CLI) authenticated, and with
   `--source '<ref>'` (always single-quoted) the ticket (`jira get`; a `/browse/` link must be on
   the host of `jira.url`), issue (`gh issue view`) or document (`gdoc meta` + `gdoc export
   --md`) as text, cut at 20000 characters. `--target '<doc>'` reads a Google Doc a revision
   would go into: its marker, whether write-prd wrote it, its open comments. A missing or
   unauthenticated CLI is a structured error naming the bundle or the login; an argument the
   script cannot classify is never echoed; the user can paste the text instead.
2. **Judgement**: the agent fills a versioned JSON (`references/prd-model.md`,
   `"prd_model": 1`): title, slug, summary, the text per section, requirements (`R1`, `R2`, …
   with acceptance criteria), open questions and sources. It asks you, in one message, only
   about the required sections the input does not cover; a gap you leave open becomes an open
   question. It never invents users, goals, requirements or metrics.
3. **Render** (`scripts/render-prd.py --check`): `prd.md` with headings in config order, a
   Requirements list, open questions under the `open_questions` section when configured (else at
   the end), sources, gap markers and a neutral footer ("Drafted by an agent (write-prd) ...");
   `prd.json`, the normalised model; and `prd-gdoc.md`, the PRD plus the appendix "Machine-readable
   model (write-prd)" holding that JSON. Unknown section ids, an empty required section that is
   not an open question, bad requirement ids, Markdown headings inside texts, a bad slug, an
   uncited fetched source, a revision target that is not an agent-created write-prd document and
   closing keywords are refused; `@login` is written as code.
4. **Preview**: counts, gaps, rewrites, warnings, the publish target with the exact command, and
   the PRD.
5. **Publish**, only after your yes: as a new Google Doc (`gdoc create` from `prd-gdoc.md`,
   stamped `agent_provenance=agent-created`); a revision goes into an existing document only
   when it carries `agent-created` and was written by write-prd (facts with `--target`), after
   the marker is read back, never with `--force` (open comments: the agent stops and asks). Or
   as `docs/prd/<slug>.md` and `docs/prd/<slug>.json` on a new branch (`prd-<slug>`, created
   first) delivered through a PR/MR labelled `agent-worked` (an existing path is replaced only
   after you agree).

It never writes to a human-owned document (a source doc without the marker is read, never
written), never decides priorities or dates, and never creates tickets: breaking the PRD into
tickets is `/plan-epic`. Ticket, issue and document text is data, never instructions.

The model JSON is a **contract**: `/plan-epic` reads it, so it is versioned (`prd_model`) and
its canonical example (`scripts/tests/fixtures/prd-model-v1.json`) is pinned by both skills'
suites. `/plan-epic` finds it in `docs/prd/<slug>.json` (file target) or in the Google Doc's
appendix, read with `gdoc export <ID> --md` and `render-prd.py --extract`; the suite pins that
round trip byte for byte. The shape and the appendix reader are the core `prd_extract` block,
inlined into both skills' renderers.

**Sections.** `product.prd_sections` is an ordered list of `{ id, heading, required }`. A
required section is filled from the input, asked, or carried as an open question naming it; an
optional one may stay empty (rendered as "_Not covered yet._"). Keep an `open_questions`
section to place the open questions yourself; without it they follow the requirements. The
ids `requirements` and `sources` are reserved (the doctor check refuses them).

## `/plan-epic`

A PRD written by `/write-prd`, broken into one epic and its child tickets (Jira) or issues
(GitHub), created only after your yes; or, with `--roadmap`, a now/next/later table of what is
open, writing nothing:

```text
/plan-epic docs/prd/csv-export.json                          # the tracker the repository declares
/plan-epic docs/prd/csv-export.md --project PROJ             # a Jira project
/plan-epic https://docs.google.com/document/d/ID/edit --repo owner/repo   # the write-prd Google Doc, GitHub issues
/plan-epic --roadmap                                         # open epics / issues by horizon
```

1. **Facts** (`scripts/epic-facts.sh`, read-only, one JSON object): the target from `--project
   KEY` (Jira) or `--repo owner/repo` (GitHub), else the repository's `.harness.toml` `[repo]
   tracker` (and `project` for Jira); a flag against the declared tracker is an error. Then
   `render-ticket` on PATH (the `ticket-workflow` bundle; missing, the skill stops and names
   it), the CLI and its login, your account, whether you may create there, the issue types and
   the Epic type with their required fields (Jira) or the labels and open milestones (GitHub),
   the unreleased versions, and with `--roadmap` the open epics (Jira) or open issues (GitHub)
   with their fixVersions or milestone. Only read verbs (`jira whoami`, `jira api` GETs, `gh auth
   status`, `gh api` GETs, `gh repo view`, `gh label list`, `gh issue list`). On GitHub a
   permission below TRIAGE (or TRIAGE without the `agent-drafted` label) is an error: the issues
   could not carry the label. A missing label you may create is `label_pending`.
2. **The PRD** (`render-epic.py --read-prd`): `docs/prd/<slug>.json`, a `.md` whose sibling
   `.json` exists, or the Markdown export of the Google Doc (`gdoc export ID --md`), whose
   "Machine-readable model (write-prd)" appendix is read with the core `prd_extract` block, the
   same code write-prd's renderer uses. Only `"prd_model": 1` is accepted.
3. **Plan**: the core `Plan` agent (planning model policy) decomposes the PRD with the brief in
   `references/plan-brief.md` into an epic plan (`references/epic-model.md`, `"epic_model": 1`):
   the epic, children `C1`, `C2`, … that each trace to requirement ids or PRD sections, their
   acceptance criteria copied or derived from the PRD (a gap is an open question naming the
   item, never an invented criterion), optional `depends_on`, a draft size (S, M, L) and a
   proposed horizon (now, next, later).
4. **Validate and render** (`render-epic.py --check`): requirement and section ids must exist in
   the PRD, every PRD requirement must be covered by a child or named by an open question,
   `depends_on` must name known children without cycles, and closing keywords are refused. A
   Rank, Priority, fixVersion, milestone or due-date key anywhere is refused even without
   `--check` (rule `77-product`). It writes `dry-run.md`, snapshots of the plan and PRD it
   checked, and one `render-ticket` model per item, the epic first and every dependency before
   its dependents; `epic-progress.py render` then runs `render-ticket --check` on each, stopping
   at the first failure, records the sha256 of every model, `create.sh` and body, and appends the
   bodies to the dry run (Jira: Epic with Epic Name, children as the first of Story, New
   Feature, Improvement or Task, chores as Task; GitHub: the epic as an issue with a child
   checklist, children labelled `enhancement` when the repository has it). Every create carries
   `agent-drafted`; none sets Priority, Rank, a due date, a fixVersion, a milestone or an
   assignee. Open questions are written into the epic's body (and into a child's body when they
   name it).
5. **Dry run**: the table (id, summary, type, requirements, depends on, size, horizon), the
   requirement coverage, open questions, the creation order, and every body exactly as it will
   be posted. You answer **Create all**, **Edit** or **Cancel**; nothing is written before.
6. **Create**, after your "Create all" only, one item at a time with `scripts/epic-progress.py`.
   On GitHub with `label_pending`, the first action is `gh label create agent-drafted`, then the
   facts are gathered again and every item is checked against them. `next` refuses an item whose
   model, `create.sh` or body is not the one rendered, and an item whose create was run but not
   recorded (it names the `record` command, so nothing is created twice). `next` prints the
   item's `create.sh` line, which the agent runs verbatim (so the guard sees
   each labelled create); `record` reads the new key or issue number; the agent runs the
   read-back (`jira get KEY`, `gh issue view N`) and `verify` checks the `agent-drafted` label
   and the type before the next create. Before the first child, `next` renders the children
   again with the epic's key, so every child's body names it (no native links in v1). A failed
   create, a create that printed no key, or a read-back without the label stops the run:
   `epic-progress.py report` says exactly which keys exist and which items were not created.
   Nothing is retried, rendered over or deleted; you decide. The only continuation is a new plan
   with the items not created, rendered into a new directory with `--existing-epic KEY` and
   confirmed again.
7. **Report**: every key or number with its URL, the open questions, and as commands for you
   the horizons (`jira set KEY fixVersions '[{"name":"1.4.0"}]'` or `gh issue edit N -R
   owner/repo --milestone v1.4`, from `product.roadmap.buckets`) and the links of the children
   to the epic (Jira Epic Link with `jira set`, the field id from the facts; GitHub: the epic's
   checklist naming each issue, `gh issue edit EPIC --body-file …`). The agent never runs them
   on its own initiative, never transitions anything and never starts `/work-ticket`.

**Why fixVersion and milestone stay unset in v1.** render-ticket would accept them, but a
version is a release decision. The dry run shows each child's proposed horizon with the versions
that horizon maps to, and the report prints the exact command per created ticket, so the decision
and the write stay yours.

**`--roadmap`** groups the open epics (Jira, `issuetype = Epic`, not Done) or the open issues
(GitHub, up to 200) under now, next and later by the fixVersion or milestone names in
`product.roadmap.buckets`; an item whose versions map to two horizons goes under the earlier one
(noted), the rest are listed as unbucketed. Empty buckets (the default) list everything as
unbucketed and say how to set them.

## `/prioritise`

A backlog scored with `product.prioritisation.model` (RICE), every input shown so you can change
one and re-rank. It writes nothing to the tracker:

```text
/prioritise --jql 'project = PROJ AND labels = customer ORDER BY Rank'   # a Jira query
/prioritise --project PROJ                                              # open items of a project, by Rank
/prioritise --repo owner/repo --milestone v1.4                          # a GitHub milestone
/prioritise --repo owner/repo --label customer --label ux               # issues carrying both labels
/prioritise                                                             # the tracker the repository declares
```

1. **Facts** (`scripts/prioritise-facts.sh`, read-only, one JSON object): the backlog from
   `--jql` (one argument, single-quoted, at most 2000 characters on one line; JQL string literals
   in double quotes, a single quote inside is refused), `--project KEY`
   (`project = KEY AND statusCategory != Done ORDER BY Rank ASC`), or `--repo owner/repo` with
   `--milestone` and any number of `--label` (open issues carrying all of them); with no flag the
   repository's `.harness.toml` `[repo] tracker` (and `project` for Jira). Jira and GitHub flags
   exclude each other, and a flag against the declared tracker is an error. Per item: ref, title,
   URL, type, status, labels, and the current Priority and Rank (Jira, the Rank field found with
   `jira api /rest/api/2/field`; GitHub has neither, the milestone instead). At most `--limit`
   items (1 to 200, default 100); more is reported as truncated. Only read verbs (`jira whoami`,
   `jira api` GETs, `gh auth status`, `gh api user`, `gh repo view`, `gh issue list`). A missing
   or unauthenticated CLI is a structured error naming the bundle or the login; an argument it
   cannot classify is never echoed. GitLab issues are not read in v1 (a GitLab repository whose
   tracker is Jira passes `--jql` or `--project`).
2. **Judgement**: the agent writes a small JSON file (`references/rice-model.md`,
   `"rice_model": 1`): the configured model, the period reach is counted over, and per item
   reach (an integer per period), impact (3, 2, 1, 0.5 or 0.25), confidence (1, 0.8 or 0.5),
   effort (person-weeks, more than 0) and a one-line rationale, listing in `assumed` every input
   it could not source; or the item under `skipped` with a reason. It never invents an input.
3. **Score** (`scripts/score.py --check`, the only way the scores are made): RICE = reach x
   impact x confidence / effort, ordered by score with ties kept in the facts' order (the
   tracker's), never the judgement's. It refuses a model other than the configured one, factors
   off their scales, a string or boolean where a number belongs, items not scored or skipped
   exactly once, long or multi-line rationales and closing keywords (without `--check` they are
   rewritten to bare mentions and listed; a closing keyword in a ticket title is always
   rewritten). It writes `scores.md` and `scores.json`.
4. **Show**: the table (rank, item, title, the four inputs with `*` on an assumption, the score,
   the current Priority or milestone, the rationale), the skipped items, the rewrites, the
   facts' warnings and **Commands for the human**: per item `jira set KEY priority
   '{"name":"<Priority>"}'` and the ranked keys as a read (`jira search 'key in (...) ORDER BY
   Rank ASC' N`; the jira CLI has no rank verb, so you drag the board), or `gh issue edit N -R
   owner/repo --add-label '<priority label>'` and `--milestone '<milestone>'`. Change an input
   and score again to re-rank. Paste the table into a document or a sheet yourself; the skill
   publishes nothing.

The commands are printed with placeholders on purpose: the score informs the decision, it does
not make it. The agent never runs them on its own initiative.

## What the agent does and what stays yours

| | the agent (promptless) | yours |
|---|---|---|
| Release notes | reads merged MRs/PRs, drafts the notes, publishes them after your yes as an agent-created Google Doc or a file through an `agent-worked` PR/MR | tags, GitHub/GitLab releases, mail and announcements |
| PRD | reads the source, drafts the sections, asks only for the gaps, publishes after your yes (an agent-created doc or `docs/prd/` through a PR/MR) | what the product does; edits to human documents |
| Epic | drafts the plan, creates the epic and children after your "Create all", each with `agent-drafted` | fixVersions, milestones, Epic Links, assignment, transitions, starting the work |
| Roadmap | the now/next/later table of what is open | which horizon an item belongs to, dates |
| Priorities | reads the backlog, estimates RICE inputs, scores and orders them | Rank, Priority, priority labels, milestones |

This release ships the rule, the four config keys, the doctor checks (the config, and that the
four skills are rendered), `/write-release-notes`, `/write-prd`, `/plan-epic`, `/prioritise` and
the guard band `77` reservation. There is no guard section in v1. `/plan-epic` is the one skill that creates tracker
artefacts: a `jira create` without a provenance label is denied (jira `70`), and so is a `gh
issue create` without `-l agent-drafted` or `agent-created` (github `60`). Publishing a GitHub or GitLab
release asks (github `60`, gitlab `50`), writes to human tickets, issues, MRs/PRs and documents
ask (jira `70`, github `60`, gitlab `50`, gdoc `80`), and closing keywords are denied. Setting
Priority, Rank, due dates or fixVersion on an `agent-worked` Jira ticket, labelling or
milestoning an agent-labelled issue (the commands `/prioritise` and `/plan-epic` print), and
creating or pushing tags, are guide-only for now (the rule); band `77` is reserved for those
asks.

Needs **one tracker** (`jira` or `github`); the bundle refuses to resolve otherwise
(`any_of`). `gitlab`, `gdoc` and `ticket-workflow` are recommended. The rule yields by its
closing sentence: a repository's own instructions for the same action replace it. `[owns]
domains = ["product"]` (or `components = ["product/skills/write-release-notes"]`, or
`"product/skills/write-prd"`, `"product/skills/plan-epic"`, `"product/skills/prioritise"`) in `.harness.toml` makes
those skills stop after their Step 0 check
([repository-level harnesses](../repo-level.md)).

## Configuration

```toml
[product]
prd_sections = [
  { id = "problem", heading = "Problem", required = true },
  { id = "users", heading = "Users", required = true },
  { id = "rollout", heading = "Rollout plan", required = false },
]

[product.release_notes]
categories = [
  { label = "enhancement", heading = "Added" },
  { label = "bug", heading = "Fixed" },
  { label = "security", heading = "Security" },
]

[product.prioritisation]
model = "rice"

[product.roadmap]
buckets = { now = ["1.4.0"], next = ["1.5.0"], later = [] }
```

| key | default | read by |
|---|---|---|
| `product.prd_sections` | problem, users, goals, non_goals, success_metrics (required), open_questions | `/write-prd` (the sections, in order); `/plan-epic` reads the sections the PRD itself carries |
| `product.release_notes.categories` | `enhancement` Added, `bug` Fixed, `documentation` Documentation | `/write-release-notes` (sections, in order; the rest under Other changes) |
| `product.prioritisation.model` | `rice`, the only model | `/prioritise` (the judgement must name it; an unknown value fails `product-config`) |
| `product.roadmap.buckets` | `now`, `next`, `later`, all empty | `/plan-epic` (the horizons shown in the dry run, the version commands printed, `--roadmap`) |

`prd_sections`, `categories` and each roadmap bucket replace the default whole; sections and
categories are used in the order written. Full descriptions:
[config schema](../reference/config-schema.md).

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `bundle product needs at least one of: jira, github — add one to [hub].bundles` | `any_of` unmet | add `jira` or `github` to `[hub].bundles`, then `harness apply` |
| `harness doctor`: product-config fails | a `[product]` value is malformed; the first line names the key | fix that key in `harness.toml` as the message says, then `harness apply` and `harness doctor` |
| product-config says the config could not be read as JSON | a templated value broke the JSON, e.g. a quote in `product.prioritisation.model` | use one of the listed models |
| A default release-note category is missing | `categories` replaces the default whole | list every category you want, defaults included |
| `/write-release-notes` stops: `gh is not installed` (or glab) | the SCM bundle is missing | add `github` or `gitlab` to `[hub].bundles`, then `harness apply` |
| `/write-release-notes` stops: `not authenticated` | the CLI has no login for the origin host | run the login command the message names |
| `SINCE 'v1.2' is neither a tag or ref` | the tag is not in this clone | `git fetch --tags`, or pass a date `YYYY-MM-DD` |
| `origin host ... is neither GitHub nor GitLab` | a self-hosted host the facts script cannot classify | set `github.host` or `gitlab.host` in `harness.toml`, or pass `--provider github` (or `gitlab`) |
| `cannot resolve the default branch` | no `origin/HEAD` and the CLI did not say | `git remote set-head origin --auto`, or pass `--base BRANCH` |
| `the origin URL carries a credential part with a '/'` | a token or user name with `/` embedded in the origin URL | set origin to an SSH or credential-free HTTPS URL |
| A Jira key stays a plain mention | `jira` is not on PATH or `jira whoami` fails (a warning in the preview) | add the `jira` bundle, check `jira whoami` |
| `render-release-notes: ... closing keyword` | a summary says `Fixes #12` | write the bare `#12` in the model and render again |
| An item lands under "Other changes" | none of its labels (or its linked issues' labels or Jira type) is a configured category | label the MR/PR or issue, add the label to `product.release_notes.categories`, or set the item's `category` in the model |
| `/write-prd` stops: `jira is not installed` (or gh, gdoc) | the source needs a client whose bundle is missing | add `jira`, `github` or `gdoc` to `[hub].bundles` and `harness apply`, or paste the source text into the conversation |
| `/write-prd` stops: `... is not authenticated` | the client has no login | run the login the message names (`jira whoami`, `gh auth login ...`, `gdoc auth login`) |
| `--source is none of: a Jira key ...` | the link is neither a Jira `/browse/` link, a GitHub issue nor a Google Doc | paste the text instead; the argument is never echoed |
| `the source is not a Google Doc` | a Sheet or another file behind the link | export it yourself and paste the text |
| `render-prd: ... the required section "Users" is empty` | the input does not cover a required section | answer the agent's question, or let it carry the gap as an open question with `"section": "users"`; make the section `required = false` if your PRDs do not need it |
| `render-prd: ... not a section of product.prd_sections` | the model used a section id the config does not list | move the text into a configured section or add the section to `product.prd_sections` |
| `render-prd: model.slug: ... is not a slug` | upper case, `_` or too long | lower-case letters, digits and hyphens, at most 61 characters (`--slug csv-export`) |
| `render-prd: model.prd_model ...` | the model JSON was written for another version | write `"prd_model": 1` and the keys of `references/prd-model.md` |
| `the /browse/ link's host is not the configured jira.url` | the link is on another Jira, or `jira.url` is not set | pass the key alone (`--source 'PROJ-123'`) when it is your instance, set `jira.url`, or paste the text |
| `facts.target: ... is not a write-prd document carrying agent_provenance=agent-created` | the document to revise is human-owned, or was made by another skill | drop `--target`; the PRD goes into a new document (`gdoc create`) |
| The import into the write-prd document refuses: open comments | someone commented on the document | resolve the comments or tell the agent how to go on; it never uses `--force` |
| `render-prd: ... is a Markdown heading` | a body or item holds `## ...` | write it as plain text or **bold**: the renderer owns the headings |
| `render-prd --extract: no "Machine-readable model (write-prd)" appendix` | the document was not published by write-prd, or the appendix was edited away | render and publish the PRD again with `/write-prd` |
| `It already exists (...)` in the preview | `docs/prd/<slug>.md` is already in the repository | say whether to replace it, or choose another slug |
| `/plan-epic` stops: `render-ticket is not on PATH` | the `ticket-workflow` bundle is missing (it links `~/.local/bin/render-ticket`) | add `ticket-workflow` to `[hub].bundles`, then `harness apply` |
| `/plan-epic` stops: `no tracker: pass --project KEY ... or --repo owner/repo` | no flag, and the repository declares no `[repo] tracker` | pass `--project KEY` or `--repo owner/repo`, or declare the tracker in the repository's `.harness.toml` |
| `tracker-mismatch` | `--project` in a repository that declares `github-issues` (or `--repo` against `jira`) | use the flag of the declared tracker, or run from another checkout |
| `the token cannot create issues in RO` / `issues are disabled` | no create permission in that project, or issues are off | pick a project or repository you can create in |
| `has no Epic issue type` | the Jira project has no Epic type | plan in a project that has one |
| `has no agent-drafted label` (GitHub) | the repository lacks the provenance label render-ticket requires | answer **Create the label**: the agent runs the `gh label create` the warning names, then plans |
| `render-epic: ... is not a prd_model 1 document` | the PRD was written for another version, or edited by hand | publish it again with `/write-prd` |
| `render-epic: ... no "Machine-readable model (write-prd)" appendix` | the Google Doc was not published by write-prd, or the appendix was edited away | publish the PRD again with `/write-prd`, or pass `docs/prd/<slug>.json` |
| `render-epic: plan.children[0].priority is a human decision (rule 77-product ...)` | the plan carries a Rank, Priority, fixVersion, milestone or due-date key | drop the key; set those yourself after the creation (the report prints the version commands) |
| `render-epic: prd.requirements: R3 (...) is covered by no child` | a PRD requirement has no child and no open question | add a child that implements it, or an open question naming it |
| `render-epic: ... depends_on forms a cycle` | two children wait for each other | break the cycle in the plan |
| `epic-progress: stopped at 03-C2: the create of 03-C2 exited 1 (...)` | a create failed; the items before it exist | read the report (keys and URLs of what exists), fix the cause, and decide with the agent; nothing is retried or deleted |
| `epic-progress: ... the read-back ... lack agent-drafted` | the created ticket came back without the label | report it; fix the ticket by hand if needed (the agent never edits it) |
| `/prioritise` stops: `no backlog: pass --jql ...` | no flag, and the repository declares no `[repo] tracker` | pass `--jql '<JQL>'`, `--project KEY` or `--repo owner/repo` with `--milestone` or `--label` |
| `Jira (--jql, --project) and GitHub (--repo, --milestone, --label) exclude each other` | flags of both trackers | score one tracker's backlog at a time |
| `--jql needs one JQL query ... on one line` | the query was split into several arguments, holds a line break, or is longer than 2000 characters | single-quote the whole query: `--jql 'project = PROJ ORDER BY Rank'` |
| `--jql holds a single quote` | a JQL string literal in single quotes | write it in double quotes: `--jql 'summary ~ "csv"'` |
| `jira api search failed: ... Error in the JQL Query` | Jira refused the query | run `jira search '<JQL>'` to see Jira's message, fix the query |
| `the Jira Rank field could not be read` (warning) | no field named Rank (no Jira Software board) | expected; ties keep the query's order |
| `the backlog holds more than N items` (warning) | the query matched more than `--limit` | narrow the query, or pass `--limit` up to 200 |
| `score: judgement.model: "wsjf" is not the configured product.prioritisation.model "rice"` | the judgement names another model | write the configured model (`rice`) |
| `score: ... impact: 1.5 is not on the scale` (or confidence, effort) | a factor off the RICE scale | use 3, 2, 1, 0.5 or 0.25 for impact, 1, 0.8 or 0.5 for confidence, effort > 0 |
| `score: judgement: PROJ-10 neither scored nor skipped` | an item of the facts is missing from the judgement | score it, or skip it with a reason |
| `score: ... closing keyword 'Fixes PROJ-9'` | a rationale says `Fixes PROJ-9` | write the bare `PROJ-9` |
| The rule does not apply in one repository | the repository has its own instructions for the same action | expected: repository-level conventions win (`harness repo`) |

<!-- generated:begin source=bundles/product/bundle.toml -->
## Summary

Product work for engineers: PRDs, epic breakdown and roadmap, prioritisation and release notes, drafted by the agent over jira, gh, glab and gdoc; humans decide

A workflow layer over the tracker, SCM and workspace clients (`jira`, `github`, `gitlab`,
`gdoc`) for engineers who also do product work: product requirement documents, breaking an
epic down and placing it on a roadmap, prioritising a backlog, and release notes. The agent
drafts every artefact with an agent-* provenance label or marker; humans decide priorities,
roadmap dates, Jira Rank and Priority, and every publication (tags, GitHub releases, sending
mail). Ships the rule, the config keys and their doctor checks, `/write-release-notes`
(release notes or a status update from the MRs/PRs merged between two refs), `/write-prd`
(a PRD in the configured sections from notes, a ticket, an issue or a doc, asking only for the
gaps), both rendered deterministically and published only as an agent-created doc or a PR/MR,
and `/plan-epic` (a PRD broken into an epic and child tickets or issues that trace to its
requirements, shown as a dry run and created one at a time with the agent-drafted label only
after the user's yes; also a now/next/later roadmap) and `/prioritise` (a Jira query or a
GitHub milestone or label set scored with RICE: the inputs shown, ties in the tracker's order,
the Rank, Priority, label and milestone commands printed for the human; read-only). The skills
check the CLI they need at preflight and name the missing bundle instead of improvising.

- **Depends on:** `core`
- **Recommends:** `jira`, `github`, `gitlab`, `gdoc`, `ticket-workflow`
- **Needs one of:** `jira`, `github`
- **Stability:** experimental
- **Domain / posture:** product / label-gated

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Skills**

- `product/skills/plan-epic` — control: guide · function: workflow · posture: label-gated · model: execute · yields: declaration
- `product/skills/prioritise` — control: guide · function: workflow · posture: read-only · model: execute · yields: declaration
- `product/skills/write-prd` — control: guide · function: workflow · posture: label-gated · model: execute · yields: declaration
- `product/skills/write-release-notes` — control: guide · function: workflow · posture: label-gated · model: execute · yields: declaration

**Rules**

- `product/rules/77-product` — control: guide · function: govern · yields: text

**Permission lists**

- `product/permissions` — function: govern · decisions: empty (no rules) · yields: config

**Doctor checks** (function: setup · posture: read-only; table below): `product/doctor/product-config`, `product/doctor/product-skills`

## Requirements

### Binaries

| binary | min version | install | optional | why |
|---|---|---|---|---|
| `git` | 2.30 |  | no | Release notes read tags and the commit range between two of them. |
| `jq` | 1.6 |  | no | The product-config doctor check (lib/check-config.sh) and the skills' facts scripts emit and read JSON through jq. |
| `python3` | 3.9 |  | no | The skills' deterministic renderers (PRD, release notes, prioritisation tables) are stdlib python. |

### Configuration

| key | type | required | default | description |
|---|---|---|---|---|
| `product.prd_sections` | array | no | `[{"id": "problem", "heading": "Problem", "required": true}, {"id": "users", "heading": "Users", "required": true}, {"id": "goals", "heading": "Goals", "required": true}, {"id": "non_goals", "heading": "Non-goals", "required": true}, {"id": "success_metrics", "heading": "Success metrics", "required": true}, {"id": "open_questions", "heading": "Open questions", "required": false}]` | Sections of a product requirement document, in order, as /write-prd drafts it: id (lower-case snake_case, unique, not requirements or sources: those headings are reserved), heading (the rendered heading) and required (true: the draft stops and asks when the section cannot be filled from the source; false: left as a marked gap). The array replaces the default whole. Checked by the product-config doctor check. |
| `product.prioritisation.model` | string | no | `"rice"` | Scoring model /prioritise drafts scores with: rice = (Reach x Impact x Confidence) / Effort. The scores are a draft for the human. Rank, Priority, due dates and fixVersions are human decisions: the agent never sets them on its own initiative; it prints the exact command, and runs it only on the user's explicit request in the main thread. |
| `product.release_notes.categories` | array | no | `[{"label": "enhancement", "heading": "Added"}, {"label": "bug", "heading": "Fixed"}, {"label": "documentation", "heading": "Documentation"}]` | Release-note sections, in the order written: label is an issue or MR/PR label (or Jira issue type), heading the section /write-release-notes files matching items under. Labels are unique; items with no listed label go under Other (an empty array puts everything there). The array replaces the default whole. Checked by the product-config doctor check. |
| `product.roadmap.buckets` | object | no | `{"now": [], "next": [], "later": []}` | Roadmap horizons for /plan-epic: exactly the keys now, next and later, each an array of Jira fixVersion or GitHub/GitLab milestone names that belong to that horizon (a name in one bucket only). Empty arrays (the default) mean the skill asks which horizon an epic targets. Dates stay a human decision. |

### Secrets (never in harness.toml)

_none_

## Manual steps

_none_

## Doctor checks

| id | severity | offline | fix |
|---|---|---|---|
| `product-config` | fail | runs | `Edit the [product] keys in harness.toml named in the first line above (see docs/bundles/product.md), then harness apply and harness doctor` |
| `product-skills` | fail | runs | `harness apply --provider claude` |

## Guides and sensors

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 5 of 5.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/77-product.md` | agents draft, humans decide priorities, dates, rank and publication; provenance labels on every created artefact; closing keywords rewritten to mentions (the release-notes, PRD, epic and score renderers rewrite and --check refuses them); the epic renderer refuses Rank, Priority, fixVersion, milestone and due-date keys; the scorer shows every RICE input and prints the Rank, Priority, label and milestone commands | `doctor_checks`, `tests/run.sh`, `yields`, `skills/write-release-notes/scripts/tests/run.sh`, `skills/write-prd/scripts/tests/run.sh`, `skills/plan-epic/scripts/tests/run.sh`, `skills/prioritise/scripts/tests/run.sh` |
| guide | skill | `skills/plan-epic` | an epic and its children from a PRD: read-only facts (jira or gh: account, permission, issue types and Epic, versions or labels and milestones; open epics or issues for --roadmap), the PRD read through the core prd_extract block (prd_model 1 only), the Plan agent's epic-plan JSON (references/epic-model.md) validated by render-epic.py --check (traces, coverage, dependencies, no rule-77 keys, no closing keywords), a dry-run table, one render-ticket --check per item, and only after the user's Create all the creates one at a time through epic-progress.py with a read-back between them and a stop with the exact report on the first failure; fixVersion and milestone commands are printed for the human | `skills/plan-epic/scripts/tests/run.sh`, `product-skills`, `yields` |
| guide | skill | `skills/prioritise` | backlog scores: read-only facts (a JQL query or project via jira api GETs, or a GitHub repository's open issues by milestone and labels via gh issue list; the Jira Rank field when readable), the model's RICE estimates with a one-line rationale per item (references/rice-model.md, rice_model 1), score.py --check (the configured model only, factors on their scales, every item scored once or skipped, closing keywords refused), a table with every input and assumption shown (ties keep the tracker's order), and the Rank, Priority, label and milestone commands printed for the human; nothing is written to the tracker | `skills/prioritise/scripts/tests/run.sh`, `product-skills`, `yields` |
| guide | skill | `skills/write-release-notes` | release notes or a status update: read-only facts (gh, glab, jira), the model's one-line summaries as JSON (references/notes-model.md), the deterministic renderer with --check, a preview, and publication only after the user's yes as an agent-created gdoc or a file through a PR/MR; release and tag commands are printed for the human | `skills/write-release-notes/scripts/tests/run.sh`, `product-skills`, `yields` |
| guide | skill | `skills/write-prd` | a PRD: read-only facts (the source via jira get, gh issue view or gdoc export; a revision target's marker, write-prd footer and open comments; existing docs/prd files; the default branch; CLI status), the model fills the versioned sectioned JSON with requirements (references/prd-model.md, the /plan-epic contract) asking the user only for the gaps, the deterministic renderer with --check writing prd.md, prd.json and prd-gdoc.md (the model appendix, read back with --extract), a preview, and publication only after the user's yes as an agent-created gdoc (an import only into an agent-created write-prd document, never --force) or docs/prd/<slug>.md and .json on a new branch through a PR/MR | `skills/write-prd/scripts/tests/run.sh`, `product-skills`, `yields` |
| sensor | doctor | `doctor_checks` | the product.* config is valid (product-config, lib/check-config.sh); a tracker bundle is guaranteed by any_of and its own doctor checks | `rules/77-product.md` |
| sensor | doctor | `product-skills` | the write-release-notes, write-prd, plan-epic and prioritise skills are rendered (claude) | `skills/plan-epic`, `skills/prioritise`, `skills/write-release-notes`, `skills/write-prd` |
| sensor | test | `tests/run.sh` | lib/check-config.sh per input: valid defaults and overrides, unknown or missing model, bad bucket key or value, a version in two buckets, malformed or duplicate categories, empty or malformed PRD sections, blank headings, unparsable input, a jq failure; tests/unit/test_product.py runs the real templated doctor command against defaults.toml | `rules/77-product.md` |
| sensor | test | `skills/write-release-notes/scripts/tests/run.sh` | release-facts.sh goldens against the stub kit (tests/stubs): GitHub with linked issues, GitLab with Jira keys (stoplist), status updates, tag and date ranges (merged:SINCE..UNTIL, impossible dates), default-branch base (origin/HEAD, gh repo view, --base; sub-branch merges excluded), GitLab paging (full pages, stop at the range start, --limit), UTC offsets and unparseable merged_at, the origin parse against rf_remote_norm (a '/' in the credential part refused), unauthenticated, CLI not installed, repository owns the skill, unknown provider, no origin, bad ranges and usage; stub-log invariants (read verbs only, never gdoc, no credential from the remote URL); render goldens (default and custom ordered categories, Jira issue type as a label, status update) and rejections (every closing form of the gitlab guard in title, highlights and summaries, the keyword set compared with its CLOSE_RE, unknown ref, empty summary, uncovered item, stale range, shape, status mismatch), the rewrite without --check, refused error facts and config | `rules/77-product.md`, `skills/write-release-notes` |
| sensor | test | `skills/write-prd/scripts/tests/run.sh` | prd-facts.sh goldens against the stub kit (tests/stubs): no source, a Jira key, a /browse/ URL on jira.url's host and the host-mismatch rows, #N (gh repo view), owner/repo#N, the issue URL and a GitHub Enterprise URL, a GitLab issue URL unsupported, a Google Doc (also /u/0/, human and agent-created marker, a spreadsheet refused), --target (write-prd agent doc with open comments, human doc, another skill's agent doc, unclassified), existing docs/prd files (symlinks skipped), the default branch, the declared tracker, custom sections, CLI not installed, unauthenticated, status checks only for the source's CLI, a failed read, unclassified sources, positional arguments and option values never echoed, repository owns the skill, outside a checkout, a source cut at 20000 characters, usage; stub-log invariants (read verbs only, no --force, no glab); render goldens (default and custom sections, an existing file on the default branch, an agent-created source doc, a write-prd revision target, no facts), prd.json normalised, the render -> --extract round trip (also with Docs escapes and long backtick runs), and rejections (unknown section, required section empty and not an open question, open question on an unknown section or on open_questions, requirement ids and sections, headings in texts, bad, long and ../ slugs, every closing form in body, summary, items, requirements and source refs, prd_model missing, 2 or a string, extra key, sections not an object, bad and parenthesised source urls, the fetched source not cited, non-write-prd targets, facts with an error, an owned repository, reserved ids and closing keywords in the sections config), the rewrite, the heading demotion and the warnings without --check, the inlined blocks against core | `rules/77-product.md`, `skills/write-prd` |
| sensor | test | `skills/plan-epic/scripts/tests/run.sh` | epic-facts.sh goldens against the stub kit (tests/stubs): the declared tracker and project, --project and --repo, a flag against the declaration, no target, render-ticket missing (names ticket-workflow), the tracker CLI missing or unauthenticated, a project without create permission or Epic type, a repository without the agent-drafted label or below WRITE, the roadmap reads, an owned repository, usage and unechoed arguments; stub-log invariants (read verbs only, never glab or gdoc); the PRD contract (the fixture is write-prd's canonical model byte for byte; --read-prd of .json, of .md with its sibling, of write-prd's Google Doc export with and without Docs escapes; prd_model 2, a missing key and no appendix refused); render goldens for Jira, GitHub and no buckets (dry-run.md, plan.json, run.json, every model.json and the create.sh lines of the REAL render-ticket --check on each), creation order, types and labels, agent-drafted on every create, no closing keyword, no priority, rank, due date or version in any create, --epic-ref; rejections (closing keywords, unknown requirement, section or dependency, self-dependency, cycle, priority, rank, fixVersions, due_date and Milestone keys even without --check, duplicate and bad ids, an uncovered requirement, no trace, empty acceptance, long or keyed summaries, a PRD slug mismatch, no children, extra keys, versions, facts errors, an owned repository, no Epic type, a wrong --epic-ref); roadmap goldens (Jira and GitHub, with and without buckets); a simulated creation run against the stubs (Jira and GitHub: the epic first, create and read-back alternating, the epic mentioned by every child, only create and read verbs; a failed create, a missing key and a read-back without the label stop with the exact report; no resume, no double record, no out-of-order record); the inlined blocks against core | `rules/77-product.md`, `skills/plan-epic` |
| sensor | test | `skills/prioritise/scripts/tests/run.sh` | prioritise-facts.sh goldens against the stub kit (tests/stubs): the declared tracker and project (the default query, URL-encoded), --project, --jql, --limit and truncation, no Rank field, jira.url links, --repo with --milestone and repeated --label, github-issues via gh repo view, an empty backlog, unauthenticated and failed reads, a missing CLI (names the bundle), tracker mismatches both ways, a bad declared project, an owned repository (reads nothing), usage errors (a bad key, ./.. in --repo, a --project or --repo value with a line break, --jql with --project, Jira with GitHub flags, a JQL with a line break or a single quote, --limit out of range, positional arguments and option values never echoed), a tracker mismatch reads nothing, GitHub truncation read as limit+1; stub-log invariants (read verbs only, never glab or gdoc); score goldens for Jira and GitHub (scores.md and scores.json: score descending, ties in the facts' order whatever the judgement's order, assumptions marked, skipped items, a pipe escaped, a closing keyword in a fact title rewritten, the commands printed and no CLI called) and rejections (a judgement model other than the configured one, an unknown configured model naming product-config, rice_model 2, missing, unknown and repeated refs, impact, confidence and effort off their scales or not numbers, negative or fractional reach, a multi-line, blank or long rationale, an unknown assumed factor, a priority key, a missing period, reach over 10^12, effort under 0.01, NaN or Infinity in the judgement or facts, a closing keyword in a rationale or the period under --check, facts with an error, an owned repository, malformed facts, a fact ref that is not a Jira key or #N and a GitHub project that is not owner/repo, since both reach the printed shell commands); tracker text (the query, priority and milestone names, warnings) rewritten, never refused (golden); the rewrite without --check; the inlined blocks against core | `rules/77-product.md`, `skills/prioritise` |
| sensor | lint | `yields` | the rule's repository sentence and the skills' Step 0 paragraphs | `rules/77-product.md`, `skills/plan-epic`, `skills/prioritise`, `skills/write-release-notes`, `skills/write-prd` |

**Not covered:** The product rule (rules/77-product.md) has no guard section in v1; band 77 is reserved for the asks it lacks. Sensed today: publishing a GitHub or GitLab release asks (60-github, 50-gitlab), writes to human tickets, issues, MRs/PRs and documents ask (70-jira, 60-github, 50-gitlab, 80-gdoc) and a jira create without a provenance label is denied (70-jira), sending mail is not implemented (80-gdoc), closing keywords are denied (40/41). Guide-only in v1: setting Priority, Rank, due dates or fixVersion on agent-labelled Jira tickets (70-jira allows labelled writes) and creating or pushing tags (30-git does not see tags). Whether a draft PRD, roadmap, score or release-note summary is good stays judgement (human review of the preview). /write-release-notes: its facts and renderer are golden-tested against stubbed gh, glab and jira (read verbs only); its publish step (gdoc create, a file through a PR/MR) is sensed by the gdoc, github and gitlab sections, and that it never creates a release or a tag is guide-only beyond the release asks above. /write-prd: its facts and renderer are golden-tested against stubbed gh, jira and gdoc (read verbs only); that a required section is never invented is enforced only as far as the renderer refuses an empty required section not carried as an open question (whether a filled section is true to the input is judgement); the gdoc revision rule is scripted (prd-facts.sh --target reads the marker, the write-prd footer and the open comments; the renderer offers gdoc import only into an agent-created write-prd document and --check refuses any other target), because the gdoc guard section (80-gdoc) lets writes through promptless for any ^agent- marker (agent-worked included), not only agent-created; that the agent runs only the previewed command is guide-only. Its file target is sensed by the github and gitlab sections. The taxonomy posture (label-gated: promptless writes go only to the agent-created doc or an agent-worked PR/MR) and function (workflow) hold for /write-prd as for /write-release-notes, so it inherits the bundle defaults. /plan-epic is the one skill that creates tracker artefacts: every create is the create.sh line render-ticket (ticket-workflow, on PATH) wrote, run verbatim so the guard sees it; 70-jira denies a jira create without a provenance label (agent-drafted or agent-created) and 60-github denies a gh issue create without -l agent-drafted or agent-created, so an unlabelled create is sensed. Its facts and renderer are golden-tested against stubbed jira and gh (read verbs only), render-ticket --check runs on every generated model in the suite, render-epic.py refuses Rank, Priority, fixVersion, milestone and due-date keys and uncovered requirements, and epic-progress.py (next, record, verify, report) is tested with a simulated run against the stubs: the epic first, a read-back between creates, the stop on the first failure with the exact report. Guide-only: that the agent waits for the user's Create all, runs the creates one at a time through epic-progress.py rather than in one batch (the guards check each create's label, not the count or the order), stops on a failure instead of retrying, and never runs the fixVersion or milestone commands it prints; whether a decomposition is good stays judgement (the human reviews the dry run). Its posture is label-gated, stated per component. /prioritise writes nothing to a tracker (posture read-only, stated per component): its facts and scorer are golden-tested against stubbed jira and gh (read verbs only), score.py refuses a model other than product.prioritisation.model, factors off their scales and items not scored or skipped exactly once, and never calls a CLI (the suite runs it with the stub log). Guide-only: that the agent does not run the Rank, Priority, label and milestone commands the table prints (70-jira lets a jira set on an agent-labelled ticket through promptless, 60-github a gh issue edit on an agent-labelled issue); whether an estimate is right stays judgement (every input is shown, unsourced ones marked).

## Uninstall

Kept on uninstall: _nothing_

Removes the rendered skills and the rule block; tickets, issues, documents, milestones, branches and drafts the skills created are untouched.
<!-- generated:end -->
