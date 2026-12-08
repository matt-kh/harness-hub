# Dry run: CSV export for reports

PRD `csv-export` ("CSV export for reports", read from `HERE/fixtures/prd-model-v1.json`): 2 requirement(s). Plan: 1 epic and 3 child issue(s) in owner/repo (GitHub).

**Nothing has been created.** After your "Create all" they are created one at a time, the epic first, each carrying the label `agent-drafted` and read back before the next; the first failure stops the run.

| # | id | summary | type | requirements | depends on | size | horizon |
|---|---|---|---|---|---|---|---|
| 1 | epic | CSV export for reports | issue (epic checklist) | R1, R2 | — | — | — |
| 2 | C1 | Add a CSV export action to every report | issue, label enhancement | R1 | — | M | now → v1.4 |
| 3 | C2 | Keep the report's number and date formats in the CSV | issue, label enhancement | R2 | C1 | S | next → v1.5 |
| 4 | C3 | Document the CSV export for report users | issue | R1, section users | C2 | S | later → v2.0 (not open in owner/repo) |

## Requirement coverage

| requirement | covered by |
|---|---|
| R1 Every report offers an export as a CSV file | C1, C3; open question |
| R2 Numbers and dates in the CSV keep the formats the report shows | C2 |

## Open questions

- **R1:** Must an export respect row-level permissions? The PRD leaves it open.

## Not set by the agent (your decisions, rule 77-product)

Every issue is created without Rank, Priority, due date and milestone, and unassigned; the agent never sets them and never starts work on them (`/work-ticket` is your call). Children mention the epic in their body; there are no native links in v1.

The horizons map to versions in `product.roadmap.buckets`. When you decide, after the creation (the report prints them again with the real numbers):

```sh
gh issue edit <C1 number> -R owner/repo --milestone v1.4
gh issue edit <C2 number> -R owner/repo --milestone v1.5
gh issue edit <C3 number> -R owner/repo --milestone v2.0
```

## Creation order

1. `epic` CSV export for reports — `SANDBOX/render/github/items/01-epic`
2. `C1` Add a CSV export action to every report — `SANDBOX/render/github/items/02-C1`
3. `C2` Keep the report's number and date formats in the CSV — `SANDBOX/render/github/items/03-C2`
4. `C3` Document the CSV export for report users — `SANDBOX/render/github/items/04-C3`

Each directory gets its `create.sh` from `render-ticket --check`; the skill runs them one at a time with `epic-progress.py` (next, record, verify).
