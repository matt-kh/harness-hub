# Architecture

harness-hub is a bootstrap kit for **agent harnesses**: the instructions, skills, sub-agents,
permission lists, MCP servers and command guards that make an AI coding agent behave like a
disciplined colleague. One config file describes *your* organisation; the hub renders it into
every agent provider you use. This repository is governed by [PRINCIPLES.md](PRINCIPLES.md)
(one document per principle in [`principles/`](principles/)): read it before changing the
contracts below, and name the principle a change serves.

```
                bundles/*  (public, generic)        local/  (gitignored, yours)
                ────────────────────────────        ─────────────────────────────
                rules, skills, agents, guard        harness.toml, private bundles
                rules, permissions, manifests       (org hosts, field ids, trust)
                              │                                   │
                              └──────────────┬────────────────────┘
                                             ▼
                                 harness render / plan / apply
                                             │
        ┌──────────────┬──────────────┬──────┴───────┬──────────────┬──────────────┐
        ▼              ▼              ▼              ▼              ▼              ▼
    ~/.claude      ~/.gemini      ~/.copilot     ~/.codex     ~/.config/opencode  ~/.local/bin
   (Claude Code)  (Gemini CLI)   (Copilot CLI)  (Codex CLI)   (OpenCode / Kilo)   (CLIs)
```

Provider directories are **render targets**. The hub never lives inside them, never touches
their runtime state (sessions, credentials, plugins, memory), and records every file it writes
in a state file so `plan`, `sync`, `doctor` and `uninstall` know exactly what they own.

## Contracts

The sections below are normative. Bundle authors, provider adapters and the engine all depend
on them; change them only with a schema version bump and a CHANGELOG "Migration" entry.

### 1. Repository layout

```
PRINCIPLES.md, principles/ the governing principles (summary + one document each)
AGENTS.md (CLAUDE.md)     instructions for agents changing this repository
bootstrap                 curl-able entry: exec bin/harness bootstrap "$@"
bin/harness               bash launcher: checks python3 >= 3.9, jq, git; exec python3 -m harness
lib/harness/              engine, python stdlib only (no pip); _vendor/tomli for python < 3.11
schema/                   JSON Schema (2020-12 subset) for harness.toml, bundle.toml, provider.toml
bundles/<name>/           one bundle per capability (see §3)
providers/<name>/         one adapter per agent product (see §4)
profiles/<name>.toml      named bundle+provider selections for `bootstrap --profile`
tools/<tool>.lock.json    pinned tool downloads: version + sha256 per os/arch
tools/gate/               private-identifier gate (patterns, allowlist, script), companion-file gate
templates/                harness.toml template (generated from schema)
tests/                    engine unit tests, fakes/bin/*, fixtures, smoke scripts
docs/                     hand-written pages with generated regions (see §8)
local/                    GITIGNORED private overlay (see §2)
build/                    GITIGNORED render products (config.json, guard.env, rendered tree),
                          build/release/ (default `harness pack --out`); HARNESS_BUILD_DIR relocates it
```

### 2. Configuration: `local/harness.toml`

Single source of truth for everything organisation- or person-specific. TOML, comments
allowed, **secrets never** (validation rejects keys named `*token*|*secret*|*password*|*bearer*`
and 30+ character high-entropy strings; secrets live in the files the tools own, listed in
`docs/reference/secrets.md`).

Layering, lowest to highest precedence:

1. `bundles/<b>/defaults.toml` for every active bundle
2. org overlay file passed to `harness init --from` (stored as `local/harness.org.toml`)
3. `local/harness.toml`
4. `local/harness.user.toml` (machine-specific)
5. environment `HARNESS_<SECTION>_<KEY>` (e.g. `HARNESS_JIRA_URL`)

Resolution: `--config PATH` > `$HARNESS_CONFIG` > `$HARNESS_HOME/local/harness.toml`.
`bin/harness` sets `HARNESS_HOME` to the checkout it lives in (an inherited value naming another
checkout is ignored with a note); `python3 -m harness` and rendered scripts read the variable as is.

Canonical keys (bundles declare what they need under `[requires.config]`; the compiled schema
is the union):

```toml
schema_version = 1

[identity]
email = "you@example.com"

[hub]
bundles   = ["core", "github", "ticket-workflow"]
providers = ["claude"]
# profile = "github-dev"            # alternative to listing bundles; explicit lists win

[core]
default_branch_re = "^(master|main)$"   # git push here is denied (repo can opt in to ask)
ticket_example    = "PROJ-123"          # used in reasons and docs
model_policy      = { plan = "fable", execute = "opus" }
agent_labels      = { worked = "agent-worked", created = "agent-created", drafted = "agent-drafted" }
agent_label_re    = "^agent-"

[gitlab]
host = "gitlab.example.com"
personal_repo_re = ""                   # top-level paths where a default-branch push asks instead of denying

[github]
host  = "github.com"
login = "octocat"

[jira]
url  = "https://jira.example.com"
kind = "server"                         # server | cloud (only server is implemented)
link_types = ["relates", "blocks", "issue split"]
[jira.fields.PROJ]                      # per project, from `jira fields PROJ`
problem_description = "customfield_20000"
[[jira.issue_types]]                    # optional per-org type rules for create-ticket
name = "Task"; standalone = true; requires = []
[jira.mcp]
enabled = true

[k8s]
prod_re          = "(^|[-_./:])(prod|production)([-_./:]|$)"
gitops_root      = "~/dev/gitops"
gitops_repo_match = "gitops"
clusters_doc     = "local/bundles/<org>/references/clusters.md"
broken_contexts  = []

[google]
domain = "example.com"

[trust]                                 # rendered into Claude Code autoMode.environment
source_control = ["github.com/octocat/*"]
domains        = []
notes          = ""

[providers.gemini]
ask_as = "deny"                         # providers without an "ask" decision: deny | allow
[providers.copilot]
ask_as = "deny"

[doctor]
warn_only = []                          # doctor check ids downgraded to WARN
```

