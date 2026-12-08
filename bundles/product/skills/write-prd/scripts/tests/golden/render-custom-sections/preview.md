# Preview: Shared CSV writer

Slug `shared-csv-writer`; 1 of 3 section(s) filled; 1 open question(s); 1 source(s).

## Gaps

- Who it is for: carried as 1 open question(s)
- Rollout plan: optional, left empty

## Publish (only after the user's yes)

**File** `docs/prd/shared-csv-writer.md` on a new non-default branch, delivered through a PR/MR labelled `agent-worked`:

A new path.

```sh
mkdir -p SANDBOX/repos/bare/docs/prd && cp SANDBOX/render/render-custom-sections/prd.md SANDBOX/repos/bare/docs/prd/shared-csv-writer.md
```

## PRD

# Shared CSV writer

One CSV writer that every report service reuses.

## Problem

Each service writes CSV its own way; quoting differs between them (other/lib#7).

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
