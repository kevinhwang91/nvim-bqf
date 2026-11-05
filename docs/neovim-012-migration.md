# Neovim 0.12 migration

Current minimum: Neovim 0.10.4. Stable acceptance baseline: 0.12.6.
This is a historical migration log. The parser-ownership/cache-removal decisions below
are superseded by [Tree-sitter restoration](treesitter-cache-restoration.md) and the
[design audit](refactor-design-audit.md). The subsequent
[buffer-parser restoration](treesitter-buffer-cache.md) restores the original
buffer-parser cache after measuring the snapshot implementation against `c282a62`.

## Phases

1. Add isolated regression tests for quickfix/location lists, previews and filtering.
2. Migrate deprecated APIs and remove obsolete version branches.
3. Replace internal C/FFI line measurements with `nvim_win_text_height()`.
4. Manage preview Tree-sitter highlighting through public buffer APIs.
5. Verify floating-window statuslines, layout options, scrolling and fzf.
6. Update requirements/help/changelog and add stable/nightly CI.

Each phase must pass its relevant checks before the next phase starts. Review and
commit each coherent change separately.

## Validation

- Isolated headless tests, without personal configuration or optional plugins.
- Screen-line measurements: wrapping, folds, virtual lines, diff filler, tabs and Unicode.
- Tree-sitter: installed/missing parsers, switching languages, source-buffer isolation,
  unloading/reopening previews and repeated buffer switches.
- Window options: `winbar`, `splitkeep`, `cmdheight=0`, titles and scrollbars.
- Real fzf terminal integration when its Vim runtime is available.
- Lua language-server lint and stable/nightly regression runs.

## Decisions

- Minimum version is 0.10.4; existing setup keys and public bqf functions stay compatible.
- Native text-height results preserve capped/uncapped text and separate filler measurements.
- Reuse loaded source parsers without changing their source or highlighter. Cache
  unloaded-file parsers (48 entries), shrinking to 12 recent valid sources on close.
- The earlier cold-switch timing did not compare the original design and did not
  justify removing its cache. Correctness checks are not performance equivalence checks.

## Progress

- Research complete: old API calls, FFI entry points and Tree-sitter private-state use identified.
- Implementation in isolated worktree on `feat/neovim-012`.
- Baseline tests: `make test` passes 6 tests on 0.12.6, covering both list types,
  preview lifecycle/scrolling, filtering/history, unloaded sources and extmarks.
- Tests attach a virtual UI to an embedded Neovim. Explicit redraw in a pure
  headless instance crashed in `grid_clear_line()` even with magic-window disabled;
  the attached-UI tests pass with magic-window enabled.
- API migration complete: `make test` passes 12 tests; no old API/version-gate
  references remain in Lua. Highlight conversion tests cover links, RGB/indexed
  colors, reverse video, defaults and missing groups. Deprecation calls fail tests.
- Native line measurements complete: `make test` passes 18 tests. Added wrapping,
  uncapped/capped height during resize, virtual lines, closed folds in another
  window, byte columns with tabs/Unicode, nowrap and real diff-filler checks.
  Removed FFI and its internal C declarations. Cache raw heights so temporary
  window resizing does not reuse a height capped for a different window size.
- Tree-sitter migration complete: `make test` passes 24 tests. Preview-owned
  parsers use public start/stop APIs and bundled queries without requiring
  nvim-treesitter. Covered source-parser isolation, language switching, unloaded
  filenames with spaces, missing-parser fallback, reopen and disabled syntax.
  Twelve 1000-line previews took 42 ms locally; weak-reference checks confirm
  previous parsers are collected. That phase removed the source-parser LRU cache;
  this decision is reversed by the restoration documented above.
- Window/input checks complete: `make test FZF_RTP=...` passes 37 regression
  tests plus real scrolling-key, mouse-click and double-click input checks.
  Covered four layouts with global winbar/statusline and cmdheight=0, viewport
  retention with wrapping/folds/virtual lines, native splitkeep modes, and fzf
  acceptance, multi-select, cancellation/statusline restoration and 1002-item
  headless streaming. Preview windows explicitly use minimal style; obsolete
  title fallback and resize-event fallbacks are removed.
- Lint now loads the selected Neovim's bundled Lua/API/uv definitions; `make lint`
  reports no diagnostics. This also identified two remaining deprecated error
  writes and corrected option/timer/list annotations. View adjustment packs its
  two results across `nvim_win_call()`, whose callback result is a single object;
  a regression test checks calls from another current window.
- Cross-version checks pass 38 regression tests and real input checks on official
  0.12.0, 0.12.6 and 0.13.0-dev-1953+g3ee26cf91f. The isolated runtime preserves
  bundled parsers under `lib/nvim`; highlight assertions use `vim.inspect_pos()`
  to avoid a query helper deprecated in nightly.
