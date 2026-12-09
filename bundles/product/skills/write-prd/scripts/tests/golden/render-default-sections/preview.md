# Preview: CSV export for reports

Slug `csv-export`; 5 of 6 section(s) filled; 2 requirement(s); 2 open question(s); 1 source(s).

## Gaps

- Success metrics: carried as 1 open question(s)

## Publish (only after the user's yes)

**Google Doc** (a new document, stamped `agent_provenance=agent-created` by the create):

```sh
gdoc create 'CSV export for reports' --from SANDBOX/render/render-default-sections/prd-gdoc.md
```

A later revision: gather the facts with `prd-facts.sh --target '<ID>'` and render again; the import is offered only into a write-prd document carrying `agent-created`.

**File** `docs/prd/csv-export.md` and `docs/prd/csv-export.json` on a new non-default branch, delivered through a PR/MR labelled `agent-worked`:

It already exists (CSV export for reports): replace it only after the user agrees; else choose another slug.

You are on the default branch (main): create the branch first; never commit to main.

```sh
git -C SANDBOX/repos/prd switch -c prd-csv-export
mkdir -p SANDBOX/repos/prd/docs/prd && cp SANDBOX/render/render-default-sections/prd.md SANDBOX/repos/prd/docs/prd/csv-export.md && cp SANDBOX/render/render-default-sections/prd.json SANDBOX/repos/prd/docs/prd/csv-export.json
```

Commit both files (imperative subject, no ticket key, no closing keyword) and deliver them the way the repository delivers changes.

## PRD

# CSV export for reports

Report users can export any report as a CSV file instead of copying tables into spreadsheets by hand.

## Problem

Report users copy tables into spreadsheets by hand, and the number formats break on the way (PROJ-123).

## Users

- Finance analysts, who asked for a CSV export twice this quarter
- Team leads, for their review decks

## Goals

- Export any report as CSV
- Keep the number and date formats the report shows

## Non-goals

- Excel (.xlsx) files

## Success metrics

_Open: see the open questions._

## Open questions

To settle before the epic is broken down.

- **Success metrics:** Which signal says the export works? The ticket names none.
- Must an export respect row-level permissions? The ticket does not say.

## Requirements

- **R1** Every report offers an export as a CSV file _(Goals)_
  - Acceptance: The CSV holds the rows and columns the report shows
- **R2** Numbers and dates in the CSV keep the formats the report shows _(Goals)_

## Sources

- [PROJ-123](https://jira.example.com/browse/PROJ-123): CSV export for reports

---

Drafted by an agent (write-prd) from 1 source; a draft for review, not an approved requirement.
