# GitHub provider (github.com PRs, GitHub Issues as the tracker)

Used when preflight reports `provider: "github"` (PR commands) and `tracker.tracker:
"github-issues"` (issue commands). Same procedure, same non-negotiables as `SKILL.md`; this
file only maps each step's commands. Section numbers match SKILL steps (`§0` … `§7`). The
issue rows never call `jira`. A GitHub repository whose tracker is declared `jira`
(`.harness.toml [repo] tracker` or `ticket_workflow.trackers`) keeps the Jira ticket commands of
SKILL.md and takes only the PR rows from here; the tracker is declared, never inferred from
the host alone.

**Command rules (the guard hook reads the command text):**
- Always `-R OWNER/REPO` **literally** in the command (like literal Jira keys). Never `$REPO`,
  never `GH_REPO=…` (the hook cannot look the PR/issue up → it asks).
- Literal issue/PR numbers in every write (`gh issue edit 12`, `gh pr edit 34`).
- `gh pr create`: never `--fill`, `--fill-first`, `--fill-verbose` (`-f` is `--fill`); body
  always from a file with `-F` (`--body-file`); `-B` base, `-H` head (`user:branch` for forks).
- `gh api` is GET-only for this skill: never `-X/--method`, `-f/-F/--input` (any field
  auto-POSTs).
- Closing keywords are denied in commits, PR titles, sub PRs, fork PRs, issue text and
  `gh api` payloads: `close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved` + `#N`,
  `owner/repo#N` or an issues URL (case-insensitive). **Mention** `#N` instead — the issue
  timeline gets the cross-reference. **One exception — close on merge:** when preflight
  `issue.close_on_merge` is `true` (tracker GitHub Issues, `github.close_issue_on_merge` on, not
  the fork flow, origin = `base_repo`, the issue in `base_repo`, the guard's own `guard.env`
  switch not off), the **body of the one PR whose base is `default_branch`** says `Closes #12`
  for the worked issue (plus its `agent-worked` sub-issues, at most 10 refs, each a bare `#N`),
  so GitHub closes them when a human merges that PR. The guard allows only that form in `-t`/`-b`
  text (github section 41); this skill passes the body with `-F`, a file the guard cannot read,
  so preflight's `issue.close_on_merge` and the read-back in §6a are the gate. `close_on_merge`
  `false` or `null`, or a base other than the default
  branch → mention only; the human closes the issue after merge (or explicitly asks the agent to
  run `gh issue close N -R OWNER/REPO` in the main thread — the guard asks on a human issue).
  Jira keys never take a closing keyword, in any mode.

## Command mapping

