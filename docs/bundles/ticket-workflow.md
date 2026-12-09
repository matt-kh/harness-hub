# Bundle: ticket-workflow

Two skills that turn a ticket into reviewed work, with the governance of the tracker and SCM
bundles you enabled:

- **`work-ticket`** — "work on PROJ-123" / "#12": reads and verifies the ticket against the
  code, triages and sizes it, labels it `agent-worked` (the label gate), implements on a
  branch named after a short description (no ticket key), runs the checks CI lacks, and opens
  **one MR/PR** that mentions the ticket. Large tickets are decomposed by the Plan agent into
  parts delivered as **stacked MRs/PRs** (one per part, targeting the ticket branch, plus the
  main one); humans decide the merges, bottom-up. It never merges, transitions or closes the
  ticket on its own: it names the command, and runs one only on your explicit request in the
  main thread (the guard asks; a subagent is denied). On GitHub Issues the PR to the default
  branch (the single PR, or a stack's main PR) carries `Closes #N` for the worked issue (not
  in the fork flow), so your merge of that PR closes it (`github.close_issue_on_merge`,
  default on).
- **`create-ticket`** — drafts one ticket or issue from free text, asks only for the gaps,
  renders the description deterministically, creates it with the `agent-drafted` label, reads
  it back and stops.

The renderer is also linked as `~/.local/bin/render-ticket` (a `[provides] bin`), so other
bundles call it by name instead of reaching into this bundle's files: the `product` bundle's
`/plan-epic` renders its tickets with it. `create-ticket` keeps calling its own copy.

Needs **one tracker** (`jira` or `github`) and **one SCM** (`gitlab` or `github`); the bundle
refuses to resolve otherwise (`any_of`). Provider-specific commands come in as skill
fragments from those bundles.

With the `lessons` bundle installed and the harness CLI found, both skills end with a gated
retro step: when `harness lessons review` says a retro is due they run `/retro` once for the
ticket, when it is not due they print one `Retro: not due` line, and otherwise they say nothing
([lessons](lessons.md)).

If a repository owns the ticket workflow (`.harness.toml` or its own skill), `work-ticket`
runs only its read-only preflight and hands over completely
([repository-level harnesses](../repo-level.md)).

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| "no tracker bundle active" during bootstrap | `any_of` unmet | enable `jira` or `github` |
| Preflight stops at the label gate | the label could not be added or read back (permissions, or a fork you cannot label) | fix permissions; in fork flow the triage goes into the PR body instead |
| The agent asks before every comment on the ticket | the ticket is human-only (no `agent-*` label yet) | expected until the label gate passes; answer once |
| Stacked MR parts have no CI | pipelines/workflows filter on target branch | see the gitlab/github bundle troubleshooting tables |
| Branch names contain the ticket key in one repo | that repo declares `WORK_TICKET_KEY_IN_BRANCH` or owns `delivery` | expected: repository-level conventions win |
| Draft PRs unavailable | private repo on GitHub Free | the skill uses a `[WIP]` title plus the `agent-wip` label |

<!-- generated:begin source=bundles/ticket-workflow/bundle.toml -->
## Summary

/work-ticket (ticket → governed MR/PR, stacked delivery) and /create-ticket (one drafted ticket or issue)

Two skills on top of a tracker bundle and an SCM bundle. `/work-ticket KEY|#N` verifies the
ticket against the code, sizes it, gates every tracker write behind the agent-worked label,
implements on key-free branches (subagents in local worktrees), runs only the checks CI lacks
and opens MRs/PRs that mention the key without closing it (GitHub Issues: the PR to the default
branch may close the worked issue when github.close_issue_on_merge is on); large tickets are planned by the
Plan agent and delivered as stacked MRs/PRs. `/create-ticket <text>` renders ONE ticket or
GitHub issue deterministically (render-ticket.py), creates it with the agent-drafted label,
reads it back and stops. Works with Jira + GitLab, Jira + GitHub, or GitHub alone; the skills
check the CLI they need at preflight and name the missing bundle instead of improvising.
Org-specific issue-type rules and field ids come from jira.issue_types / jira.fields.

