# Getting help

harness-hub is maintained by volunteers ([MAINTAINERS.md](MAINTAINERS.md)). There is no paid
support and no response-time guarantee, but every issue gets read.

## Before you ask

1. Run `harness doctor`. Each failing check names the manual step that fixes it, and
   `harness steps --pending` lists the steps still open.
2. Check the Troubleshooting section of the bundle's page in [docs/bundles/](docs/bundles/)
   and of your provider's page in [docs/providers/](docs/providers/).
3. Search the [existing issues](https://github.com/matt-kh/harness-hub/issues?q=is%3Aissue),
   open and closed.

## Where to go

| You have | Go to |
|---|---|
| A bug: a crash, a wrong guard decision, a doctor check that lies | a [bug report](https://github.com/matt-kh/harness-hub/issues/new/choose) with `harness version` and the output |
| A security vulnerability, or a guard bypass that matters | **not** a public issue: use [private reporting](SECURITY.md#reporting-a-vulnerability) |
| A Code of Conduct concern | the private channel in [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md#enforcement) |
| A request for a new bundle, a provider change, or a manual step that is out of date | the matching [issue template](https://github.com/matt-kh/harness-hub/issues/new/choose) |
| A question on how something works | [docs/concepts.md](docs/concepts.md) and [docs/getting-started.md](docs/getting-started.md) first, then an issue |
| A contribution | [CONTRIBUTING.md](CONTRIBUTING.md) |

## Supported versions

Fixes, security fixes included, go to the latest minor release; see
[SECURITY.md](SECURITY.md#supported-versions). When you report a bug, include
`harness version` and the provider (and its version) you run.

## Organisation instances

When your organisation runs its own instance (a fork or mirror with an org overlay), ask your
instance's maintainers first: the problem may be in the org bundles or the overlay, not
upstream. Report it here only once you can reproduce it on upstream harness-hub.
