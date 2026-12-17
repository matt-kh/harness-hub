# Strategy map: layout-tie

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
| SC1 | Criterion SC1 holds | checked by hand | S1 |
| SC2 | Criterion SC2 holds | checked by hand | S14, S12 |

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
| S1 | Step S1 | the S1 deliverable | now | - | SC1 | - | S1 done | manual | Part of the path. |
| S9 | Step S9 | the S9 deliverable | now | - | - | - | S9 done | manual | Part of the path. |
| S13 | Step S13 | the S13 deliverable | now | S9 | - | - | S13 done | manual | Part of the path. |
| S14 | Step S14 | the S14 deliverable | now | S13 | SC2 | - | S14 done | manual | Part of the path. |

### P2 Phase P2 (next)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S10 | Step S10 | the S10 deliverable | next | - | - | - | S10 done | manual | Part of the path. |
| S11 | Step S11 | the S11 deliverable | next | S10 | - | - | S11 done | manual | Part of the path. |
| S12 | Step S12 | the S12 deliverable | next | S11 | SC2 | - | S12 done | manual | Part of the path. |

## Path map

Layers run left to right: goal, phases, steps by dependency, success criteria. Thick links are the critical path; dotted links show which criteria a step covers.

```mermaid
flowchart LR
  n__5Fgoal["Goal: Let finance export invoices as CSV"]
  n_P1["P1 Phase P1 (now)"]
  n_P2["P2 Phase P2 (next)"]
  n_S1["S1 Step S1"]
  n_S10["S10 Step S10"]
  n_S9["S9 Step S9"]
  n_S11["S11 Step S11"]
  n_S13["S13 Step S13"]
  n_S12["S12 Step S12"]
  n_S14["S14 Step S14"]
  n_SC1["SC1 Criterion SC1 holds"]
  n_SC2["SC2 Criterion SC2 holds"]
  n__5Fgoal --> n_P1
  n__5Fgoal --> n_P2
  n_P1 --> n_S1
  n_P1 --> n_S9
  n_P2 --> n_S10
  n_S9 ==> n_S13
  n_S10 --> n_S11
  n_S1 -.-> n_SC1
  n_S11 --> n_S12
  n_S13 ==> n_S14
  n_S12 -.-> n_SC2
  n_S14 -.-> n_SC2
  classDef critical stroke-width:3px
  class n_S9,n_S13,n_S14 critical
```

Critical path: S9 → S13 → S14

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 Step S1 | the S1 deliverable | manual |
| S9 Step S9 | the S9 deliverable | manual |
| S13 Step S13 | the S13 deliverable | manual |
| S14 Step S14 | the S14 deliverable | manual |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
