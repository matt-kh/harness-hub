# Route: Deliver the parser fix and then its follow-up ticket

Clarity: start known, end known, path known.

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | `/work-ticket` (hub, ticket-workflow) | Delivers the parser fix. | issue #12 | an open PR for #12 |
| 2 | `/create-ticket` (hub, ticket-workflow) | The review asked for a follow-up. | an open PR for #12 | issue #13 labelled agent-drafted |
| 3 | `/work-ticket` (hub, ticket-workflow) again: a second ticket, worked after the first is in review | Delivers the follow-up. (medium confidence) | issue #13 labelled agent-drafted | an open PR for #13 |

---

A route is a recommendation drafted by an agent (route-task): the first skill runs only after your yes, and each skill keeps its own gates.