| Step | GitLab / Jira (SKILL.md) | GitHub |
|---|---|---|
| §0 auth | `jira whoami` + `glab auth status` | `gh auth status` only (no jira calls). Not authed → stop: user runs `! gh auth login --git-protocol ssh` |
| §0 preflight | `preflight.sh [<short> …]` | `preflight.sh <N> [<short> <short>-sub-01-x]` — issue first, then candidates |
| §0 ticket | `jira get KEY` | `bash scripts/issue-facts.sh N` (`issue`, `parent`, `sub_issues`, `perms`, `agent_labelled`); `Could not resolve to an Issue` → stop, wrong repo/number |
| §0 existing MRs | `glab mr list --search KEY --all -F json` | preflight `existing_prs` / `stack_detected` (or `gh pr list -R OWNER/REPO --state all --search N --json number,title,headRefName,baseRefName,state,isDraft,url`) |
| §1 parent / links | `jira get PARENT`, `jira links` | `issue-facts.sh` `parent`, `existing_children` |
| §1 attachments | `jira attachments/download` | images/files are links in the issue body/comments; private `user-attachments` need the browser → ask the user if one matters |
| §2 triage comment | Jira wiki `*bold*` | Markdown `**bold**`, same fields (template below) |
| §3 label gate | `jira label KEY add agent-worked` | label bootstrap + `gh issue edit N -R OWNER/REPO --add-label agent-worked` (below) |
| §3 comment | `jira comment KEY …` | `gh issue comment N -R OWNER/REPO -F "$SCRATCH/N-triage.md"` |
| §3b sub-tickets | `jira-facts.sh`, `jira create … --link "Issue split:KEY"` | `issue-facts.sh N` → `sub_tickets_available`; `gh issue create` + `--add-sub-issue` (below) |
| §3b In Progress | `jira transition CHILD` | none — GitHub issues have no In-Progress state; skip silently (Projects are out of scope) |
| §4 branch | `git fetch origin`; `git switch -c "$BR" "origin/$BASE"` | same (fork flow: `upstream/$BASE`, see Fork flow) |
| §5 checks | `ci.mr_pipeline`, `ci.checks` | same keys from the Actions parser; also `ci.pr_ci_on_ticket_base` for stacked parts |
| §6 title style | `glab mr list --merged -P 10` | `gh pr list -R OWNER/REPO --state merged -L 10 --json title` |
| §6a create | `glab mr create … --label agent-worked --squash-before-merge --remove-source-branch` | `gh pr create -R OWNER/REPO -H "$BR" -B "$BASE" -t … -F … -l agent-worked` (no per-PR squash/delete flags — see below) |
| §6 read-back | `glab mr view IID -F json` | `gh pr view "$BR" -R OWNER/REPO --json number,title,body,isDraft,labels,baseRefName,headRefName,milestone,url` + `--json closingIssuesReferences` (§6a) |
| §6 CI exists | `glab api …/pipelines` | `gh pr checks N -R OWNER/REPO` (exit 8 = pending; "no checks reported" = no CI) |
| §6b/6c edit | `glab mr update IID …` | `gh pr edit N -R OWNER/REPO -F … / -B "$BR" / -t …`; Draft → `gh pr ready N -R OWNER/REPO` |
| §6b native stack | none (GitLab CE has no native stack object) | `GH_STACK_NO_UPDATE_NOTIFIER=1 gh stack link --base feat-x 35 36 37` per linear chain, PR numbers only (hook: allow); read back with `gh api "repos/OWNER/REPO/stacks?pull_request=35"` — see **Native stack (gh-stack)** |
| §6c stack merge | `glab mr merge IID` (human decision) | `gh stack merge [N]` — only on the user's explicit request in the main thread, as a plain one-line command (hook: allow when every open PR in the range is an `agent-worked` `-sub-` part of a ticket-branch stack, else ask; a subagent is denied); one part: `gh pr merge N --squash` (hook: allow for an `agent-worked` PR whose base is not the default branch, else ask) |
| §7 handoff | `jira comment KEY …` | `gh issue comment N -R OWNER/REPO -F "$SCRATCH/N-handoff.md"` ("merging the PR will close issue #N" when CLOSE, else "close it yourself") |
| never on own initiative | `glab mr merge/approve`, `jira transition KEY` | `gh pr merge`, `gh pr review --approve`, `gh issue close/reopen` on the parent — name the command; run it only on the user's explicit request (hook: ask (main thread) / deny (subagent); a plain-line merge of an `agent-worked` MR/PR into a branch other than the default branch: allow) |

Milestone: the issue's own milestone if it is still open (`preflight.milestones`), else none.
Never create milestones or labels other than the `agent-*` ones.

## §0 Preflight

```bash
gh auth status                                                   # non-zero → stop (auth)
bash ~/.claude/skills/work-ticket/scripts/preflight.sh 12 <short> <short>-sub-01-x
bash ~/.claude/skills/work-ticket/scripts/issue-facts.sh 12
```
Key facts: `base_repo` (where PRs and issues go), `default_branch`, `can_label`, `fork_flow`,
`draft_prs_available`, `project.delete_branch_on_merge`, `project.squash_merge_allowed`,
`protected_branches` (classic + rulesets; `default_branch_protection.status` 403 = private Free
repo or not admin — the guard hook is then the only default-branch protection), `mr_template`,
`pr_templates` (multiple → pick one with `-T NAME` only if the user asks; else fill the default),
`codeowners`, `contributing`, `labels`, `milestones`, `existing_prs`, `ci.*`,
`gh_stack` (read-only: `installed` means github/gh-stack — another `gh stack` shows only in
`repo` —, `version` / `version_raw`, `version_ok` against `expected_version`, `pinned` from
the extension's manifest, `repo_enabled` and the repository's `stacks`
`[{number, base, open, pull_requests}]`; never install the extension yourself: it is the
user's manual step `gh-stack-extension`; `repo_enabled: false` means the Stacks API answered
404: stacks are not enabled on the repository, or, with a fine-grained PAT, the token lacks
pull-request read permission there),
`issue.close_on_merge` (whether the PR to the default branch carries the closing keyword, §6;
`null` or `false` = mention only). The guard cannot see a `-F` body, so this fact and the §6a
read-back are what keep a keyword out of every other PR.
`fork_flow: true` → **Fork flow** below (single delivery only). `auth_ok: false` → stop.

