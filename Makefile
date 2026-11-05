SHELL := /bin/bash
DEPS ?= build

LUA_LS ?= $(DEPS)/lua-language-server
LINT_LEVEL ?= Hint
NVIM ?= nvim
LUA_LS_BIN ?= lua-language-server

all:

format format-check:
	@mkdir -p "$(DEPS)/format"
	@NVIM_LOG_FILE="$(abspath $(DEPS))/format/nvim.log" \
		XDG_CACHE_HOME="$(abspath $(DEPS))/format/cache" \
		XDG_STATE_HOME="$(abspath $(DEPS))/format/state" \
		$(NVIM) --headless -u NONE -i NONE -n -l scripts/format.lua \
		"$@" "$(LUA_LS_BIN)" "$(abspath $(DEPS))/format"

test:
	@mkdir -p $(DEPS)/cache $(DEPS)/state
	@for spec in tests/*_spec.lua; do \
		NVIM_LOG_FILE=$(abspath $(DEPS))/nvim-test.log \
		BQF_FZF_RTP="$(FZF_RTP)" \
		XDG_CACHE_HOME=$(abspath $(DEPS))/cache XDG_STATE_HOME=$(abspath $(DEPS))/state \
		$(NVIM) --headless -u tests/minimal_init.lua -i NONE -l tests/run.lua "$$spec" || exit $$?; \
	done
	@NVIM_LOG_FILE=$(abspath $(DEPS))/nvim-test.log \
		XDG_CACHE_HOME=$(abspath $(DEPS))/cache XDG_STATE_HOME=$(abspath $(DEPS))/state \
		$(NVIM) --headless -u tests/minimal_init.lua -i NONE -l tests/loading.lua
	@NVIM_LOG_FILE=$(abspath $(DEPS))/nvim-test.log \
		XDG_CACHE_HOME=$(abspath $(DEPS))/cache XDG_STATE_HOME=$(abspath $(DEPS))/state \
		$(NVIM) --headless -u tests/minimal_init.lua -i NONE -l tests/input.lua

lint:
	@rm -rf $(LUA_LS)
	@mkdir -p $(LUA_LS)
	@VIMRUNTIME="$$(NVIM_LOG_FILE=$(abspath $(DEPS))/nvim-lint.log $(NVIM) --headless -u NONE -i NONE --cmd 'lua io.write(vim.env.VIMRUNTIME)' +qa)" \
		"$(LUA_LS_BIN)" --check $(PWD) --checklevel=$(LINT_LEVEL) --logpath=$(LUA_LS)
	@[[ -f $(LUA_LS)/check.json ]] && { cat $(LUA_LS)/check.json 2>/dev/null; exit 1; } || true

clean:
	rm -rf $(DEPS)

.PHONY: all deps clean format format-check lint test
