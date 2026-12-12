SHELL := /bin/bash
ZSH_FILES := yubikey-ssh.plugin.zsh $(wildcard tests/*.zsh tests/lib/*.zsh)
SH_FILES := install.sh uninstall.sh scripts/setup-piv.sh

.PHONY: check lint test install uninstall

check: lint test

lint:
	@for f in $(ZSH_FILES); do [ -f "$$f" ] && zsh -n "$$f" || [ ! -f "$$f" ] || exit 1; done
	@for f in $(SH_FILES); do [ ! -f "$$f" ] || bash -n "$$f" || exit 1; done
	@if command -v shellcheck >/dev/null 2>&1; then \
	  files=""; for f in $(SH_FILES); do [ -f "$$f" ] && files="$$files $$f"; done; \
	  [ -z "$$files" ] || shellcheck $$files; \
	else echo "shellcheck not installed, skipping"; fi
	@echo "lint ok"

test:
	@zsh tests/run.zsh

install:
	./install.sh

uninstall:
	./uninstall.sh