## §2 Triage comment (Markdown)

```markdown
[agent-triage] <date> <me> via Claude Code (work-ticket)
**Verified:** yes — <path:line evidence> | partial — <gap> | no
**Classification:** <bug|enhancement|task|chore> / severity <low|med|high> / scope <S|M|L> / feasibility <ok|risky — why>
**Affected areas:** OWNER/REPO — <paths>
**Plan:**
1. <task>
**Open questions:** <numbered, or "none">
**Repo/branch:** OWNER/REPO <default-branch> -> <short-name>
```

## §3 Label gate + label bootstrap

```bash
gh label list -R OWNER/REPO --json name --limit 300 | jq -e 'any(.[]; .name=="agent-worked")' >/dev/null || \
  gh label create agent-worked -R OWNER/REPO -c 7057ff -d "Worked by an AI agent (work-ticket skill)"   # hook: allow (agent-* label)
gh issue edit 12 -R OWNER/REPO --add-label agent-worked                                              # hook: allow (agent-* label only)
gh issue view 12 -R OWNER/REPO --json labels | jq -e '.labels | any(.name=="agent-worked")'          # read-back; failure → stop
gh issue comment 12 -R OWNER/REPO -F "$SCRATCH/12-triage.md"                                         # hook: allow (labelled)
```
Same bootstrap for `agent-created` (sub-issues) and `agent-wip` (Draft fallback), colour
`7057ff` / `fbca04`. `can_label: false` (fork flow) → **no label gate is possible**: post
nothing on the upstream issue by default (any write would prompt — it is a human issue); the
triage lives in the PR body instead.

## §3b Sub-issues (L/XL, Q7 = create)

```bash
bash ~/.claude/skills/work-ticket/scripts/issue-facts.sh 12     # sub_tickets_available = has_issues && can_label
gh issue create -R OWNER/REPO -t "[#12] <imperative task title>" -F "$SCRATCH/12-sub-01.md" \
  -l agent-created,agent-worked -a @me ${MILESTONE:+"--milestone=$MILESTONE"}                         # hook: allow (provenance label)
gh issue create -R OWNER/REPO -t "[#12] <…>" -F "$SCRATCH/12-sub-02.md" -l agent-created,agent-worked -a @me
gh issue edit 12 -R OWNER/REPO --add-sub-issue 41 --add-sub-issue 42                        # hook: allow (parent agent-labelled)
bash ~/.claude/skills/work-ticket/scripts/issue-facts.sh 12 | jq '.existing_children'        # read-back: [41,42]
```
Batch the creates in one Bash call; take the new numbers from the printed URLs. Body: the
`decomposition.md` sub-ticket text in Markdown, with `Split from #12` (a mention, never a
keyword). Hard sibling deps: write `Depends on #41` in the body (no native link needed).
No state changes on children or parent.

Sub-issues are the default only for stacked delivery (`enquiries.md` "Q7 default logic"): one
sub-issue per sub PR, which the sub PR mentions. They stay open until the main PR merges into
the default branch and closes them with the parent (sub PRs into the ticket branch close
nothing), so the parent's progress bar moves only at the end; per-part progress lives in the
main PR's `## Stack` table. Never close a sub-issue per merged part to move the bar.

## §6 PR body template

Repo template (`mr_template`) set → fill its headings; put the issue line below where it asks
for the issue. Otherwise the skeleton below. **Issue line** — CLOSE = `issue.close_on_merge`
is `true` (`null` counts as `false`) **and** this PR's base (`-B`) is `default_branch` (the
single PR, or the main PR of a stack). The `-F` body is invisible to the guard, so this rule
and the §6a read-back are the gate:
- CLOSE → a `Closes #12` line for the worked issue, then one `Closes #41` line per
  `agent-worked` sub-issue: at most 10 refs in all, so with more than 9 sub-issues keep the
  worked issue + the first 9 and list the rest in the §7 handoff for the human to close. Bare
  `#N` of `base_repo` only, never `owner/repo#N` or a URL. The issue title goes on its **own
  line**, never right after the keyword (a raw title can carry its own keyword + ref). GitHub
  closes them when a human merges this PR.
- otherwise (sub PRs, fork flow, `close_on_merge` false or null, another base) → the mention
  `#12 — <issue title>`, never a keyword.

