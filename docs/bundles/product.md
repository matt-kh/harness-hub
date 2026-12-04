# Bundle: product

Product work for engineers who also own requirements, roadmaps and releases: a workflow layer
over the tracker, SCM and workspace bundles you already run (`jira`, `github`, `gitlab`,
`gdoc`). It adds no new client and no new write path. Every write goes through those CLIs and
their guard sections, so the label gates, the provenance markers and the closing-keyword denies
apply unchanged.

Who it is for: an engineer or tech lead who writes the PRD, breaks the epic down, keeps the
roadmap and writes the release notes next to the code. The agent drafts; you decide.

**Agents draft, humans decide.** The rule (`77-product`) keeps priorities, roadmap and due
dates, Jira Rank and Priority, and every publication with you: tags, GitHub/GitLab releases,
sending mail. Every artefact the agent creates carries a provenance label or marker
(`agent-drafted` on tickets and issues, the Drive marker `agent_provenance` on documents).
Closing keywords it finds in source text are written as plain mentions.

Planned skills, arriving in the following parts of the work (#124):

- **`/write-release-notes`** — release notes from the merged MRs/PRs and closed issues between
  two refs, grouped by `product.release_notes.categories`; a draft, never a published release.
- **`/write-prd`** — a product requirement document in the sections of `product.prd_sections`,
  drafted from a ticket, an issue or notes, as a Google Doc or Markdown.
- **`/plan-epic`** — an epic broken down into drafted child tickets or issues, placed on the
  roadmap horizons of `product.roadmap.buckets` (now, next, later).
- **`/prioritise`** — a backlog scored with `product.prioritisation.model` (RICE), inputs
  shown so you can change one and re-rank; the agent never writes Rank or Priority.

This release ships the rule, the four config keys, the doctor checks that validate them and
the guard band `77` reservation (no guard section in v1: the jira `70`, gdoc `80`, github `60`
and gitlab `50` sections already sense every write).

Needs **one tracker** (`jira` or `github`); the bundle refuses to resolve otherwise
(`any_of`). `gitlab`, `gdoc` and `ticket-workflow` are recommended. A repository that runs its
own product workflow declares `[owns] domains = ["product"]` in `.harness.toml`, and the rule
yields there ([repository-level harnesses](../repo-level.md)).

## Configuration

```toml
[product]
prd_sections = [
  { id = "problem", heading = "Problem", required = true },
  { id = "users", heading = "Users", required = true },
  { id = "rollout", heading = "Rollout plan", required = false },
]

[product.release_notes]
categories = { enhancement = "Added", bug = "Fixed", security = "Security" }

[product.prioritisation]
model = "rice"

[product.roadmap]
buckets = { now = ["1.4.0"], next = ["1.5.0"], later = [] }
```

`prd_sections` and each roadmap bucket replace the default whole; `categories` merges with the
default label by label. Full descriptions: [config schema](../reference/config-schema.md).

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| "no tracker bundle active" during bootstrap | `any_of` unmet | enable `jira` or `github` |
| `harness doctor`: product-tracker fails | neither `jira` nor `gh` is on PATH | activate the `jira` or `github` bundle (`hub.bundles`), then `harness apply` |
| `harness doctor`: product-config fails | a `[product]` value is malformed; the first line names the key | fix that key in `harness.toml` as the message says, then `harness apply` and `harness doctor` |
| product-config says the config could not be read as JSON | a templated value broke the JSON, e.g. a quote in `product.prioritisation.model` | use one of the listed models; headings may contain any text |
| A release-note label you removed still appears | `categories` merges with the default key by key | set that label's heading explicitly, or name the default labels you want under other headings |
| The rule does not appear in one repository | the repository owns domain `product` or has its own instructions | expected: repository-level conventions win (`harness repo`) |

<!-- generated:begin source=bundles/product/bundle.toml -->
## Summary

Product work for engineers: PRDs, epic breakdown and roadmap, prioritisation and release notes, drafted by the agent over jira, gh, glab and gdoc; humans decide

A workflow layer over the tracker, SCM and workspace clients (`jira`, `github`, `gitlab`,
`gdoc`) for engineers who also do product work: product requirement documents, breaking an
epic down and placing it on a roadmap, prioritising a backlog, and release notes. The agent
drafts every artefact with an agent-* provenance label or marker; humans decide priorities,
roadmap dates, Jira Rank and Priority, and every publication (tags, GitHub releases, sending
mail). Four skills are planned: `/write-release-notes`, `/write-prd`, `/plan-epic` and
`/prioritise`; this release ships the rule, the config keys and their doctor checks. The
skills check the CLI they need at preflight and name the missing bundle instead of improvising.

- **Depends on:** `core`
- **Recommends:** `jira`, `github`, `gitlab`, `gdoc`, `ticket-workflow`
- **Needs one of:** `jira`, `github`
- **Stability:** experimental
- **Domain / posture:** product / label-gated

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Rules**

- `product/rules/77-product` — control: guide · function: govern · yields: text

**Permission lists**

- `product/permissions` — function: govern · decisions: empty (no rules) · yields: config

**Doctor checks** (function: setup · posture: read-only; table below): `product/doctor/product-config`, `product/doctor/product-tracker`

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
| `product.prioritisation.model` | string | no | `"rice"` | Scoring model /prioritise drafts scores with: rice = (Reach x Impact x Confidence) / Effort. The scores are a draft for the human; the agent never writes Jira Rank or Priority. |
| `product.release_notes.categories` | object | no | `{"enhancement": "Added", "bug": "Fixed", "documentation": "Documentation"}` | Release-note sections by label: each key is an issue or MR/PR label (or Jira issue type), each value the heading /write-release-notes files matching items under, in the order written. Items with no matching label go under Other. Merged key by key with the default: set a label to change its heading or add one. |
| `product.roadmap.buckets` | object | no | `{"now": [], "next": [], "later": []}` | Roadmap horizons for /plan-epic: exactly the keys now, next and later, each an array of Jira fixVersion or GitHub/GitLab milestone names that belong to that horizon. Empty arrays (the default) mean the skill asks which horizon an epic targets. Dates stay a human decision. |

### Secrets (never in harness.toml)

_none_

## Manual steps

_none_

## Doctor checks

| id | severity | offline | fix |
|---|---|---|---|
| `product-tracker` | fail | runs | `Activate the jira or github bundle next to product (hub.bundles) and run harness apply` |
| `product-config` | fail | runs | `Edit the [product] keys in harness.toml named in the first line above (see docs/bundles/product.md), then harness apply and harness doctor` |

## Guides and sensors

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 1 of 1.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/77-product.md` | agents draft, humans decide priorities, dates, rank and publication; provenance labels on every created artefact; closing keywords rewritten to mentions | `doctor_checks`, `tests/run.sh`, `yields` |
| sensor | doctor | `doctor_checks` | a tracker CLI on PATH (product-tracker); the product.* config is valid (product-config, lib/check-config.sh) | `rules/77-product.md` |
| sensor | test | `tests/run.sh` | lib/check-config.sh per input: valid defaults and overrides, unknown model, bad bucket key or value, non-map categories, empty or malformed PRD sections, unparsable input | `rules/77-product.md` |
| sensor | lint | `yields` | the rule's repository sentence | `rules/77-product.md` |

**Not covered:** The product rule (rules/77-product.md) has no guard section in v1: every write it governs goes through the jira, gdoc, github and gitlab CLIs, whose guard sections (70-jira, 80-gdoc, 60-github, 50-gitlab, plus the 40/41 closing-keyword sections) sense them; band 77 is reserved. Whether a draft PRD, roadmap or score is good stays judgement (human review). The skills and their suites arrive in later parts.

## Uninstall

Kept on uninstall: _nothing_

Removes the rule block; tickets, documents, milestones and drafts the skills created are untouched.
<!-- generated:end -->
