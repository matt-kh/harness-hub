# harness-hub

[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/matt-kh/harness-hub/badge)](https://scorecard.dev/viewer/?uri=github.com/matt-kh/harness-hub)

One governed harness for the AI coding agents your developers already use: the rules,
skills, sub-agents, permission lists, MCP servers and command guard that make Claude Code,
Gemini CLI, Copilot CLI, Codex and OpenCode work like a careful colleague on GitHub, GitLab,
Jira, Kubernetes, AWS, Google Workspace and the software supply chain. Built for platform teams
rolling out one baseline to many developers, and for the developer who wants that baseline on
their own machine.

Without it, an agent can read a token file, push to `main` or close a ticket with a commit
message, and five providers get configured five different ways, by hand, on every machine.

The repository is the product: installing means owning a copy. No service, registry, daemon
or package manager.

## What you get

Pick the bundles you need; each one is a capability with its own docs page.

<!-- generated:begin source=bundles/*/bundle.toml#readme -->
| Bundle | Domain / posture | Stability | What agents get | One-time setup |
|---|---|---|---|---|
| [aws](docs/bundles/aws.md) | infrastructure / read-only | experimental | AWS client for agents (awsx CLI + skill): reads free, credential and secret output denied, every AWS change one human-approved command | [3 steps](docs/bundles/aws.md#manual-steps) |
| [core](docs/bundles/core.md) | base / local | stable | Guard engine, credential and git rules, conventions, Plan / Auto / code-reviewer agents | [3 steps](docs/bundles/core.md#manual-steps) |
| [gdoc](docs/bundles/gdoc.md) | workspace / label-gated | beta | gdoc CLI for Google Docs / Drive / Sheets / Gmail with provenance-gated writes; drafts only, never sends | [6 steps](docs/bundles/gdoc.md#manual-steps) |
| [github](docs/bundles/github.md) | scm / label-gated | stable | GitHub CLI, PR-based workflow, GitHub Issues as the tracker, gh governance rules | [5 steps](docs/bundles/github.md#manual-steps) |
| [gitlab](docs/bundles/gitlab.md) | scm / label-gated | stable | GitLab via glab: MR-based workflow, agent-label write gates, stacked-MR rules, Jira closing-keyword deny | [4 steps](docs/bundles/gitlab.md#manual-steps) |
| [jira](docs/bundles/jira.md) | tracker / label-gated | stable | Jira Server client (jira CLI + skill), read-only jira-mcp server, Jira write governance in the guard | [3 steps](docs/bundles/jira.md#manual-steps) |
| [k8s](docs/bundles/k8s.md) | kubernetes / read-only | stable | Read-only Kubernetes client (k8s CLI + skill), triage / audit / architect agents, kubeconfig and Secret guards | [4 steps](docs/bundles/k8s.md#manual-steps) |
| [lessons](docs/bundles/lessons.md) | base / local | experimental | The lessons loop: a /retro skill that turns a session's journal signals into at most two evidence-backed candidate lessons, an /evaluate-lessons skill that checks the open ones against the current code, a rule that has agents consult them, and hooks that record user corrections and nudge for a retro | [2 steps](docs/bundles/lessons.md#manual-steps) |
| [linux](docs/bundles/linux.md) | infrastructure / read-only | experimental | Linux hosts over SSH aliases: read-only lx CLI, skill and triage / audit agents; guards on remote mutations, interactive sessions, tunnels, uploads, disabled host-key checking, copied private keys and local disk / network changes | [2 steps](docs/bundles/linux.md#manual-steps) |
| [obs](docs/bundles/obs.md) | operations / read-only | experimental | Read-only observability client (obs CLI + skill) for SigNoz, Prometheus and Grafana, an obs-triage agent, and API-key and raw-backend guards | [2 steps](docs/bundles/obs.md#manual-steps) |
| [product](docs/bundles/product.md) | product / label-gated | experimental | Product work for engineers: PRDs, epic breakdown and roadmap, prioritisation and release notes, drafted by the agent over jira, gh, glab and gdoc; humans decide | none |
| [provision](docs/bundles/provision.md) | infrastructure / local | experimental | Provisioning Ubuntu, NixOS, Proxmox VE and Talos hosts with the external prov renderer (kind/backend specs): workflow skill, design-only planner agent, and guards that hand every apply step (VM create, disk or USB write, talosctl apply, nixos-anywhere) to the human | [2 steps](docs/bundles/provision.md#manual-steps) |
| [repo-bootstrap](docs/bundles/repo-bootstrap.md) | scm / label-gated | experimental | Bootstrap git repositories to a standard, locally and on GitHub or GitLab: a standard intake, architecture packs, and `repoboot` (questions, answer, plan, render, apply, check) | [1 step](docs/bundles/repo-bootstrap.md#manual-steps) |
| [skill-router](docs/bundles/skill-router.md) | base / read-only | experimental | Routes a task to the installed skills: rule 05-routing has the agent run /route-task instead of improvising when no skill clearly fits, two fit or the task crosses domains; /route-task proposes a validated chain of skills, and the first runs only after the user's yes | none |
| [stack](docs/bundles/stack.md) | scm / label-gated | experimental | Stacked MRs/PRs on free tiers: the `stk` CLI (plan, status, check, sync) keeps a chain of dependent parts retargeted, rebased and pushed | [3 steps](docs/bundles/stack.md#manual-steps) |
| [strategy](docs/bundles/strategy.md) | strategy / label-gated | experimental | Turns a goal with a known start and end into a strategy map of options, phases, steps, risks and assumptions, drafted by the agent; the human chooses the option and decides priorities, dates and commitments | none |
| [supply-chain](docs/bundles/supply-chain.md) | security / local | experimental | Software supply chain: pin what you add, install inside the project, never switch verification off (guard 38, the supply CLI, /pin-deps, /audit-deps and three read-only agents) | [2 steps](docs/bundles/supply-chain.md#manual-steps) |
| [ticket-workflow](docs/bundles/ticket-workflow.md) | delivery / label-gated | beta | /work-ticket (ticket → governed MR/PR, stacked delivery) and /create-ticket (one drafted ticket or issue) | [1 step](docs/bundles/ticket-workflow.md#manual-steps) |
<!-- generated:end -->

- New repositories start from one standard: `/bootstrap-repo` (bundle `repo-bootstrap`) asks
  only what is still open, renders the baseline and your architecture packs, and creates and
  configures the GitHub or GitLab remote; `repoboot check` reports drift on existing ones.
- Stacked delivery stays human-merged on both forges: sub MRs/PRs never target the default
  branch, and on GitHub the `gh stack` extension is guarded too (`gh stack merge`, run on
  your request, asks again unless every part it merges is an `agent-worked` sub PR, `gh stack link` is promptless only for agent-labelled sub PRs onto the ticket branch),
  and `stk sync` keeps a linked native stack consistent after each merge; with the extension
  installed, `/work-ticket` links each chain of sub PRs into a native stack.
- Product work rides on the same clients: the experimental `product` bundle has the agent
  draft PRDs, epic breakdowns, priority scores and release notes, while priorities, roadmap
  dates, rank and every publication stay your decision. `/write-release-notes`, `/write-prd`,
  `/plan-epic` (a PRD broken into an epic and child tickets or issues, created only after your
  yes, one at a time with the `agent-drafted` label) and `/prioritise` (a backlog scored with
  RICE, every input shown, the Rank and Priority commands printed for you) cover it.
- When no skill clearly fits a task, two fit or it crosses domains, the experimental
  [`skill-router`](docs/bundles/skill-router.md) bundle has the agent ask for a route instead of
  improvising: rule `05-routing` points it at `/route-task`, which reads the installed skills
  and agents and the repository's own read-only, and shows a route (a table of skills with what
  each hands to the next, the gaps and the open questions) that a script has checked against
  what is installed; the first skill runs only after your yes. When the path itself is unclear
  it points at `/map-strategy` and names the `strategy` bundle.
- Cloud accounts start with AWS (bundle `aws`): agents read freely, production included, with
  an explicit profile and region; credentials never reach the transcript, and secret values
  only through a redactor the guard trusts for the reads it is proven to mask;
  every AWS change is one command a human approves (a subagent hands it back), and
  `awsx classify` shows how the guard would decide a command without running it. The
  `aws-triage` agent investigates incidents read-only. Google Cloud and Azure are planned as
  their own bundles ([roadmap](docs/roadmap.md)).
- When you know where you are and where you want to be but not how to get there, the
  experimental [`strategy`](docs/bundles/strategy.md) bundle has `/map-strategy` draft a
  strategy map: options with one recommended, now / next / later steps, assumptions and risks,
  checked by a script and drawn as an offline `strategy.html` path map. You choose the option
  and decide priorities and dates; the map is saved after your yes, and a PR/MR or an artifact
  each wait for their own.
- Every bundle pairs **guides**, which steer the agent before it acts (rules, skills,
  permissions, agent definitions), with **sensors**, which check at or after the action
  (guard sections, doctor checks, test rows, a code-review agent), after Martin Fowler's
  [harness engineering](https://martinfowler.com/articles/harness-engineering.html).
  `harness lint` warns when a guide has no sensor; coverage per bundle:
  [harness coverage](docs/reference/harness-coverage.md).
- Every component has a stable id and a domain, function and posture (the strongest effect
  it has without a human prompt). The full list: [catalog](docs/catalog.md) or
  `harness catalog`.

## How it works

1. **Describe your organisation once**, in one gitignored file, `local/harness.toml`: your
   email, hosts, project keys, which tracker each repository uses (GitHub Issues or Jira;
   a repository's own `.harness.toml` can declare it too), the bundles and providers you use.
2. **Pick bundles**, or a profile from `profiles/`. Dependencies are added for you; a
   conflict stops with one sentence saying what is missing.
3. **Run `bootstrap`.** It renders the bundles into every provider you selected: it shows
   the plan, applies it with backups, runs `harness doctor` and lists the manual steps
   still pending.

Afterwards, `harness plan` previews a change, `harness apply` writes it, `harness doctor`
checks the machine, `harness status --matrix` prints the capability matrix and
`harness upgrade` moves to a newer release.

## Install

**From upstream**, on a connected workstation: clone and bootstrap in one line.

```sh
git clone https://github.com/matt-kh/harness-hub.git ~/harness-hub && ~/harness-hub/bootstrap
```

**From your organisation's instance**, a fork or mirror on your git host with org bundles
and an org overlay: clone it the same way; set one up with the
[self-host runbook](docs/runbooks/self-host.md).

```sh
git clone <your instance URL> ~/harness-hub && ~/harness-hub/bootstrap
```

**From a bundle file**, air-gapped: a release is one `git bundle` file plus optional tool
archives and `SHA256SUMS` (built with `harness pack`), also shipped as one self-extracting
`harness-hub-X.Y.Z.run`.

```sh
sh harness-hub-X.Y.Z.run --check && sh harness-hub-X.Y.Z.run --offline --no-install-tools
# or, from the bundle file:
shasum -a 256 -c SHA256SUMS
git clone harness-hub-X.Y.Z.bundle ~/harness-hub && ~/harness-hub/bootstrap --offline --no-install-tools
```

To pin a release, clone with `-b X.Y.Z`, or run `harness upgrade --to X.Y.Z` in an existing
hub. Releases are on the [releases page](https://github.com/matt-kh/harness-hub/releases): a
minor about once a month, and fixes ship for the latest minor. Every release carries an SPDX
SBOM, build-provenance attestations and a keyless Sigstore signature per file; the commands
to check them are in [SECURITY.md](SECURITY.md#verifying-a-release).

Step by step: [getting started](docs/getting-started.md). Tiers, release files, cadence and
support: [distribution](docs/distribution.md).

## Works with

<!-- generated:begin source=providers/*/provider.toml#readme -->
| capability | claude | codex | copilot | gemini | opencode |
|---|---|---|---|---|---|
| guard hook | enforced | advisory | enforced | enforced | advisory |
| ask decision | native | - | mapped (ask_as) | mapped (ask_as) | - |
| subagent deny (merge, state) | native | - | mapped (ask_as) | mapped (ask_as) | - |
| permission lists | native | advisory | advisory | advisory | none |
| instructions | native | native | native | native | native |
| skills | native | native | native | native | native |
| agents | native | inlined | native | inlined | inlined |
| mcp | native | native | native | native | none |
| extra hook events (prompt, stop) | prompt, stop | - | prompt, stop | prompt, stop | - |

**Tier:** enforced on claude; partial on copilot, gemini; advisory on codex, opencode.
<!-- generated:end -->

Where a provider has no "ask", an ask maps to **deny** (`[providers.<name>].ask_as`).
"Subagent deny" is how the guard treats a merge, approval or PR/MR/issue/ticket state change:
`native` denies a sub-agent and asks the main thread; `mapped (ask_as)` cannot tell the caller
apart, so every caller gets `ask_as` (default deny); `-` is advisory.
"Extra hook events" are the neutral `prompt` and `stop` events bundles can hook beyond the
guard; on a provider showing `-` such hooks are not rendered.
Details per provider: [capability matrix](docs/reference/capability-matrix.md).

<!-- generated:begin source=PRINCIPLES.md#readme -->
## Built on ten principles

Ten principles govern every change to the hub; each links to its document (checks, tensions, examples). Summary and vocabulary: [PRINCIPLES.md](PRINCIPLES.md).

- **1. Lightweight.** → [01-lightweight](principles/01-lightweight.md)
- **2. Developer-first.** → [02-developer-first](principles/02-developer-first.md)
- **3. A platform for everyone.** → [03-platform-for-everyone](principles/03-platform-for-everyone.md)
- **4. Installed as a platform, distributable air-gapped.** → [04-install-as-a-platform](principles/04-install-as-a-platform.md)
- **5. Distributed as a git repository.** → [05-distributed-as-a-git-repo](principles/05-distributed-as-a-git-repo.md)
- **6. Harness engineering.** → [06-harness-engineering](principles/06-harness-engineering.md)
- **7. Extensible core.** → [07-extensible-core](principles/07-extensible-core.md)
- **8. User-level by design: repository-level wins.** → [08-user-level-by-design](principles/08-user-level-by-design.md)
- **9. Deterministic by construction.** → [09-deterministic-by-construction](principles/09-deterministic-by-construction.md)
- **10. Composable bundles.** → [10-composable-bundles](principles/10-composable-bundles.md)
<!-- generated:end -->

## Governance you can audit

- The guard **denies** reading credential files, pushing to a default branch and closing
  tickets by keyword (one exception: in a repository whose tracker is GitHub Issues,
  the PR to the default branch may close its agent-worked issue when a human merges it). It **asks** before cluster mutations, writes to human-owned tickets,
  MRs and PRs, and piping a download into a shell (`curl … | sh`). Every reason names what to
  do instead ([hook policy](docs/reference/hook-policy.md)). With the experimental
  [`supply-chain`](docs/bundles/supply-chain.md) bundle it also denies switching TLS or
  signature verification off and asks before installs into the machine and unpinned
  dependencies; its read-only `supply` CLI reports unpinned actions, images and
  dependencies, known vulnerabilities and unverified signatures, and `/pin-deps` and
  `/audit-deps` turn the findings into a diff you review. It is the first bundle of the
  [security track](docs/reference/security.md).
- **Humans decide merges, approvals and state.** An agent merges, approves, closes, reopens
  or readies a PR/MR, closes an issue or transitions a ticket only when you explicitly ask for
  it in the main thread, and the guard asks you to confirm the call (state changes of
  agent-labelled artefacts, and merges of `agent-worked` MRs/PRs into a branch other than the
  default branch, stay promptless). A subagent that tries is denied and hands the
  command back ([governance](docs/governance.md#3-humans-decide-merges-approvals-and-state)).
- Agents write without a prompt only to artefacts they own, marked by an `agent-*` label
  ([governance](docs/governance.md)).
- **User-level by design.** Everything the hub installs is a baseline that yields wholesale
  to a repository's own harness, declared in a committed `.harness.toml` or found by name or
  text. Only the rules protecting your own credentials stay
  ([repository-level harnesses](docs/repo-level.md)).
- Hundreds of table-driven test rows, bypass attempts included, specify the guard.
- An opt-in, local-only journal of guard asks and denies feeds `harness lessons`: a private
  library of evidence-backed lessons that a human confirms before one becomes an issue
  draft; nothing leaves the workstation ([lessons](docs/reference/lessons.md)). The
  experimental [`lessons`](docs/bundles/lessons.md) bundle closes the loop: an opt-in prompt
  hook records corrections (the class, never the text), a stop hook nudges once when a
  session is due for review, `/retro` writes at most two evidence-backed candidates, and
  `/evaluate-lessons` checks the open ones against the current code and recommends a decision
  for each.
- `harness plan` shows every path before `harness apply` writes; modified files are backed
  up; `harness uninstall` removes only the paths it recorded. Your text outside managed
  blocks is never touched.

## Your organisation stays out of the repo

- Everything specific to your organisation or to you lives in gitignored `local/`: config,
  private bundles, your gate denylist.
- Public bundles use `{{ config.keys }}` and documentation values (`example.com`,
  `PROJ-123`).
- **Secrets never go in config**: validation rejects them; tokens stay in their CLIs' own
  files, which the guard denies agents reading ([secrets](docs/reference/secrets.md)).
- A [private-identifier gate](tools/gate/README.md) checks contents, file names, commit
  messages and author emails in pre-commit and CI.

## Requirements

Linux, WSL2 or macOS (native Windows: use WSL2), at least one of Claude Code, Gemini CLI,
Copilot CLI, Codex or OpenCode, and `curl` for downloads (not needed offline). Every script
parses under macOS `/bin/bash` 3.2; the engine is python standard library only. The core
bundle requires:

<!-- generated:begin source=bundles/core/bundle.toml#readme -->
| Binary | Minimum | Why |
|---|---|---|
| `bash` | ≥ 3.2 | The guard hook and every script are bash. 3.2 parses everything; bash >= 4 is recommended (doctor warns). |
| `git` | ≥ 2.30 | Hub checkout, and the guard resolves the current branch before a push. |
| `jq` | ≥ 1.6 | The guard parses the hook JSON with jq and FAILS CLOSED without it: every shell command is denied until jq is installed. |
| `python3` | ≥ 3.9 | Engine, skill CLIs (jira, gdoc, k8s) and helper scripts are stdlib python. |
<!-- generated:end -->

Tool downloads are pinned, sha256-verified, mirrorable (`HARNESS_TOOLS_MIRROR`) and work
offline ([air-gapped runbook](docs/runbooks/air-gapped.md)). No telemetry; every outbound
call is listed in [SECURITY.md](SECURITY.md).

## Documentation

| | |
|---|---|
| [Principles](PRINCIPLES.md) | principles, vocabulary, change procedure |
| [Getting started](docs/getting-started.md) | first run on Linux / WSL2 / macOS |
| [Concepts](docs/concepts.md) | config, bundles, providers, guides and sensors |
| [Governance](docs/governance.md) | the rules and why |
| [Repository-level harnesses](docs/repo-level.md) | what the hub does in your repo, `.harness.toml`, provider collision facts |
| [Distribution](docs/distribution.md) | tiers, release bundle |
| [Self-host](docs/runbooks/self-host.md) | an org platform instance |
| [Runbooks](docs/runbooks/new-machine.md) | new machine, upgrade, air-gapped, migration, rotation |
| [Catalog](docs/catalog.md) | every bundle, skill, agent, rule, guard section and check, with its id and facets |
| [Reference](docs/reference/cli.md) | CLI, config schema, hook policy, secrets, [taxonomy](docs/reference/taxonomy.md), [lessons](docs/reference/lessons.md), [security](docs/reference/security.md) |
| [Roadmap](docs/roadmap.md) | planned bundles and extensions by tranche, the SRE and security tracks, reserved guard prefixes, rejected ideas |
| [Architecture](ARCHITECTURE.md) | normative contracts |
| [AGENTS.md](AGENTS.md) | for agents changing this repo |
| [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md) | |
| [Project governance](GOVERNANCE.md) · [Maintainers](MAINTAINERS.md) · [Code of Conduct](CODE_OF_CONDUCT.md) · [Support](SUPPORT.md) | how the project is run, who maintains it, where to get help |

## License

[MIT](LICENSE) © matt-kh
