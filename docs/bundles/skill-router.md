# Bundle: skill-router

The skill router answers one question before work starts: which of the installed skills
should handle this task, and in what order? With a dozen bundles active, a task often fits
no skill cleanly, fits two, or crosses domains (a ticket that also needs a cluster read and a
document). Without a router the agent improvises; with it, the agent proposes a route and
waits for your yes.

**When it applies.** Rule `05-routing` tells the agent to run `/route-task` instead of
improvising when no skill clearly fits, when two or more fit, or when the task crosses
domains. When the end is clear but the path is not, the agent suggests `/map-strategy` from
the `strategy` bundle, and says so when that bundle is not installed.

**The flow.** `/route-task` arrives with the skill in a later part of this bundle. It reads
the installed harness read-only (`harness catalog`, `harness repo show`, the repository's own
skills and the skills in the provider's skills directory), asks at most one clarifying
question, and writes a route:

| step | skill | why | input | output |
|---|---|---|---|---|
| 1 | the first skill | one line | the goal | what it hands on |
| 2 | the next skill | one line | the previous output | what it hands on |

followed by the gaps (what no installed skill covers, and which bundle would), open
questions and whether `/map-strategy` is worth running first.

**What stays yours.** A route is a recommendation. The first skill runs only after your yes,
and every skill in the chain keeps its own guards and prompts. A repository's own skill wins
over a hub skill of the same job, as everywhere in the hub
([repository-level harnesses](../repo-level.md)).

**Permissions.** The bundle allows only the read-only prefixes the router uses:
`harness catalog`, `harness repo owns` and `harness repo show`. It never allows
`harness repo:*`, which would also match `harness repo init --write` (the guard asks on that).

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `/route-task` is not available | the skill ships in a later part of this bundle, or the bundle is not active | enable `skill-router` in `harness.toml` and `harness apply`; until the skill lands, the rule alone applies |
| The agent improvises instead of routing | the rule is guide-only: nothing senses whether the agent reaches for the router | ask for `/route-task` by name |
| The agent suggests `/map-strategy` but it is missing | the `strategy` bundle is not installed | enable the `strategy` bundle when it is available, or plan the path with the agent by hand |
| `harness repo init --write` asks although the bundle allows `harness repo show` | intended: the bundle allows only `repo owns` and `repo show`, and 30-git asks on writing `.harness.toml` | review the draft from `harness repo init` and commit it yourself |
| The route ignores a hub skill | the repository owns that component, or a repository skill of the same name wins | `harness repo show` lists what the repository owns and yields |

<!-- generated:begin source=bundles/skill-router/bundle.toml -->
## Summary

Routes a task to the installed skills: a rule that has the agent ask /route-task instead of improvising when no skill clearly fits, two fit or the task crosses domains; a route runs only after the user's yes

A read-only router over the installed harness. The rule `05-routing` tells the agent to run
`/route-task` instead of improvising when no skill clearly fits a task, when two or more fit,
or when the task crosses domains, and to suggest `/map-strategy` (bundle `strategy`) when the
end is clear but the path is not. `/route-task` reads the catalog of skills and agents, the
repository's declaration and its own skills, and proposes a chain of skills with what each
hands to the next, the gaps and the questions; a route is a recommendation, and the first
skill runs only after the user's yes. This part ships the rule and the read-only permissions;
the skill arrives in a later part.

- **Depends on:** `core`
- **Stability:** experimental
- **Domain / posture:** base / read-only

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Rules**

- `skill-router/rules/05-routing` — control: guide · function: govern · yields: text

**Permission lists**

- `skill-router/permissions` — control: guide · function: govern · decisions: allow 3 · yields: config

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

_none_

## Guides and sensors

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 2 of 2.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/05-routing.md` | run /route-task instead of improvising when no skill clearly fits, two or more fit or the task crosses domains; suggest /map-strategy (bundle strategy) when the end is clear but the path is not; a route is a recommendation and the first skill runs only after the user's yes | `tests/run.sh`, `yields` |
| guide | permission | `permissions.toml` | allows only the read-only harness prefixes the router uses (catalog, repo owns, repo show); never harness repo:* (it would match harness repo init --write) | `permissions-vs-guard`, `tests/run.sh` |
| sensor | test | `tests/run.sh` | the rule ends with the repository sentence and names /route-task, /map-strategy and the strategy bundle; every allow prefix passes a core + skill-router guard (not asked, not denied); harness repo init --write still asks | `rules/05-routing.md`, `permissions.toml` |
| sensor | lint | `yields` | the rule's repository sentence | `rules/05-routing.md` |
| sensor | lint | `permissions-vs-guard` | no allow rule shadows a guard ask or deny | `permissions.toml` |

**Not covered:** The routing rule (rules/05-routing.md) has no guard section in v1: nothing it wraps mutates (the router reads the catalog, the repository declaration and skill front matter), so band 05 holds the rule only. Guide-only: whether the agent reaches for /route-task when no skill clearly fits, and that the first skill of a route runs only after the user's yes. Whether a route is good stays human judgement (the user reviews it before anything runs). The rule text and the read-only permission prefixes are tested (tests/run.sh: none of them is asked or denied by a core guard, and harness repo init --write still asks). The /route-task skill, its facts and renderer suites and its doctor check land in a later commit of this PR.

## Uninstall

Kept on uninstall: _nothing_

Removes the rule block and the permission rules; nothing outside the harness is touched.
<!-- generated:end -->
