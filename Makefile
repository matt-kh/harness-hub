# harness-hub developer loop. Every target delegates to bin/harness or tools/gate.
.PHONY: all test lint lint-python lint-tools bump-lint-tools gate docs docs-generate render-check install release-check release-build

HARNESS    ?= bin/harness
CI_CONFIG  ?= tests/fixtures/harness.ci.toml
RENDER_TMP ?= $(or $(TMPDIR),/tmp)/harness-render-check
TAG        ?=
TOOLS      ?= linux/amd64,linux/arm64,darwin/amd64,darwin/arm64
# dev-only Python lint tools (ruff, mypy), pinned by hash; never part of an install path
LINT_VENV  ?= .venv-lint

all: lint test gate docs

test:
	@$(HARNESS) test

lint: lint-python
	@$(HARNESS) lint
	@tools/gate/check-links.sh

# ruff through the ratchet (tools/lint/ruff-baseline.json only goes down) and mypy (mypy.ini).
# Uses the tools from `make lint-tools` when present, else ruff and mypy on PATH.
lint-python:
	@PATH="$(CURDIR)/$(LINT_VENV)/bin:$$PATH" python3 tools/lint/ruff_ratchet.py
	@PATH="$(CURDIR)/$(LINT_VENV)/bin:$$PATH" mypy
	@PATH="$(CURDIR)/$(LINT_VENV)/bin:$$PATH"; if command -v zizmor >/dev/null; then zizmor --offline --quiet .github/workflows/; \
	  else echo "lint-python: zizmor needs python >= 3.11 for make lint-tools; CI runs it"; fi

lint-tools:
	@python3 -m venv $(LINT_VENV)
	@$(LINT_VENV)/bin/python -m pip install --quiet --disable-pip-version-check --require-hashes -r tools/lint/requirements.txt
	@$(LINT_VENV)/bin/ruff --version && $(LINT_VENV)/bin/mypy --version

# Bump ruff, mypy and zizmor (tools/lint/bump.sh: cooldown, bounds, lock on the 3.9 floor,
# pre-commit pins); needs uv. The lint-tools-bump workflow runs the same script weekly.
bump-lint-tools:
	@tools/lint/bump.sh

gate:
	@tools/gate/private-ids.sh
	@tools/gate/tests/selftest.sh
	@tools/gate/tests/companions-selftest.sh
	@tools/gate/companions.sh --range origin/main..HEAD

docs:
	@$(HARNESS) docs check

docs-generate:
	@$(HARNESS) docs generate

render-check:
	@rm -rf $(RENDER_TMP) && mkdir -p $(RENDER_TMP)/home
	@HOME=$(RENDER_TMP)/home $(HARNESS) render --config $(CI_CONFIG) --out $(RENDER_TMP)/r1
	@HOME=$(RENDER_TMP)/home $(HARNESS) render --config $(CI_CONFIG) --out $(RENDER_TMP)/r2
	@diff -r $(RENDER_TMP)/r1 $(RENDER_TMP)/r2 && echo "render-check: deterministic"

install:
	@pre-commit install --hook-type pre-commit --hook-type commit-msg --hook-type pre-push

# Releases (CONTRIBUTING.md "Releases"): after `git tag -a X.Y.Z`, before `git push origin X.Y.Z`.
release-check:
	@test -n "$(TAG)" || { echo "usage: make release-check TAG=X.Y.Z"; exit 2; }
	@$(HARNESS) release check $(TAG)

# The release workflow's build job, locally, into build/release (TOOLS= for an offline rehearsal).
release-build:
	@test -n "$(TAG)" || { echo "usage: make release-build TAG=X.Y.Z [TOOLS=os/arch,...]"; exit 2; }
	@$(HARNESS) pack --out build/release --tag $(TAG) $(if $(TOOLS),--tools $(TOOLS)) --self-extract
	@$(HARNESS) verify build/release/harness-hub-$(TAG).bundle
	@sh build/release/harness-hub-$(TAG).run --check