The engine compiles the layered result to `build/config.json` (for itself and for python
tools) and `build/guard.env` (flat `KEY=value` lines parsed by the guard, never sourced; see
§5). Every
bundle contributes its env names in `[provides.env]`.

Build directory: `$HARNESS_BUILD_DIR` if set; else `<hub>/build` only when the config is the
canonical `<hub>/local/harness.toml` (by realpath), because rendered skills read
`${HARNESS_HOME}/build/config.json`; any other config (fixtures, CI, experiments) compiles to
`${XDG_CACHE_HOME:-~/.cache}/harness/build/<sha1(realpath(config))[:12]>/`. `harness test`
gives every child suite a fresh temporary `HARNESS_BUILD_DIR`, so tests never overwrite the
live compiled config. `harness status` prints the resolved directory; `doctor` and
`steps --pending` export `HARNESS_CONFIG_JSON` pointing into it.

### 3. Bundles: `bundles/<name>/`

```
bundle.toml               manifest (schema/bundle.schema.json)
defaults.toml             default config values this bundle needs
rules/NN-<topic>.md       instruction fragments; rendered as managed blocks (templated)
skills/<skill>/           complete skills, Agent Skills layout (SKILL.md + scripts/ + references/)
skill-fragments/<skill>/  files overlaid into a skill owned by another bundle (same relative paths; org overlays only, principle 10)
agents/<name>.md          sub-agent definitions (Claude Code front-matter; other providers inline)
guard.d/NN-<topic>.sh     guard rule sections (bash, sourced by concatenation, see §5)
guard.d/tests.sh          guard test rows for this bundle (uses the shared t/tc/tr/g helpers)
hooks/<name>.sh           event hook scripts ([[provides.hooks]], neutral events, §5); copied verbatim
permissions.toml          [permissions] allow/ask/deny lists in Claude Code rule syntax
mcp.toml                  [servers.<name>] command/args/env; secrets only as env_files = { VAR = "~/path" }
bin/                      scripts exposed in ~/.local/bin (symlinked to the rendered copy)
install/<tool>.sh         tool installers used by `harness install <tool>`
doctor/*.sh               check scripts (exit 0 ok, 1 warn, 2 fail)
tests/run.sh              bundle test entry (skills' own tests live under skills/*/scripts/tests)
```

Manifest (`bundle.toml`):

```toml
[bundle]
name = "github"; schema_version = "1"; summary = "…"; description = """…"""
depends_on = ["core"]; recommends = ["ticket-workflow"]; conflicts_with = []; any_of = []
owners = []; docs = "docs/bundles/github.md"; stability = "stable"     # tags: deprecated, use [taxonomy]

[requires.binaries.gh]
min_version = "2.60.0"; version_cmd = "gh --version"; version_regex = 'gh version ([0-9.]+)'
install = "gh"; optional = false; why = "…"

[requires.config."github.login"]
type = "string"; required = true; pattern = '^[A-Za-z0-9-]+$'; description = "…"; example = "octocat"

[requires.secrets.gh_token]
where = "~/.config/gh/hosts.yml"; written_by = "gh auth login"; mode = "0600"; description = "…"; rotate = "docs/runbooks/rotate-github-token.md"

[provides]
rules = ["rules/40-github.md"]; skills = []; skill_fragments = ["skill-fragments/work-ticket/**"]
agents = []; guard_rules = ["guard.d/60-github.sh"]; permissions = "permissions.toml"; mcp = ""
bin = []; env = { WORK_TICKET_GH = "gh" }

[[provides.hooks]]        # neutral hook events beyond the guard (§5); none by default
event = "stop"; script = "hooks/stop-note.sh"; when = "github.stop_note"; timeout = 5; note = "…"

[[manual_steps]]
id = "gh-auth"; title = "…"; once_per = "account"; needs = ["browser"]; minutes = 3
why = "…"; how = """markdown, may use {{ github.host }}"""
[manual_steps.verify]
cmd = "gh auth status --hostname {{ github.host }}"; expect = { exit = 0, stdout_regex = "Logged in" }
unblocks = ["gh-auth"]

[[doctor_checks]]
id = "gh-auth"; severity = "fail"; cmd = "…"; expect = { exit = 0 }; timeout = 10
offline_skip = true; fix = "gh-auth"; providers = []

[uninstall]
keeps = ["~/.config/gh/**"]; notes = "…"

[taxonomy]                # component classification, docs/reference/taxonomy.md
domain = "scm"; posture = "label-gated"; function = "govern"
[taxonomy.components]     # overrides, keyed by the component id without "<bundle>/"
"guard.d/41-github-closing" = { domain = "tracker" }

[harness]                 # guides (feedforward) and sensors (feedback), principle 6
coverage_note = "what the pairing does not cover"
guides  = [ { kind = "rule", ref = "rules/60-github.md", checks = ["guard.d/60-github.sh"], note = "…" },
            { kind = "permission", ref = "permissions.toml", checks = ["guard.d/60-github.sh"] } ]
sensors = [ { kind = "guard", ref = "guard.d/60-github.sh" }, { kind = "doctor", ref = "doctor_checks" },
            { kind = "test", ref = "guard.d/tests.sh" } ]
```

Rules:
- `{{ section.key }}` is the only template syntax (spaces required, lowercase dotted key). It is
  expanded in `rules/*.md`, `agents/*.md`, `*.md` under `skills/`, and in manifest strings
  (`how`, `cmd`). Scripts are copied verbatim. A missing key with no default is a `plan` error.
- `doctor_checks[].fix` must name a `manual_steps[].id` in the same bundle or be a literal
  command; `harness lint` fails on dangling ids.
