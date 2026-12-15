# Route: Fix the rounding bug in invoice totals and deliver it as a reviewed pull request

Clarity: start known, end known, path known.

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | `/create-ticket` (hub, ticket-workflow) | The bug has no ticket yet; the delivery flow starts from one. | the bug report from the user | issue #12 labelled agent-drafted |
| 2 | `/work-ticket` (hub, ticket-workflow) | Implements the ticket on a branch and opens the PR. | issue #12 once a human has labelled it agent-worked | an open PR that mentions #12 |
| 3 | `Plan` agent (hub, core) | Only if the change turns out large: decompose it before stacking. (low confidence) | an open PR that mentions #12 | a task list for the stack |
| 4 | `/stk` (hub, stack) | Keeps the stacked parts in sync after each merge \| if the work is stacked. (medium confidence) | a task list for the stack | a stack ready for the human to merge bottom-up |

---

A route is a recommendation drafted by an agent (route-task): the first skill runs only after your yes, and each skill keeps its own gates.