- **Depends on:** `core`
- **Recommends:** `jira`, `gitlab`, `github`, `stack`, `lessons`
- **Needs one of:** `jira`, `github`
- **Needs one of:** `gitlab`, `github`
- **Stability:** beta
- **Domain / posture:** delivery / label-gated

## Components

Stable ids derived from the path, with their [taxonomy](../reference/taxonomy.md) facets (domain shown only where it differs from the bundle's). All bundles: [catalog](../catalog.md).

**Skills**

- `ticket-workflow/skills/create-ticket` — control: guide · function: workflow · posture: label-gated · model: execute · yields: declaration
- `ticket-workflow/skills/work-ticket` — control: guide · function: workflow · posture: label-gated · model: execute · yields: declaration

**Rules**

- `ticket-workflow/rules/75-ticket-workflow` — control: guide · function: govern · yields: text

**Guard sections**

- `ticket-workflow/guard.d/75-ticket-workflow` — control: sensor · function: govern · decisions: ask 4 · yields: declaration

**Permission lists**

- `ticket-workflow/permissions` — function: govern · decisions: empty (no rules) · yields: config

**CLIs**

- `ticket-workflow/bin/render-ticket` — function: client · posture: local · yields: n/a

**Doctor checks** (function: setup · posture: read-only; table below): `ticket-workflow/doctor/ticket-workflow-render-ticket`, `ticket-workflow/doctor/ticket-workflow-scm`, `ticket-workflow/doctor/ticket-workflow-skills`, `ticket-workflow/doctor/ticket-workflow-tracker`, `ticket-workflow/doctor/ticket-workflow-trackers`

**Manual steps** (function: setup; table below): `ticket-workflow/steps/repo-overrides`

## Requirements

### Binaries

| binary | min version | install | optional | why |
|---|---|---|---|---|
| `git` | 2.30 |  | no | Worktrees for subagents, branch facts, stacked delivery. |
| `jq` | 1.6 |  | no | Every preflight / facts script emits JSON through jq. |
| `python3` | 3.9 |  | no | render-ticket.py and the preflight helpers. |

### Configuration

| key | type | required | default | description |
|---|---|---|---|---|
| `ticket_workflow.trackers` | array | no | `[]` | Which tracker each repository uses, by origin remote: [[ticket_workflow.trackers]] match (ERE on <host>/<path>, case-insensitive), tracker (github-issues or jira), project (jira only: create-ticket's default project). First match wins; a repository's .harness.toml [repo] tracker wins over it; no match = the host decides (github.com -> github-issues, GitLab -> jira). |

### Secrets (never in harness.toml)

_none_

## Manual steps

<a id="repo-overrides"></a>

### repo-overrides — Know how a repository yields and overrides (read once)

*once per org · needs nothing but a terminal · ~2 min*

**Why:** The hub is a user-level baseline (principle 8): a repository that owns its ticket workflow replaces these skills wholesale, and a few guard behaviours can be switched per repository, never globally.

**How:**

In the repository's `.harness.toml` (provider-neutral, committed; `harness repo` shows the effect):
- `[owns] domains = ["delivery"]` — this repository runs its own ticket → MR/PR workflow;
  `/work-ticket` and `/create-ticket` stop after their read-only preflight and hand over.
- `[overrides] WORK_TICKET_KEY_IN_BRANCH = "1"` — the repository puts ticket keys in branch
  names and commit subjects: the guard lets key-named branches and key-prefixed subjects
  pass instead of asking.
- `[overrides] WORK_TICKET_ALLOW_DEFAULT_PUSH_RE = "<regex>"` — a default-branch push asks
  instead of denying (personal repositories).
A provider `env` override (Claude Code: `.claude/settings.json` → `"env"`) of the same name
wins per key. A repository workflow skill is also detected at preflight by its description.
Full list and the credential exemption: docs/repo-level.md.

**Verify:** `true` (exit 0)

## Doctor checks

| id | severity | offline | fix |
|---|---|---|---|
| `ticket-workflow-tracker` | fail | runs | `Activate the jira or github bundle (hub.bundles) and run harness apply` |
| `ticket-workflow-scm` | fail | runs | `Activate the gitlab or github bundle (hub.bundles) and run harness apply` |
| `ticket-workflow-skills` | fail | runs | `harness apply --provider claude` |
| `ticket-workflow-render-ticket` | fail | runs | `harness apply` |
| `ticket-workflow-trackers` | fail | runs | `Edit [[ticket_workflow.trackers]] in harness.toml at the index named above: match is an ERE on <host>/<path> (escape dots), tracker is github-issues or jira, project only with jira; then harness doctor` |

## Guides and sensors

Guides steer the agent before it acts; sensors detect at or after the action. Pairing: **paired**; guides with a declared check: 3 of 3.

| side | kind | ref | note | pairs with |
|---|---|---|---|---|
| guide | rule | `rules/75-ticket-workflow.md` | ticket to MR/PR flow, label gate, key-free branches, stacked delivery; the tracker is declared per repository (sensed by the work-ticket golden suite and the ticket-workflow-trackers doctor check) | `guard.d/75-ticket-workflow.sh`, `doctor_checks`, `skills/work-ticket/scripts/tests/run.sh` |
| guide | skill | `skills/work-ticket` | the governed ticket workflow and its preflight scripts (github preflight issue.close_on_merge decides whether the default-branch PR carries a closing keyword; the closingIssuesReferences read-back is its sensor, since the guard cannot read -F files); Step 8 runs the retro skill only when harness lessons review is due (lessons bundle) | `guard.d/75-ticket-workflow.sh`, `skills/work-ticket/scripts/tests/run.sh` |
| guide | skill | `skills/create-ticket` | one drafted ticket or issue, rendered deterministically (render-ticket.py, also linked as ~/.local/bin/render-ticket for other bundles); Step 9 runs the retro skill only when harness lessons review is due (lessons bundle) | `skills/create-ticket/scripts/tests/run.sh` |
| sensor | guard | `guard.d/75-ticket-workflow.sh` | key-free branches and subjects, sub worktree paths, squash delivery | `rules/75-ticket-workflow.md`, `skills/work-ticket` |
| sensor | doctor | `doctor_checks` | a tracker CLI and an SCM CLI on PATH, both skills rendered, render-ticket on PATH and answering --help | `rules/75-ticket-workflow.md` |
| sensor | doctor | `ticket-workflow-trackers` | every ticket_workflow.trackers match compiles, tracker is known, project only with jira | — |
| sensor | test | `tests/run.sh` | this bundle's guard rows against core + ticket-workflow only, then every skill suite, then the ticket-workflow-trackers doctor script (lib/check-trackers.sh) per input, then the github guard's inlined rf_remote_norm block (section 41) against repo-facts.sh | — |
| sensor | test | `guard.d/tests.sh` | rows for section 75 incl. bypasses | — |
| sensor | test | `skills/work-ticket/scripts/tests/run.sh` | preflight dispatch, GitHub and GitLab preflights, issue and Jira facts, repo-facts incl. the rf-tracker table (repo > config > host), issue.close_on_merge (default on; knob off in config, env or guard.env, jira tracker, fork flow, origin not base_repo, issue in another repository -> off): one JSON object per run, goldens per fixture repository with and without PyYAML, read-only stub-log invariants | `rules/75-ticket-workflow.md`, `skills/work-ticket` |
| sensor | test | `skills/create-ticket/scripts/tests/run.sh` | golden renders of every ticket class (also through a render-ticket symlink on PATH from another directory: the bin entry); create-facts goldens for Jira and GitHub (config, unreachable, unauthenticated, not installed, GitHub Enterprise templates, --repo tracker); the inlined rf_tracker block matches work-ticket's | `skills/create-ticket` |

**Not covered:** The size rubric, Q-checklist and MR body content are judgement calls (inferential: code-reviewer); SCM verb conventions are sensed by the gitlab/github guard sections; the preflight and facts scripts are sensed by golden suites against stubbed gh, glab and jira.

## Uninstall

Kept on uninstall: _nothing_

Removes the two rendered skills, the rule block and the ~/.local/bin/render-ticket link; tickets, MRs and labels they created are untouched.
<!-- generated:end -->
