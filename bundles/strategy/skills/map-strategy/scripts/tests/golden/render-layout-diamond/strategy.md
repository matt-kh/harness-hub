# Strategy map: layout-diamond

A draft: the human chooses the option and decides priorities, dates and commitments.

## Goal

Let finance export invoices as CSV

## Current state

Finance copies invoice totals by hand from the web view.

## End state

Finance downloads a CSV of any month's invoices from the web view.

### Success criteria

| id | criterion | measure | covered by |
|---|---|---|---|
| SC1 | Criterion SC1 holds | checked by hand | S4 |

## Options

| option | summary | effort | risk | pros | cons |
|---|---|---|---|---|---|
| **O1 CSV button in the web view (recommended)** | Add an export button that streams CSV. | S | low | small change | no scheduling |
| O2 Nightly export job | Write a CSV to shared storage every night. | M | medium | no clicks | new job to run |

Recommended: O1 CSV button in the web view. The recommendation is the agent's; the choice is yours.

## Phases and steps

### P1 Phase P1 (now)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S1 | Step S1 | the S1 deliverable | now | - | - | - | S1 done | manual | Part of the path. |
| S2 | Step S2 | the S2 deliverable | now | S1 | - | - | S2 done | manual | Part of the path. |
| S3 | Step S3 | the S3 deliverable | now | S1 | - | - | S3 done | manual | Part of the path. |
| S4 | Step S4 | the S4 deliverable | now | S2, S3 | SC1 | - | S4 done | manual | Part of the path. |

## Path map

Layers run left to right: goal, phases, steps by dependency, success criteria. Thick links are the critical path; dotted links show which criteria a step covers.

```mermaid
flowchart LR
  n__5Fgoal["Goal: Let finance export invoices as CSV"]
  n_P1["P1 Phase P1 (now)"]
  n_S1["S1 Step S1"]
  n_S2["S2 Step S2"]
  n_S3["S3 Step S3"]
  n_S4["S4 Step S4"]
  n_SC1["SC1 Criterion SC1 holds"]
  n__5Fgoal --> n_P1
  n_P1 --> n_S1
  n_S1 ==> n_S2
  n_S1 --> n_S3
  n_S2 ==> n_S4
  n_S3 --> n_S4
  n_S4 -.-> n_SC1
  classDef critical stroke-width:3px
  class n_S1,n_S2,n_S4 critical
```

Critical path: S1 → S2 → S4

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 Step S1 | the S1 deliverable | manual |
| S2 Step S2 | the S2 deliverable | manual |
| S3 Step S3 | the S3 deliverable | manual |
| S4 Step S4 | the S4 deliverable | manual |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
