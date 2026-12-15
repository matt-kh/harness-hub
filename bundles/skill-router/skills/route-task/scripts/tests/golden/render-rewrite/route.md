# Route: Fix the totals; #9

Clarity: start known, end known, path known.

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | `/create-ticket` (hub, ticket-workflow) | PROJ-123 in the totals, thanks `@alice` | the bug report from the user | issue #12 labelled agent-drafted |
| 2 | `/work-ticket` (hub, ticket-workflow) | Implements the ticket on a branch and opens the PR. | owner/repo#7 | an open PR that mentions #12 |
| 3 | `Plan` agent (hub, core) | Only if the change turns out large: decompose it before stacking. (low confidence) | an open PR that mentions #12 | a task list for the stack |
| 4 | `/stk` (hub, stack) | Keeps the stacked parts in sync after each merge \| if the work is stacked. (medium confidence) | a task list for the stack | a stack ready for the human to merge bottom-up |

## Notes

- Closing keyword rewritten in goal: `resolves #9` -> `#9`.
- Closing keyword rewritten in chain[0].why: `Fixes PROJ-123` -> `PROJ-123`.
- Closing keyword rewritten in chain[1].input: `Closes owner/repo#7` -> `owner/repo#7`.

---

A route is a recommendation drafted by an agent (route-task): the first skill runs only after your yes, and each skill keeps its own gates.
