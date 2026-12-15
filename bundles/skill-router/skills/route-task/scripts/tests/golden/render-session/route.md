# Route: Summarise last night's logs into a short status note

Clarity: start known, end known, path known.

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | `/plain-skill` (provider) | Reads the log files and summarises them. | the log directory the user named | a summary of the errors |
| 2 | `/example-plugin:status-note` (session, unverified) | Turns the summary into the team's status note format. (medium confidence) | a summary of the errors | a status note draft |

## Notes

- `/example-plugin:status-note` is a session skill, unverified: not in the hub catalog, the repository or the provider skills directory; check that this session lists it before the step runs.

---

A route is a recommendation drafted by an agent (route-task): the first skill runs only after your yes, and each skill keeps its own gates.