- `[harness]` declares what the bundle steers with and what checks it (Fowler's harness
  engineering). Guide kinds: `rule`, `skill`, `permission`, `agent`, `template`; sensor kinds:
  `guard`, `doctor`, `test`, `lint`, `review-agent`, `provider-feature`. `ref` is a
  bundle-relative path; for `doctor` a `doctor_checks` id or `doctor_checks` (all of them), for
  `lint` a lint rule name (`manifest`, `templates`, `guard-syntax`, `guard-reasons`,
  `guard-messages`, `guides-sensors`, `dependencies`, `private-ids`, `taxonomy`, `env-provides`,
  `rule-guard-pairing`, `permissions-vs-guard`, `agent-tools`, `skill-description`,
  `fragments-target`, `profile-sane`, `stability`, `yields`, `provider-honesty`, `shim-fixtures`,
  `guide-checks`, `hooks-events`), for `provider-feature` `<provider>:<feature>`
  naming an entry of that provider's `features` (§4) — an inferential sensor that lives in the
  product, such as `claude:auto-mode-classifier`. A ref that resolves to nothing is a lint error; a bundle with guides but no
  sensors, sensors but no guides, or (public bundles) no `[harness]` at all is a lint warning.
  A guide's optional `checks` lists the sensors that check it, as `ref` values of the same
  bundle's `sensors`; lint (`guide-checks`) errors on a ref no sensor declares and warns on a
  public guide without `checks` unless `coverage_note` names its topic (basename without
  extension and `NN-`). `Bundle.pairing()` stays per bundle; `unpaired_guides()` is per guide.
  `coverage_note` states what is deliberately not sensed. Rendered as "Guides and sensors" in
  `docs/bundles/<b>.md` (with a **pairs with** column) and summarised in
  `docs/reference/harness-coverage.md` (with an **unpaired guides** column).
- `[[provides.hooks]]` registers a script for a **neutral hook event** (§5): `event` is
  `prompt` or `stop` (`session-start` and `session-end` are reserved), `script` is
  `hooks/<name>.sh`, `when` a dotted config key or a list of them that must all be truthy,
  `timeout` 1–60 seconds (default 5). Render copies the script into the hooks directory of
  every provider that declares the event (§4) and registers it there; a provider that does
  not gets a plan note, an unknown event is a render error. The script reads the neutral
  envelope on stdin, prints nothing or one JSON object, and never blocks. Lint
  (`hooks-events`) checks that the script exists and parses, that the `when` keys exist,
  that some provider declares the event (warning) and that no two bundles ship the same
  script name. Hook scripts are components (`<bundle>/hooks/<name>`, function `govern`, no
  posture, yields `n/a`).
- Every `deny`/`ask` `# rule:` reason in `guard.d/` states the alternative action; lint warns
  (`guard-reasons`) when the reason contains none of *use, instead, ask, run, mention, see,
  pass, pipe, check, drop, hand*. The runtime `deny "…"` / `ask "…"` / `defer "…"` strings the
  agent actually sees carry that alternative too; lint warns (`guard-messages`) on one that,
  with `$(…)`, `${…}` and `$NAME` removed, contains none of those words.
- Every component has a stable **id** derived from its path, never declared and never
  renamed to fit: `<bundle>/<kind-dir>/<name>` without the extension
  (`k8s/agents/k8s-triage`, `core/guard.d/30-git`, `core/permissions`, `jira/mcp/jira-mcp`,
  `jira/bin/jira`, `github/install/gh`, `core/doctor/jq`, `core/steps/install-jq`); bundles
  are bare, providers and profiles are `providers/<p>` and `profiles/<p>`, so the bundle
  names `providers` and `profiles` are reserved.
- `[taxonomy]` classifies the components ([taxonomy](docs/reference/taxonomy.md)): `domain`
  and `posture` are required on public bundles, `function` is an optional default for skills
  and agents; `[taxonomy.components]` overrides `domain`, `function`, `posture` or `note` per
  component. Every public skill and agent has a function and a posture, every CLI and MCP
  server a posture; rules, guard sections, permission lists, installers and manual steps
  take no posture and have a fixed function (as do CLIs, MCP servers and doctor checks).
  Kind, control, model and decisions are derived. Facets never go into provider-format
  front matter. `harness lint` (rule `taxonomy`) checks all of this; `harness catalog` and
  `docs/catalog.md` list every component. `yields` is derived from the kind (declaration,
  name, text, config, never, n/a); `never` is reserved for `core/guard.d/20-credentials` and
  `core/permissions`; a declaration guard section starts with
  `repo_owns <id> <domain> && return 0` (§5, §11).
- Numeric prefixes order rule fragments and guard sections across bundles
  (`05` routing (rule only), `10` k8s, `15` lessons, `20` credentials, `25` k8s rules, `27` aws, `30` git, `32` obs, `35` shell hygiene, `38` supply chain, `40`/`41` closing keywords
  (gitlab/github), `50` gitlab, `60` github, `65` stack, `67` repo bootstrap, `70` jira, `75` ticket workflow, `77` product, `78` strategy (rule only), `80` gdoc,
  `82`/`83` linux (definitions / rules), `85` provision,
  `90+` private); a rule and the guard section that enforces it share `NN-<topic>`.
  Bands reserved for planned bundles are listed in [docs/roadmap.md](docs/roadmap.md).

### 4. Providers: `providers/<name>/`

```
provider.toml             where each artifact goes and how it is written
shim.sh                   hook envelope translation (only if the provider has command hooks)
shim-<event>.sh           neutral event translation and output filter, one per declared event (§5)
README.md                 verified-against version and date, quirks
tests/*.in.json,*.out.json  shim fixtures: NAME starts with the case word (allow, deny, ask,
                          unknown-tool, malformed), variants after `-` (lint `shim-fixtures`)
tests/<event>/*.in.json   event shim fixtures, with .out.json and an optional .envelope.json
                          (the neutral envelope the hook must receive; lint `hooks-events`)
```

