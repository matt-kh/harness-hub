# Strategy map: invoice-export

A draft: the human chooses the option and decides priorities, dates and commitments.

## Goal

Let finance export invoices as CSV

## Current state

Finance copies invoice totals by hand from the web view.

## End state

Finance downloads a CSV of any month's invoices from the web view, and receives one by mail each month.

### Success criteria

| id | criterion | measure | covered by |
|---|---|---|---|
| SC1 | A month's invoices download as one CSV | finance confirms the export replaces the manual copy | S2 |
| SC2 | The monthly CSV arrives without a click | finance receives the CSV on the first working day of the month | S4 |

## Non-goals

- PDF exports

## Options

| option | summary | effort | risk | pros | cons |
|---|---|---|---|---|---|
| O1 CSV button in the web view | Add an export button that streams CSV. | S | low | small change | no scheduling |
| O2 Nightly export job | Write a CSV to shared storage every night. | M | medium | no clicks | new job to run |
| **O3 Button plus monthly mail (recommended)** | The export button, and a monthly job that mails the same CSV. | M | medium | covers both needs; one CSV writer | a scheduled job |

Recommended: O3 Button plus monthly mail. The recommendation is the agent's; the choice is yours.

## Phases and steps

### P1 Ship the export (now)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S1 | Ticket the export | an issue labelled agent-drafted | now | - | - | - | the issue states the CSV columns | `/create-ticket` | The work has no ticket yet. |
| S2 | Build the button | a PR with the export button | now | S1 | SC1 | - | finance downloads a test month | `/work-ticket` | The button is the shared CSV writer. |

### P2 Monthly mail (next)

| step | title | deliverable | horizon | depends on | covers | relies on | exit criteria | next skill | rationale |
|---|---|---|---|---|---|---|---|---|---|
| S3 | Spike: mail a test CSV | a test mail with a month's CSV attached | next | S2 | - | - | the relay delivered the attachment | manual | A1 has low confidence. |
| S4 | Schedule the monthly mail | a PR with the monthly job | next | S3 | SC2 | A1 | finance received a test month | `/work-ticket` | Delivers the scheduled half of the option. |

## Risks

| id | risk | likelihood | impact | mitigation | step |
|---|---|---|---|---|---|
| R1 | The relay strips attachments | low | medium | Fall back to a link to shared storage | S3 |

## Assumptions

| id | assumption | confidence | test step | relied on by |
|---|---|---|---|---|
| A1 | The mail relay accepts attachments of a month's CSV | low | S3 | S4 |

## Decisions for the human

| id | question | options | owner |
|---|---|---|---|
| D1 | Which mailbox receives the monthly CSV? | the finance team list; a named person | human |

## Sources

- finance's request in the review of the first map

## Hand-off

| step | deliverable | next skill |
|---|---|---|
| S1 Ticket the export | an issue labelled agent-drafted | `/create-ticket` |
| S2 Build the button | a PR with the export button | `/work-ticket` |

These commands are printed, not run: each starts only after your yes, and each skill keeps its own gates.

---

A strategy map is a draft written by an agent (map-strategy): the human chooses the option and decides priorities, dates and commitments; no hand-off command runs without your yes.
