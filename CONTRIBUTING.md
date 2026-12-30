# Contributing

Thanks for helping. harness-hub is used on real machines to keep AI agents inside governance
rules, so changes are judged first on *can this make an agent do something it should not*,
then on everything else. [PRINCIPLES.md](PRINCIPLES.md) is the core,
[ARCHITECTURE.md](ARCHITECTURE.md) is the normative contract, and this page is the practical
loop. Agents: start with [AGENTS.md](AGENTS.md). Everyone taking part follows the
[Code of Conduct](CODE_OF_CONDUCT.md); how decisions are made and who maintains what is in
[GOVERNANCE.md](GOVERNANCE.md) and [MAINTAINERS.md](MAINTAINERS.md).

## Principles first

- Every PR names the principle(s) it serves in the PR template's "Principle(s) served" line,
  or writes "neutral". Numbers are enough: "1, 6".
- A change that conflicts with a principle says so and either changes course or proposes the
  principle change in the same PR ([change procedure](principles/README.md#change-procedure)).
- The checks that implement the principles:

  | Principle | Check |
  |---|---|
  | [1 Lightweight](principles/01-lightweight.md) | `tests/unit/test_deps.py` (stdlib imports only), `harness lint` binary allow-list, bash 3.2 parse in CI |
  | [2 Developer-first](principles/02-developer-first.md) | guard reasons state an alternative; doctor `fix` names a real step |
  | [3 Platform for everyone](principles/03-platform-for-everyone.md) | private-identifier gate, template key lint |
  | [4 Install as a platform](principles/04-install-as-a-platform.md) | offline bootstrap smoke test |
  | [5 Distributed as a git repo](principles/05-distributed-as-a-git-repo.md) | `tests/smoke/pack.sh` |
  | [6 Harness engineering](principles/06-harness-engineering.md) | `harness lint` guides/sensors pairing and taxonomy checks, guard test rows, companion-file gate (rows, CHANGELOG entry, README, issue reference), `ticket-workflow-trackers` doctor check |
  | [7 Extensible core](principles/07-extensible-core.md) | PR template, CHANGELOG "Principles" entries |
  | [8 User-level by design](principles/08-user-level-by-design.md) | `harness lint` `yields` rule, guard rows for `.harness.toml` yield, `harness repo` unit test |
  | [9 Deterministic by construction](principles/09-deterministic-by-construction.md) | render-determinism smoke, guard build `cmp`, pack unit tests, create-ticket and k8s goldens, `harness lint` `stability`, section-75 guard rows |
  | [10 Composable bundles](principles/10-composable-bundles.md) | `sync_inline.py --check` in core tests, `harness lint` `manifest`, `profile-sane`, `fragments-target`, `dependencies`; per-bundle core-only guard builds; shared shim runner |

## Contributions are the steering loop

The harness improves when a recurring problem becomes a guide or a sensor
([principle 6](principles/06-harness-engineering.md)).

- **An agent repeated a mistake** → add or sharpen a guide (rule text, skill step) *and* pair
  it with a sensor (guard rule plus rows, lint rule, test). A guide alone is a hope.
- **A check fired without saying what to do** → fix the cause, then rewrite the message so it
  names the alternative. Agents read these messages as instructions for their next attempt.
- **A sensor fired on legitimate work** → that is a sensor bug: narrow the pattern and add a
  row for the legitimate case.
- **A sensor stayed silent when it should have fired** → add the missed case as a test row
  first, then fix the sensor.
- Agents may draft the rule, row or doc; a human reviews it like any other change.

## Development loop

```sh
git clone git@github.com:<you>/harness-hub.git && cd harness-hub
git config user.email "<id>+<login>@users.noreply.github.com"   # the gate rejects other addresses
make install        # pre-commit hooks: pre-commit, commit-msg, pre-push (unit + smoke only)
make test           # bin/harness test — guard rows, engine unit tests, bundle tests (~5 min serial; `bin/harness test --jobs auto` runs them in parallel; run before pushing guard/skill changes)
make lint-tools     # once: pinned ruff, mypy, zizmor into .venv-lint (dev-only, never an install path)
make lint           # ruff ratchet + mypy, bin/harness lint, Markdown link check
make gate           # private-identifier gate + its self-test
make docs           # bin/harness docs check (generated regions are current)
make render-check   # render twice into fresh HOMEs, diff -r must be empty
```

The noreply address covers commits you make locally; merges made through the GitHub UI use
your account's primary email instead. Before you merge a pull request in the browser, enable
both switches under GitHub *Settings → Emails*: **Keep my email addresses private** and
**Block command line pushes that expose my email**. Without them the merge commit carries the
primary address and the `gate` job on the default branch fails.

### Python lint and types

The Python code (engine, bundle CLIs, tests, tools) is checked by
[ruff](https://docs.astral.sh/ruff/) and [mypy](https://mypy.readthedocs.io/), dev-only tools
pinned by hash in `tools/lint/requirements.txt`. CI's `lint` job, the pre-commit hooks and
`make lint` all run them:

- **ruff** uses the rules in `ruff.toml` (pyflakes, error-level pycodestyle, bugbear, bandit;
  target python 3.9). Legacy findings are counted per file and rule in
  `tools/lint/ruff-baseline.json`, and `tools/lint/ruff_ratchet.py` holds them to a ratchet:
  - a **new file** must be clean;
  - a **changed file** may not add findings, though its old ones may stay;
  - when you **fix** findings, run `tools/lint/ruff_ratchet.py --update` and commit the
    lower counts. The check fails until you do, so the baseline only shrinks;
  - when you **rename** a file with findings, move its entry in `ruff-baseline.json` to the
    new path in the same change, or it counts as a new file.

  Look at one file with `ruff check --config ruff.toml FILE`. Formatting is not enforced yet.
- **zizmor** audits `.github/workflows/` for security problems (template injection,
  persisted credentials, unpinned or impostor actions). It needs python 3.11 or newer, so
  `make lint` skips it on older pythons; CI always runs it, with the online audits. A finding
  that is intended gets an inline `# zizmor: ignore[<rule>]` with the reason.
- **mypy** checks the files listed in `mypy.ini` against python 3.9, with no baseline. The
  pin stays below mypy 1.20 (`tools/lint/bounds.txt`), the first release that needs python
  3.10 to run, because the lock must resolve for the engine's 3.9 floor.
  `tests/unit/test_lint_tools.py` keeps the pre-commit versions equal to
  `tools/lint/requirements.in` and every pin below its bound.

Bumping a tool touches three files: the pin in `tools/lint/requirements.in`, the lock
`requirements.txt` (compiled with the command in its header, for python 3.9), and the two
`additional_dependencies` in `.pre-commit-config.yaml`. `make bump-lint-tools` (needs
[uv](https://docs.astral.sh/uv/)) runs `tools/lint/bump.sh`, which does all three for the
newest releases that are at least a week old and within `tools/lint/bounds.txt`. Dependabot
does not handle these tools: it cannot keep the 3.9 floor in the lock. Instead the weekly
`lint-tools-bump` workflow runs the same script. When something is due, it pushes the
`lint-tools-bump` branch and opens or comments on the "Lint tool bump ready" issue, with a
link that opens the PR. Open the PR from that link so CI runs as usual. Commit any follow-up
(a lower ruff baseline, a mypy fix) to that branch; once it carries your commits the workflow
never overwrites it. A pin never moves backwards, and a tool that drops python 3.9 stops the
script with a message: add a bound for it to `tools/lint/bounds.txt`.

Work against a throw-away home so nothing touches your real provider directories:

```sh
HOME=$(mktemp -d) bin/harness plan --config tests/fixtures/harness.ci.toml
```

Put your own identifiers in `local/gate-denylist.txt` (gitignored, one ERE per line) before
your first commit: the gate then catches your company's hostnames and project keys, not only
the generic shapes. See [tools/gate/README.md](tools/gate/README.md).

## Adding a bundle

Read [ARCHITECTURE §3](ARCHITECTURE.md#3-bundles-bundlesname) first. Checklist:

- [ ] `bundles/<name>/bundle.toml` validates (`bin/harness lint`); `depends_on = ["core"]`
      unless there is a reason; `docs = "docs/bundles/<name>.md"`.
- [ ] Every organisation-specific value is a `[requires.config."<section>.<key>"]` with a
      description, a pattern where it makes sense and a documentation-value `example`.
      Defaults go in `defaults.toml`. Nothing organisation-specific is hard-coded anywhere.
- [ ] Secrets are declared in `[requires.secrets.<id>]` by **path only**, with the tool that
      writes them and a `rotate` runbook. The bundle never reads them.
- [ ] Guard rules in `guard.d/NN-<topic>.sh` use only the engine helpers (`allow`, `ask`,
      `deny`, `defer`, `human_decision`, `human_decision_defer`) and the `pending_allow`
      variable (an assignment, `pending_allow="reason"`, not a function); pick the
      numeric prefix from the table in §3; every rule has a
      `# rule: <pattern> -> <decision> : <reason>` comment (feeds
      [hook-policy](docs/reference/hook-policy.md)).
- [ ] Human decisions (merge, approve, PR/MR, issue or ticket state) go through
      `human_decision` / `human_decision_defer`, never a plain `ask`/`defer`: they deny a
      subagent caller and ask the main thread ([ARCHITECTURE §5](ARCHITECTURE.md#5-guard));
      add rows for both callers (`T_AGENT`). The optional second argument, a subagent note
      (`human_decision "REASON" "NOTE"`), replaces the default merge/state text in the
      subagent deny, so a bundle can use the same mechanism for its own human-approved actions
      (e.g. cloud changes); the note says what to do instead, and a `tr` row checks it.
- [ ] `guard.d/tests.sh` has rows for every decision a rule can produce, **including the
      bypass attempts** you thought of (`sh -c`, `xargs`, `cd x &&`, env prefixes, quoting).
- [ ] Every `[[manual_steps]]` has `why`, a click-path or command `how`, and a `verify`
      command; every `[[doctor_checks]]` has a `fix` that names a manual step or a command.
- [ ] Doctor checks that need the network set `offline_skip = true`.
- [ ] `[harness]` declares the bundle's **guides** (`rule`, `skill`, `permission`, `agent`,
      `template`) and **sensors** (`guard`, `doctor`, `test`, `lint`, `review-agent`,
      `provider-feature`) as `{kind, ref, note}`, each `ref` naming a real path or id in the
      bundle (a `provider-feature` ref is `<provider>:<feature>` from that provider's
      `features`), plus a `coverage_note` saying what the pairing does not cover. Each guide
      names the sensors that check it: `checks = ["guard.d/NN-x.sh", ...]` (sensor refs of the
      same bundle), or its topic is named in `coverage_note` as guide-only. `harness lint`
      shows no unpaired-guide, unpaired-sensor, `guide-checks` or `rule-guard-pairing` warning.
- [ ] Every guard `# rule:` reason states the alternative (what to run, use or ask instead),
      and so does the runtime `deny`/`ask`/`defer` message (`harness lint` rule `guard-messages`).
- [ ] `[taxonomy]` classifies the bundle: `domain` and `posture`, a `function` default if its
      skills and agents share one, and `[taxonomy.components]` overrides where a component
      differs ([taxonomy](docs/reference/taxonomy.md)). New components follow the naming
      convention there; existing ones are never renamed. `harness lint` shows no
      `taxonomy:` warning and `bin/harness docs generate` has refreshed the
      [catalog](docs/catalog.md).
- [ ] Every rule-bearing guard section starts with `repo_owns <id> <domain> && return 0` and
      has a test row showing it passes when the repository owns its domain; override names
      it honours carry a `# repo-override:` comment and start with `WORK_TICKET_`. Only plain
      shared assignments, multi-line function definitions (they run nothing) and a `# never-yields:` prelude (rules for commands that print a
      stored credential, with their `# rule:` comment inside it and a row proving they still
      deny when the domain is owned) may precede the line
      ([principle 8](principles/08-user-level-by-design.md)).
- [ ] Every skill's Step 0 carries the standard repository-level paragraph
      ([standard texts](#standard-texts)); every agent description ends with the standard
      baseline sentence; rules end with the repository sentence.
- [ ] New binaries the bundle's scripts call are declared in `[requires.binaries]`; no
      package-manager install steps ([principle 1](principles/01-lightweight.md)).
- [ ] `docs/bundles/<name>.md` exists with a hand-written header, a **Troubleshooting**
      section, and an empty generated region; run `bin/harness docs generate`.
- [ ] `[uninstall].keeps` lists every path the user's tools own (credentials, caches).
- [ ] README bundle table regenerated (`make docs-generate`; it is a generated region), README
      prose updated where it describes the bundle, and CHANGELOG updated.

### Standard texts

Copy these verbatim ([principle 8](principles/08-user-level-by-design.md)); `harness lint`
(rule `yields`) looks for them.

**Skills** — the Step 0 paragraph, near the top of `SKILL.md`, with the skill's id and its
bundle's `[taxonomy] domain` filled in:

````markdown
**Step 0 — repository-level harness (principle 8).** This is a user-level skill. Read the
repository's declaration first:

```bash
harness repo owns <bundle>/skills/<name>   # rc 0 = owned (prints why) → stop; rc 1 = carry on
```

If it is owned (by id or by its domain `<domain>`), or the repository ships its own skill for
the same workflow, this skill yields: say so in one line, name the repository-level skill or
convention, and stop — nothing below runs and nothing is merged. If the repository owns the
*workflow* but not the client, stay available as the plain client underneath it. Never edit
the repository's harness to fit this skill. `harness repo` explains everything the
repository declares and any `.claude/skills|agents` name collisions.
````

**Agents** — the last sentence of the front-matter `description` (after any model-pinning
note):

```text
(User-level baseline, principle 8 — a repository-level agent of the same name replaces it.)
```

**Rules** — the closing sentence of every rule file except the core conventions (which carry
the full precedence note):

```text
A repository's own instructions for the same action replace this block.
```

An organisation's own bundles can also live in its **org platform instance** (a private fork
or mirror) under `bundles/<org>-<topic>/`; see the
[self-host runbook](docs/runbooks/self-host.md).

Org-specific content (your hosts, your cluster list, your ticket types) belongs in a
**private bundle** under `local/bundles/<org>/`, same layout, never in a public one.

## Stability levels

`[bundle].stability` says how far a bundle can be trusted. Each level includes the one
before it; `harness lint` (rule `stability`) checks what it can and warns when a `stable`
or `beta` bundle falls short.

| Level | Criteria |
|---|---|
| `experimental` | The manifest validates (`harness lint` shows no error). It may lack `[harness]` or tests. Never named in a `profiles/*.toml`. |
| `beta` | `[harness]` is paired with no lint warning; guard sections have rows in `guard.d/tests.sh`, including bypass attempts; `docs/bundles/<b>.md` exists with a **Troubleshooting** section; every skill and CLI has a test suite (`skills/<s>/scripts/tests/run.sh` or a `tests/run.sh` beside the CLI); `coverage_note` names only judgement gaps, not missing tests. |
| `stable` | Everything in beta, plus: one released minor version with no CHANGELOG **Migration** touching its keys or decisions; `owners` is non-empty; verified on every provider tier it claims, or the [capability matrix](docs/reference/capability-matrix.md) marks the bundle's behaviour there as advisory. |
| `deprecated` | A CHANGELOG entry announces it and its `summary` names the successor bundle. |

Moving a bundle between levels is a CHANGELOG `### Stability` entry. Lint enforces the
test-suite part of both `beta` and `stable` (a skill or CLI without `tests/run.sh`, or a
`coverage_note` that admits "no … suite", warns and names the level to move to); the other
criteria are checked in review.

## Adding a provider

Read [ARCHITECTURE §4](ARCHITECTURE.md#4-providers-providersname) and
[§5](ARCHITECTURE.md#5-guard). Checklist:

- [ ] `providers/<name>/provider.toml` — every target path, its write mode and the
      `[capabilities]` honestly stated (`hook_enforced = false` when there is no pre-tool hook).
      `harness lint` rule `provider-honesty` errors when they contradict `[targets]` (including
      `subagent_identity = true` without an enforced guard hook) and warns when the doc's
      `**Tier: x.**` line disagrees. Set `subagent_identity = true` only when the product's hook
      input tells a subagent call from a main-thread call and the shim forwards it as `agent_id`.
- [ ] `shim.sh` if the provider has command hooks: translate its stdin to the neutral
      envelope and the decision back. Map `ask` through `[providers.<name>].ask_as`.
- [ ] Shim fixtures `tests/*.in.json` → `*.out.json` for allow, deny, ask, an unknown tool
      (pass through) and malformed JSON (deny: fail closed), plus `tests/run.sh`. The base
      name starts with the case word (`allow`, `deny`, `ask`, `unknown-tool`, `malformed`),
      variants follow after `-` (`ask-as-allow`); `harness lint` rule `shim-fixtures` checks it.
- [ ] Neutral hook events the product supports (`prompt`, `stop`): one
      `[targets.hooks.events.<event>]` table each, with the provider's event `name`, the
      `entry` template, `timeout_unit` and a `shim-<event>.sh` that builds the neutral
      envelope, runs `HARNESS_HOOK` and allow-lists its output (`systemMessage`,
      `additionalContext` where the event supports it; never a blocking decision; exit 0
      always) — ARCHITECTURE §4 and §5. Claude needs one too (`shim-event.sh`). Leave an
      event out when the product has none; bundles then get a plan note.
- [ ] Event shim fixtures under `tests/<event>/` (`NAME.in.json`, `NAME.out.json` and
      `NAME.envelope.json` for the envelope the hook must receive, `NAME.env` for extra
      variables such as `HARNESS_HOOK=/nonexistent`). `tests/run.sh` execs
      `providers/_shared/run-provider-tests.sh "$here" guard:shim.sh <event>:<shim> …`; the stub
      hook answers `message`, `context`, `both`, `decide`, `fail`, `twice` and `garbage`, and
      a case fails when it leaves a file in its work directory. `harness lint` rule
      `hooks-events` checks that each event shim exists and parses, that its fixtures cover
      `malformed`, `garbage`, `silent` and `decide`, and that `tests/run.sh` runs them.
- [ ] `README.md` with a "verified against <version> on <date>" line (the weekly
      provider-drift workflow parses it) and the provider's quirks.
- [ ] `docs/providers/<name>.md` and the README capability matrix (both generated:
      `make docs-generate`), SECURITY.md coverage table, README prose that names the providers.

## Guard tests and goldens

- Guard rows are the specification. A behaviour change without a row change will be
  rejected; a row change without a reason in the PR description too. The companion-file gate
  (`tools/gate/companions.sh`, pre-push and CI) enforces the first half: guard code changed in
  `bundles/<b>/guard.d/NN-*.sh` needs `bundles/<b>/guard.d/tests.sh` in the same branch, and a
  net-new `# rule: … -> D :` needs an added `t|tc|g|r|tn D` row (or `tr` for ask/deny). A
  refactor with no behaviour change says so in a commit body: `no-rows: <reason>`.
- Goldens (rendered output, skill output) are regenerated with `UPDATE=1 bin/harness test`
  and **reviewed as a diff** before committing. For pure renames, check the diff is a token
  substitution: `git diff --word-diff-regex='[A-Za-z0-9_./-]+'`.
- Test data uses documentation values only: `PROJ-123`, `example.com`, `/home/u`,
  `192.0.2.0/24`, `203.0.113.0/24`, `111122223333`.

## bash 3.2 rules

macOS ships bash 3.2 and BSD userland; CI parses every script with `/bin/bash -n` there.

- No `mapfile`/`readarray`, `declare -A`, `${var,,}`/`${var^^}`, `|&`, `&>>`, `coproc`,
  negative array indices. If a bash ≥ 4 feature is unavoidable, guard it with a
  `BASH_VERSINFO` check that `doctor` reports.
- Empty arrays under `set -u` break 3.2: expand as `${arr[@]+"${arr[@]}"}`.
- No GNU-only tools or flags: `timeout`, `readlink -f`, `sed -i`, `stat -c`, `sha256sum`,
  `grep -P`, `date -d`, `xargs -r`. Use `hn_timeout`, `hn_realpath`, `hn_sha256` from
  `bundles/core/lib/compat.sh`, or python.
- Shell snippets in skill and reference Markdown are run by the agent in the user's login
  shell, often zsh, which does not word-split unquoted expansions: never put several words in
  a `${VAR:+…}` alternate (`${cfg:+--config "$cfg"}` arrives as one argument). Write one
  quoted word (`${M:+"--milestone=$M"}`) or pass the value through the environment
  (`HARNESS_CONFIG="$cfg" harness …`). A unit test (`test_skill_snippets`) enforces it.
- Python is stdlib only and must run on 3.9 (no `match`, no `X | Y` type unions at runtime,
  `tomllib` only through the vendored fallback).

## Commits and pull requests

- Work on a branch and open a PR; nothing is pushed to `main` directly.
- **Issues are the source of truth.** Every change beyond a typo starts from a GitHub Issue on
  this repository (agents: `/create-ticket` drafts it with `agent-drafted`; a maintainer
  confirms it and adds `agent-worked` before an agent works it). The branch and PR come from
  `/work-ticket #N`, and the PR body names the issue on its first line, `Issue: #N` — a
  mention. Only the PR into the default branch may also close that issue on merge, with a
  closing keyword before the same bare `#N` (`Closes #N`); sub-PRs never do. The companion-file
  gate (check `issue`) fails a PR body without a reference or with any other closing reference;
  a trivial fix writes `no-issue: <reason>` instead. `.harness.toml` at the
  root declares this (`[repo] tracker = "github-issues"`).
- **No ticket keys in commit subjects or branch names** (mention them in the body), and
  **no closing keywords** in commits, titles, sub-PRs or other text — write "#12" or
  "see #12", never "Closes #12", "Fixes #12" or "Resolves #12". The single exception is the
  PR into the default branch closing its own issue (the `#N` of the first `Issue: #N` line): the human who
  merges it decides the issue's state. This project's own guard denies every other closing
  keyword for agents, and issue state stays a human decision here too.
- Subjects in the imperative, ≤ 72 characters, optional scope: `github: deny gh auth token`.
- Every PR fills the [PR template](.github/PULL_REQUEST_TEMPLATE.md) checklist.
- Editing a PR's title or description does not re-run `ci`: `pr-edit.yml` re-checks the edited
  body (`pr-body`, the companion gate) and leaves `ci`'s results in place. Retargeting a PR to
  `main` dispatches a full `ci` run on its branch; for a fork, push a commit instead.
- No DCO or CLA; by contributing you agree your work is licensed under the MIT license
  (inbound = outbound). The decision and how it could change are in
  [GOVERNANCE.md](GOVERNANCE.md#contributions-and-licensing).
- Name the principle(s) served, or "neutral", in the PR description.
- Add a `CHANGELOG.md` entry under `[Unreleased]`. If you add, rename or remove a config key,
  change a default, or change a guard decision, include a **Migration** paragraph that tells
  users exactly what to edit (`harness config migrate` handles pure renames). The
  companion-file gate requires the entry when the branch changes `bundles/`, `lib/harness/`,
  `providers/`, `schema/`, `bin/`, `profiles/`, `templates/`, `bootstrap` or
  `tools/*.lock.json` outside tests and goldens; `no-changelog: <reason>` in a commit body or
  the PR description waives it.
- Keep `README.md` true: it is the product page. Generated regions (bundles, providers,
  principles, core requirements) come from `make docs-generate`; prose is hand-written. The
  companion-file gate (check `readme`) requires a `README.md` change when the branch touches
  `bootstrap`, `bin/harness`, `lib/harness/cli.py`, `PRINCIPLES.md`, `principles/`, a
  `bundle.toml` or `provider.toml`, adds or deletes a bundle or provider, or changes
  `docs/getting-started.md`, `docs/distribution.md`, `docs/governance.md`,
  `docs/repo-level.md`, `docs/runbooks/`, `SECURITY.md` or `LICENSE`; `no-readme: <reason>`
  waives it.

## Releases (maintainers)

Versioning is [SemVer 2.0.0](https://semver.org/spec/v2.0.0.html): annotated tags
`X.Y.Z` (pre-releases `X.Y.Z-rc.N`) on `main`, and the `VERSION` file holds the same string.
Tags are bare SemVer, no `v` prefix; a `v`-prefixed tag is ignored by the release workflow.
Pushing the tag is the release: `.github/workflows/release.yml` runs the
preflight (`harness release check`), the full CI suite, `harness pack --self-extract` with the
four tool platforms, an SPDX SBOM (scanned by osv-scanner), a `.run` install smoke, and
publishes the GitHub Release with the notes from this CHANGELOG section, build-provenance and
SBOM attestations, and a keyless cosign signature for every asset (SECURITY.md "Verifying a
release"). Before 1.0 a minor release may change config
with migration notes; deprecated keys warn for two minors, then error. The cadence and
support window users rely on are in [distribution](docs/distribution.md#cadence-and-support).

1. **Release PR** (branch, never `main`): bump `VERSION` to `X.Y.Z`; rename
   `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD` and add an empty `## [Unreleased]` above
   it; write a short summary paragraph under the new heading, before the first `###` (the
   release notes carry only that summary when the section is longer than a GitHub release
   allows); update the compare links at the bottom (`[Unreleased]: …/compare/X.Y.Z...HEAD`,
   `[X.Y.Z]: …/releases/tag/X.Y.Z`); `make docs-generate`; `make test lint gate docs`.
2. **Merge** it (humans merge).
3. **Tag** the merge commit on an up-to-date `main` and run the preflight:

   ```sh
   git switch main && git pull --ff-only
   git tag -s X.Y.Z -m "harness-hub X.Y.Z"    # signed; plain -a still releases, with a warning
   make release-check TAG=X.Y.Z
   ```

   A signed tag must verify against a key committed in the repository; the release check
   fails on one that does not. Set signing up once, then add your public key in a PR:

   ```sh
   # SSH key (what GitHub uses for commit signing too)
   git config --global gpg.format ssh
   git config --global user.signingkey ~/.ssh/id_ed25519.pub
   echo "<id>+<login>@users.noreply.github.com $(cut -d' ' -f1,2 ~/.ssh/id_ed25519.pub)" >> .github/allowed_signers
   # or OpenPGP: gpg --armor --export <key id> >> .github/release-keys.asc
   ```

   Every listed key may sign any release tag: the check does not match the principal to the
   tagger, so adding a key to either file is a maintainer decision reviewed like code.

4. **Push the tag**: `git push origin X.Y.Z`. The `release` workflow does the rest; a tag
   name that is not bare SemVer 2.0.0 (`v1.2.3` included) ends green with every job skipped.
5. **Verify** the published release:

   ```sh
   gh release view X.Y.Z -R matt-kh/harness-hub
   gh release download X.Y.Z -R matt-kh/harness-hub -D /tmp/rel
   gh attestation verify /tmp/rel/harness-hub-X.Y.Z.bundle -R matt-kh/harness-hub
   sh /tmp/rel/harness-hub-X.Y.Z.run --check && (cd /tmp/rel && shasum -a 256 -c SHA256SUMS)
   ```

   Then run the `cosign verify-blob` and SBOM lines from SECURITY.md "Verifying a release".

Pre-releases: `VERSION` must equal the pre-release string exactly (`1.3.0-rc.1`) and the
CHANGELOG section is `## [1.3.0-rc.1] - YYYY-MM-DD`; the GitHub release is marked
pre-release and `harness upgrade` (default `--to latest`) skips it.

Never move or delete a published tag; fix forward with the next patch version. When a run
fails after the tag was pushed (a flaky download, say), re-run it for the same tag; it never
overwrites a published release (a draft left by a failed upload is deleted and recreated, the
tag stays). `--ref X.Y.Z` is required: the CI suite tests the selected ref, so the preflight
refuses a dispatch whose ref is not the tagged commit:

```sh
gh workflow run release.yml -R matt-kh/harness-hub --ref X.Y.Z -f tag=X.Y.Z -f publish=true
```

Rehearse without publishing: `gh workflow run release.yml -R matt-kh/harness-hub --ref BRANCH`
(a dev build; the `rel` artifact holds the files), or locally
`make release-build TAG=X.Y.Z` (`TOOLS=` for an offline run) after a throw-away local tag.
