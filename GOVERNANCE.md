# Project governance

How the harness-hub project makes decisions, who maintains it and how that changes. The
rules the hub gives *agents* (label gates, "humans decide", closing keywords) are a separate
topic, covered in [docs/governance.md](docs/governance.md).

## Roles

| Role | Who | Can |
|---|---|---|
| **User** | anyone running the hub | open issues, report vulnerabilities privately, ask for help ([SUPPORT.md](SUPPORT.md)) |
| **Contributor** | anyone with an open or merged PR | propose changes through issues and PRs ([CONTRIBUTING.md](CONTRIBUTING.md)) |
| **Maintainer** | listed in [MAINTAINERS.md](MAINTAINERS.md) | review and merge PRs, label issues `agent-worked`, cut releases, enforce the [Code of Conduct](CODE_OF_CONDUCT.md) |

Code owners in [CODEOWNERS](CODEOWNERS) are the maintainers responsible for an area. GitHub
requests their review on PRs that touch it.

## How decisions are made

- **Every change starts from an issue**, then becomes a PR (see CONTRIBUTING, "Issues are the
  source of truth"). Discussion happens on the issue or the PR, in public.
- **Humans merge.** A maintainer merges a PR once CI is green and the change follows the
  [principles](PRINCIPLES.md). Agents open PRs and never merge on their own initiative.
- **Lazy consensus.** With more than one maintainer, a PR may merge when no maintainer has
  objected for two working days after review was requested. An objection must say what would
  resolve it. A maintainer may merge their own PR inside their own area without waiting.
  Changes that cross areas, or that touch governance or principle files, wait for lazy
  consensus.
- **Disagreements** that the issue thread cannot settle go to a vote of the maintainers: a
  simple majority, and the lead maintainer breaks a tie. While the project has one
  maintainer, that maintainer decides.
- **Principle changes** ([PRINCIPLES.md](PRINCIPLES.md), `principles/`) need an issue that
  states the problem, a PR that bumps `principles_version`, and agreement from every active
  maintainer, not just lazy consensus. A principle change outranks code: code that conflicts
  with a principle is changed to fit, or the principle is changed first.
- **Releases** follow [CONTRIBUTING.md](CONTRIBUTING.md#releases-maintainers) and the
  versioning rules in [distribution](docs/distribution.md#versioning). Which releases get
  fixes is in [SECURITY.md](SECURITY.md#supported-versions).
- **Security** reports are handled privately as described in [SECURITY.md](SECURITY.md).

## Maintainers

- **Becoming a maintainer:** a contributor with a record of merged, reviewed work in an area
  can be nominated by any maintainer in an issue. They join when no maintainer objects within
  one week, or with everyone's agreement if an objection is raised. The nomination PR adds
  them to MAINTAINERS.md and to the matching CODEOWNERS lines.
- **Stepping down:** a maintainer may step down at any time with a PR to MAINTAINERS.md.
  Someone inactive for six months (no reviews, merges or issue activity) is moved to the
  emeritus list after a public notice on an issue. Their write and admin access and their
  CODEOWNERS lines are removed in the same PR. They can return the same way they joined.
- **Lead maintainer:** listed first in MAINTAINERS.md. The lead breaks ties, owns the
  repository settings, and hands the role over with a PR when they step down.
- **Bus factor:** the project aims for at least two maintainers with admin access, so that
  releases, security fixes and repository settings never depend on one person. Until then,
  MAINTAINERS.md says so.

## Contributions and licensing

- **No DCO and no CLA.** Contributions are accepted under the project's [MIT license](LICENSE)
  (inbound = outbound): by opening a PR you agree your work is licensed under it. Commits
  need no `Signed-off-by` line. This was decided on purpose, to keep contributing simple.
  Changing it is a governance change (see the last section).
- Commit identities use a GitHub noreply address (see [AGENTS.md](AGENTS.md)).

## Repository settings as code

The protection of the default branch is kept in
[`.github/rulesets/main.json`](.github/rulesets/main.json). It requires a PR (no direct
pushes, no force pushes, no deletion) and green `lint`, `gate`, `docs` and `test` checks before
a merge. Approvals are not required while there is a single maintainer, who cannot approve
their own PR; raise `required_approving_review_count` to 1 once a second maintainer joins.
Code owners are asked to review, but their approval is not required
(`require_code_owner_review` is false). The required checks name the expanded matrix jobs
(`test (ubuntu-latest, 3.12)` and so on). Never add the bare `test` name: GitHub reports a
skipped job under that name, and a skipped check counts as passing.

A repository admin applies or updates the ruleset. Agents never do:

```sh
# create (first time)
gh api -X POST repos/matt-kh/harness-hub/rulesets --input .github/rulesets/main.json
# update (later): find its id, then PUT the file
gh api repos/matt-kh/harness-hub/rulesets -q '.[] | select(.name=="main") | .id'
gh api -X PUT repos/matt-kh/harness-hub/rulesets/<id> --input .github/rulesets/main.json
```

Changing the file and applying it are two steps: the PR that changes the file is reviewed
first, and an admin applies it after the merge. If the live ruleset drifts from the file, the
file wins.

## Changing this document

Changes to GOVERNANCE.md, to the licensing decision, and to CODE_OF_CONDUCT.md need an
issue, a PR, and agreement from every active maintainer. Unlike principle changes, they do
not bump `principles_version`. GitHub cannot enforce that agreement, so the maintainers keep
to it as a process rule.
