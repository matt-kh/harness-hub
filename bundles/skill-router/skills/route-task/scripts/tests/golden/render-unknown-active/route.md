# Route: Plan and deliver the export feature

Clarity: start known, end known, path known.

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | `Plan` agent (hub, core) | Breaks the feature into parts. | the feature request | a task list |
| 2 | `/work-ticket` (hub, ticket-workflow) | Delivers the parts. | a task list | open PRs |

## Notes

- Whether the `core` bundle is enabled is unknown (no rendered config): `Plan` may not be installed; run `harness apply` to render the config, then route again.
- Whether the `ticket-workflow` bundle is enabled is unknown (no rendered config): `work-ticket` may not be installed; run `harness apply` to render the config, then route again.
- From the facts: no rendered config (HARNESS_CONFIG_JSON or <hub>/build/config.json): active bundles are unknown; run `harness apply` to render it

---

A route is a recommendation drafted by an agent (route-task): the first skill runs only after your yes, and each skill keeps its own gates.
