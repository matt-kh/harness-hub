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

Each directory gets its `create.sh` from `render-ticket --check`; the skill runs them one at a time with `epic-progress.py` (next, record, verify).
