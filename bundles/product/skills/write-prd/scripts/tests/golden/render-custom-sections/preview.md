# Preview: Shared CSV writer

Slug `shared-csv-writer`; 1 of 3 section(s) filled; 0 requirement(s); 1 open question(s); 1 source(s).

## Gaps

- Who it is for: carried as 1 open question(s)
- Rollout plan: optional, left empty

## Publish (only after the user's yes)

**File** `docs/prd/shared-csv-writer.md` and `docs/prd/shared-csv-writer.json` on a new non-default branch, delivered through a PR/MR labelled `agent-worked`:

A new path.

```sh
git -C SANDBOX/repos/bare switch -c prd-shared-csv-writer
mkdir -p SANDBOX/repos/bare/docs/prd && cp SANDBOX/render/render-custom-sections/prd.md SANDBOX/repos/bare/docs/prd/shared-csv-writer.md && cp SANDBOX/render/render-custom-sections/prd.json SANDBOX/repos/bare/docs/prd/shared-csv-writer.json
```

Commit both files (imperative subject, no ticket key, no closing keyword) and deliver them the way the repository delivers changes.

## PRD

# Shared CSV writer

One shared CSV writer the report services can reuse.

## Problem

Each report service writes CSV its own way and the quoting differs between them (other/lib#7).

## Who it is for

_Open: see the open questions._

## Rollout plan

_Not covered yet._

## Open questions

- **Who it is for:** Which services adopt it first?

## Sources

- [other/lib#7](https://github.com/other/lib/issues/7): Shared CSV writer

---

Drafted by an agent (write-prd) from 1 source; a draft for review, not an approved requirement.
