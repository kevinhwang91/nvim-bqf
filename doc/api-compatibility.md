# API compatibility

The minimum runtime version is Neovim **0.10.4**. Current APIs are preferred when
available; runtime differences live in `lua/bqf/compat.lua`, without modifying `vim`.

| Operation | Current path | Compatibility path |
| --- | --- | --- |
| Argument validation | Positional `vim.validate()` from 0.11 | Table-form `vim.validate()` on 0.10 |
| Buffer-scoped autocmds and keymaps | `buf` from 0.12.6 | `buffer` on older supported releases |
| Open a buffer in a new tab | `nvim_open_tabpage()` when available | Structured `:tab sbuffer` using the buffer number, with `switchbuf` temporarily disabled and restored even on error |
| Report an editor error | `nvim_echo()` with `err` from 0.11 | `nvim_echo()` and `v:errmsg` on 0.10 |
| Resolve a Tree-sitter language | `language.get_lang()` | Known filetype's first component if an alias is not registered on 0.10 |

Autocmd creation, queries and cleanup use the same buffer scope. Global window
context and resize handlers remain global. Preview transfers preserve the existing
`noautocmd` boundaries. Tree-sitter source-parser reuse, unloaded-file caching and
legacy highlight policy are documented in the [design restoration](../docs/treesitter-cache-restoration.md).

Public APIs shared by supported releases remain appropriate: quickfix/location-list
functions, view/fold/syntax functions, `matchaddpos()`, and `nvim_win_set_config()`.
The presence of a `vim.fn` call does not mean that interface is deprecated.

Preview ranges pass their complete position list directly to `matchaddpos()`.
Neovim 0.10.4 already accepts more than eight positions per call, so no Lua
batching layer is needed. Matches remain window-local, with range priority 10,
cursor priority 11 and the existing cleanup timing.

The borderless scrollbar uses one multiline extmark for its contiguous thumb.
Neovim 0.10 fully supports these highlight ranges, so per-row marks are unnecessary.
An empty thumb still creates no mark; bounds and cleanup retain their existing rules.

Selection signs use the named `BqfSign` definition through `sign_place()`, backed
by Neovim's native extmarks in the `BqfSignGroup` namespace. This preserves custom
text/highlight attributes and automatic updates to already placed signs after a
definition changes. Direct extmark decoration fields do not retain that definition
relationship. Default definitions are registered only when missing; removal and
cleanup remain scoped to bqf's namespace.

Commands use structured `vim.cmd.<name>()`/`nvim_cmd()` arguments. Configurable jump
command prefixes are parsed with `nvim_parse_cmd()` so modifiers such as `tab` and
`vertical` survive. File arguments disable filename/command expansion; `:drop`
additionally uses `fnameescape()` because its argument-list parser splits whitespace.
Syntax listings and Vimscript text callback names use captured `nvim_cmd()` output.

Deliberate Ex bridges retain `:noautocmd call deletebufline()` and
`:noautocmd call bufload()` for file-preview transfers, and
`:noautocmd call nvim_set_current_win()` for alternate-window restoration.
Replacing these with direct buffer or temporary-window API calls would change
their event/context behavior. Cursor commands retain their existing `normal!`,
remapped `normal`, and `keepjumps` settings.

Timer cancellation checks `handle:is_closing()` before closing a handle.
`handle:has_ref()` controls whether a handle keeps the event loop alive; an
unreferenced timer still requires explicit closure. Debounce/throttle signatures,
leading/trailing rules, flushing and scheduled-callback behavior are unchanged.

Fzf initialization requires 0.56.3 through `fzf#exec('0.56.3')`. Optional checks
reuse this helper's cached version and disable installation prompts. From 0.58,
the embedded finder resets global style presets and uses a literal `|` delimiter
instead of regex splitting. From 0.66, `--gutter ' '` restores the original blank
gutter, which `--color gutter:-1` alone no longer hides. No separate version
subprocess or Lua version parser is added.

The finder defaults to one candidate per row, without extra gaps, margins or
padding. Up to 1000 candidates use `--sync` for a settled initial frame; larger
lists explicitly use `--no-sync` to retain live streaming. bqf's `extra_opts`
remain last and can override these defaults.

Fzf watcher cleanup is shared by file events and buffer wipeout. A per-watcher
release state ensures that the native watcher and file descriptor are closed once,
including when a captured cleanup callback is invoked again after closure.

After fzf restores its `winrestcmd()` snapshot, the preview session reapplies its
own window sizes. Numbered resize commands can otherwise shrink the preview or
expand its non-focusable scrollbar into a background-colored rectangle. Existing
preview windows, contents and mouse interaction are retained.

Paths use `vim.fs.joinpath()`, title widths use `nvim_strwidth()`, and window
variables use `vim.w`. `vim.fn.mkdir(..., 'p')` remains the stable public directory
creation interface; the newer `vim.fs.mkdir()` is unavailable on supported stable releases.

Run `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf` for each supported version.
CI covers 0.10.4, 0.11.0, 0.12.0, stable and nightly, including lazy loading,
preview options, Tree-sitter, history signs, file transfers, real fzf and keyboard/mouse input.
Window assertions use rendered UI contents and option values where older releases
omit newer result fields.

Run `make lint NVIM=/path/to/nvim` with 0.12 or later for Hint-level diagnostics.
Older runtimes lack the complete bundled API/uv type definitions used by the lint
configuration; their compatibility is checked by running the full runtime suite.

Pre-cache-restoration validation snapshot (2026-10-28): 0.10.4, 0.11.0, 0.12.0, 0.12.6 and
0.13.0-dev-1953 each pass 92 tests plus real keyboard/mouse checks, with fzf
enabled and no skipped tests. Hint-level lint passes on 0.12.0, 0.12.6 and nightly.
The native API metadata audit finds no missing or deprecated calls on stable/nightly.