```markdown
## Issue
Closes #12                     <- CLOSE only (+ one line per agent-worked sub-issue); otherwise "#12 — <issue title>"
<issue title>                  <- CLOSE: on its own line

## Why
<problem, from the issue + verification evidence>

## What
<approach; behaviour-level, not a file list>

## Task list
- [x] <task>
- [ ] <task — only while Draft/WIP>

## Checks
| check | in PR workflow? | ran locally? | result |
|---|---|---|---|

## CI recommendations
<ONLY when a gap exists — wording below>

## Stack
<ONLY for stacked delivery (main PR) — table below>

## Agent notes
- Issue #12 labelled `agent-worked`. CLOSE: "merging this PR will close issue #12[, #41, #42]";
  otherwise: "issue state unchanged — close it yourself after merge (this PR deliberately
  uses no closing keyword)". Never put a keyword directly before a ref outside the `## Issue`
  lines.
- Sub-issues: #41, #42 (`agent-created`) — or "none". Delivery: <single | stacked — M parts>.
- Squash/delete-branch: chosen by the human at merge (repo: squash <allowed|not>, auto-delete <on|off>).
- Harness: repo-level `CLAUDE.md` / `.claude/` updated in this PR: <paths — why> — or "none".
```

**Title**: the repo's observed style (`gh pr list -R OWNER/REPO --state merged -L 10 --json
title`), **without** `#N` (the squash-merge subject is the PR title and the harness keeps
ticket refs out of commit subjects; the `## Issue` mention carries the link). Sub PRs:
`[part N/M] <task>`. Never a closing keyword in a title (nor in a commit), in any mode.

**CI recommendations (Actions wording)** — only the ones that apply:
- `ci.mr_pipeline == false`: "No workflow runs on `pull_request`, so the checks above ran once
  locally before push. Recommended, **not implemented in this PR**: add a workflow with
  `on: pull_request` running pre-commit (`pre-commit/action`)."
- `ci.pr_ci_on_ticket_base == false` (stacked): "Workflows trigger on `pull_request` only for
  base `<branches>` (`on.pull_request.branches`), so the part PRs targeting `<BR>` run **no
  CI** — their checks ran locally per part. Recommended, **not implemented here**: drop the
  `branches` filter or add `'**'` to it, and gate expensive jobs to PRs into the default
  branch (the `mr_heavy_jobs` wording below)."
- `ci.per_branch_heavy == true`: "`on.push` has no `branches` filter, so every pushed branch
  runs `<per_branch_heavy_jobs>`; each stacked part pays that. Recommended: `on.push.branches:
  [<default>]` or `branches-ignore: ['**-sub-*']`."
- `ci.mr_heavy_jobs` non-empty (stacked): "`<jobs>` run on every PR regardless of base, and
  every `stk sync` lease push re-runs them on each part. Recommended, **not implemented here**:
  `if: github.event_name != 'pull_request' || github.base_ref == github.event.repository.default_branch`
  on them (`base_ref` is empty on `push` and `workflow_dispatch`, so the bare comparison would
  skip them on the default branch too). Do not add `edited` to that workflow's
  `on.pull_request.types`: a description edit (every `stk sync` rewrites the main PR's Stack
  table) would start a run that skips them, and a ruleset or branch protection reads the
  commit's newest run, so required checks go missing. For a part retargeted to the default
  branch, a separate workflow on `edited` that runs `gh workflow run <file> --ref <head branch>`
  when `github.event.changes.base` is set gives it the full run. The stack's main PR then tests the
  integrated branch; `gh workflow run <file> --ref <sub branch>` runs a part on demand."
- `ci.paths_filters` present: note which parts will skip which workflows.
These stay recommendations unless the ticket's scope or the user asks for the workflow change
(SKILL.md non-negotiable 6, the same rule as for `.gitlab-ci.yml`).

## §6a Single delivery