```toml
features = ["auto-mode-classifier", "permission-prompt"]   # optional; provider-feature sensor refs (§3)

[provider]
name = "claude"; binary = "claude"; version_cmd = "claude --version"; min_version = "2.0.0"; home = "~/.claude"

[targets]
instructions = { path = "~/.claude/CLAUDE.md", mode = "managed-block" }
skills       = { path = "~/.claude/skills/<name>", mode = "dir" }
agents       = { path = "~/.claude/agents/<name>.md", mode = "file" }
settings     = { path = "~/.claude/settings.json", mode = "json-merge", owner_keys = ["hooks", "permissions", "env", "autoMode"] }
hooks        = { path = "~/.claude/hooks", mode = "dir", event = "PreToolUse", matcher = "Bash", shim = "" }
mcp          = { mode = "json-merge", path = "~/.claude.json", key = "mcpServers" }

[targets.hooks.events.stop]   # neutral events beyond the guard (§5), keyed by the neutral name
name = "Stop"; entry = '{"hooks": [{"type": "command", "command": "{command}", "timeout": {timeout}}]}'
shim = ""; timeout_unit = "s"; matcher = ""; note = ""   # all optional

[capabilities]
hook_enforced = true; permissions = "native"; ask = true; subagent_identity = true; skills = "native"; agents = "native"; models = "core"; mcp = "native"
```

`[capabilities]` states what the adapter can do, honestly (`harness lint` `provider-honesty`):
`hook_enforced` (the guard runs as a blocking pre-tool hook), `ask` (the hook protocol has an
"ask the user" decision), `subagent_identity` (optional, default false: the hook input tells a
subagent call from a main-thread call, so the guard can deny human decisions in a subagent;
only with an enforced guard hook), `permissions`, `skills`, `agents`, `models`, `mcp`,
`instructions` and free-text `notes`. `harness status --matrix` and the generated
[capability matrix](docs/reference/capability-matrix.md) render them per provider.

`[targets.hooks.events.<neutral>]` maps a neutral hook event to the provider's event `name`.
`entry` is the JSON template of one hook entry: `{command}`, `{matcher}`, `{event}` (the
provider event name) and `{hook}` (the script name without `.sh`) are substituted as JSON
string contents, `{timeout}` as a bare integer in `timeout_unit` (`s`, default, or `ms`;
bundles declare seconds). A top-level `"matcher": ""` is dropped when no `matcher` is
declared. With a `shim`, the command is `HARNESS_HOOK=<hooks dir>/<script> bash <hooks
dir>/<shim>` (the shim is copied next to the script, as the guard shim is); without one it
is `bash <hooks dir>/<script>`. Registration follows the guard's `register`: `settings`
merges `[entry]` into the settings target at `hooks.<name>`; `file` adds it to the
`hooks.<name>` array of the register file, whose base is the guard `entry` document (with
no event hooks the file is byte-identical to the guard-only one). Entries are ordered by
bundle (dependency order), then script name. Providers without a hooks target or without
the event get a plan note instead.

Write modes: `dir` and `file` (copy, tracked by sha256), `managed-block` (insert/replace a
block delimited by `<!-- harness:begin bundle=<b> file=<f> -->` … `<!-- harness:end bundle=<b> file=<f> -->`,
everything outside untouched), `json-merge` (deep merge; only `owner_keys` are replaced, every
other key preserved; on conflict the user wins and the plan shows `CONFLICT`), `toml-block`
(a fenced managed table in Codex `config.toml`).

### 5. Guard

The guard is a bash script that decides `allow | ask | deny | pass` for a shell command.
Its **neutral envelope is the Claude Code PreToolUse format** so that the existing 500+ test
rows stay valid:

```
stdin : {"tool_name":"Bash","tool_input":{"command":"…"},"cwd":"…"}
        optional: "session_id":"…" (journal), "agent_id":"…" (set only on a subagent's call)
stdout: {"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow|ask|deny","permissionDecisionReason":"…"}}
        (nothing on stdout = pass, let the provider's own permission system decide)
exit  : 0 always; malformed input → deny (fail closed)
```

`bundles/core/guard/engine.sh` holds the input parsing, decision helpers (`allow`, `ask`,
`deny`, `defer`, `human_decision`, `human_decision_defer`, `flush`), the `pending_allow`
variable and the final flush. `pending_allow` is a variable assignment
(`pending_allow="reason"`), not a function: the flush emits it as an allow after every section
has run, unless a deny or a deferred ask came first.

**Caller identity.** A non-empty `agent_id` sets `IN_SUBAGENT=true`; absent, empty or `null`
leaves it `false` (`agent_type` is never read: Claude Code also sets it on the main thread of a
session started with `--agent`). Human decisions — merge, approve, PR/MR, issue and ticket
state — go through `human_decision` (deny when `IN_SUBAGENT`, else `ask`) or
`human_decision_defer` (deny when `IN_SUBAGENT`, else `defer`), so the main thread carries one
out only on the user's explicit, confirmed request. Both take `REASON [SUBAGENT_NOTE]`: the
subagent deny reason is `REASON — SUBAGENT_NOTE`, and without a note (or with an empty one) the
default text about merges and PR/MR, issue and ticket state. The note lets a bundle use the same
mechanism for its own human-approved actions (e.g. cloud changes) with a message that fits them;
it must still say what to do instead. The main-thread ask or defer never shows the note. Only providers with `subagent_identity`
(claude) send `agent_id`. Elsewhere the fallback is the ask path: on copilot and gemini the shim
builds the envelope from scratch (no `agent_id`, fixtures `ask-agent-id`) and maps `ask`
through `ask_as` (default deny) for every caller; on codex and opencode the guard is advisory.
The capability matrix row "subagent deny (merge, state)" shows which. Each bundle's
`guard.d/NN-*.sh` is a section that only uses those helpers. **Render concatenates**
`engine.sh` + active sections sorted by prefix + `engine-flush.sh` into one
`hooks/guard-bash.sh` per provider home, so runtime cost equals today's single file and the
audit surface is one file. The concatenated script parses `hooks/guard.env` (from
`build/guard.env`; flat `KEY=value`, never sourced) at start; environment variables already
set win.

