# Strategy map: self-serve-onboarding

A draft: the human chooses the option and decides priorities, dates and commitments.

## Goal

Cut the time a new team needs to deploy its first service

## Current state

New teams open a request and wait for the platform team to create the repository, pipeline and namespace by hand.
The steps live in a wiki page that is out of date.

## End state

A new team creates a repository from a template and deploys a sample service without a platform-team ticket.

### Success criteria

| id | criterion | measure | covered by |
|---|---|---|---|
| SC1 | A team deploys its first service without a ticket | first-deploy requests to the platform team drop to zero for teams that used the template | S4, S5 |
| SC2 | The onboarding steps are documented in one place | the template's README covers every step; the wiki page redirects to it | S2 |
| SC3 | Template repositories pass the standard checks | the repository standard check reports no drift on a fresh template repository | S4 |

## Constraints

- No new paid services
- The deploy path stays through the existing GitOps repository

## Non-goals

- Migrating existing services
- Multi-region deploys

## Options

| option | summary | effort | risk | pros | cons |
|---|---|---|---|---|---|
| **O1 Template plus bootstrap (recommended)** | A template repository bootstrapped with the standard tool and a GitOps opt-in file. | M | medium | reuses existing tools; teams own their repository from day one | one template for every stack |
| O2 Self-service portal | A web portal that creates the repository, pipeline and namespace. | XL | high | guided flow | a new service to run; longer to build |
| O3 Better wiki only | Rewrite the wiki page and keep the manual steps. | S | low | no build work | still needs the platform team |

Recommended: O1 Template plus bootstrap. The recommendation is the agent's; the choice is yours.

## Phases and steps

### P1 Prove the template (now)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S1 | Spike: interview two new teams | notes on what a first service needs | now | - | - | - | two teams interviewed; A1 confirmed or rejected | manual | A1 has low confidence; everything after it relies on it. |
| S2 | Write the PRD | a PRD for the template and the opt-in file | now | S1 | SC2 | A1 | the PRD lists the template's files | `/write-prd` | Turns the interview notes into requirements. |

### P2 Build and adopt (next)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S3 | Plan the epic | an epic with child issues | next | S2 | - | - | every PRD requirement has a child | `/plan-epic` | Splits the build into reviewable pieces. |
| S4 | Build the template | a template repository and its GitOps opt-in | next | S3 | SC1, SC3 | A1, A2 | a fresh repository passes the standard check; a sample service deploys | `/work-ticket` | Implements the recommended option. |
| S5 | Onboard a pilot team | one team deployed through the template | later | S4 | SC1 | - | the pilot team deployed without a ticket | manual | Proves the end state with a real team. |

## Path map

Layers run left to right: goal, phases, steps by dependency, success criteria. Thick links are the critical path; dotted links show which criteria a step covers.

```mermaid
flowchart LR
  n__5Fgoal["Goal: Cut the time a new team needs to deploy its first s..."]
  n_P1["P1 Prove the template (now)"]
  n_P2["P2 Build and adopt (next)"]
  n_S1["S1 Spike: interview two new teams"]
  n_S2["S2 Write the PRD"]
  n_S3["S3 Plan the epic"]
  n_S4["S4 Build the template"]
  n_S5["S5 Onboard a pilot team"]
  n_SC1["SC1 A team deploys its first service without a ticket"]
  n_SC2["SC2 The onboarding steps are documented in one place"]
  n_SC3["SC3 Template repositories pass the standard checks"]
  n__5Fgoal --> n_P1
  n__5Fgoal --> n_P2
  n_P1 --> n_S1
  n_S1 ==> n_S2
  n_S2 ==> n_S3
  n_S2 -.-> n_SC2
  n_S3 ==> n_S4
  n_S4 ==> n_S5
  n_S4 -.-> n_SC1
  n_S4 -.-> n_SC3
  n_S5 -.-> n_SC1
  classDef critical stroke-width:3px
  class n_S1,n_S2,n_S3,n_S4,n_S5 critical
```

Critical path: S1 → S2 → S3 → S4 → S5

## Risks

| id | risk | likelihood | impact | mitigation | step |
|---|---|---|---|---|---|
| R1 | Teams need stacks the template does not cover | medium | high | Interview teams first and keep the template's stack list in the PRD | S1 |
| R2 | GitOps review becomes a bottleneck | low | medium | Pre-approve the opt-in file shape | S4 |

## Assumptions

| id | assumption | confidence | test step | relied on by |
|---|---|---|---|---|
| A1 | Teams accept a fixed template for their first service | low | S1 | S2, S4 |
| A2 | The GitOps repository can take one directory per new team | medium | - | S4 |
| A3 | The repository bootstrap tool covers the template's files | high | - | - |

## Decisions for the human

| id | question | options | owner |
|---|---|---|---|
| D1 | Which stack does the first template target? | Python service; Node service | human |
| D2 | Who owns the template after the pilot? | - | human |

## Open questions

1. Is the platform team available for the pilot?
2. Thanks to `@alice` for the interview list; who joins the second interview?

## Sources

- issue #42 (onboarding requests)
- the onboarding wiki page

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 Spike: interview two new teams | notes on what a first service needs | manual |
| S2 Write the PRD | a PRD for the template and the opt-in file | `/write-prd` |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
