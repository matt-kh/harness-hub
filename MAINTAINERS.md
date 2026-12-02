# Maintainers

Who maintains harness-hub, and which areas they own. How someone becomes a maintainer, steps
down, or is moved to emeritus is described in [GOVERNANCE.md](GOVERNANCE.md#maintainers).
[CODEOWNERS](CODEOWNERS) mirrors the areas below.

## Active

| Maintainer | Role | Areas |
|---|---|---|
| [@matt-kh](https://github.com/matt-kh) | lead | everything |

> **Bus factor 1.** The project has one maintainer today, who alone holds admin access,
> release rights and the security inbox. A second maintainer is wanted. Read
> [GOVERNANCE.md](GOVERNANCE.md#maintainers) and start by reviewing PRs in an area below.

## Areas

When a maintainer joins, they take one or more of these areas, and the matching lines in
CODEOWNERS name them.

| Area | Paths |
|---|---|
| Engine and CLI | `bin/`, `bootstrap`, `lib/harness/`, `schema/`, `templates/`, `profiles/`, `tests/` |
| Guard and core | `bundles/core/` |
| Providers | `providers/` |
| SCM and delivery | `bundles/github/`, `bundles/gitlab/`, `bundles/stack/`, `bundles/ticket-workflow/`, `bundles/jira/`, `bundles/repo-bootstrap/` |
| Infrastructure and operations | `bundles/k8s/`, `bundles/linux/`, `bundles/provision/`, `bundles/obs/` |
| Security and supply chain | `bundles/supply-chain/`, `tools/`, `SECURITY.md` |
| Knowledge and documents | `bundles/gdoc/`, `bundles/lessons/` |
| Docs and governance | `docs/`, `principles/`, `PRINCIPLES.md`, `ARCHITECTURE.md`, `README.md`, `CONTRIBUTING.md`, `AGENTS.md`, `LICENSE`, `GOVERNANCE.md`, `MAINTAINERS.md`, `CODE_OF_CONDUCT.md`, `SUPPORT.md`, `CODEOWNERS` |
| CI and release | `.github/`, `Makefile`, `CHANGELOG.md`, `VERSION` |

## Emeritus

None yet.
