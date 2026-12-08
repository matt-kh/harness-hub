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
- doc00000000000000000000001: CSV export: kickoff notes

---

Drafted by an agent (write-prd) from 2 sources; a draft for review, not an approved requirement.

## Machine-readable model (write-prd)

```json
{
  "open_questions": [
    {
      "question": "Which signal says the export works? The ticket names none.",
      "section": "success_metrics"
    },
    {
      "question": "Must an export respect row-level permissions? The ticket does not say."
    }
  ],
  "prd_model": 1,
  "requirements": [
    {
      "acceptance": [
        "The CSV holds the rows and columns the report shows"
      ],
      "id": "R1",
      "section": "goals",
      "text": "Every report offers an export as a CSV file"
    },
    {
      "id": "R2",
      "section": "goals",
      "text": "Numbers and dates in the CSV keep the formats the report shows"
    }
  ],
  "sections": {
    "goals": {
      "body": "",
      "items": [
        "Export any report as CSV",
        "Keep the number and date formats the report shows"
      ]
    },
    "non_goals": {
      "body": "",
      "items": [
        "Excel (.xlsx) files"
      ]
    },
    "open_questions": {
      "body": "To settle before the epic is broken down."
    },
    "problem": {
      "body": "Report users copy tables into spreadsheets by hand, and the number formats break on the way (PROJ-123)."
    },
    "success_metrics": {
      "body": ""
    },
    "users": {
      "body": "",
      "items": [
        "Finance analysts, who asked for a CSV export twice this quarter",
        "Team leads, for their review decks"
      ]
    }
  },
  "slug": "csv-export",
  "sources": [
    {
      "ref": "PROJ-123",
      "title": "CSV export for reports",
      "url": "https://jira.example.com/browse/PROJ-123"
    },
    {
      "ref": "doc00000000000000000000001",
      "title": "CSV export: kickoff notes"
    }
  ],
  "summary": "Report users can export any report as a CSV file instead of copying tables into spreadsheets by hand.",
  "title": "CSV export for reports"
}
```