```bash
git push -u origin "$BR"                                                       # the ONLY push
# label bootstrap as in §3 (agent-worked; agent-wip too when the Draft fallback applies)
gh pr create -R OWNER/REPO -H "$BR" -B "$BASE" -t "<title>" -F "$SCRATCH/12-pr.md" \
  -l agent-worked ${MILESTONE:+"--milestone=$MILESTONE"} ${DRAFT:+--draft}               # hook: allow
gh pr view "$BR" -R OWNER/REPO --json number,title,isDraft,labels,baseRefName,milestone,url
# closing-keyword read-back. The PR was created with -F: the guard cannot see the body, so preflight's
# issue.close_on_merge + this read-back are the gate. Runs as is in both modes; per PR set:
#   CLOSE=true only when issue.close_on_merge is true (null or false counts as false) AND this PR's base is
#   default_branch (the single PR / the stack's main PR); WANT = the refs the body closes, as owner/repo#N
CLOSE=true; WANT='["owner/repo#12","owner/repo#41"]'   # e.g. sub PR / fork / off: CLOSE=false (WANT is then [])
KW_FOREIGN='\b(clos(e|es|ed|ing)|fix(es|ed|ing)?|resolv(e|es|ed|ing)|implement(s|ed|ing)?):?\s+[A-Z]+-[0-9]+|\b(close[sd]?|fix(e[sd])?|resolve[sd]?):?\s+([[:alnum:]_.-]+/[[:alnum:]_.-]+#[0-9]+|https?://(www\.)?github\.com/[^/[:space:]]+/[^/[:space:]]+/issues/[0-9]+)'
KW_HASH='\b(close[sd]?|fix(e[sd])?|resolve[sd]?):?\s+#[0-9]+'
# 1. never, any mode: a keyword before a Jira key, owner/repo#N or an issues URL (title or body); a #N keyword in the title
gh pr view 34 -R OWNER/REPO --json title,body | jq -r '.title, .body' | grep -nEi "$KW_FOREIGN" \
  && echo "FIX: closing keyword on a Jira key or a foreign ref — gh pr edit"
gh pr view 34 -R OWNER/REPO --json title | jq -r .title | grep -nEi "$KW_HASH" \
  && echo "FIX: closing keyword in the title — gh pr edit -t"
# 2. never, any mode: a keyword in the PR's commit messages (they become history; the squash subject is the title)
gh pr view 34 -R OWNER/REPO --json commits | jq -r '.commits[] | .messageHeadline, .messageBody' \
  | grep -nEi "$KW_FOREIGN|$KW_HASH" && echo "FIX: closing keyword in a commit — reword it on the branch"
# 3. not CLOSE: no #N keyword in the body either (GitHub links keywords only on PRs to the default branch,
#    so step 4 alone cannot see one on a sub PR)
if [ "$CLOSE" != true ]; then
  WANT='[]'
  gh pr view 34 -R OWNER/REPO --json body | jq -r .body | grep -nEi "$KW_HASH" \
    && echo "FIX: closing keyword in a mention-only PR — gh pr edit"
fi
# 4. what GitHub closes on merge = EXACTLY $WANT (any other ref, e.g. a manual Development link → fix).
#    GitHub fills closingIssuesReferences asynchronously: on a mismatch wait a few seconds and read once more.
refs_ok() { gh pr view 34 -R OWNER/REPO --json closingIssuesReferences | jq -e --argjson want "$WANT" \
  '[.closingIssuesReferences[] | "\(.repository.owner.login)/\(.repository.name)#\(.number)" | ascii_downcase] | sort == ($want | map(ascii_downcase) | sort)' >/dev/null; }
refs_ok || { sleep 5; refs_ok; } || echo "FIX: closing references differ from $WANT — gh pr edit"
gh pr checks 34 -R OWNER/REPO                                                    # CI present?
```
Each `FIX:` → correct the body file (or reword the commit) and `gh pr edit 34 -R OWNER/REPO -F …`,
then read back again; never leave a PR whose closing references differ from the expected set.
Squash / delete-branch have no per-PR flags on GitHub: report `project.squash_merge_allowed`
and `project.delete_branch_on_merge` in Q11 and the handoff; the human picks at merge. Turning
on the repo setting is `gh repo edit` (hook: ask) — suggest it, don't run it.

## Draft fallback

`draft_prs_available: false` (private repo on the Free plan) → no `--draft`. Instead:
title prefix `[WIP] `, labels `-l agent-worked,agent-wip` (create `agent-wip` with
`gh label create agent-wip -R OWNER/REPO -c fbca04 -d "Work in progress (agent)"` if missing —
hook: allow). Later, when ready:
`gh pr edit 34 -R OWNER/REPO -t "<title without [WIP]>" --remove-label agent-wip` (hook: allow,
agent-labelled). With real Drafts: `gh pr ready 34 -R OWNER/REPO`.

## §6b Stacked delivery (owned repos only — never fork flow)

