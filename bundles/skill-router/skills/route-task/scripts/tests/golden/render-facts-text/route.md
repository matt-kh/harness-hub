# Route: Work issue #12 and deploy the result to staging

Clarity: start known, end known, path known.

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | `/work-ticket` (hub, ticket-workflow) | Delivers the change as a PR. | issue #12 | a merged PR |
| 2 | `/deploy-app` (repo) | The repository's own deployment to staging. | a merged PR | the change running on staging.example.com |

## Notes

- `work-ticket` collides with the repository's .claude/skills/work-ticket: PROJ-123: user level wins.
- From the facts: lessons list failed; #12 was skipped
- Closing keyword rewritten in facts repo.collisions[0].effect: `fixes PROJ-123` -> `PROJ-123`.
- Closing keyword rewritten in facts warnings[0]: `closes #12` -> `#12`.

---

A route is a recommendation drafted by an agent (route-task): the first skill runs only after your yes, and each skill keeps its own gates.
