.DEFAULT_GOAL := help

# Pinned so the local gate and CI validate with the same rules.
CLAUDE_CODE_VERSION := 2.1.310
ZIZMOR_VERSION := 1.27.0
CLAUDE := npx -y @anthropic-ai/claude-code@$(CLAUDE_CODE_VERSION)
EVAL_BUILD := .eval-build/mcpscore
# What the eval sandbox may do: run the audit, edit the fixture server, and reach PyPI and the audited host.
EVAL_GRANTS := "Bash(uvx mcpscore@latest:*)" "Bash(pipx run mcpscore:*)" Edit \
	"WebFetch(domain:pypi.org)" "WebFetch(domain:files.pythonhosted.org)" "WebFetch(domain:mcp.deepwiki.com)"

.PHONY: install
install: ## Install for development
	uv sync --all-groups

.PHONY: format
format: ## Auto-format code
	uv run ruff check --fix
	uv run ruff format

.PHONY: lint
lint: ## Lint code (no auto-fix)
	uv run ruff check
	uv run ruff format --check

.PHONY: typecheck
typecheck: ## Type check with pyright
	uv run pyright

.PHONY: test
test: ## Run unit tests (no network)
	uv run pytest -q

.PHONY: test-live
test-live: ## Check the published mcpscore CLI's report against the skill (network)
	uv run pytest -q -m live

.PHONY: check
check: ## Check manifests, skill, evals and changelog agree with each other
	uv run python scripts/check_plugin.py --report tests/fixtures/report-deepwiki.json

.PHONY: validate
validate: ## Validate the marketplace and the plugin with Claude Code's validator
	$(CLAUDE) plugin validate .
	$(CLAUDE) plugin validate --profile directory plugins/mcpscore

.PHONY: workflows
workflows: ## Audit the GitHub workflows with zizmor (pinned, as CI does)
	uvx zizmor==$(ZIZMOR_VERSION) --no-progress .github/workflows/

.PHONY: all
all: lint typecheck test check validate workflows ## Run all checks (mirrors CI)

.PHONY: release-dry-run
release-dry-run: ## Run all release checks without creating anything
	uv run python scripts/release.py --dry-run

.PHONY: release
release: ## Cut a release: create the GitHub Release on tag mcpscore--v<version>
	uv run python scripts/release.py

# `claude plugin eval` reads cases from inside the plugin, so assemble a copy that has both.
.PHONY: eval-build
eval-build: ## Assemble the plugin and its evals in .eval-build/
	mkdir -p $(EVAL_BUILD)/evals
	rsync -a --delete --exclude /evals plugins/mcpscore/ $(EVAL_BUILD)/
	rsync -a --delete --exclude /results evals/ $(EVAL_BUILD)/evals/

.PHONY: eval
eval: eval-build ## Run the agent eval suite: real Claude sessions on your account (about 8 USD)
	cd $(EVAL_BUILD) && claude plugin eval . --trust-plugin --scaffold --allow-tools $(EVAL_GRANTS)

.PHONY: eval-smoke
eval-smoke: eval-build ## One run per case, no baseline arm
	cd $(EVAL_BUILD) && claude plugin eval . --trust-plugin --scaffold --runs 1 --ablation none --allow-tools $(EVAL_GRANTS)

.PHONY: help
help: ## Show available commands
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-14s %s\n", $$1, $$2}'