- All implementation phases complete. README, help and changelog document the
  0.12 minimum, native highlighting, syntax fallback/disable behavior and checks.
  Minimum/stable/nightly GitHub Actions workflow passes actionlint 1.7.12;
  `helptags doc` succeeds. The workflow has not been run on GitHub from this worktree.

## Autocommand and diagnostics follow-up

1. Replace all Ex autocommand registration/cleanup with public Lua APIs, preserving
   buffer scope, event order, nested callbacks and one-shot handlers. Verify list
   re-enabling, independent windows, close events and real fzf lifecycle.
2. Enable Hint-level lint and previously disabled type checks, fix reported
   diagnostics, and migrate the README's autocommand examples. Verify full lint
   and scan for old event commands.
3. Run regression/input checks on supported stable releases and nightly, review
   diffs and commit the completed changes.

Research: four event-owning modules still used Ex autocommands. Hint-level lint
finds the unused `utils` import that Information-level checks omitted. Unmasking
type checks additionally reports legacy argument/annotation mismatches.

Event migration verified: 43 regression tests and real input checks pass. Five
new lifecycle tests cover repeated enabling, independent list cleanup, closing
from another window, disabling before delayed initialization and one-shot
scrolloff/cursor restoration. The independent-list test reproduced the old
global augroup cleanup bug before the fix. Current configured Hint-level lint
passes; enabling the suppressed type checks is the next phase.

Diagnostics verified: default `make lint` now checks through Hint with the global
diagnostic exclusions removed, and reports no problems. Fixed syntax-ID argument
types, native buffer switching and optional/tuple annotations. LuaLS 3.14 limits
union checks to 100 members, so editor-only overloads cover valid trailing
Neovim window events and their mixed lists. A separate diagnostic self-check
accepts valid events while rejecting an invalid event, invalid buffer type and
unused local. README event examples now use the same Lua APIs.

Final follow-up verification: Neovim 0.12.0, 0.12.6 and nightly each pass all 43
regressions plus keyboard/mouse input checks, and their bundled definitions pass
Hint-level lint without global diagnostic exclusions. The official LuaLS 3.14.0
archive used by CI also passes against nightly's definitions. Buffer-local
patterns avoid the buffer-option key rename across releases; window size changes
use the public `nvim_win_set_config()` API supported by all three versions.
Quickfix annotations share native return types with fallback field declarations
for older metadata. CI now runs the full lint in every compatibility job, and
actionlint passes. GitHub Actions has not been triggered remotely.

## API audit follow-up (2026-10-28)

The earlier deprecation checks established compatibility for the tested paths;
they did not complete the migration to native Lua interfaces. A fresh review of
all production Lua modules also found supported but obsolete implementation
patterns in keymaps, signs, highlight definitions, process execution and option
access.

Phases and acceptance checks:

1. Replace generated `<Cmd>lua` mappings with `vim.keymap.set()` callbacks and
   `vim.keymap.del()`, using the 0.12 `buf` option. Track ownership rather than
   parsing RHS strings. Check visual/count mappings, mouse input, non-current
   buffer cleanup and user replacements before continuing.
2. Replace Vimscript signs with namespaced extmarks and define default highlight
   groups through `nvim_set_hl()`. Check selection/filter history, independent
   buffers and preservation of other plugins' signs/highlight overrides.
3. Replace `systemlist()` with `vim.system()`, remove the old scrolloff workaround,
   use native option access and extmark overlap queries, and replace API calls
   embedded in Ex strings where structured commands preserve the same behavior.
   Check fzf actions/statuslines, inherited options, overlapping highlights and
   preview source-buffer isolation. Retain the fzf Vimscript bridge until its
   Funcref round-trip behavior is checked. Check quickfix return shapes and
   location-list window ownership, and migrate native tab creation.
4. Run the complete regressions, real keyboard/mouse/fzf integration and Hint-level
   Lua diagnostics on 0.12.0, 0.12.6 and nightly. Record the interfaces intentionally
   retained and the limitations of this local verification.

Supported interfaces to retain: quickfix/location-list functions, `winlayout()`,
fold/view queries, Vim syntax inspection and editor commands such as Normal-mode
motions and `:read`. Neovim provides these as part of its programming interface;
`vim.fn` or an Ex command alone does not establish deprecation.

Phase 1 verified on 0.12.6: 54 regressions plus real count/Visual/scroll/mouse
input pass, and Hint-level lint reports no problems. Callback ownership fixes
non-current buffer cleanup and preserves user mappings that call bqf. Mouse
mappings are included in disposal, including Select/Operator modes.

