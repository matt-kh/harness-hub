# Catalog

Every bundle, component, provider and profile this hub ships, with its stable id and its
[taxonomy](reference/taxonomy.md) facets. The same list on the command line: `harness catalog`
(`--kind`, `--bundle`, `--domain`, `--json`). Private bundles are listed there, never here.

<!-- generated:begin source=bundles/*/bundle.toml#catalog -->
## Bundles

**Reach:** selected in `[hub].bundles` or through a profile; rendered into every active provider.

| id | domain | posture | functions | stability | summary |
|---|---|---|---|---|---|
| [`aws`](bundles/aws.md#components) | infrastructure | read-only | govern, client, investigate, setup | experimental | AWS client for agents (awsx CLI + skill): reads free, credential and secret output denied, every AWS change one human-approved command |
| [`core`](bundles/core.md#components) | base | local | govern, plan, execute, review, setup | stable | Guard engine, credential and git rules, conventions, Plan / Auto / code-reviewer agents |
| [`gdoc`](bundles/gdoc.md#components) | workspace | label-gated | govern, client, setup | beta | gdoc CLI for Google Docs / Drive / Sheets / Gmail with provenance-gated writes; drafts only, never sends |
| [`github`](bundles/github.md#components) | scm | label-gated | govern, setup | stable | GitHub CLI, PR-based workflow, GitHub Issues as the tracker, gh governance rules |
| [`gitlab`](bundles/gitlab.md#components) | scm | label-gated | govern, setup | stable | GitLab via glab: MR-based workflow, agent-label write gates, stacked-MR rules, Jira closing-keyword deny |
| [`jira`](bundles/jira.md#components) | tracker | label-gated | govern, client, setup | stable | Jira Server client (jira CLI + skill), read-only jira-mcp server, Jira write governance in the guard |
| [`k8s`](bundles/k8s.md#components) | kubernetes | read-only | govern, client, investigate, plan, review, setup | stable | Read-only Kubernetes client (k8s CLI + skill), triage / audit / architect agents, kubeconfig and Secret guards |
| [`lessons`](bundles/lessons.md#components) | base | local | govern, workflow, setup | experimental | The lessons loop: a /retro skill that turns a session's journal signals into at most two evidence-backed candidate lessons, an /evaluate-lessons skill that checks the open ones against the current code, a rule that has agents consult them, and hooks that record user corrections and nudge for a retro |
| [`linux`](bundles/linux.md#components) | infrastructure | read-only | govern, client, investigate, review, setup | experimental | Linux hosts over SSH aliases: read-only lx CLI, skill and triage / audit agents; guards on remote mutations, interactive sessions, tunnels, uploads, disabled host-key checking, copied private keys and local disk / network changes |
| [`obs`](bundles/obs.md#components) | operations | read-only | govern, client, investigate, setup | experimental | Read-only observability client (obs CLI + skill) for SigNoz, Prometheus and Grafana, an obs-triage agent, and API-key and raw-backend guards |
| [`product`](bundles/product.md#components) | product | label-gated | govern, workflow, setup | experimental | Product work for engineers: PRDs, epic breakdown and roadmap, prioritisation and release notes, drafted by the agent over jira, gh, glab and gdoc; humans decide |
| [`provision`](bundles/provision.md#components) | infrastructure | local | govern, workflow, plan, setup | experimental | Provisioning Ubuntu, NixOS, Proxmox VE and Talos hosts with the external prov renderer (kind/backend specs): workflow skill, design-only planner agent, and guards that hand every apply step (VM create, disk or USB write, talosctl apply, nixos-anywhere) to the human |
| [`repo-bootstrap`](bundles/repo-bootstrap.md#components) | scm | label-gated | govern, client, setup | experimental | Bootstrap git repositories to a standard, locally and on GitHub or GitLab: a standard intake, architecture packs, and `repoboot` (questions, answer, plan, render, apply, check) |
| [`skill-router`](bundles/skill-router.md#components) | base | read-only | govern, workflow, setup | experimental | Routes a task to the installed skills: rule 05-routing has the agent run /route-task instead of improvising when no skill clearly fits, two fit or the task crosses domains; /route-task proposes a validated chain of skills, and the first runs only after the user's yes |
| [`stack`](bundles/stack.md#components) | scm | label-gated | govern, client, setup | experimental | Stacked MRs/PRs on free tiers: the `stk` CLI (plan, status, check, sync) keeps a chain of dependent parts retargeted, rebased and pushed |
| [`strategy`](bundles/strategy.md#components) | strategy | label-gated | govern, workflow, plan, setup | experimental | Turns a goal with a known start and end into a strategy map of options, phases, steps, risks and assumptions, drafted by the agent; the human chooses the option and decides priorities, dates and commitments |
| [`supply-chain`](bundles/supply-chain.md#components) | security | local | govern, client, workflow, investigate, plan, review, setup | experimental | Software supply chain: pin what you add, install inside the project, never switch verification off (guard 38, the supply CLI, /pin-deps, /audit-deps and three read-only agents) |
| [`ticket-workflow`](bundles/ticket-workflow.md#components) | delivery | label-gated | govern, client, workflow, setup | beta | /work-ticket (ticket → governed MR/PR, stacked delivery) and /create-ticket (one drafted ticket or issue) |

## Skills

**Reach:** native on claude, codex, copilot, gemini, opencode.

| id | control | domain | function | posture | model | yields | summary |
|---|---|---|---|---|---|---|---|
| `aws/skills/awsx` | guide | infrastructure | client | read-only | execute | declaration | Read-only AWS client via the `awsx` CLI and explicit-profile AWS CLI reads. |
| `gdoc/skills/gdoc` | guide | workspace | client | label-gated | execute | declaration | Read, write and search the user's corporate Google Workspace ({{ google.domain }}) — Google Docs, Drive, Sheets and Gmail — with the `gdoc` CLI. |
| `jira/skills/jira` | guide | tracker | client | label-gated | execute | declaration | Interact with the org's self-hosted Jira Server ({{ jira.url }}) — read/search/update tickets, sprints, versions, transitions, attachments, comments. |
| `k8s/skills/k8s` | guide | kubernetes | client | read-only | execute | declaration | Read-only Kubernetes operator client for every context in the user's kubeconfig via the `k8s` CLI and explicit-context kubectl. |
| `lessons/skills/evaluate-lessons` | guide | base | workflow | local | execute | declaration | Evaluate the open lessons of the private lessons library against the hub's current code, tests, issues and PRs, and recommend one decision per lesson with its… |
| `lessons/skills/retro` | guide | base | workflow | local | execute | declaration | Reflect on the task just finished and record at most two evidence-backed candidate lessons (one invariant, one for the task's domain) in the private lessons li… |
| `linux/skills/linux` | guide | infrastructure | client | read-only | execute | declaration | Read-only Linux host client over the aliases in ~/.ssh/config via the `lx` CLI and plain read-only `ssh HOST <command>`. |
| `obs/skills/obs` | guide | operations | client | read-only | execute | declaration | Read-only observability client for SigNoz, Prometheus and Grafana via the `obs` CLI. |
| `product/skills/plan-epic` | guide | product | workflow | label-gated | execute | declaration | Break a PRD written by /write-prd (docs/prd/<slug>.json, its .md, or the write-prd Google Doc) into one epic and child tickets (Jira) or issues (GitHub): read-… |
| `product/skills/prioritise` | guide | product | workflow | read-only | execute | declaration | Score a backlog with the configured model (product.prioritisation.model, RICE) as a draft for the human: a read-only facts script reads the items of a Jira JQL… |
| `product/skills/write-prd` | guide | product | workflow | label-gated | execute | declaration | Draft a product requirement document (PRD) in the sections of `product.prd_sections` from rough notes, a Jira ticket, a GitHub issue or a Google Doc: a read-on… |
| `product/skills/write-release-notes` | guide | product | workflow | label-gated | execute | declaration | Draft release notes (or a status update) from the MRs/PRs merged between two refs or dates: a read-only facts script reads them with gh or glab (linked issues,… |
| `provision/skills/provision` | guide | infrastructure | workflow | local | execute | declaration | Provision or reinstall hosts from one reviewed spec with the external `prov` renderer: draft `<kind>/<name>/spec.toml`, render and validate its backend's artef… |
| `repo-bootstrap/skills/bootstrap-repo` | guide | scm | setup | label-gated | execute | declaration | Bootstrap a git repository to a standard, locally or on GitHub / GitLab, with the `repoboot` CLI. |
| `skill-router/skills/route-task` | guide | base | workflow | read-only | execute | declaration | Route a task to the installed skills before work starts: a read-only facts script reads the catalog of hub skills and agents, the repository's declaration and… |
| `stack/skills/stk` | guide | scm | client | label-gated | execute | declaration | Stacked MRs/PRs on free tiers with the `stk` CLI over native glab, gh and git: check a repository's readiness, plan a stack (topology, bottom-up merge order, t… |
| `strategy/skills/map-strategy` | guide | strategy | workflow | label-gated | execute | declaration | Turn a goal with a known start and a clear end, but no agreed path, into a strategy map drafted for the human: a read-only facts script reads the installed ski… |
| `supply-chain/skills/audit-deps` | guide | security | workflow | local | execute | declaration | Fix known-vulnerable dependencies within the same major version, as a diff for review: runs `supply audit`, upgrades each vulnerable package to its fixed versi… |
| `supply-chain/skills/pin-deps` | guide | security | workflow | local | execute | declaration | Pin the moving references in a checkout as a diff for review: GitHub Actions by tag to their commit sha, images by tag to their digest, git dependencies by tag… |
| `supply-chain/skills/supply` | guide | security | client | read-only | execute | declaration | Read-only software supply-chain client via the `supply` CLI: ecosystem detection, unpinned actions, images and dependencies, CI workflow hardening, vulnerabili… |
| `ticket-workflow/skills/create-ticket` | guide | delivery | workflow | label-gated | execute | declaration | Create ONE Jira ticket (self-hosted Jira Server 8.x) from the user's free-text ask in any project they can create in (discovered, never hardcoded). |
| `ticket-workflow/skills/work-ticket` | guide | delivery | workflow | label-gated | execute | declaration | Governed Jira-ticket → GitLab-MR workflow for any repo. |

## Agents

**Reach:** native on claude, copilot; inlined on codex, gemini, opencode.

| id | control | domain | function | posture | model | yields | summary |
|---|---|---|---|---|---|---|---|
| `aws/agents/aws-triage` | guide | infrastructure | investigate | read-only | execute | name | Read-only AWS incident triage. |
| `core/agents/Auto` | guide | base | execute | local | execute | name | Execution agent pinned to {{ core.model_policy.execute }} — the auto-mode counterpart to Plan. |
| `core/agents/Plan` | guide | base | plan | read-only | plan | name | Software architect agent for designing implementation plans. |
| `core/agents/code-reviewer` | sensor (inferential) | base | review | read-only | execute | name | Expert code review specialist. |
| `k8s/agents/infra-architect` | guide | kubernetes | plan | read-only | plan | name | Use this agent for expert guidance on infrastructure design, platform architecture, or DevOps strategy — advisory/planning only. |
| `k8s/agents/k8s-auditor` | guide | kubernetes | review | read-only | execute | name | Read-only Kubernetes posture review of a context or namespace — pod security, PSA labels, RBAC, Secret hygiene, certificate expiry, capacity headroom, deprecat… |
| `k8s/agents/k8s-triage` | guide | kubernetes | investigate | read-only | execute | name | Read-only Kubernetes incident triage. |
| `linux/agents/linux-auditor` | guide | infrastructure | review | read-only | execute | name | Read-only Linux host posture review over ssh aliases — sshd settings, network exposure, host firewall, sudoers shape, automatic and pending security updates, p… |
| `linux/agents/linux-triage` | guide | infrastructure | investigate | read-only | execute | name | Read-only Linux host incident triage over ssh aliases. |
| `obs/agents/obs-triage` | guide + sensor (inferential) | operations | investigate | read-only | execute | name | Read-only signal triage across observability backends (SigNoz, Prometheus, Grafana). |
| `provision/agents/provision-planner` | guide | infrastructure | plan | read-only | plan | name | Design-only provisioning planner. |
| `strategy/agents/strategy-planner` | guide | strategy | plan | read-only | plan | name | Design-only strategy planner for /map-strategy. |
| `supply-chain/agents/supply-architect` | guide | security | plan | read-only | plan | name | Design-only software supply-chain architect. |
| `supply-chain/agents/supply-auditor` | guide + sensor (inferential) | security | review | read-only | execute | name | Read-only software supply-chain review of a checkout — unpinned actions, images and dependencies, unverified downloads, CI workflow hardening, known vulnerabil… |
| `supply-chain/agents/supply-triage` | guide | security | investigate | read-only | execute | name | Read-only investigation of one software supply-chain problem — a vulnerability id (CVE, GHSA, OSV) reported by `supply audit`, a failed `supply verify` signatu… |

## Rules

**Reach:** native on claude, codex, copilot, gemini, opencode.

| id | control | domain | yields | summary |
|---|---|---|---|---|
| `core/rules/00-conventions` | guide | base | text | Global conventions |
| `skill-router/rules/05-routing` | guide | base | text | Choosing skills |
| `k8s/rules/10-k8s` | guide | kubernetes | text | Kubernetes |
| `lessons/rules/15-lessons` | guide | base | text | Lessons (lessons loop) |
| `aws/rules/27-aws` | guide | infrastructure | text | AWS |
| `obs/rules/32-obs` | guide | operations | text | Observability |
| `core/rules/35-shell-hygiene` | guide | base | text | Shell hygiene |
| `supply-chain/rules/38-supply-chain` | guide | security | text | Software supply chain |
| `gitlab/rules/50-gitlab` | guide | scm | text | GitLab ({{ gitlab.host }}) |
| `github/rules/60-github` | guide | scm | text | GitHub ({{ github.host }}) |
| `stack/rules/65-stack` | guide | scm | text | Stacked MRs/PRs (stk) |
| `repo-bootstrap/rules/67-repo-bootstrap` | guide | scm | text | Repository bootstrap (repoboot) |
| `jira/rules/70-jira` | guide | tracker | text | Jira ({{ jira.url }}) |
| `ticket-workflow/rules/75-ticket-workflow` | guide | delivery | text | Ticket workflow |
| `product/rules/77-product` | guide | product | text | Product work |
| `strategy/rules/78-strategy` | guide | strategy | text | Strategy maps |
| `gdoc/rules/80-gdoc` | guide | workspace | text | Google Workspace ({{ google.domain }}) |
| `linux/rules/82-linux` | guide | infrastructure | text | Linux hosts |
| `provision/rules/85-provision` | guide | infrastructure | text | Provisioning |

## Guard sections

**Reach:** enforced on claude; partial on copilot, gemini; advisory on codex, opencode.

| id | control | domain | decisions | yields | note |
|---|---|---|---|---|---|
| [`k8s/guard.d/10-k8s`](reference/hook-policy.md) | sensor | kubernetes | helper (no rules) | n/a | kubectl/helm clause parsing shared by the rules section |
| [`lessons/guard.d/15-lessons`](reference/hook-policy.md) | sensor | base | ask 1 | declaration | asks on harness lessons confirm\|retire\|propose (human decisions), however wrapped; every other harness lessons call passes |
| [`core/guard.d/20-credentials`](reference/hook-policy.md) | sensor | base | deny 7 | never | denies credential file reads and secret env dumps before they run |
| [`k8s/guard.d/25-k8s-rules`](reference/hook-policy.md) | sensor | kubernetes | deny 4 · ask 7 | declaration | kubeconfig, Secret data, cluster, release, GitOps and IaC mutations |
| [`aws/guard.d/27-aws`](reference/hook-policy.md) | sensor | infrastructure | deny 12 · ask 9 · allow 1 | declaration | credential printing, credential files and secret minting denied (never yields), also when hidden in a form the walker cannot read; secret reads denied and env-carrying reads asked unless piped directly into bare awsx redact; a secret-bearing read piped into awsx redact asked unless the redactor is proven to mask it (aws_redok); configure set\|import\|add-model and eks update-kubeconfig denied; sso login\|logout, login, configure sso and logs tail --follow asked; every aws call not a read (references/read-verbs.md), deployment tools (cdk, sam, copilot, eb, serverless, cdktf, chalice, amplify, awscurl) and curl --aws-sigv4 asked with profile, region, [PROD] and bulk flags, denied from a subagent; unreadable aws calls (a $-word, a pipe rewriting code into a shell, an interpreter, ssh or docker string) counted as changes; two changes in one command or one in a loop, xargs, parallel, watch, find -exec, a trap, function or alias denied; a command made only of plain aws reads, awsx and stdin filters allowed (read fast path, emitted after every later section; never for a glob, {X..Y} or control-character word, --endpoint-url, --ca-bundle or a secret-bearing read outside awsx redact or not redact-proven; aws.read_extra_re widens reads, never changing verbs, ignored when too broad) |
| [`core/guard.d/30-git`](reference/hook-policy.md) | sensor | scm | deny 1 · ask 6 · allow 1 | declaration | denies default-branch pushes; asks on force-push and destructive git |
| [`obs/guard.d/32-obs`](reference/hook-policy.md) | sensor | operations | deny 2 · ask 4 | declaration | key files, literal API keys, raw backend requests, amtool/logcli/grafana-cli |
| [`core/guard.d/35-shell-hygiene`](reference/hook-policy.md) | sensor | base | ask 1 | declaration | asks before a download is piped into an interpreter (also through groups, compound bodies and >( )), run through <( ), or run as the string of sh -c / eval or the program of python -c / perl -e |
| [`supply-chain/guard.d/38-supply-chain`](reference/hook-policy.md) | sensor | security | deny 8 · ask 8 | declaration | verification-off denies, global-install and unpinned-dependency asks, cosign signing and insecure-download asks |
| [`gitlab/guard.d/40-gitlab-closing`](reference/hook-policy.md) | sensor | tracker | deny 1 | declaration | denies closing keywords with a ticket key |
| [`github/guard.d/41-github-closing`](reference/hook-policy.md) | sensor | tracker | deny 2 · allow 1 | declaration | denies closing keywords that would change issue state; lets only the PR to the default branch close its agent-worked #N in a github-issues repository (github.close_issue_on_merge) |
| [`gitlab/guard.d/50-gitlab`](reference/hook-policy.md) | sensor | scm | deny 4 · ask 11 · allow 4 | declaration | API writes, merges/approvals and MR/issue state (main thread asks, subagent denied; a plain glab mr merge of an agent-worked MR into a branch other than the default branch is allowed), stacked MR targets, label-gated edits; MR creates with --fill or --related-issue, or a -t title not matching gitlab.mr_title_re, ask |
| [`github/guard.d/60-github`](reference/hook-policy.md) | sensor | scm | deny 12 · ask 14 · allow 6 | declaration | token printing, API writes, merges/reviews and PR/issue state (main thread asks, subagent denied), provenance labels, stacked PR targets; gh pr merge and gh stack merge (human decisions; label-gated allow in the main thread for agent-worked PRs whose base is not the default branch), gh stack link (label-gated -sub- PR numbers onto the ticket branch), gh stack push\|submit\|sync\|... (deny on the default branch, else ask); PR creates with --fill* or a -t title matching github.pr_title_forbid_re ask |
| [`stack/guard.d/65-stack`](reference/hook-policy.md) | sensor | scm | ask 1 · allow 1 | declaration | stk sync --include-human asks; a sole stk sync allows |
| [`repo-bootstrap/guard.d/67-repo-bootstrap`](reference/hook-policy.md) | sensor | scm | ask 1 | declaration | repoboot apply asks, however it is wrapped |
| [`jira/guard.d/70-jira`](reference/hook-policy.md) | sensor | tracker | deny 5 · ask 5 · allow 4 | declaration | label-gated writes, provenance label on create, human-ticket transitions ask, subagent transitions denied |
| [`ticket-workflow/guard.d/75-ticket-workflow`](reference/hook-policy.md) | sensor | delivery | ask 4 | declaration | key-free branches and subjects, sub worktree paths, squash delivery |
| [`gdoc/guard.d/80-gdoc`](reference/hook-policy.md) | sensor | workspace | deny 1 · ask 2 · allow 2 | declaration | GET-only api, provenance check before writes, ask on mark and mail send |
| [`linux/guard.d/82-linux`](reference/hook-policy.md) | sensor | infrastructure | helper (no rules) | n/a | clause lexer, ssh/scp/rsync parsing, remote allow-list and device targets shared by the rules section |
| [`linux/guard.d/83-linux-rules`](reference/hook-policy.md) | sensor | infrastructure | deny 3 · ask 9 | declaration | remote mutations, sessions, tunnels, uploads, host-key checking, sshpass, private keys, local disk and network changes |
| [`provision/guard.d/85-provision`](reference/hook-policy.md) | sensor | infrastructure | deny 3 · ask 10 | declaration | Proxmox VE, Talos, NixOS, libvirt and QEMU apply steps ask; kubeconfig and talosconfig writes deny; credential prints never yield |

## Hook scripts

**Reach:** registered on every provider that declares its neutral event (`harness status --matrix`, row "extra hook events"); a plan note names the providers that do not.

| id | domain | yields | summary |
|---|---|---|---|
| `lessons/hooks/prompt-signal` | base | n/a | on `prompt` when `lessons.prompt_signals`; records correction / dissatisfaction journal lines (class only, never the prompt); prints nothing |
| `lessons/hooks/stop-retro-nudge` | base | n/a | on `stop` when `lessons.journal`; once per session, a systemMessage when `harness lessons review` is due; never blocks |

## Permission lists

**Reach:** native on claude; advisory on codex, copilot, gemini; none on opencode.

| id | control | domain | decisions | yields | note |
|---|---|---|---|---|---|
| `aws/permissions` | guide | infrastructure | deny 1 · allow 4 | config | awsx, aws sts get-caller-identity and aws configure list\|list-profiles allowed; aws configure export-credentials denied |
| `core/permissions` | guide | base | deny 11 · ask 2 · allow 2 | never | denies reads of credential files in the provider's own permission system |
| `gdoc/permissions` | guide | workspace | ask 1 · allow 12 | config | read commands allowed, writes left to the guard |
| `github/permissions` | guide | scm | deny 1 · ask 73 · allow 34 | config | read-only gh commands allowed; token printing denied |
| `gitlab/permissions` | guide | scm | ask 19 · allow 13 | config | read-only glab commands allowed |
| `jira/permissions` | guide | tracker | allow 12 | config | read commands allowed; writes left to the guard |
| `k8s/permissions` | guide | kubernetes | deny 12 · ask 45 · allow 42 | config | read-only kubectl/helm allowed |
| `lessons/permissions` | guide | base | ask 2 · allow 1 | config | harness lessons allowed; hand edits of the library ask |
| `linux/permissions` | guide | infrastructure | deny 5 · ask 21 · allow 8 | config | local host reads allowed, storage and network changes ask, sshpass and disabled host-key checking denied |
| `obs/permissions` | guide | operations | deny 1 · ask 3 · allow 5 | config | obs and read-only rule tooling allowed, alert-state changes ask, key files denied to Read |
| `product/permissions` |  | product | empty (no rules) | config |  |
| `provision/permissions` | guide | infrastructure | deny 2 · ask 15 · allow 12 | config | prov, uv run --frozen prov and the read forms allowed, apply steps ask, kubeconfig and talosconfig edits denied |
| `repo-bootstrap/permissions` | guide | scm | allow 5 | config | repoboot questions\|answer\|plan\|render\|check allowed; apply is not (the guard asks); never Bash(repoboot:*) |
| `skill-router/permissions` | guide | base | allow 5 | config | allows only the read-only harness prefixes the router uses (catalog, repo owns, repo show) and the two route-task scripts (claude path); never harness repo:* (it would match harness repo init --write) |
| `stack/permissions` | guide | scm | allow 4 | config | stk plan\|status\|check\|sync allowed; never Bash(stk:*) |
| `strategy/permissions` | guide | strategy | allow 10 | config | allows only the read-only harness prefixes (catalog, repo owns, repo show, lessons list), the two map-strategy scripts (claude path), git rev-parse --show-toplevel, the default-branch symbolic-ref read and gh/glab auth status; never harness repo:*, never push or PR/MR creation |
| `supply-chain/permissions` | guide | security | deny 4 · ask 6 · allow 21 | config | verification and audit tools allowed, cosign signing asks, verification-off config and cosign keys denied |
| `ticket-workflow/permissions` |  | delivery | empty (no rules) | config |  |

## MCP servers

**Reach:** native on claude, codex, copilot, gemini; none on opencode.

| id | domain | posture | note |
|---|---|---|---|
| `jira/mcp/jira-mcp` | tracker | read-only | runs `uvx mcp-atlassian` |

## CLIs

**Reach:** provider-independent: linked into `~/.local/bin`, callable by every provider and by you.

| id | domain | posture | target |
|---|---|---|---|
| `aws/bin/awsx` | infrastructure | read-only | `skills/awsx/scripts/awsx.py` |
| `gdoc/bin/gdoc` | workspace | label-gated | `skills/gdoc/scripts/gdoc.py` |
| `jira/bin/jira` | tracker | label-gated | `skills/jira/scripts/jira.py` |
| `k8s/bin/k8s` | kubernetes | read-only | `skills/k8s/scripts/k8s.py` |
| `linux/bin/lx` | infrastructure | read-only | `skills/linux/scripts/lx.py` |
| `obs/bin/obs` | operations | read-only | `skills/obs/scripts/obs.py` |
| `repo-bootstrap/bin/repoboot` | scm | label-gated | `skills/bootstrap-repo/scripts/repoboot.py` |
| `stack/bin/stk` | scm | label-gated | `skills/stk/scripts/stk.py` |
| `supply-chain/bin/supply` | security | read-only | `skills/supply/scripts/supply.py` |
| `ticket-workflow/bin/render-ticket` | delivery | local | `skills/create-ticket/scripts/render-ticket.py` |

## Installers

**Reach:** provider-independent: run by `harness install <tool>`.

| id | domain | script |
|---|---|---|
| `github/install/gh` | scm | `install/gh.sh` |

## Doctor checks

**Reach:** provider-independent: run by `harness doctor`.

| id | control | domain | title |
|---|---|---|---|
| [`aws/doctor/aws-cli`](bundles/aws.md#doctor-checks) | sensor | infrastructure | AWS CLI v2 on PATH |
| [`aws/doctor/aws-identity`](bundles/aws.md#doctor-checks) | sensor | infrastructure | the default AWS profile is logged in (awsx whoami) |
| [`aws/doctor/aws-prod-re`](bundles/aws.md#doctor-checks) | sensor | infrastructure | aws.prod_re compiles as a POSIX ERE (grep -E) |
| [`aws/doctor/aws-read-extra-re`](bundles/aws.md#doctor-checks) | sensor | infrastructure | aws.read_extra_re compiles as a POSIX ERE (grep -E) and matches no canary change (else the guard ignores it whole) |
| [`aws/doctor/awsx-cli`](bundles/aws.md#doctor-checks) | sensor | infrastructure | awsx CLI on PATH |
| [`core/doctor/bash-version`](bundles/core.md#doctor-checks) | sensor | base | bash >= 4 on PATH |
| [`core/doctor/guard-denies-credentials`](bundles/core.md#doctor-checks) | sensor | base | Guard denies reading a credential file |
| [`core/doctor/guard-hook`](bundles/core.md#doctor-checks) | sensor | base | Guard hook rendered, non-empty, executable and parses |
| [`core/doctor/jq`](bundles/core.md#doctor-checks) | sensor | base | jq installed |
| [`core/doctor/local-bin-path`](bundles/core.md#doctor-checks) | sensor | base | ~/.local/bin on PATH |
| [`core/doctor/python3`](bundles/core.md#doctor-checks) | sensor | base | python3 >= 3.9 |
| [`gdoc/doctor/gdoc-auth`](bundles/gdoc.md#doctor-checks) | sensor | workspace | gdoc signed in |
| [`gdoc/doctor/gdoc-cli`](bundles/gdoc.md#doctor-checks) | sensor | workspace | gdoc CLI on PATH |
| [`gdoc/doctor/gdoc-client`](bundles/gdoc.md#doctor-checks) | sensor | workspace | OAuth Desktop client installed |
| [`gdoc/doctor/gdoc-modes`](bundles/gdoc.md#doctor-checks) | sensor | workspace | ~/.config/gdoc is 0700 and its files 0600 |
| [`github/doctor/gh-auth`](bundles/github.md#doctor-checks) | sensor | scm | gh authenticated to {{ github.host }} |
| [`github/doctor/gh-binary`](bundles/github.md#doctor-checks) | sensor | scm | gh installed |
| [`github/doctor/gh-ssh`](bundles/github.md#doctor-checks) | sensor | scm | SSH to {{ github.host }} works |
| [`github/doctor/gh-stack-extension`](bundles/github.md#doctor-checks) | sensor | scm | gh stack extension absent or at the pinned v{{ github.stack_extension_version }} |
| [`github/doctor/gh-token-mode`](bundles/github.md#doctor-checks) | sensor | scm | gh hosts.yml is private (0600) |
| [`gitlab/doctor/gitlab-ssh`](bundles/gitlab.md#doctor-checks) | sensor | scm | SSH to {{ gitlab.host }} works |
| [`gitlab/doctor/glab-auth`](bundles/gitlab.md#doctor-checks) | sensor | scm | glab authenticated to {{ gitlab.host }} |
| [`gitlab/doctor/glab-binary`](bundles/gitlab.md#doctor-checks) | sensor | scm | glab installed |
| [`gitlab/doctor/glab-token-mode`](bundles/gitlab.md#doctor-checks) | sensor | scm | glab config is private (0600) |
| [`jira/doctor/jira-auth`](bundles/jira.md#doctor-checks) | sensor | tracker | jira whoami succeeds against {{ jira.url }} |
| [`jira/doctor/jira-cli`](bundles/jira.md#doctor-checks) | sensor | tracker | jira CLI on PATH |
| [`jira/doctor/jira-token-file`](bundles/jira.md#doctor-checks) | sensor | tracker | ~/.config/jira present and private (0600) |
| [`jira/doctor/uvx`](bundles/jira.md#doctor-checks) | sensor | tracker | uvx available for jira-mcp |
| [`k8s/doctor/clusters-doc`](bundles/k8s.md#doctor-checks) | sensor | kubernetes | clusters doc generated |
| [`k8s/doctor/helm-binary`](bundles/k8s.md#doctor-checks) | sensor | kubernetes | helm installed |
| [`k8s/doctor/k8s-cli`](bundles/k8s.md#doctor-checks) | sensor | kubernetes | k8s CLI on PATH |
| [`k8s/doctor/kube-contexts`](bundles/k8s.md#doctor-checks) | sensor | kubernetes | kubeconfig has at least one context |
| [`k8s/doctor/kubectl-binary`](bundles/k8s.md#doctor-checks) | sensor | kubernetes | kubectl installed |
| [`lessons/doctor/lessons-index-fresh`](bundles/lessons.md#doctor-checks) | sensor | base | lessons INDEX.md is not older than the newest lesson record |
| [`lessons/doctor/lessons-review-keys`](bundles/lessons.md#doctor-checks) | sensor | base | lessons.correction_re and lessons.dissatisfaction_re compile under grep -E |
| [`lessons/doctor/lessons-stale-candidates`](bundles/lessons.md#doctor-checks) | sensor | base | No stale candidate lessons |
| [`linux/doctor/lx-cli`](bundles/linux.md#doctor-checks) | sensor | infrastructure | lx CLI on PATH |
| [`linux/doctor/ssh-agent`](bundles/linux.md#doctor-checks) | sensor | infrastructure | ssh-agent holds a key (exit code only; keys are never printed) |
| [`linux/doctor/ssh-aliases`](bundles/linux.md#doctor-checks) | sensor | infrastructure | ~/.ssh/config has at least one Host alias |
| [`linux/doctor/ssh-binary`](bundles/linux.md#doctor-checks) | sensor | infrastructure | OpenSSH client installed |
| [`obs/doctor/obs-backends`](bundles/obs.md#doctor-checks) | sensor | operations | at least one observability backend configured |
| [`obs/doctor/obs-cli`](bundles/obs.md#doctor-checks) | sensor | operations | obs CLI on PATH |
| [`obs/doctor/obs-hosts-re`](bundles/obs.md#doctor-checks) | sensor | operations | obs.hosts_re is a POSIX ERE covering every configured backend |
| [`obs/doctor/obs-keys`](bundles/obs.md#doctor-checks) | sensor | operations | every backend's key file exists |
| [`obs/doctor/obs-reach`](bundles/obs.md#doctor-checks) | sensor | operations | every backend reachable and accepts its key |
| [`product/doctor/product-config`](bundles/product.md#doctor-checks) | sensor | product | product.* config is valid (PRD sections, release-note categories, prioritisation model, roadmap buckets) |
| [`product/doctor/product-skills`](bundles/product.md#doctor-checks) | sensor | product | write-release-notes, write-prd, plan-epic and prioritise skills rendered |
| [`provision/doctor/infra-root`](bundles/provision.md#doctor-checks) | sensor | infrastructure | provision.infra_root is set and is a git repository |
| [`provision/doctor/kvm`](bundles/provision.md#doctor-checks) | sensor | infrastructure | /dev/kvm is writable (fast local VM tests; without it QEMU falls back to slow TCG) |
| [`provision/doctor/nix`](bundles/provision.md#doctor-checks) | sensor | infrastructure | nix installed (optional: locking and building nixos-disko flakes, the installer ISO, nixos-anywhere --vm-test) |
| [`provision/doctor/prov-cli`](bundles/provision.md#doctor-checks) | sensor | infrastructure | prov renderer on PATH or pinned in provision.infra_root (optional; the skill explains the steps without it) |
| [`provision/doctor/pve-assistant`](bundles/provision.md#doctor-checks) | sensor | infrastructure | proxmox-auto-install-assistant installed (optional: Proxmox VE answer-file ISOs) |
| [`provision/doctor/qemu`](bundles/provision.md#doctor-checks) | sensor | infrastructure | qemu-system-x86_64 installed (optional: local VM tests) |
| [`provision/doctor/seed-iso`](bundles/provision.md#doctor-checks) | sensor | infrastructure | xorriso or cloud-localds installed (optional: building NoCloud seed ISOs) |
| [`provision/doctor/talosctl`](bundles/provision.md#doctor-checks) | sensor | infrastructure | talosctl installed (optional: Talos config generation and validation) |
| [`provision/doctor/virsh`](bundles/provision.md#doctor-checks) | sensor | infrastructure | virsh installed (optional: libvirt VM tests) |
| [`repo-bootstrap/doctor/repoboot-cli`](bundles/repo-bootstrap.md#doctor-checks) | sensor | scm | repoboot CLI on PATH and its packs parse |
| [`repo-bootstrap/doctor/repoboot-scm-cli`](bundles/repo-bootstrap.md#doctor-checks) | sensor | scm | An SCM CLI is on PATH (gh or glab) |
| [`skill-router/doctor/skill-router-skills`](bundles/skill-router.md#doctor-checks) | sensor | base | route-task skill rendered |
| [`stack/doctor/stk-cli`](bundles/stack.md#doctor-checks) | sensor | scm | stk CLI on PATH |
| [`stack/doctor/stk-git-update-refs`](bundles/stack.md#doctor-checks) | sensor | scm | git supports rebase --update-refs (2.38+) |
| [`stack/doctor/stk-scm-cli`](bundles/stack.md#doctor-checks) | sensor | scm | An SCM CLI is on PATH (glab or gh) |
| [`strategy/doctor/strategy-config`](bundles/strategy.md#doctor-checks) | sensor | strategy | strategy.* config is valid (map directory, number of options) |
| [`strategy/doctor/strategy-skills`](bundles/strategy.md#doctor-checks) | sensor | strategy | map-strategy skill and strategy-planner agent rendered |
| [`supply-chain/doctor/supply-cli`](bundles/supply-chain.md#doctor-checks) | sensor | security | supply CLI on PATH |
| [`supply-chain/doctor/supply-config`](bundles/supply-chain.md#doctor-checks) | sensor | security | every signer identity_re is anchored ^...$ and does not match the empty string |
| [`supply-chain/doctor/supply-detect`](bundles/supply-chain.md#doctor-checks) | sensor | security | supply detect runs offline on the current directory |
| [`ticket-workflow/doctor/ticket-workflow-render-ticket`](bundles/ticket-workflow.md#doctor-checks) | sensor | delivery | render-ticket CLI on PATH |
| [`ticket-workflow/doctor/ticket-workflow-scm`](bundles/ticket-workflow.md#doctor-checks) | sensor | delivery | An SCM CLI is on PATH (glab or gh) |
| [`ticket-workflow/doctor/ticket-workflow-skills`](bundles/ticket-workflow.md#doctor-checks) | sensor | delivery | work-ticket and create-ticket skills rendered |
| [`ticket-workflow/doctor/ticket-workflow-tracker`](bundles/ticket-workflow.md#doctor-checks) | sensor | delivery | A tracker CLI is on PATH (jira or gh) |
| [`ticket-workflow/doctor/ticket-workflow-trackers`](bundles/ticket-workflow.md#doctor-checks) | sensor | delivery | ticket_workflow.trackers entries are valid (match compiles, tracker known, project only with jira) |

## Manual steps

**Reach:** provider-independent: done once by a human; `harness steps --pending` lists the open ones.

| id | domain | title |
|---|---|---|
| [`aws/steps/aws-cli-install`](bundles/aws.md#aws-cli-install) | infrastructure | Install the AWS CLI v2 |
| [`aws/steps/aws-readonly-profile`](bundles/aws.md#aws-readonly-profile) | infrastructure | Make a read-only role the default profile |
| [`aws/steps/aws-sso-login`](bundles/aws.md#aws-sso-login) | infrastructure | Configure an SSO profile and log in |
| [`core/steps/bash4`](bundles/core.md#bash4) | base | Use bash >= 4 (macOS ships 3.2) |
| [`core/steps/install-jq`](bundles/core.md#install-jq) | base | Install jq (the guard fails closed without it) |
| [`core/steps/local-bin-path`](bundles/core.md#local-bin-path) | base | Put ~/.local/bin on your PATH |
| [`gdoc/steps/admin-trust`](bundles/gdoc.md#admin-trust) | workspace | Admin allow-list (only if sign-in says 'blocked by your administrator') |
| [`gdoc/steps/consent-screen`](bundles/gdoc.md#consent-screen) | workspace | Configure the OAuth consent screen as Internal |
| [`gdoc/steps/desktop-client`](bundles/gdoc.md#desktop-client) | workspace | Create a Desktop OAuth client and install its JSON |
| [`gdoc/steps/enable-apis`](bundles/gdoc.md#enable-apis) | workspace | Enable the Drive, Docs, Sheets and Gmail APIs |
| [`gdoc/steps/gcp-project`](bundles/gdoc.md#gcp-project) | workspace | Create a GCP project inside your organisation |
| [`gdoc/steps/gdoc-login`](bundles/gdoc.md#gdoc-login) | workspace | Sign in |
| [`github/steps/agent-labels`](bundles/github.md#agent-labels) | scm | Create the agent-* labels in repos you will work in (optional, per repo) |
| [`github/steps/gh-auth`](bundles/github.md#gh-auth) | scm | Authenticate gh (browser device flow, PAT fallback) |
| [`github/steps/gh-stack-extension`](bundles/github.md#gh-stack-extension) | scm | Install the gh stack extension at the pinned version (optional) |
| [`github/steps/install-gh`](bundles/github.md#install-gh) | scm | Install the GitHub CLI |
| [`github/steps/ssh-key`](bundles/github.md#ssh-key) | scm | Register an SSH key with GitHub |
| [`gitlab/steps/gitlab-agent-labels`](bundles/gitlab.md#gitlab-agent-labels) | scm | Create the agent-* labels in the groups you work in (optional) |
| [`gitlab/steps/gitlab-ssh-key`](bundles/gitlab.md#gitlab-ssh-key) | scm | Register an SSH key with {{ gitlab.host }} |
| [`gitlab/steps/glab-auth`](bundles/gitlab.md#glab-auth) | scm | Authenticate glab to {{ gitlab.host }} |
| [`gitlab/steps/install-glab`](bundles/gitlab.md#install-glab) | scm | Install the GitLab CLI (glab) |
| [`jira/steps/install-uv`](bundles/jira.md#install-uv) | tracker | Install uv (for the read-only jira-mcp server) |
| [`jira/steps/jira-fields`](bundles/jira.md#jira-fields) | tracker | Record your projects' custom field ids in harness.toml (optional) |
| [`jira/steps/jira-pat`](bundles/jira.md#jira-pat) | tracker | Create a Jira personal access token and store it in ~/.config/jira |
| [`k8s/steps/clusters-doc`](bundles/k8s.md#clusters-doc) | kubernetes | Generate the clusters doc |
| [`k8s/steps/gitops-checkout`](bundles/k8s.md#gitops-checkout) | kubernetes | Clone your GitOps repo and set k8s.gitops_root (optional) |
| [`k8s/steps/install-kubectl`](bundles/k8s.md#install-kubectl) | kubernetes | Install kubectl (and helm) |
| [`k8s/steps/kubeconfig-contexts`](bundles/k8s.md#kubeconfig-contexts) | kubernetes | Merge your clusters' kubeconfig contexts (human-managed) |
| [`lessons/steps/enable-journal`](bundles/lessons.md#enable-journal) | base | Turn on the journal and prompt signals (opt-in) |
| [`lessons/steps/read-the-loop`](bundles/lessons.md#read-the-loop) | base | Read how the lessons loop works (you confirm, retire and propose) |
| [`linux/steps/ssh-agent-key`](bundles/linux.md#ssh-agent-key) | infrastructure | Load your SSH key into ssh-agent |
| [`linux/steps/ssh-aliases`](bundles/linux.md#ssh-aliases) | infrastructure | Give every host an alias in ~/.ssh/config |
| [`obs/steps/configure-backends`](bundles/obs.md#configure-backends) | operations | Describe your observability backends in local/harness.toml |
| [`obs/steps/obs-api-key`](bundles/obs.md#obs-api-key) | operations | Create a read-only API key per backend |
| [`provision/steps/infra-root`](bundles/provision.md#infra-root) | infrastructure | Point provision.infra_root at your infrastructure repository |
| [`provision/steps/install-prov`](bundles/provision.md#install-prov) | infrastructure | Install the prov renderer (optional) |
| [`repo-bootstrap/steps/repo-bootstrap-packs`](bundles/repo-bootstrap.md#repo-bootstrap-packs) | scm | Optional: point repo_bootstrap.pack_dirs at your architecture packs |
| [`stack/steps/stack-github-repo-settings`](bundles/stack.md#stack-github-repo-settings) | scm | GitHub: repository settings for stacked PRs |
| [`stack/steps/stack-gitlab-project-settings`](bundles/stack.md#stack-gitlab-project-settings) | scm | GitLab: project settings for stacked MRs |
| [`stack/steps/stack-read-the-flow`](bundles/stack.md#stack-read-the-flow) | scm | Read how a stack is merged (you merge it) |
| [`supply-chain/steps/configure-identities`](bundles/supply-chain.md#configure-identities) | security | Name the signers `supply verify` trusts in local/harness.toml |
| [`supply-chain/steps/install-supply-tools`](bundles/supply-chain.md#install-supply-tools) | security | Install the pinned supply-chain scanners you want (osv-scanner, cosign, syft) |
| [`ticket-workflow/steps/repo-overrides`](bundles/ticket-workflow.md#repo-overrides) | delivery | Know how a repository yields and overrides (read once) |

## Providers

**Reach:** the tier: enforced (guard hook with ask), partial (guard hook, ask mapped), advisory (no hook).

| id | tier | summary |
|---|---|---|
| [`providers/claude`](providers/claude.md) | enforced | Claude Code CLI |
| [`providers/codex`](providers/codex.md) | advisory | OpenAI Codex CLI |
| [`providers/copilot`](providers/copilot.md) | partial | GitHub Copilot CLI |
| [`providers/gemini`](providers/gemini.md) | partial | Gemini CLI |
| [`providers/opencode`](providers/opencode.md) | advisory | OpenCode / Kilo |

## Profiles

**Reach:** a named bundle and provider selection: `[hub].profile` or `harness bootstrap --profile`.

| id | domains | posture | bundles | providers | summary |
|---|---|---|---|---|---|
| `profiles/github-dev` | base, scm, delivery | label-gated | core, github, ticket-workflow | claude | GitHub SCM + Issues, ticket workflow, Claude Code |
| `profiles/gitlab-jira` | base, scm, tracker, delivery | label-gated | core, gitlab, jira, ticket-workflow | claude | GitLab MRs + Jira tickets, ticket workflow, Claude Code |
| `profiles/minimal` | base | local | core | claude | core only, Claude Code |
| `profiles/platform-engineer` | base, scm, tracker, delivery, kubernetes, workspace, infrastructure | label-gated | core, gitlab, github, jira, ticket-workflow, k8s, gdoc, aws | claude, gemini | GitLab + GitHub + Jira + k8s + gdoc + aws, Claude Code and Gemini CLI |
<!-- generated:end -->

## Posture by domain

<!-- generated:begin source=bundles/*/bundle.toml#posture -->
Skills, agents, CLIs and MCP servers by domain and posture (the strongest effect without a human prompt, weakest first).