```bash
git push -u origin "$BR"; for s in <sub branches in order>; do git push -u origin "$s"; done
# main PR first — Draft (or [WIP]) until every part is merged
gh pr create -R OWNER/REPO -H "$BR" -B "$BASE" --draft -t "<summary>" -F "$SCRATCH/12-pr.md" -l agent-worked
git rev-list --count "$TARGET..$BR-sub-01-<task>"                                 # ≥ 1 before every create
gh pr create -R OWNER/REPO -H "$BR-sub-01-<task>" -B "$TARGET" -t "[part 1/M] <task>" \
  -F "$SCRATCH/12-sub-01.md" -l agent-worked ${UNFINISHED:+--draft}              # -B = ticket/sub branch; base → denied
# every linear chain of ≥ 2 parts → checks, gh stack link + read-back here (Native stack (gh-stack) below)
# second pass: numbers known → regenerate Stack table + sub headers
gh pr list -R OWNER/REPO --state all --limit 100 --json number,headRefName,baseRefName,isDraft,state,url \
  | jq --arg br "$BR" '[.[] | select(.headRefName==$br or (.headRefName|startswith($br+"-sub-")))]' > "$SCRATCH/12-stack.json"
gh pr edit 34 -R OWNER/REPO -F "$SCRATCH/12-pr.md" && gh pr edit 35 -R OWNER/REPO -F "$SCRATCH/12-sub-01.md"   # hook: allow
# read-back per PR as in §6a: main PR #34 → CLOSE as for a single PR; every sub PR → CLOSE=false (WANT '[]' + step 3 grep)
```
**Closing keyword in a stack**: only the **main PR** (base = `default_branch`) carries
`Closes #12` (plus the `agent-worked` sub-issues, at most 10 refs) when `issue.close_on_merge`
is `true`; its second-pass edits keep it. Sub PRs — first pass and second pass alike — keep
`#12` / `#41` as **mentions only** (`for #12`, `part of #41`); their `closingIssuesReferences`
must read back empty and their body grep (§6a step 3) must find nothing. Commits and titles
never carry a keyword. `stk sync` never rewrites a PR body (it only retargets with `-B`,
labels and readies), so the main PR's keyword survives every sync.

**Stack mechanics on GitHub** (differs from GitLab CE):
- Sub PRs target the ticket branch `$BR` (fan-in) or their blocker's sub branch (chain).
- When a part merges **and its head branch is deleted**, GitHub retargets the PRs based on it
  onto the merged PR's base — exactly what a chain needs. If the branch is *not* deleted, the
  dependent keeps targeting the stale branch. So: tell the human to click **"Delete branch"**
  after merging each part (or rely on `delete_branch_on_merge: true`; suggest enabling it).
- **Never delete a sub branch before its PR merges** — GitHub closes the PR.
- `## Stack` table: same columns as `mr-description.md` with `#35` numbers, sub-issue column
  `#41` (or `part N`), target `feat-x` (never `main`), main PR row `#34 (this)`.
- Sub PR header: `> **Stack — part N of M** for #12 · main PR #34 · prev #35 · next #37`
  ``> **Merge after:** #35 · **Target:** `<BR>` (never `main`) · click "Delete branch" after merging.``
- Stack readiness (stack bundle): `command -v stk >/dev/null && stk check --stack "$BR" --json >
  "$SCRATCH/12-stk.json"`; its warn/fail findings (permission, `delete_branch_on_merge` off)
  go into `## CI recommendations`.

**Native stack (gh-stack)** — links each linear chain of sub PRs into one GitHub stack, so
reviewers see the parts as a stack. It changes no branch, base or merge order.
- **Precondition**: preflight `gh_stack.installed && gh_stack.version_ok &&
  gh_stack.repo_enabled`. `pinned: false` → still link, and add an Agent notes line recommending
  the pin (``gh extension remove stack``, then
  ``gh extension install github/gh-stack --pin v<expected_version>``).
- **What is linked**: only **linear chains of ≥ 2 parts rooted at `$BR`** — the bottom part
  targets `$BR`, each next part its blocker's sub branch, and **no part of the chain has more
  than one dependent**. A chain with a branching part (a part two others depend on) stays
  unlinked as a whole, and so do fan-in leaves (`depends_on: []`, target `$BR`, merged after
  the chain). The main PR always stays **outside**. A PR belongs to one stack only, so each
  linear chain gets its own stack.