Phase 2 verified on 0.12.6: 58 regressions and real input pass, with clean
Hint-level lint. Signs initially used the `bqf-sign` namespace; tests covered default
appearance, selection/history behavior and ID reuse on repeated placement. The later
named-sign compatibility fix restores `BqfSignGroup` and custom/runtime definitions. Native default
highlight definitions preserve user overrides. Four new regressions cover these
behaviors plus independent-buffer/foreign-sign cleanup.

Phase 3 implementation:

- `vim.system()` handles fzf version capture; the verified direct
  `fzf#run(fzf#wrap(opts))` call removes the old Vimscript wrapper.
- Fzf's headless source uses native Lua options/variables, structured commands,
  `-l`, quoted process arguments and UTF-8 exported text. Its runtime is located
  through `nvim_get_runtime_file()` instead of assuming a checkout directory name.
- `nvim_open_tabpage()` preserves unnamed target buffers. Effective `scrolloff`
  comes from `nvim_get_option_value()`, including inherited values.
- Extmark queries use all namespaces, `overlap` and the highlight type filter;
  copied highlights preserve `hl_eol` and `hl_mode`.
- Buffer resets preserve `noautocmd` through structured editor commands. File
  transfer passes literal paths without interpolating them into Ex code.
- Quickfix index comparisons now read the returned `.idx` field. Location-list
  queries and the Vimscript callback bridge use the requested window/list.
  The three new list tests each reproduced the corresponding old behavior.

Intentionally retained interfaces:

| Interface | Reason |
| --- | --- |
| `getqflist()` / `getloclist()` and their setters | Current supported list API; no equivalent `vim.api` replacement. |
| `winlayout()`, `winsaveview()`, `winrestview()`, fold/virtual-column queries | Current supported editor geometry/view interfaces. |
| `synID()`, syntax command capture, matches and Normal-mode commands | Preserve Vim syntax, window-local matches and editor motions. |
| Vimscript quickfixtextfunc bridge | Funcrefs cross the supported Lua API as `vim.NIL`. Native references retain partial arguments, dictionary identity and anonymous functions until their Lua wrappers are collected; Lua callbacks pass directly. |
| `noautocmd` window switching and rare `bufload()` fallback | Preserve event suppression; the direct setters do not accept a `noautocmd` flag. |
| `:read` through `nvim_cmd()` | Preserve editor file decoding/read semantics without loading the source buffer. |

Additional path checks: bqf's generated 1002-item source executes successfully
from a temporary directory containing spaces and an apostrophe, returns UTF-8
text and produces no stderr. Full fzf terminal integration fails under such
`TMPDIR` paths in the installed fzf Vim runtime; a standalone reproduction
without bqf fails with the same shell/option errors. That external dependency
limitation is not claimed fixed or covered by the passing standard-path tests.

