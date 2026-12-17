# Strategy map: layout-disconnected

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
| SC1 | Criterion SC1 holds | checked by hand | S2 |
| SC2 | Criterion SC2 holds | checked by hand | S5 |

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
| S2 | Step S2 | the S2 deliverable | now | S1 | SC1 | - | S2 done | manual | Part of the path. |

### P2 Phase P2 (next)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S3 | Step S3 | the S3 deliverable | next | - | - | - | S3 done | manual | Part of the path. |
| S4 | Step S4 | the S4 deliverable | next | S3 | - | - | S4 done | manual | Part of the path. |
| S5 | Step S5 | the S5 deliverable | next | S4 | SC2 | - | S5 done | manual | Part of the path. |

## Path map

Layers run left to right: goal, phases, steps by dependency, success criteria. Thick links are the critical path; dotted links show which criteria a step covers.

```mermaid
flowchart LR
  n__5Fgoal["Goal: Let finance export invoices as CSV"]
  n_P1["P1 Phase P1 (now)"]
  n_P2["P2 Phase P2 (next)"]
  n_S1["S1 Step S1"]
  n_S3["S3 Step S3"]
  n_S2["S2 Step S2"]
  n_S4["S4 Step S4"]
  n_S5["S5 Step S5"]
  n_SC1["SC1 Criterion SC1 holds"]
  n_SC2["SC2 Criterion SC2 holds"]
  n__5Fgoal --> n_P1
  n__5Fgoal --> n_P2
  n_P1 --> n_S1
  n_P2 --> n_S3
  n_S1 --> n_S2
  n_S3 ==> n_S4
  n_S4 ==> n_S5
  n_S2 -.-> n_SC1
  n_S5 -.-> n_SC2
  classDef critical stroke-width:3px
  class n_S3,n_S4,n_S5 critical
```

Critical path: S3 → S4 → S5

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 Step S1 | the S1 deliverable | manual |
| S2 Step S2 | the S2 deliverable | manual |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