**Repository yield.** Before the sections run, the engine resolves the repository root from
the hook's `cwd` (not from a command's target directory) and reads `.harness.toml` (§11)
without a subshell per line, so a full-size file stays inside the hook's time budget. Every
section runs as a function; a yielding section's first command is the yield check, and it
emits nothing when the repository owns its domain or id. Only plain shared assignments, multi-line function definitions and a
marked `# never-yields:` prelude may precede the check: the prelude holds the rules no
repository lifts (commands that print a stored credential; the ask on shell writes to
`.harness.toml`). `20-credentials` carries no check (and is hard-listed in
`REPO_NEVER_YIELDS`). Override precedence: environment > `.harness.toml` `[overrides]` >
`guard.env` > default; only allow-listed `WORK_TICKET_*` names (the `# repo-override:`
comments) are read from the file.

Provider shims translate envelopes:

| provider | stdin | decision mapping |
|---|---|---|
| claude | native | native |
| gemini | `{tool_name:"run_shell_command", tool_input:{command}, cwd}` → neutral | `allow`→`{decision:"allow"}`, `deny`→`{decision:"deny",reason}`, `ask`→ per `providers.gemini.ask_as` |
| copilot | `{toolName:"bash", toolArgs:"<json string>"}` → neutral | `deny`→`{permissionDecision:"deny",permissionDecisionReason}`, `ask`→ per `providers.copilot.ask_as` |
| codex, opencode | no command hook | advisory only; `harness status --matrix` says so |

**Neutral hook events.** Hook scripts beyond the guard (`[[provides.hooks]]`, §3) use the
same convention: the neutral envelope of each event is the Claude Code payload of the
matching event, minus the fields the hub never reads (`transcript_path`, the last assistant
message). Unlike the guard, every event has a shim, Claude included: it builds the envelope and
allow-lists the hook's output, so a hook can never block or inject text. The command is
`HARNESS_PROVIDER=<provider> HARNESS_HOOK=<script> bash <shim>`, every path shell-quoted:

```
prompt  stdin : {"session_id":"…","cwd":"…","prompt":"…","hook_event_name":"UserPromptSubmit"}
stop    stdin : {"session_id":"…","cwd":"…","stop_hook_active":false,"hook_event_name":"Stop"}
        stdout: nothing, or one JSON object with any of
                {"systemMessage":"…"}                                (shown to the user)
                {"hookSpecificOutput":{"additionalContext":"…"}}     (added to the model's context)
exit    : 0 always; these hooks never block, never print a decision
```

Claude Code adds plain stdout of a `UserPromptSubmit` hook to the model's context and honours
`decision`, `continue` and `reason`; "Claude speaks the envelope natively" holds for the guard
only, and the event shim lets none of that through.

| provider | `prompt` | `stop` | translation |
|---|---|---|---|
| claude | `UserPromptSubmit` | `Stop` | `shim-event.sh` for both: the payload minus `transcript_path` and `last_assistant_message`; output allow-listed to `systemMessage` (and `hookSpecificOutput {hookEventName, additionalContext}` on `UserPromptSubmit`), exactly one object or nothing; timeouts in seconds |
| gemini | `BeforeAgent` | `AfterAgent` (every turn) | `shim-prompt.sh` / `shim-stop.sh`: Gemini parses stdout as one JSON object, so the shim prints `systemMessage` (and, on `BeforeAgent` only, `hookSpecificOutput {hookEventName, additionalContext}`) as that object, or nothing (non-JSON hook output is dropped); never `decision`, `continue` or `reason`; timeouts in ms |
| copilot | `userPromptSubmitted` | `sessionEnd` | `shim-prompt.sh` / `shim-stop.sh`: prompt from `.prompt // .userPrompt // .message`, session from `.session_id // .sessionId`; no message channel, so the hook's output is discarded; written to the published spec, verify on install |
| codex, opencode | – | – | no hook contract; the scripts are not rendered (plan note) |

Every event shim requires `jq`; it prints nothing without it, when stdin is not exactly one JSON
object, when `HARNESS_HOOK` is unreadable or when the hook exits non-zero, and it exits 0. The
payload is data: it reaches the hook through jq on stdin, never through the command line.
Fixtures pin this per event (`tests/<event>/`, lint `hooks-events`): at least the cases
`malformed`, `garbage`, `silent` and `decide`, run from `tests/run.sh` as `<event>:<shim>`.

Test rows live in `bundles/<b>/guard.d/tests.sh` and use the shared helpers from
`bundles/core/guard/tests/lib.sh` (`t EXPECTED 'cmd'`, `tc EXPECTED cwd 'cmd'`,
`tr EXPECTED 'reason-regex' 'cmd'`, `g` for git-stub state, `tj on|off|unset EXPECTED 'cmd'`
for the opt-in journal: line shape, and no word of the command in the file). `harness test guard` builds the
concatenated script for **all** bundles into `build/` and runs every bundle's rows against it
with stubs from `bundles/core/guard/tests/stubs/` on `PATH`. Under `harness test --jobs N`
(N > 1) the guard is built once and the rows run as one `guard[<bundle>]` shard per bundle
(`HARNESS_TEST_ROWS=<bundle>`), in parallel with the other suites.

### 6. Engine commands

`bootstrap [--from FILE.bundle [--dest DIR] [--origin URL]]`, `init`, `bundles`,
`catalog [--kind K] [--bundle B] [--domain D]`,
`config validate|get|set|explain|migrate`, `plan`, `apply`, `sync`, `render`, `doctor`,
`status [--matrix]`, `install <tool>`, `upgrade [--to latest|TAG|BRANCH]`,
`pack [--out DIR] [--tag TAG] [--tools os/arch,...] [--self-extract]`,
`verify FILE.bundle|FILE.run`, `release check [TAG]|notes TAG`, `uninstall`, `test [suite]`, `lint [--skip RULE]`, `docs generate|check`,
`repo [show] [DIR] | owns ID [DIR] | init [DIR] [--write]` (§11),
`lessons list|show|new|note|confirm|retire|review|stats|validate|propose|index|journal`,
`steps [--pending]`, `version`. Global flags: `--config`, `--home`, `--json`, `--offline`,
`--yes`, `--dry-run`. Environment: `HARNESS_HOME`, `HARNESS_CONFIG`, `HARNESS_OFFLINE`,
`HARNESS_BUILD_DIR` (where `build/` products go; tests point it at a temp dir so a live hub's
`build/config.json` is never overwritten), `NO_COLOR`.