- **When**: after the sub PR creates and before the second pass. Check first, per chain; any
  failed check → do not link that chain, report it in the main PR's Agent notes:
  - bases: from the PR JSON below, the bottom PR's `baseRefName` is `$BR` and each next PR's
    `baseRefName` equals the previous PR's `headRefName`;
  - membership: no PR of the chain appears in another stack's `pull_requests` in preflight
    `gh_stack.stacks` (a PR belongs to one stack; the human unstacks it first).
  ```bash
  gh pr list -R OWNER/REPO --state open --limit 100 --json number,headRefName,baseRefName > "$SCRATCH/12-link.json"
  GH_STACK_NO_UPDATE_NOTIFIER=1 gh stack link --base feat-x 35 36 37   # hook: allow; from the main checkout
  gh api "repos/OWNER/REPO/stacks?pull_request=35" \
    --jq 'map({number, base: .base.ref, open, prs: [.pull_requests[].number]})'   # read-back; no `|` inside --jq (the hook asks)
  ```
  Arguments: the ticket branch **literally** after `--base` (a `$BR` variable makes the hook
  ask), then the chain's sub PR **numbers bottom to top** — never branch names (`link` would
  push them and open unlabelled PRs: denied), never URLs, never the main PR (denied), never
  `--open` (marks PRs ready: asks; a subagent is denied), never `--remote`, `cd`, `GH_HOST=` or
  a gh-level `-R` (the PRs cannot be label-checked: asks). Run it from the main checkout of
  `OWNER/REPO`. `link` needs ≥ 2 PRs, only appends at the top, and rewrites a mismatched base
  to the chain (hence the base check above).
