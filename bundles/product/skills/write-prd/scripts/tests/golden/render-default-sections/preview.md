# Preview: CSV export for reports

Slug `csv-export`; 5 of 6 section(s) filled; 2 open question(s); 1 source(s).

## Gaps

- Success metrics: carried as 1 open question(s)

## Publish (only after the user's yes)

**Google Doc** (a new document, stamped `agent_provenance=agent-created` by the create):

```sh
gdoc create 'CSV export for reports' --from SANDBOX/render/render-default-sections/prd.md
```

A revision goes only into that same document, after its marker reads `agent-created`:

```sh
gdoc meta <ID> | jq -r .properties.agent_provenance   # must print agent-created
gdoc import <ID> SANDBOX/render/render-default-sections/prd.md
```

**File** `docs/prd/csv-export.md` on a new non-default branch, delivered through a PR/MR labelled `agent-worked`:

It already exists (CSV export for reports): replace it only after the user agrees; else choose another slug.

```sh
mkdir -p SANDBOX/repos/prd/docs/prd && cp SANDBOX/render/render-default-sections/prd.md SANDBOX/repos/prd/docs/prd/csv-export.md
```

## PRD

# CSV export for reports

Report users can export any report as a CSV file and work with the numbers in a spreadsheet, without copying tables by hand.

## Problem

Report users copy tables into spreadsheets by hand, and the number formats break on the way (PROJ-123).
Finance asked for an export twice this quarter.

## Users

- Finance analysts who reconcile monthly totals
- Team leads who share report numbers in reviews

## Goals

- Export any report as CSV in one step
- Keep number and date formats as the report shows them

## Non-goals

- Excel (.xlsx) export
- Scheduled exports by mail

## Success metrics

_Open: see the open questions._

## Open questions

To settle before the epic is broken down.

- **Success metrics:** Which signal says the export works: exports per week, or fewer manual-copy support requests?
- Must an export respect row-level permissions? The data team (`@data-team`) owns them.

## Sources

- [PROJ-123](https://jira.example.com/browse/PROJ-123): CSV export for reports

---

Drafted by an agent (write-prd) from 1 source; a draft for review, not an approved requirement.