| domain | read-only | local | label-gated |
|---|---|---|---|
| base | `core/agents/Plan`, `core/agents/code-reviewer`, `skill-router/skills/route-task` | `core/agents/Auto`, `lessons/skills/evaluate-lessons`, `lessons/skills/retro` | — |
| scm | — | — | `repo-bootstrap/bin/repoboot`, `repo-bootstrap/skills/bootstrap-repo`, `stack/bin/stk`, `stack/skills/stk` |
| tracker | `jira/mcp/jira-mcp` | — | `jira/bin/jira`, `jira/skills/jira` |
| delivery | — | `ticket-workflow/bin/render-ticket` | `ticket-workflow/skills/create-ticket`, `ticket-workflow/skills/work-ticket` |
| kubernetes | `k8s/agents/infra-architect`, `k8s/agents/k8s-auditor`, `k8s/agents/k8s-triage`, `k8s/bin/k8s`, `k8s/skills/k8s` | — | — |
| workspace | — | — | `gdoc/bin/gdoc`, `gdoc/skills/gdoc` |
| operations | `obs/agents/obs-triage`, `obs/bin/obs`, `obs/skills/obs` | — | — |
| infrastructure | `aws/agents/aws-triage`, `aws/bin/awsx`, `aws/skills/awsx`, `linux/agents/linux-auditor`, `linux/agents/linux-triage`, `linux/bin/lx`, `linux/skills/linux`, `provision/agents/provision-planner` | `provision/skills/provision` | — |
| security | `supply-chain/agents/supply-architect`, `supply-chain/agents/supply-auditor`, `supply-chain/agents/supply-triage`, `supply-chain/bin/supply`, `supply-chain/skills/supply` | `supply-chain/skills/audit-deps`, `supply-chain/skills/pin-deps` | — |
| product | `product/skills/prioritise` | — | `product/skills/plan-epic`, `product/skills/write-prd`, `product/skills/write-release-notes` |
| strategy | `strategy/agents/strategy-planner` | — | `strategy/skills/map-strategy` |
<!-- generated:end -->

Posture says what a component does without a prompt; which writes stay with a human whatever
the posture is in [governance §9 "Who does what"](governance.md#9-who-does-what).
