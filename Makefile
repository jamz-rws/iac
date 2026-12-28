SHELL := bash
.SHELLFLAGS := -e -o pipefail -c
.DEFAULT_GOAL := help
.NOTPARALLEL:
.ONESHELL:
.PHONY: $(MAKECMDGOALS) # this Makefile is a script runner, not a build system
.SILENT: # use `make SHELL="bash -x"` to see the commands
MAKEFLAGS += --no-print-directory

ifeq ($(filter oneshell,$(.FEATURES)),)
$(error GNU Make $(MAKE_VERSION) is too old (needs 3.82+ for .ONESHELL). Run `brew install make`, then use `gmake`)
endif

HOST ?= redwood
SYSTEM := x86_64-linux

# The node is linux/amd64. On a Linux box with Nix, use it directly. Anywhere
# else (a Mac), run Nix in a linux/amd64 container. The named volume on /nix
# keeps the store between runs, so repeat builds are incremental.
# safe.directory: /work can be owned by a uid other than the container's root,
# and Nix's libgit2 refuses such a repo.
VOLUME := iac-nix
DOCKER_RUN = docker run --rm $(DOCKER_FLAGS) --platform linux/amd64 \
	-v "$(CURDIR)":/work -w /work -v $(VOLUME):/nix nixos/nix:2.36.0 \
	sh -c 'git config --global --add safe.directory "*" && exec "$$@"' --

ifeq ($(shell uname -s),Linux)
NIX_ON_HOST := $(shell command -v nix)
endif
ifdef NIX_ON_HOST
RUNNER := nix
NIX := nix
else
RUNNER := docker
# filter-syscalls: the seccomp filter does not load under amd64 emulation on
# Apple Silicon. The image already sets sandbox = false (no namespaces in an
# unprivileged container).
NIX = $(DOCKER_RUN) nix --extra-experimental-features "nix-command flakes" --option filter-syscalls false
endif

hint.docker := install Docker Desktop (brew install --cask docker) and start it
probe.docker := info

want-%:
	$* $(or $(probe.$*),--version) >/dev/null 2>&1 || {
		echo >&2 "$* is missing or not working: $(or $(hint.$*),install $*)."
		exit 1
	}

##@ Build

build: want-$(RUNNER) ## Build the full system for HOST (default redwood)
	$(NIX) build .#nixosConfigurations.$(HOST).config.system.build.toplevel --print-out-paths

build/site: want-$(RUNNER) ## Build only the site package
	$(NIX) build .#packages.$(SYSTEM).site --print-out-paths

##@ Check

check: check/format check/flake ## Run every check

check/format: want-$(RUNNER) ## nixfmt, statix, deadnix
	$(NIX) build .#checks.$(SYSTEM).lint --no-link

check/flake: want-$(RUNNER) ## nix flake check (the VM test boots only on Linux with KVM)
ifeq ($(RUNNER),docker)
	echo "No KVM in the container: evaluating every check, booting none. CI boots the VM test."
	$(NIX) flake check --no-build
else
	$(NIX) flake check
endif

fix: format ## Same as format

format: want-$(RUNNER) ## Format every Nix file
	$(NIX) fmt

##@ Inputs

update: want-$(RUNNER) ## Update every flake input, or only INPUTS="quark site"
	$(NIX) flake update $(INPUTS)

update/site: want-$(RUNNER) ## Update only the site input
	$(NIX) flake update site

##@ Other

shell: DOCKER_FLAGS := -it
shell: want-docker ## Interactive shell in the Nix container
	$(DOCKER_RUN) bash

clean: ## Remove result links and the Nix volume
	rm -f result result-*
	! command -v docker >/dev/null || docker volume rm -f $(VOLUME) >/dev/null

help: ## Show this help
	awk 'BEGIN { FS = ":.*## " } /^[a-zA-Z_\/-]+:.*## / { printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2 } /^##@/ { printf "\n%s\n", substr($$0, 5) }' $(MAKEFILE_LIST)