`pack`, `verify`, `bootstrap --from`, `upgrade` and `release` are the distribution commands (§10). `lint` adds
principle and consistency checks to the manifest checks: `guides-sensors`, `guard-reasons`, `guard-messages`,
`taxonomy` (§3), `yields` (§11), `rule-guard-pairing` and `guide-checks` (§3); `env-provides` (`[provides.env]` keys the guard would
drop); `permissions-vs-guard` (each `Bash(<prefix>:*)` allow/deny rule run through the guard
built from core + the bundle); `agent-tools` (read-only agents with write tools or a
permissionMode, hard-coded models); `skill-description` (length, trigger phrase, workflow
scope); `fragments-target`; `profile-sane`; `stability` (CONTRIBUTING "Stability levels"); and
`dependencies`: every binary a script in `bin/`, `bootstrap`, `bundles/**/*.sh`,
`providers/**/*.sh`, `tools/gate/*.sh` or `lib/harness/*.sh` (the `.run` header) invokes must be on the allow-list in
`lib/harness/lint.py` or declared by some bundle (`[requires.binaries]`, `[provides] bin`);
the scan is a heuristic (`lib/harness/shell_scan.py`) and reports one warning per binary.
`tests/unit/test_deps.py` holds the engine to stdlib-or-`_vendor` imports.

`plan` renders to a temporary tree and diffs against the live targets and the state file:
`create | update | skip | conflict | orphan` per path. `apply` executes the plan, backing up
every modified file to `~/.local/state/harness/backups/<timestamp>/` and writing
`<provider home>/.harness-state.json` (`{version, applied_at, files: {path: {sha256, bundle, mode}}}`).
`sync` (and `status`) classifies each managed path as `clean | drifted | missing | foreign`;
merged targets (`json-merge`, `managed-block`, `toml-block`) compare only the owned values or
blocks, so keys and text the provider or user own never count as drift. It can adopt a
drifted rendered file back into its source bundle (`--adopt`) so that edits made through the
provider land in the repo.

`lessons` (`lib/harness/lessons.py`, the only parser and writer of lesson records) keeps a
private library under `lessons.dir` (default `<state>/lessons`; refused under the hub or inside
any git checkout) and reads the guard journal (§5) read-only; `review` exits 0 due, 1 not due,
3 without journal, session or lines, 4 on an error; `validate` runs the hub's own sensors on a `git archive
HEAD` copy with the candidate edit applied; `propose` writes an issue draft and a `create.sh`
it never runs ([lessons](docs/reference/lessons.md)).

Rendering is deterministic: sorted keys, LF endings, no timestamps inside rendered content
([principle 9](principles/09-deterministic-by-construction.md)).

### 7. State, backups, safety

- The engine only ever writes paths it declared in the plan. Runtime state of a provider
  (`projects/`, `sessions/`, `.credentials.json`, `plugins/`, `skills/synced/`, memory) is
  never read, listed or written.
- Foreign files (present, not in state) are kept; `--adopt PATH` backs up and replaces; nothing
  is deleted without a backup and never outside the managed set.
- `uninstall` removes only state-listed paths and honours every bundle's `[uninstall].keeps`.

### 8. Documentation

Hand-written pages with generated regions:
`<!-- generated:begin source=bundles/github/bundle.toml -->` … `<!-- generated:end -->`.
`harness docs generate` rewrites the regions from manifests, provider adapters, the CLI help
and the `# rule: <pattern> -> <decision> : <reason>` comments in guard sections;
`harness docs check` fails when a region is stale. Manual steps in `docs/bundles/<b>.md` use
`### <id> — <title>` headings so `doctor` can link `docs/bundles/<b>.md#<id>`.

Generated pages and regions: `docs/bundles/<b>.md` (summary, **Components**, requirements,
manual steps, doctor checks, guides and sensors, uninstall), `docs/providers/<p>.md`, and in
`docs/reference/`: `cli.md`, `config-schema.md`, `hook-policy.md`, `secrets.md`,
`capability-matrix.md`, `harness-coverage.md` and `taxonomy.md` (facet values, facets and
reach by kind, source `lib/harness/taxonomy.py`); `docs/catalog.md` holds two regions, every
component by kind (`bundles/*/bundle.toml#catalog`) and the domain × posture matrix
(`bundles/*/bundle.toml#posture`). `README.md` holds four regions: the bundle table
(`bundles/*/bundle.toml#readme`), the provider matrix with tiers (`providers/*/provider.toml#readme`),
the principle heading, count and list (`PRINCIPLES.md#readme`) and the core bundle's required
binaries (`bundles/core/bundle.toml#readme`); the rest of the README is prose, kept true by the
companion-file gate's `readme` check.

### 9. Portability

Supported: Linux, WSL2, macOS. Bash 3.2 must parse every script (`bash -n` in CI on macOS);
bash ≥ 4 features (`mapfile`, `declare -A`) are allowed only behind a `BASH_VERSINFO` check
that `doctor` reports. Never rely on GNU-only `timeout`, `readlink -f`, `sed -i`, `stat -c`,
`sha256sum`: use the `hn_timeout`, `hn_realpath`, `hn_sha256` helpers from
`bundles/core/lib/compat.sh` or python. All python is stdlib and runs on 3.9+.
Regexes in `sed`/`awk` are POSIX ERE only: BSD sed has no `\s \S \b \w \< \>` (they match the
literal letter; use `[[:space:]]`, `[^[:alnum:]_]`, …). Brace a variable that is directly followed
by a non-ASCII character (`"${var}—"`, not `"$var—"`): macOS ctype counts bytes ≥ 0x80 as
identifier characters, so the unbraced form names another, unset variable. `bundles/core/tests/run.sh`
checks both.

