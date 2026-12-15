# Strategy map: invoice-export

A draft: the human chooses the option and decides priorities, dates and commitments.

## Goal

Let finance export invoices; #9

## Current state

Finance copies invoice totals by hand from the web view.

## End state

Finance downloads a CSV of any month's invoices from the web view.

### Success criteria

| id | criterion | measure | covered by |
|---|---|---|---|
| SC1 | A month's invoices download as one CSV | finance confirms the export replaces the manual copy | S2 |

## Options

| option | summary | effort | risk | pros | cons |
|---|---|---|---|---|---|
| **O1 CSV button in the web view (recommended)** | Add an export button that streams CSV. | S | low | small change | no scheduling |
| O2 Nightly export job | Write a CSV to shared storage every night. | M | medium | no clicks | new job to run |

Recommended: O1 CSV button in the web view. The recommendation is the agent's; the choice is yours.

## Phases and steps

### P1 Ship the export (now)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S1 | Ticket the export | an issue labelled agent-drafted | now | - | - | - | the issue states the CSV columns | `/create-ticket` | PROJ-123, thanks `@alice` |
| S2 | Build the button | a PR with the export button | now | S1 | SC1 | - | finance downloads a test month | `/work-ticket` | Implements the recommended option. |

## Path map

Layers run left to right: goal, phases, steps by dependency, success criteria. Thick links are the critical path; dotted links show which criteria a step covers.

```mermaid
flowchart LR
  _goal["Goal: Let finance export invoices; #35;9"]
  P1["P1 Ship the export (now)"]
  S1["S1 Ticket the export"]
  S2["S2 Build the button"]
  SC1["SC1 A month's invoices download as one CSV"]
  _goal --> P1
  P1 --> S1
  S1 ==> S2
  S2 -.-> SC1
  classDef critical stroke-width:3px
  class S1,S2 critical
```

Critical path: S1 → S2

## Sources

- owner/repo#7

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 Ticket the export | an issue labelled agent-drafted | `/create-ticket` |
| S2 Build the button | a PR with the export button | `/work-ticket` |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

## Notes

- Closing keyword rewritten in goal: `resolves #9` -> `#9`.
- Closing keyword rewritten in sources[0]: `Closes owner/repo#7` -> `owner/repo#7`.
- Closing keyword rewritten in phases[0].steps[0].rationale: `Fixes PROJ-123` -> `PROJ-123`.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