Primary references: [0.12 deprecations](https://github.com/neovim/neovim/blob/v0.12.0/runtime/doc/deprecated.txt),
[Lua interface](https://neovim.io/doc/user/lua/),
[native API](https://neovim.io/doc/user/api/), and
[0.12 changes](https://neovim.io/doc/user/news-0.12/).

Final validation: 0.12.0, 0.12.6 and nightly each pass all 66 regressions,
including actual fzf terminal/headless streaming, and real count/Visual/mouse
input. Hint-level `make lint` passes against all three runtimes after adding
explicit assertions for optional list/callback results in the new tests. A
conservative API-name inventory across 28 production files checks 60 native
API names against each runtime's `api_info()` metadata: none are missing or
marked deprecated. This supplements behavior tests; it does not imply that
all uses of `vim.fn` or editor commands should be removed.

One concurrent full nightly run stalled during fzf and was interrupted. The
isolated fzf suite and a subsequent serial complete nightly run both pass;
the cause of that single stall is unconfirmed. Verification ran locally on
Linux; Windows and remote GitHub Actions were not run for this follow-up.

## transferBuf event scope follow-up

The file-transfer refactor in `9d0ccd5` preserved `noautocmd` on `:read`, but
replaced the two surrounding `noautocmd call deletebufline()` commands with
unscoped buffer setters. Although the resulting text matched, buffer update
callbacks observed `eventignore` as empty/all/empty rather than all/all/all.
The three mutations therefore did not retain the original command context.

Keep both deletions as structured `vim.cmd.call()` commands with
`mods.noautocmd = true`; `deletebufline()` is supported and direct buffer setters
do not accept a `noautocmd` flag. The read still uses a literal filename and
structured `nvim_cmd()`. Memory-copy fallbacks and the final modified-flag reset
remain outside that scope, as in the original implementation.

Four new regressions cover loaded/unloaded file sources, modified in-memory
sources, and a failed file read followed by copying loaded text. They pass both
the original implementation from `26ea69b` and the corrected implementation;
three fail against `9d0ccd5`. They check subscriber callback context, nested
User/file-read events, restoration of an existing eventignore value, final
contents, modified state and whether the source stays unloaded. Buffer update
notifications still run inside `noautocmd`; deferred events such as TextChanged
also are not suppressed by it. See the
[official noautocmd documentation](https://neovim.io/doc/user/autocmd/#autocmd-disable).

Verification: 0.12.0, 0.12.6 and nightly each pass all 70 regressions and real
input checks, plus Hint-level lint. Editor-only event overloads include the
FileRead/User events exercised by these tests without relaxing option types.

## Preview window options follow-up

Minimal floating-window style resets number/cursorline/sign-column options both
on reconfiguration and when switching buffers. Preview-specific options were
only set on first creation, before the reset/transfer callback, so even the first
display could lose line numbers. Apply these local options after the callback
on every display, while preserving minimal-style statusline/winbar behavior.

Two new quickfix/location-list regressions check actual rendered line-number
digits, cursorline/wrapping and the other owned options after first display,
same-buffer item changes, source switches, expanded mode, redraw and reopening.
The source window and scrollbar retain their own number settings. Both tests
reproduce the missing line numbers before this fix.

Verification: 0.12.0, 0.12.6 and nightly each pass all 72 regressions, real
keyboard/mouse/fzf checks and Hint-level lint.

## Fzf streaming syntax follow-up

Lists over 1000 items use a separate headless process to format fzf input. Custom
quickfix syntax can require a dependency available only in the parent editor.
The Lua-source refactor made such a syntax error abort the child before it
emitted candidates, producing an empty fzf list. Reproducing this with a real
custom syntax script returned exit code 1 and no results; after the fix the same
command returns 0, emits candidates and has empty stderr.

Load each optional syntax file through `pcall`, continue with the available
highlighting, and log failures when debug logging is enabled. Keep file reading
and data export outside this optional-syntax error boundary.

The new integration fixture supplies a syntax dependency only to the parent.
The test exercises asynchronous streaming with a Unicode delimiter, requires
the rendered candidate text and `1/1002` result count, and accepts the result to
verify its original index. It fails before the fix and passes after it. The
existing large-list assertion now checks the candidate's full Unicode text
instead of text that could appear solely in the query prompt.

Verification: 0.12.0, 0.12.6 and nightly pass all 73 regressions, real input
checks and Hint-level lint. The two-string fixture runtimepath setup also avoids
nightly's narrowed option-method parameter annotations.

## Fzf streaming highlight follow-up

The optional-syntax error boundary restored candidates, but the headless source
still exported only runtime directories containing quickfix syntax. A custom
syntax module could not load dependencies from other plugin directories, so its
colors disappeared above 1000 items. Reuse the parent's complete runtimepath and
packpath before sourcing syntax. The child keeps the optional-syntax boundary
for scripts requiring an attached UI or other parent-only state.

The syntax-group exporter also matched letters only, omitting valid names with
digits or underscores. Capture the complete group name so the child receives
the parent's ANSI colors and attributes for these groups too.

New tests inspect the actual fzf input for 4 and 1002 items, checking exact RGB
foreground/background colors and bold/italic attributes with a syntax dependency
from a separate runtime directory. The large-list test first reproduced missing
colors, then exposed the omitted group after the runtime fix; both now pass.
An API regression covers group-name export. The previous terminal regression
now uses syntax requiring an attached UI, ensuring error recovery remains tested
after dependencies become available in both processes.

Verification: 0.12.0, 0.12.6 and nightly pass all 76 regressions, real input
checks and Hint-level lint. An additional isolated probe using the actual custom
quickfix syntax and its promise-async dependency preserves file-name and error
RGB colors and attributes for 1002 items, with exit code 0 and empty stderr.

## Selection signs across list history

Reproducing Tab selection, `zn` and `<` with real input shows that selection
state survives, but its extmarks move to the last row or beyond the buffer.
Quickfix applies pending text/extmark updates after the FileType and buffer-enter
events return. Restoring marks inside session creation places them before those
updates finish. The old history test checked only the count of marks and missed
their incorrect positions.

Schedule restoration after those updates. Capture the quickfix buffer explicitly
and check the session, window, enabled state, buffer and current list before
restoring, so obsolete callbacks cannot affect a later session or another buffer.

Quickfix and location-list regressions now check actual rows, independent
selections in the original and filtered lists, toggling after restoration,
rapid history changes and switching to the source window before callbacks run.
Both row assertions fail before the fix. Real input checks also exercise Tab,
`zn`, `<`, visible sign-column characters and subsequent deselection.

Verification: 0.12.0, 0.12.6 and nightly each pass all 77 regressions, real
keyboard/mouse checks and Hint-level lint.
