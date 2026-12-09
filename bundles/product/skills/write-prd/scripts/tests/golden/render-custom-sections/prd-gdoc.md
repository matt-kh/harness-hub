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

## Machine-readable model (write-prd)

```json
{
  "open_questions": [
    {
      "question": "Which services adopt it first?",
      "section": "users"
    }
  ],
  "prd_model": 1,
  "sections": {
    "problem": {
      "body": "Each report service writes CSV its own way and the quoting differs between them (other/lib#7)."
    },
    "users": {
      "body": ""
    }
  },
  "slug": "shared-csv-writer",
  "sources": [
    {
      "ref": "other/lib#7",
      "title": "Shared CSV writer",
      "url": "https://github.com/other/lib/issues/7"
    }
  ],
  "summary": "One shared CSV writer the report services can reuse.",
  "title": "Shared CSV writer"
}
```