### 10. Distribution

The repository is the product: installing the hub means taking a copy of the repository and
owning it. Every channel is plain git (a remote, a mirror or a `git bundle` file); there is no
server, registry, daemon, language package or telemetry. Narrative and runbooks:
[docs/distribution.md](docs/distribution.md), [docs/runbooks/self-host.md](docs/runbooks/self-host.md).

| Tier | What | Install |
|---|---|---|
| Upstream distribution | the public hub on GitHub | nothing; it is the reference |
| Org platform instance | a fork or mirror on the org's own git host with org bundles committed in-repo and an org overlay (`harness init --from`) | `git clone` from the org remote or from a bundle file |
| Workstation | a clone plus gitignored `local/` | `bootstrap` (or `bootstrap --from FILE.bundle`) |

**Release artifact** (`harness pack`, default `--out build/release`):

```
harness-hub-<version>.bundle  git bundle: --branches --tags HEAD (history included); with --tag TAG:
                              every tag, no branches, so a clone checks out TAG
tools/<asset>                 optional, --tools os/arch,...: tools/*.lock.json assets, sha256-checked
INSTALL.txt                   verify / clone / bootstrap, plus the bootstrap --from and offline-upgrade forms
SHA256SUMS                    sha256 of every file above (`sha256sum -c` / `shasum -a 256 -c`)
harness-hub-<version>.run     optional, --self-extract: POSIX sh header + uncompressed tar of the
                              files above (the outer SHA256SUMS adds this file's line)
```

`<version>` is `--tag`, else an exact tag on `HEAD`, else `<VERSION>-g<sha7>`.

**`.run` envelope.** The header is the tracked template `lib/harness/selfextract-header.sh`
(`#!/bin/sh`, POSIX, shellcheck-clean, parses under bash 3.2) with `@VERSION@ @TAG@ @BUNDLE@
@PAYLOAD_SHA256@ @PAYLOAD_SIZE@ @SKIP@` substituted (values restricted to
`[A-Za-z0-9._+-]`); its last line is `__PAYLOAD_BELOW__` and the payload starts on line
`@SKIP@`, read with `tail -n +SKIP`. The payload is a GNU-format tar written by python
`tarfile`: sorted names, parent directories as entries, uid/gid 0, empty owner names, mode
0644 (0755 for directories), mtime of the released commit (`SOURCE_DATE_EPOCH` wins), so the
same files give the same bytes; the header is deterministic too. The git bundle inside is not
guaranteed byte-identical between builds, so `SHA256SUMS` and the build provenance identify a
specific build.
Flags: `--check` (payload size and sha256 against the header, then every inner `SHA256SUMS`
line; installs nothing), `--list`, `--extract DIR`, `--dest DIR` (default `~/harness-hub`),
`--release-dir DIR` (default `${XDG_DATA_HOME:-~/.local/share}/harness/releases/<version>/`,
the same base as the engine's data dir; `--release-dir` or `HOME` is required, as is `--dest`
or `HOME`), `--`; the first other word and everything after it are passed on, and a `--dest`
or `--release-dir` among them is refused. Install: verify, unpack into the release dir (kept, so `origin` stays
fetchable offline and `tools/` stays available to `harness install --from`), refuse a
non-empty `--dest` that is not a hub clone, `git clone [-b TAG]`, `exec` the clone's
`bootstrap`. Upgrade (when `--dest/.git` exists): first refuse a clone without `bin/harness`
and `bootstrap` and a dev build (empty `@TAG@`; it installs only), then `git fetch BUNDLE
'refs/tags/*:refs/tags/*'`, `origin` -> the bundle, `exec harness upgrade --to TAG` with the
passed-on arguments minus the bootstrap-only flags (`--bundles`, `--providers`, `--profile`,
`--email`, `--adopt`, `--from`, `--origin` with their values, `--no-install-tools`; printed).
The sha256 ladder `hn_sha256` is a copy of `bundles/core/lib/compat.sh`'s (a unit test keeps
them identical). `verify FILE.run` runs `sh FILE.run --check`, then the `SHA256SUMS` check.

**Versions and releases.** SemVer 2.0.0 (`util.SEMVER_RE`, `util.version_key` for §11
precedence; loose strings fall back to `parse_version`). Release tags are annotated bare SemVer
`X.Y.Z[-pre]` (no `v` prefix) on `main`, `VERSION` equals the tag. Pushing any tag runs
`.github/workflows/release.yml`: a `gate` job lets only bare SemVer 2.0.0 names through (any
other tag, `v1.2.3` included, ends green with every job skipped), `preflight` runs `harness
release check TAG --json`, `checks` calls `ci.yml` (`workflow_call`), `build` packs with
`--tools` for linux/darwin × amd64/arm64 and `--self-extract`, verifies, installs from the
`.run` into a temp home with the fake CLIs and writes the notes (`harness release notes`), and
`publish` (the only job with `contents: write`, `id-token: write`, `attestations: write`)
refuses an existing release, attests build provenance for every asset, creates a draft release
(`--prerelease` for pre-release tags) and then publishes it. `workflow_dispatch` builds a dev
artifact (empty tag) or rebuilds a tag (`publish=true` to publish). `release check` reports a
problem for: a tag that is not bare SemVer (a `v` prefix is rejected) or carries `+build`; a
missing or lightweight tag; `VERSION` at the tag (or in the working tree when `HEAD` is the
tag) not matching; no `## [X.Y.Z] - YYYY-MM-DD` heading with a valid date, or entries left
under `[Unreleased]`; `local/` at the tag or in its history; a dirty tree; a tag not on
`REMOTE/BRANCH` (skipped with `--no-remote`); tool assets of the release platforms sharing a
basename. It warns when the CHANGELOG link line is missing or `HEAD` is not the tag commit, and
reports signed tags. Remote-tracking refs and stashes are never bundled.

