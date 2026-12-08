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

Planned skills, arriving in the following parts of the work (#124):

- **`/write-prd`** — a product requirement document in the sections of `product.prd_sections`,
  drafted from a ticket, an issue or notes, as a Google Doc or Markdown.
- **`/plan-epic`** — an epic broken down into drafted child tickets or issues, placed on the
  roadmap horizons of `product.roadmap.buckets` (now, next, later).
- **`/prioritise`** — a backlog scored with `product.prioritisation.model` (RICE), inputs
  shown so you can change one and re-rank; Rank and Priority stay your decision.

This release ships the rule, the four config keys, the doctor checks (the config, and that the
skill is rendered), `/write-release-notes` and the guard band `77` reservation. There is no guard section in v1. Publishing a GitHub or GitLab
release asks (github `60`, gitlab `50`), writes to human tickets, issues, MRs/PRs and documents
ask (jira `70`, github `60`, gitlab `50`, gdoc `80`), and closing keywords are denied. Setting
Priority, Rank, due dates or fixVersion on an `agent-worked` Jira ticket, and creating or
pushing tags, are guide-only for now (the rule); band `77` is reserved for those asks.

Needs **one tracker** (`jira` or `github`); the bundle refuses to resolve otherwise
(`any_of`). `gitlab`, `gdoc` and `ticket-workflow` are recommended. The rule yields by its
closing sentence: a repository's own instructions for the same action replace it. `[owns]
domains = ["product"]` (or `components = ["product/skills/write-release-notes"]`) in
`.harness.toml` makes `/write-release-notes` stop after its Step 0 check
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
| The rule does not apply in one repository | the repository has its own instructions for the same action | expected: repository-level conventions win (`harness repo`) |

<!-- generated:begin source=bundles/product/bundle.toml -->
## Summary

Product work for engineers: PRDs, epic breakdown and roadmap, prioritisation and release notes, drafted by the agent over jira, gh, glab and gdoc; humans decide

A workflow layer over the tracker, SCM and workspace clients (`jira`, `github`, `gitlab`,
`gdoc`) for engineers who also do product work: product requirement documents, breaking an
epic down and placing it on a roadmap, prioritising a backlog, and release notes. The agent
drafts every artefact with an agent-* provenance label or marker; humans decide priorities,
roadmap dates, Jira Rank and Priority, and every publication (tags, GitHub releases, sending
mail). Ships the rule, the config keys and their doctor checks, and `/write-release-notes`
(release notes or a status update from the MRs/PRs merged between two refs, rendered
deterministically and published only as an agent-created doc or a PR/MR); `/write-prd`,
`/plan-epic` and `/prioritise` are planned. The skills check the CLI they need at preflight and
name the missing bundle instead of improvising.

- **Depends on:** `core`
- **Recommends:** `jira`, `github`, `gitlab`, `gdoc`, `ticket-workflow`
- **Needs one of:** `jira`, `github`
- **Stability:** experimental
- **Domain / posture:** product / label-gated

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Skills**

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
| `product.prd_sections` | array | no | `[{"id": "problem", "heading": "Problem", "required": true}, {"id": "users", "heading": "Users", "required": true}, {"id": "goals", "heading": "Goals", "required": true}, {"id": "non_goals", "heading": "Non-goals", "required": true}, {"id": "success_metrics", "heading": "Success metrics", "required": true}, {"id": "open_questions", "heading": "Open questions", "required": false}]` | Sections of a product requirement document, in order, as /write-prd drafts it: id (lower-case snake_case, unique), heading (the rendered heading) and required (true: the draft stops and asks when the section cannot be filled from the source; false: left as a marked gap). The array replaces the default whole. Checked by the product-config doctor check. |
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

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 2 of 2.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/77-product.md` | agents draft, humans decide priorities, dates, rank and publication; provenance labels on every created artefact; closing keywords rewritten to mentions (the release-notes renderer rewrites and --check refuses them) | `doctor_checks`, `tests/run.sh`, `yields`, `skills/write-release-notes/scripts/tests/run.sh` |
| guide | skill | `skills/write-release-notes` | release notes or a status update: read-only facts (gh, glab, jira), the model's one-line summaries as JSON (references/notes-model.md), the deterministic renderer with --check, a preview, and publication only after the user's yes as an agent-created gdoc or a file through a PR/MR; release and tag commands are printed for the human | `skills/write-release-notes/scripts/tests/run.sh`, `product-skills`, `yields` |
| sensor | doctor | `doctor_checks` | the product.* config is valid (product-config, lib/check-config.sh); a tracker bundle is guaranteed by any_of and its own doctor checks | `rules/77-product.md` |
| sensor | doctor | `product-skills` | the write-release-notes skill is rendered (claude) | `skills/write-release-notes` |
| sensor | test | `tests/run.sh` | lib/check-config.sh per input: valid defaults and overrides, unknown or missing model, bad bucket key or value, a version in two buckets, malformed or duplicate categories, empty or malformed PRD sections, blank headings, unparsable input, a jq failure; tests/unit/test_product.py runs the real templated doctor command against defaults.toml | `rules/77-product.md` |
| sensor | test | `skills/write-release-notes/scripts/tests/run.sh` | release-facts.sh goldens against the stub kit (tests/stubs): GitHub with linked issues, GitLab with Jira keys (stoplist), status updates, tag and date ranges (merged:SINCE..UNTIL, impossible dates), default-branch base (origin/HEAD, gh repo view, --base; sub-branch merges excluded), GitLab paging (full pages, stop at the range start, --limit), UTC offsets and unparseable merged_at, the origin parse against rf_remote_norm (a '/' in the credential part refused), unauthenticated, CLI not installed, repository owns the skill, unknown provider, no origin, bad ranges and usage; stub-log invariants (read verbs only, never gdoc, no credential from the remote URL); render goldens (default and custom ordered categories, Jira issue type as a label, status update) and rejections (every closing form of the gitlab guard in title, highlights and summaries, the keyword set compared with its CLOSE_RE, unknown ref, empty summary, uncovered item, stale range, shape, status mismatch), the rewrite without --check, refused error facts and config | `rules/77-product.md`, `skills/write-release-notes` |
| sensor | lint | `yields` | the rule's repository sentence and the skill's Step 0 paragraph | `rules/77-product.md`, `skills/write-release-notes` |

**Not covered:** The product rule (rules/77-product.md) has no guard section in v1; band 77 is reserved for the asks it lacks. Sensed today: publishing a GitHub or GitLab release asks (60-github, 50-gitlab), writes to human tickets, issues, MRs/PRs and documents ask (70-jira, 60-github, 50-gitlab, 80-gdoc) and a jira create without a provenance label is denied (70-jira), sending mail is not implemented (80-gdoc), closing keywords are denied (40/41). Guide-only in v1: setting Priority, Rank, due dates or fixVersion on agent-labelled Jira tickets (70-jira allows labelled writes) and creating or pushing tags (30-git does not see tags). Whether a draft PRD, roadmap, score or release-note summary is good stays judgement (human review of the preview). /write-release-notes: its facts and renderer are golden-tested against stubbed gh, glab and jira (read verbs only); its publish step (gdoc create, a file through a PR/MR) is sensed by the gdoc, github and gitlab sections, and that it never creates a release or a tag is guide-only beyond the release asks above. The taxonomy posture (label-gated: promptless writes go only to the agent-created doc or an agent-worked PR/MR) and function (workflow) also describe the planned skills, which arrive with their suites in later parts.

## Uninstall

Kept on uninstall: _nothing_

Removes the rendered skill and the rule block; tickets, documents, milestones, branches and drafts the skills created are untouched.
<!-- generated:end -->
