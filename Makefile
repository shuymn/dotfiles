DOTPATH := $(realpath $(dir $(lastword $(MAKEFILE_LIST))))

CHEZMOI ?= chezmoi
CHEZMOI_STATE_DIR ?= $(HOME)/.local/state/chezmoi
CHEZMOI_STATE ?= $(CHEZMOI_STATE_DIR)/chezmoistate.boltdb
CHEZMOI_CONFIG ?= $(HOME)/.config/chezmoi/chezmoi.toml
CHEZMOI_CONFIG_TEMPLATE ?= $(DOTPATH)/.chezmoi.toml.tmpl
AGE_KEY ?= $(HOME)/.config/age/key.txt
# path: includes the git-ignored host.toml, which a git+file flake would not see.
NIX_LOCAL_FLAKE := path:$(DOTPATH)
HOST_CONFIG := $(DOTPATH)/host.toml
ROLE ?= minimal
NIX ?= nix
MISE ?= $(NIX_CMD) run "$(NIX_LOCAL_FLAKE)\#mise" --
NIX_FLAGS ?= --extra-experimental-features nix-command --extra-experimental-features flakes
NIX_CMD := $(NIX) $(NIX_FLAGS)
CHEZMOI_BOOTSTRAP ?= $(NIX_CMD) shell nixpkgs\#chezmoi -c chezmoi
CHEZMOI_RUN := $(shell command -v $(CHEZMOI) >/dev/null 2>&1 && printf '%s' '$(CHEZMOI)' || printf '%s' '$(CHEZMOI_BOOTSTRAP)')
CHEZMOI_CMD := $(CHEZMOI_RUN) --source=$(DOTPATH) --persistent-state=$(CHEZMOI_STATE)

DARWIN_CONFIG ?= default
SUDO ?= sudo
BREW ?= $(shell if command -v brew >/dev/null 2>&1; then command -v brew; elif [ -x /opt/homebrew/bin/brew ]; then printf '%s' /opt/homebrew/bin/brew; elif [ -x /usr/local/bin/brew ]; then printf '%s' /usr/local/bin/brew; else printf '%s' brew; fi)

PI_EXTENSIONS_PROJECT ?= $(HOME)/ghq/github.com/shuymn/pi-extensions

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| sort \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

.PHONY: install-nix
install-nix: ## Install Nix if missing
	@if command -v $(NIX) >/dev/null 2>&1; then \
		$(NIX) --version; \
	else \
		curl -sSfL https://artifacts.nixos.org/nix-installer | sh -s -- install --enable-flakes; \
	fi

.PHONY: host
host: ## Create the git-ignored host.toml from this machine (ROLE=minimal|personal-lite|personal|devhost|work)
	@/bin/sh "$(DOTPATH)/scripts/init-host.sh" "$(HOST_CONFIG)" "$(DOTPATH)/nix/roles.toml" "$(ROLE)"

.PHONY: require-host
require-host:
	@if [ ! -f "$(HOST_CONFIG)" ]; then \
		echo "$(HOST_CONFIG) not found; run 'make host ROLE=<role>' first" >&2; \
		exit 1; \
	fi

.PHONY: check-source-state
check-source-state: ## Check chezmoi source state does not include local-only targets
	@/bin/sh "$(DOTPATH)/scripts/check-source-state.sh"

.PHONY: check
check: check-source-state ## Check source state and the Nix flake, including Home Manager/chezmoi ownership
	@$(NIX_CMD) flake check "$(NIX_LOCAL_FLAKE)"

.PHONY: check-brew
check-brew: require-host ## Check Homebrew against the nix-darwin generated Brewfile
	@set -eu; \
	tmpfile="$$(mktemp "$${TMPDIR:-/tmp}/dotfiles-brewfile.XXXXXX")"; \
	trap 'rm -f "$$tmpfile"' EXIT; \
	$(NIX_CMD) eval --raw "$(NIX_LOCAL_FLAKE)#darwinConfigurations.$(DARWIN_CONFIG).config.homebrew.brewfile" > "$$tmpfile"; \
	$(BREW) bundle check --no-upgrade --verbose --file="$$tmpfile"; \
	BREW="$(BREW)" /bin/sh "$(DOTPATH)/scripts/check-homebrew-state.sh" "$$tmpfile"

.PHONY: audit-cli-path
audit-cli-path: ## Classify non-Nix/non-mise PATH owners and shadows
	@zsh -lc 'source "$(DOTPATH)/scripts/audit-cli-path.zsh"'

