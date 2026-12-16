# Strategy map: layout-fanout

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
| SC1 | Criterion SC1 holds | checked by hand | S3, S5, S7, S9 |
| SC2 | Criterion SC2 holds | checked by hand | S2, S4, S6, S8 |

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

### P2 Phase P2 (next)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S2 | Step S2 | the S2 deliverable | next | S1 | SC2 | - | S2 done | manual | Part of the path. |
| S3 | Step S3 | the S3 deliverable | next | S1 | SC1 | - | S3 done | manual | Part of the path. |
| S4 | Step S4 | the S4 deliverable | next | S1 | SC2 | - | S4 done | manual | Part of the path. |
| S5 | Step S5 | the S5 deliverable | next | S1 | SC1 | - | S5 done | manual | Part of the path. |
| S6 | Step S6 | the S6 deliverable | next | S1 | SC2 | - | S6 done | manual | Part of the path. |
| S7 | Step S7 | the S7 deliverable | next | S1 | SC1 | - | S7 done | manual | Part of the path. |
| S8 | Step S8 | the S8 deliverable | next | S1 | SC2 | - | S8 done | manual | Part of the path. |
| S9 | Step S9 | the S9 deliverable | next | S1 | SC1 | - | S9 done | manual | Part of the path. |

## Path map

Layers run left to right: goal, phases, steps by dependency, success criteria. Thick links are the critical path; dotted links show which criteria a step covers.

```mermaid
flowchart LR
  n__5Fgoal["Goal: Let finance export invoices as CSV"]
  n_P1["P1 Phase P1 (now)"]
  n_P2["P2 Phase P2 (next)"]
  n_S1["S1 Step S1"]
  n_S2["S2 Step S2"]
  n_S4["S4 Step S4"]
  n_S6["S6 Step S6"]
  n_S8["S8 Step S8"]
  n_S3["S3 Step S3"]
  n_S5["S5 Step S5"]
  n_S7["S7 Step S7"]
  n_S9["S9 Step S9"]
  n_SC2["SC2 Criterion SC2 holds"]
  n_SC1["SC1 Criterion SC1 holds"]
  n__5Fgoal --> n_P1
  n__5Fgoal --> n_P2
  n_P1 --> n_S1
  n_S1 ==> n_S2
  n_S1 --> n_S3
  n_S1 --> n_S4
  n_S1 --> n_S5
  n_S1 --> n_S6
  n_S1 --> n_S7
  n_S1 --> n_S8
  n_S1 --> n_S9
  n_S2 -.-> n_SC2
  n_S3 -.-> n_SC1
  n_S4 -.-> n_SC2
  n_S5 -.-> n_SC1
  n_S6 -.-> n_SC2
  n_S7 -.-> n_SC1
  n_S8 -.-> n_SC2
  n_S9 -.-> n_SC1
  classDef critical stroke-width:3px
  class n_S1,n_S2 critical
```

Critical path: S1 → S2

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 Step S1 | the S1 deliverable | manual |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