Excluded, and asserted: `pack` refuses a dirty working tree (uncommitted or untracked files
would silently be missing) and refuses when any bundled ref tracks a `local/` path at its tip
or anywhere in its history; the check runs on the refs before the bundle is written and again
on the heads the finished bundle lists. `build/`, state, backups and credentials are never in
git. Provider CLIs and MCP server packages are not redistributed (pinned, verified and
documented instead). Without network (`--offline` or a failed download) the bundle is still
written; with `--tools` the missing assets are listed and `pack` exits 1.

**`verify FILE.bundle`** runs `git bundle verify` in a throw-away repository (so it works
outside any checkout), prints heads and tags, and checks every `SHA256SUMS` entry beside the
file whose file is present (a mismatch fails; a missing file warns).

**`bootstrap --from FILE.bundle [--dest DIR] [--origin URL]`** (also `./bootstrap --from`)
verifies and clones the bundle into `DIR` (default `~/harness-hub`; must be absent or empty),
checks out the newest tag when the bundle has no `HEAD`, sets `origin` to `URL` (default: the
bundle file, so `git fetch` from a newer bundle at the same path upgrades offline), and then
`exec`s the clone's own `bootstrap` with every other argument (`--from`, `--dest`,
`--origin`, `--home` and `HARNESS_HOME` are dropped: the clone is its own hub).
**Offline upgrade:** point `origin` at a newer bundle file
(`git -C ~/harness-hub remote set-url origin /path/NEW.bundle`, or fetch its tags with
`git fetch /path/NEW.bundle 'refs/tags/*:refs/tags/*'`) and run `harness upgrade --to TAG`.
`upgrade --to` tolerates a failed `git fetch --tags` when TAG is already in the clone
("fetch failed; using local tag"); otherwise it fails and names this flow.

**`upgrade [--to latest|TAG|BRANCH] [--no-apply]`**: `latest` (the default) fetches tags
(skipped with `--offline`) and checks out the highest SemVer release tag, pre-releases
excluded, failing with the `--to BRANCH` and bundle-file alternatives when there is none; a
local branch name (or one `origin/` knows) is checked out and fast-forwarded
(`git pull --ff-only`); anything else is a tag. Then the CHANGELOG sections between the old
and new `VERSION`, `plan`, `apply` (unless `--no-apply` / `--dry-run`) and `doctor`, whose
exit status is returned.

`tests/smoke/pack.sh` exercises pack → verify → `bootstrap --from` → `doctor --offline`, then
`pack --self-extract` → `.run --check/--list/--extract` → `.run` install → `doctor --offline`
→ `.run` upgrade.

### 11. Repository-level declaration: `.harness.toml`

A repository declares what its own harness covers in `.harness.toml`, provider-neutral and
committed ([principle 8](principles/08-user-level-by-design.md); authors' guide:
[docs/repo-level.md](docs/repo-level.md)).

- **Location.** The repository root: the git root of the hook's `cwd` for the guard, of the
  working directory for skill preflights (the directory holding `.git`, a directory or a
  worktree file).
- **`[repo]`** — `name`, `harness` (where the repository's own harness is described;
  informational), `tracker` (`github-issues` | `jira`: the repository's source of truth for
  tickets; wins over the user's `ticket_workflow.trackers`, which wins over the host) and
  `project` (Jira only: `/create-ticket`'s default project). The ticket-workflow facts scripts
  report the result as `tracker` with its `tracker_source` (`repo`, `config`, `host`).
- **`[owns] domains`** — taxonomy domain values (`base`, `scm`, `tracker`, `delivery`,
  `kubernetes`, `workspace`, `operations`, `infrastructure`, `security`, `product`, `strategy`); every component in an owned domain yields there.
- **`[owns] components`** — catalog ids (`core/guard.d/30-git`,
  `ticket-workflow/skills/work-ticket`).
- **`[overrides]`** — allow-listed `WORK_TICKET_*` names with string values: exactly the
  `# repo-override: NAME = "default" -> effect` comments in guard sections, documented in the
  [hook policy](docs/reference/hook-policy.md#repo-overrides). Client paths,
  `HARNESS_GUARD_ENV`, `HARNESS_CRED_EXTRA_RE` and every `*_PY`, `GUARD_*`, `HARNESS_*` or
  `*CRED*` name are deny-listed and never read from the file. Per key: environment >
  `.harness.toml` > `guard.env` > default.
- **Format.** A TOML subset the guard parses in bash 3.2: `[section]`, `key = "str"` or
  `'str'`, `key = ["a", "b"]`, one statement per line, `#` comment lines; no inline comments,
  escapes, multi-line arrays or inline tables; `[owns]` keys are arrays; a repeated key is
  ignored (the first one counts); at most 16 KiB and 400 lines, else the whole file is
  ignored. Schema: `schema/repo.schema.json`.
- **Readers.** The guard engine (§5), the skills' preflight scripts (`harness repo owns ID`)
  and `harness repo` (§6). Unknown keys, unknown names and lines outside the subset are
  ignored and reported (one stderr note per line from the guard, at most five per command,
  then a count; a problem from `harness repo`), never fatal: the file fails open.
- **Writers.** A human: the file lifts user-level rules, so `Write`/`Edit` of
  `**/.harness.toml` ask (`core/permissions`) and shell writes to it ask (the
  `core/guard.d/30-git` prelude); neither yields.
- **Credential exemption.** `core/guard.d/20-credentials`, `core/permissions` and the
  `# never-yields:` preludes (in `github/guard.d/60-github`, `k8s/guard.d/25-k8s-rules` and
  `obs/guard.d/32-obs` the commands that print a stored credential) never yield; naming them, or the domain
  `base`, in `[owns]` has no effect on them.
- Changing the allow-list or the file's keys is a contract change: schema bump and a
  CHANGELOG Migration paragraph.