- **Read-back**: exactly one stack with `base` = `$BR` and `prs` = the chain's numbers in
  order; anything else → report it, do not retry with other flags. Keep each stack number for
  the Stack table and the sub PR headers. In the second pass, compare each linked PR's
  `baseRefName` in `$SCRATCH/12-stack.json` with the expected chain (`$BR`, then the previous
  part's head branch) and report any difference.
- **Not enabled**: delivery is unchanged (plain stacked PRs). Only when at least one linear
  chain of ≥ 2 parts exists, the main PR's `## Agent notes` carry
  ``Native stack linking not enabled: <reason>; to enable: <hint>``, per reason:
  - no `gh stack` extension (`installed: false`, `repo: null`):
    ``gh extension install github/gh-stack --pin v<expected_version>``;
  - another version (`version_ok: false`) or a third-party `gh stack` (`installed: false`,
    `repo` set): ``gh extension remove stack``, then the install above;
  - `repo_enabled: false`: "Stacks API 404: enable stacked PRs on the repository or grant the
    token pull-request read";
  - `repo_enabled: null`: "Stacks API unreadable: <reason>".
  The agent never installs, removes or upgrades an extension (the user's manual step
  `gh-stack-extension`).
- **Stack table**: a GitHub-only `Stack` column after `chain` — `[stack 3](https://github.com/OWNER/REPO/stack/3)`
  on linked parts, `— (fan-in)` on fan-in leaves and parts of an unlinked chain, `— (main)` on
  the main PR row — and under the table: "Linear chains of ≥ 2 parts are linked as native
  GitHub stacks on `feat-x`; fan-in leaves, branching chains and the main PR stay outside."
  Not enabled → omit the column.
- **Sub PR header** of a linked part: `> **Stack — part N of M** for #12 · main PR #34 ·
  [stack 3](https://github.com/OWNER/REPO/stack/3) · prev #35 · next #37`.
- **Later**: `stk sync --stack "$BR"` appends new top parts to a linked stack while every
  stacked PR is open; otherwise it reports the link command as a todo for the human.
  `gh stack sync|push|submit|rebase` are not used (hook: ask; deny on the default branch).
  `gh stack merge [N]` is a human decision: only on the user's explicit request in the main
  thread (hook: allow for `agent-worked` `-sub-` parts of a ticket-branch stack, else ask; a
  subagent is denied).

## §6c Stack sync

A linked native stack (§6b **Native stack (gh-stack)**): `stk sync` appends new top parts while
every stacked PR is open, otherwise it reports the link command as a todo for the human; never
`gh stack sync`, and `gh stack merge` only on the user's explicit request.

GitHub retargets a dependent onto the merged PR's base when the head branch is deleted, but
squash and rebase merges rewrite the part's commits: the dependents still carry the pre-squash
commits and need the cascade. Prefer `stk sync --stack "$BR"` when `stk` is on PATH (hook:
allow; agent-labelled PRs only): `gh pr edit N -B "$BR"` only when GitHub did not retarget,
`git rebase --update-refs --onto` per chain in its worktree, `git push --force-with-lease` of
the rebased sub branches, `gh pr update-branch` on one fan-in leaf when a rule requires
up-to-date branches, `gh pr ready` on the main PR once every part merged. The commands below
are the fallback when `stk` is absent.

```bash
gh pr list -R OWNER/REPO --state all --limit 100 --json number,headRefName,baseRefName,state,mergedAt,headRefOid > "$SCRATCH/12-stack.json"
git fetch origin --prune
# per MERGED part P with open dependents (squash-merge rewrote P's commits):
git -C <top-of-chain wt> rebase --update-refs --onto "origin/$BR" "<P.headRefOid>" "<top-sub>"   # lower chain branches follow (detach their worktrees first)
git push --force-with-lease origin "<child-sub>" "<top-sub>"                      # hook: allow (lease push of -sub- branches only)
gh pr edit 37 -R OWNER/REPO -B "$BR"          # only if GitHub did not auto-retarget (branch not deleted); → main is DENIED
# all parts merged → gh pr ready 34 -R OWNER/REPO   (or remove [WIP] + agent-wip); regenerate Stack; §7
```
Linked PR (native stack): if `gh pr edit N -B "$BR"` fails, report the PR and its stack number
(`gh_stack.stacks`); the human unstacks that stack and re-links the remaining chain.

## Fork flow (`fork_flow: true` — viewerPermission READ/TRIAGE on `base_repo`)

- **Single delivery only** (no stack: sub branches cannot live in upstream). Q8b is not asked.
- Fork once: `gh repo fork OWNER/REPO --remote --remote-name fork` (hook: **ask** — creates a
  repo on the user's account). `origin` stays upstream; the fork is the `fork` remote.
- Branch from upstream: `git fetch origin && git switch -c "$BR" "origin/$BASE"`.
- Read `contributing` (CONTRIBUTING.md): DCO sign-off (`git commit -s`), CLA, commit style,
  required issue link wording — follow it (still never a closing keyword: fork flow is
  mention-only, `issue.close_on_merge` is `false` there).
- Push: `git push -u fork "$BR"`.
- Create: `gh pr create -R OWNER/REPO -H <me>:"$BR" -B "$BASE" -t "<title>" -F "$SCRATCH/12-pr.md"`
  — **no `-l`** (no permission); `--draft` per Q9 (upstream's `draft_prs_available`), never the
  `[WIP]` label fallback.
- Every later edit or comment on that PR or on the upstream issue **asks** (not agent-labelled,
  someone else's repo) — batch them and expect the prompt.
- First-time contributors: upstream Actions need a maintainer's **"Approve and run"** before
  CI starts — say so in the handoff; `gh pr checks` will show nothing until then.

## §7 Handoff

Owned repo (issue agent-labelled):
```bash
gh issue comment 12 -R OWNER/REPO -F "$SCRATCH/12-handoff.md"      # hook: allow (labelled)
```
```markdown
PR opened: <url> (`<BR>` -> `<BASE>`). Merge is by a maintainer — the agent never merges on its own.
CI on PR: <yes — <workflows> | no — checks ran locally once, see PR>.
Issue state unchanged until then — **merging the PR will close issue #12** (and #41, #42).   <- CLOSE (§6)
Issue state unchanged — **close the issue yourself after merge** (this PR uses no closing keyword).   <- otherwise
Sub-issues: #41, #42 (agent-created; the same merge will close them | close them with this issue).   <- only if any
Not covered by the PR (over the 10-ref limit) — close by hand after merge: #51, #52.   <- CLOSE with > 9 sub-issues only
```
Keep exactly one of the two state lines; never a keyword directly before a ref in a comment. Stacked + CLOSE: the issue closes when the **main
PR** merges (last), not when a part merges.
Stacked: list the parts in merge order (`#35 [part 1/M] <task> -> <BR>` …), "click Delete
branch after each merge so dependents retarget", main PR last; the order is the one
`stk plan --stack <BR>` prints, and after each merge `stk sync --stack <BR>` (the agent on
request, or the human) rebases and pushes the next part. Fork flow: no issue comment
unless the user asks (it would prompt); the handoff goes in the final message, plus the
"Approve and run" note.
