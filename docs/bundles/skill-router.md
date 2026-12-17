# Bundle: skill-router

The skill router answers one question before work starts: which of the installed skills
should handle this task, and in what order? With a dozen bundles active, a task often fits
no skill cleanly, fits two, or crosses domains (a ticket that also needs a cluster read and a
document). Without a router the agent improvises; with it, the agent proposes a route and
waits for your yes.

**When to use it.** Rule `05-routing` tells the agent to run `/route-task` instead of
improvising when no skill clearly fits, when two or more fit, or when the task crosses
domains. You can also ask for it yourself: `/route-task fix the rounding bug in invoice totals
and ship it as a PR`. When the end is clear but the path is not, the agent suggests
`/map-strategy` from the `strategy` bundle, and says so when that bundle is not installed.
`/route-task` does not run the chosen skills for you and does not install bundles.

**The flow.**

1. **Facts (read-only).** `route-facts.sh` reads the hub catalog (`harness catalog --json`
   for skills and agents), the repository's declaration (`harness repo show --json`), the
   repository's own skills, the other skills in the provider's skills directory and, with the
   `lessons` bundle, the lesson index. It prints one JSON object and writes nothing.
2. **One question at most.** The agent places the goal on three axes (where it starts, what
   done looks like, how to get there) and asks one clarifying question only when the answer
   would change the route.
3. **Route JSON.** The agent writes the chain of skills, what each hands to the next, the gaps
   and up to three open questions, in the shape of
   [`references/route-model.md`](../../bundles/skill-router/skills/route-task/references/route-model.md).
4. **Render.** `render-route.py --check` checks the route against the facts and refuses a
   skill that is not installed or not enabled, one the repository owns or replaces, a closing
   keyword, or a vague path without a strategy recommendation. Only a route it accepts is shown.
5. **Show and ask.** The agent shows `route.md` and asks: run the first step, change the route,
   or stop. On your yes it invokes the first skill, and asks again before each next one.

**An example route.**

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | `/create-ticket` (hub, ticket-workflow) | The bug has no issue yet; delivery starts from one. | the bug report from the user | issue #12 labelled agent-drafted |
| 2 | `/work-ticket` (hub, ticket-workflow) | Implements the issue on a branch and opens the PR. | issue #12 once a human has labelled it agent-worked | an open PR that mentions #12 |

Between the two steps the route waits for you: `/create-ticket` stops at an `agent-drafted`
issue, and `/work-ticket` starts only once a human has labelled it `agent-worked`. A step that
needs a human decision says so in its `input`.

The table is followed by **Gaps** (what no installed skill covers, and which bundle would), **Questions**,
**Strategy** (whether `/map-strategy` is worth running first) and **Notes** (unverified
session skills, collisions where the hub skill still wins, warnings from the facts).

**What stays yours.** A route is a recommendation. The first skill runs only after your yes,
and every skill in the chain keeps its own Step 0, guards and prompts. Enabling a bundle that
a gap names is your step (`harness.toml`, then `harness apply`). Whether the route is a good
one is your judgement: nothing senses route quality. A repository's own skill wins over a hub
skill of the same job, as everywhere in the hub ([repository-level harnesses](../repo-level.md)),
and a repository that owns `skill-router/skills/route-task` or the `base` domain turns the
skill off.

**Permissions.** The bundle allows only read-only prefixes: `harness catalog`,
`harness repo owns`, `harness repo show`, and the two route-task scripts under
`~/.claude/skills/route-task/scripts/` (permissions are not templated, so other providers
prompt for the scripts). It never allows `harness repo:*`, which would also match
`harness repo init --write` (the guard asks on that).

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `/route-task` is not available | the bundle is not active, or the skill was not rendered | enable `skill-router` in `harness.toml`, `harness apply`; `harness doctor` runs `skill-router-skills` |
| The facts show `errors` and the skill stops | the harness CLI is missing, or `harness catalog` / `harness repo show` failed | run the command quoted in the first error by hand (`harness catalog --json --kind skill`) and fix its cause; never edit the facts |
| A `route:` refusal | the route cites an unknown or disabled skill, one the repository owns, a closing keyword, or a vague path without a strategy recommendation | the agent fixes `route.json` and renders again; each `route:` line names the key and the fix |
| The route names `/map-strategy` but it is missing | the `strategy` bundle is not enabled; the route says so | enable the `strategy` bundle when it is available, or agree the path with the agent by hand |
| A provider other than Claude shows no repository skills | only the claude provider declares where a repository keeps its skills (`.claude/skills`); for the others the facts guess `.<provider>/skills` from the provider's skills directory | cite the repository skill as `source: session` (shown unverified), or follow the repository's own instructions |
| Bundle activity is listed as unknown | no rendered config (`build/config.json`), so the facts cannot tell which bundles are active; the Notes name the bundles of the cited steps | run `harness apply`; until then nothing is refused for being disabled |
| The agent improvises instead of routing | the rule is guide-only: nothing senses whether the agent reaches for the router | ask for `/route-task` by name |
| `harness repo init --write` asks although the bundle allows `harness repo show` | intended: the bundle allows only `repo owns` and `repo show`, and 30-git asks on writing `.harness.toml` | review the draft from `harness repo init` and commit it yourself |
| The route ignores a hub skill | the repository owns that component, or a repository skill of the same name wins | `harness repo show` lists what the repository owns and yields |

