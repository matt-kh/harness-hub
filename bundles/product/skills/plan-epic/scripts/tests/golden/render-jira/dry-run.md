# Dry run: CSV export for reports

PRD `csv-export` ("CSV export for reports", read from `HERE/fixtures/prd-model-v1.json`): 2 requirement(s). Plan: 1 epic and 3 child ticket(s) in PROJ (Jira).

**Nothing has been created.** After your "Create all" they are created one at a time, the epic first, each carrying the label `agent-drafted` and read back before the next; the first failure stops the run.

| # | id | summary | type | requirements | depends on | size | horizon |
|---|---|---|---|---|---|---|---|
| 1 | epic | CSV export for reports | Epic | R1, R2 | — | — | — |
| 2 | C1 | Add a CSV export action to every report | Story | R1 | — | M | now → 1.4.0 |
| 3 | C2 | Keep the report's number and date formats in the CSV | Story | R2 | C1 | S | next → 1.5.0, 1.6.0 (not open in PROJ) |
| 4 | C3 | Document the CSV export for report users | Task | R1, section users | C2 | S | later → 2.0.0 |

## Requirement coverage

| requirement | covered by |
|---|---|
| R1 Every report offers an export as a CSV file | C1, C3; open question |
| R2 Numbers and dates in the CSV keep the formats the report shows | C2 |

## Open questions

- **R1:** Must an export respect row-level permissions? The PRD leaves it open.

## Not set by the agent (your decisions, rule 77-product)

Every ticket is created without Rank, Priority, due date and fixVersion, and unassigned; the agent never sets them and never starts work on them (`/work-ticket` is your call). Children mention the epic in their body; there are no native links in v1.

The horizons map to versions in `product.roadmap.buckets`. When you decide, after the creation (the report prints them again with the real keys):

```sh
jira set <C1 key> fixVersions '[{"name":"1.4.0"}]'
jira set <C2 key> fixVersions '[{"name":"1.5.0"}]'   # one of: 1.5.0, 1.6.0
jira set <C2 key> fixVersions '[{"name":"1.6.0"}]'   # one of: 1.5.0, 1.6.0
jira set <C3 key> fixVersions '[{"name":"2.0.0"}]'
```

## Creation order

1. `epic` CSV export for reports — `SANDBOX/render/jira/items/01-epic`
2. `C1` Add a CSV export action to every report — `SANDBOX/render/jira/items/02-C1`
3. `C2` Keep the report's number and date formats in the CSV — `SANDBOX/render/jira/items/03-C2`
4. `C3` Document the CSV export for report users — `SANDBOX/render/jira/items/04-C3`

`epic-progress.py render` writes each directory's `create.sh` and body with `render-ticket --check` (the bodies follow below); the skill runs them one at a time with `epic-progress.py` (next, record, verify).

## Bodies

Exactly the text each create posts (render-ticket's output). Before the children are created their mention of the epic is filled in with its key; nothing else changes.

### 1. `epic` CSV export for reports

```text
*Goal:* Report users export any report as a CSV file instead of copying tables into spreadsheets by hand. Breaks down the PRD "CSV export for reports" (csv-export); requirements R1, R2.

*Open questions:*
 # Must an export respect row-level permissions? The PRD leaves it open. (R1)

*Scope:*
 # Every report offers an export as a CSV file
 # Numbers and dates in the CSV keep the formats the report shows

*Child work (to be split into tickets):*
 # C1 Add a CSV export action to every report
 # C2 Keep the report's number and date formats in the CSV
 # C3 Document the CSV export for report users

*Out of scope:*
 # Excel (.xlsx) files

----
Drafted by Claude Code (create-ticket) for dev on 2026-12-08 — review and edit freely.
```

### 2. `C1` Add a CSV export action to every report

```text
*Context:* Each report gets an Export CSV action that downloads the rows and columns the report shows. Part of the epic created first by this plan (its key is filled in when it is created) for the PRD "CSV export for reports" (csv-export); implements requirements R1. Draft size: M. Proposed horizon: now (the fixVersion is the human's decision).

*Acceptance criteria:*
 # The CSV holds the rows and columns the report shows

----
Drafted by Claude Code (create-ticket) for dev on 2026-12-08 — review and edit freely.
```

### 3. `C2` Keep the report's number and date formats in the CSV

```text
*Context:* The export writes numbers and dates the way the report shows them, not in a raw format. Part of the epic created first by this plan (its key is filled in when it is created) for the PRD "CSV export for reports" (csv-export); implements requirements R2. Depends on C1 (Add a CSV export action to every report). Draft size: S. Proposed horizon: next (the fixVersion is the human's decision).

*Acceptance criteria:*
 # Numbers and dates in the CSV keep the formats the report shows

----
Drafted by Claude Code (create-ticket) for dev on 2026-12-08 — review and edit freely.
```

### 4. `C3` Document the CSV export for report users

```text
*Context:* The report help page explains the export and the formats it keeps. Part of the epic created first by this plan (its key is filled in when it is created) for the PRD "CSV export for reports" (csv-export); implements requirements R1; sections users. Depends on C2 (Keep the report's number and date formats in the CSV). Draft size: S. Proposed horizon: later (the fixVersion is the human's decision).

*Acceptance criteria:*
 # The help page names the export and the formats it keeps

----
Drafted by Claude Code (create-ticket) for dev on 2026-12-08 — review and edit freely.
```