.PHONY: build
build: require-host ## Build the nix-darwin profile without switching
	@$(NIX_CMD) build --no-link "$(NIX_LOCAL_FLAKE)#darwinConfigurations.$(DARWIN_CONFIG).system"

.PHONY: switch
switch: require-host ## Apply nix-darwin and Home Manager
	@$(SUDO) env HOME=/var/root PATH="$$PATH" $(NIX_CMD) run "$(NIX_LOCAL_FLAKE)#darwin-rebuild" -- switch --flake "$(NIX_LOCAL_FLAKE)#$(DARWIN_CONFIG)"

.PHONY: gc
gc: ## Delete old Nix generations and garbage collect the store
	@nix-collect-garbage -d
	@$(SUDO) nix-collect-garbage -d

.PHONY: age-key
age-key: ## Generate local age identity for chezmoi encryption
	@if [ -e "$(AGE_KEY)" ]; then \
		echo "$(AGE_KEY) already exists"; \
	else \
		mkdir -p "$(dir $(AGE_KEY))"; \
		umask 077; \
		if command -v age-keygen >/dev/null 2>&1; then \
			age-keygen -o "$(AGE_KEY)"; \
		else \
			$(NIX_CMD) shell nixpkgs\#age -c age-keygen -o "$(AGE_KEY)"; \
		fi; \
	fi
	@$(MAKE) chezmoi-config

.PHONY: chezmoi-config
chezmoi-config: ## Generate chezmoi config for plain chezmoi commands
	@mkdir -p "$(CHEZMOI_STATE_DIR)" "$(dir $(CHEZMOI_CONFIG))"
	@$(CHEZMOI_CMD) execute-template < "$(CHEZMOI_CONFIG_TEMPLATE)" > "$(CHEZMOI_CONFIG)"

.PHONY: diff
diff: chezmoi-config ## Summarize and diff what apply would change
	@/bin/sh "$(DOTPATH)/scripts/chezmoi-plan.sh" $(CHEZMOI_CMD)

.PHONY: apply
apply: chezmoi-config ## Apply chezmoi-managed dotfiles, backing up overwritten home files to $(CHEZMOI_STATE_DIR)/backup
	@/bin/sh "$(DOTPATH)/scripts/chezmoi-backup.sh" "$(CHEZMOI_STATE_DIR)/backup" $(CHEZMOI_CMD)
	@$(CHEZMOI_CMD) apply

.PHONY: mise
mise: ## Install mise-managed global tools
	@MISE_LOCKED=1 $(MISE) install -C "$(HOME)"

.PHONY: agents
agents: ## Sync shared agent skills and install missing Claude Code plugins on dev roles
	@dev=$$($(CHEZMOI_CMD) execute-template '{{ has "dev" .homeProfiles }}') || exit 1; \
	work=$$($(CHEZMOI_CMD) execute-template '{{ has "work" .homeProfiles }}') || exit 1; \
	if [ "$$dev" = true ]; then \
		if [ "$$work" = true ]; then export AGENTS_SKIP_AGY=1; fi; \
		$(MISE) exec -C "$(HOME)" -- sh "$(DOTPATH)/scripts/install-agents.sh"; \
	else \
		echo "Skip agents: this role has no dev home profile"; \
	fi

.PHONY: converge
converge: require-host ## Apply chezmoi, nix-darwin, mise, and agent extras in order; rerun to resume after a failure
	@$(MAKE) --no-print-directory apply
	@$(MAKE) --no-print-directory switch
	@$(MAKE) --no-print-directory mise
	@$(MAKE) --no-print-directory agents

.PHONY: doctor
doctor: require-host ## Report drift from the declared state without changing anything
	@status=0; \
	echo "== chezmoi status"; \
	drift="$$($(CHEZMOI_CMD) status)" || status=1; \
	if [ -n "$$drift" ]; then printf '%s\n' "$$drift"; status=1; fi; \
	echo "== Homebrew"; \
	$(MAKE) --no-print-directory check-brew || status=1; \
	echo "== Commands outside Nix and mise"; \
	$(MAKE) --no-print-directory audit-cli-path; \
	exit $$status

.PHONY: install-pi
install-pi: ## Install the local pi extensions package when present
	@if [ -d "$(PI_EXTENSIONS_PROJECT)" ]; then \
		pi install "$(PI_EXTENSIONS_PROJECT)" >/dev/null; \
	else \
		echo "Skip pi-extensions package install: $(PI_EXTENSIONS_PROJECT) not found"; \
	fi