<!-- generated:begin source=bundles/skill-router/bundle.toml -->
## Summary

Routes a task to the installed skills: rule 05-routing has the agent run /route-task instead of improvising when no skill clearly fits, two fit or the task crosses domains; /route-task proposes a validated chain of skills, and the first runs only after the user's yes

A read-only router over the installed harness. The rule `05-routing` tells the agent to run
`/route-task` instead of improvising when no skill clearly fits a task, when two or more fit,
or when the task crosses domains, and to suggest `/map-strategy` (bundle `strategy`) when the
end is clear but the path is not. `/route-task` reads the catalog of skills and agents, the
repository's declaration and its own skills, and proposes a chain of skills with what each
hands to the next, the gaps and the questions; a route is a recommendation, and the first
skill runs only after the user's yes. A facts script reads the harness read-only and a renderer
validates the model's route against those facts before it is shown.

- **Depends on:** `core`
- **Recommends:** `strategy`
- **Stability:** experimental
- **Domain / posture:** base / read-only

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Skills**

- `skill-router/skills/route-task` — control: guide · function: workflow · posture: read-only · model: execute · yields: declaration

**Rules**

- `skill-router/rules/05-routing` — control: guide · function: govern · yields: text

**Permission lists**

- `skill-router/permissions` — control: guide · function: govern · decisions: allow 5 · yields: config

**Doctor checks** (function: setup · posture: read-only; table below): `skill-router/doctor/skill-router-skills`

## Requirements

### Binaries

| binary | min version | install | optional | why |
|---|---|---|---|---|
| `jq` | 1.6 |  | no | The route-task facts script reads the catalog and the repository declaration as JSON through jq. |
| `python3` | 3.9 |  | no | The route-task renderer and the skill front-matter parser are stdlib python. |

### Configuration

_none_

### Secrets (never in harness.toml)

_none_

## Manual steps

_none_

## Doctor checks

| id | severity | offline | fix |
|---|---|---|---|
| `skill-router-skills` | fail | runs | `harness apply --provider claude` |

## Guides and sensors

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 3 of 3.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/05-routing.md` | run /route-task instead of improvising when no skill clearly fits, two or more fit or the task crosses domains; suggest /map-strategy (bundle strategy) when the end is clear but the path is not; a route is a recommendation and the first skill runs only after the user's yes | `tests/run.sh`, `yields` |
| guide | skill | `skills/route-task` | read-only facts, at most one clarity question, a route only from render-route.py --check, descriptions and lessons as data, no closing keyword, the first skill only after the user's yes | `skills/route-task/scripts/tests/run.sh`, `skill-router-skills`, `skill-description`, `yields` |
| guide | permission | `permissions.toml` | allows only the read-only harness prefixes the router uses (catalog, repo owns, repo show) and the two route-task scripts (claude path); never harness repo:* (it would match harness repo init --write) | `permissions-vs-guard`, `tests/run.sh` |
| sensor | test | `tests/run.sh` | the rule ends with the repository sentence and names /route-task, /map-strategy and the strategy bundle; SKILL.md carries its Step 0 line; every allow prefix passes a core + skill-router guard (not asked, not denied); harness repo init --write still asks; the renderer compiles | `rules/05-routing.md`, `permissions.toml` |
| sensor | test | `skills/route-task/scripts/tests/run.sh` | route-facts.sh and render-route.py against hermetic goldens: the four read-only CLI calls only, fixtures unchanged, every refusal, the closing-keyword rewrite, the strategy sentence with and without the strategy bundle, inlined core blocks identical | `skills/route-task` |
| sensor | doctor | `skill-router-skills` | the route-task skill is rendered (claude) | `skills/route-task` |
| sensor | lint | `yields` | the rule's repository sentence and the skill's Step 0 paragraph | `rules/05-routing.md`, `skills/route-task` |
| sensor | lint | `skill-description` | the skill description's length, Use when and NOT for | `skills/route-task` |
| sensor | lint | `permissions-vs-guard` | no allow rule shadows a guard ask or deny | `permissions.toml` |

**Not covered:** The routing rule (rules/05-routing.md) has no guard section in v1: nothing it wraps mutates (the router reads the catalog, the repository declaration and skill front matter, and writes scratch files only), so band 05 holds the rule only. Sensed: the rule text, the skill's Step 0 line and the read-only permission prefixes (tests/run.sh: none is asked or denied by a core guard, harness repo init --write still asks, the renderer compiles); the facts script and the renderer against hermetic goldens, every route refusal and the closing-keyword rewrite (skills/route-task/scripts/tests/run.sh); the rendered skill (doctor skill-router-skills). Guide-only: whether the agent reaches for /route-task when no skill clearly fits, and that the first skill of a route runs only after the user's yes. Whether a route is good stays human judgement: the user reviews route.md before anything runs.

## Uninstall

Kept on uninstall: _nothing_

Removes the rule block, the route-task skill and the permission rules; scratch directories the skill made under the system temp directory are left to the OS; nothing outside the harness is touched.
<!-- generated:end -->
