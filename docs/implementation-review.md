# Implementation review — 2026-10-29

Baseline: `ee288f9`. The review covered runtime entrypoints, configuration and
compatibility helpers, quickfix/sign state, keymaps, fzf sources, preview/highlighting,
Tree-sitter caching, window layout and magic-window view restoration.

## Implemented

| Area | Previous implementation | Replacement and preserved behavior |
| --- | --- | --- |
| LRU | Access, deletion and eviction maintained node links in separate branches | Shared unlink/prepend operations; eviction uses the existing deletion path. Positive capacities, recency, replacement returns, nil/false deletion and deletion during iteration retain their contracts. |
| Tab expansion | Each tab copied the entire accumulated string prefix | Collect segments and concatenate once, with a no-tab path. Preserve segment display widths, Unicode, byte-based start positions and untouched prefixes. |
| Adjacent windows | Each recursive layout branch returned an intermediate list, copied by its parent | Append to one result table. Preserve spatial ordering and top/bottom edge selection. |

The 48-entry parser cache and 12-entry close-time shrink policy, source-parser reuse,
named sign definitions, file-transfer noautocmd scopes and fzf's 1000-item streaming
threshold retain their existing behavior.

## Verification

- All 13 added tests passed against the previous implementations before their
  respective changes, on Neovim 0.10.4 and 0.12.6.
- LRU operations are checked against an independent bounded recency list over
  2400 mixed operations; parser-cache eviction and shrink tests also pass.
- Tab expansion matched the previous implementation on 100,836 generated inputs.
  A local microbenchmark (median of seven batches, 20 expansions per batch) measured
  about 3.4 ms before and 0.5 ms after for a line with 4096 tabs. This is a synthetic
  long-line measurement, not an end-to-end fzf benchmark; short-line gains are not claimed.
- Window selection matched the previous implementation on 13,000 generated cases.
  Real nested splits and magic-window view restoration are checked separately.
- `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf DEPS=/tmp/bqf-review` passed
  124 tests plus real keyboard/mouse input on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and
  nightly, including real fzf integration, with no skipped tests.
- `make lint NVIM=/path/to/nvim DEPS=/tmp/bqf-review` passed at Hint level on
  0.12.0, 0.12.6 and nightly. Older runtimes were checked through runtime tests.

## Reverse iteration follow-up

The baseline `LRU:pairs(true)` can loop after reaching the head: the expression
`reverse and node.prev or node.next` falls back to `node.next` when `node.prev` is nil.
For a two-entry cache containing most-recent `2`, then `1`, successive iterator
results are `1, 2, 1` rather than `1, 2, nil`. This reproduces on the baseline.
All current runtime callers use forward iteration. The audit follow-up fixes
reverse iteration with explicit direction branches. Regression checks cover empty,
single-entry and multi-entry caches, repeated exhaustion, and deleting the current
entry while traversing in reverse.

## Second pass — baseline `a6d032b`

The second pass examined quickfix list/session state, selection restoration,
preview decorations and scrollbar updates, and fzf source preparation. It keeps
the existing list/cache invalidation, event timing and 1000-item streaming threshold.

| Area | Implementation change | Equivalence checks |
| --- | --- | --- |
| Selection reset | Restore named signs directly from the detached old selection table, removing the temporary row array | Large sparse selections return to their original rows after text insertion. The previous selection table, other namespaces, history navigation and custom/runtime sign definitions retain their behavior. |
| Borderless scrollbar | Iterate the bounded thumb range instead of testing every row in the preview height | 22,000 generated cases produce identical cleanup/highlight API traces. Native extmark tests cover endpoints, clamping, empty one-row thumbs and repeated scrolling; existing real-window tests cover preview updates. |
| fzf preparation | Write data and selection bytes directly, and replace NUL bytes once after tab expansion | 1600 source snapshots (51,200 candidate lines) match byte-for-byte, including ANSI colors, all conceal levels, Unicode, NULs, tab widths and delimiters. All 24 compared data/sign files also match byte-for-byte. |

Five added regression tests passed against their previous implementations on
0.10.4 and 0.12.6 before each runtime change. Sign/history/style checks, real fzf,
preview options and window-layout checks passed after the respective changes.

Second-pass validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf
DEPS=/tmp/bqf-review` passed 129 tests plus real keyboard/mouse input on 0.10.4,
0.11.0, 0.12.0, 0.12.6 and nightly, including real fzf, with no skipped tests.
`make lint NVIM=/path/to/nvim DEPS=/tmp/bqf-review` passed at Hint level on
0.12.0, 0.12.6 and nightly. Older runtimes were verified through runtime tests.

## Third pass — baseline `68e03e7`

The third pass examined preview range matching, Tree-sitter snapshot construction,
timer callbacks and window-position lookup. The window-position change was retained:

| Area | Implementation change | Equivalence checks |
| --- | --- | --- |
| Window positions | Resolve positions and edge windows from one layout snapshot. Inspect only the two direct neighbor nodes instead of scanning all siblings. | Public position arrays and adjacent-window results match on 42,000 generated cases. Real-window tests cover nested layouts, full-width edges, missing counterparts, floating windows and windows in another tab. |

The two added window-position tests passed against the previous implementation on
0.10.4 and 0.12.6 before the runtime change. Existing preview, API and layout tests
passed after each implementation step. The range-highlight batch reuse from
`639747b` and its three tests were subsequently reverted at the user's request:
the small allocation saving did not justify the additional batch state and cleanup.

A candidate that appended an empty array element before concatenating Tree-sitter
snapshot text helped long-line cases but slowed some short-line cases in a local
probe. It was excluded; parser snapshots, parser/cache lifecycle and timer behavior
remain unchanged.

Pre-revert third-pass validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf
DEPS=/tmp/bqf-review` passed 134 tests plus real keyboard/mouse input on 0.10.4,
0.11.0, 0.12.0, 0.12.6 and nightly, including real fzf, with no skipped tests.
`make lint NVIM=/path/to/nvim DEPS=/tmp/bqf-review` passed at Hint level on
0.12.0, 0.12.6 and nightly. Older runtimes were verified through runtime tests.

Revert validation: `make test` on 0.12.6 passed 131 tests plus real fzf and
keyboard/mouse input, with no skips. API, utility and preview-option checks on
0.10.4 passed all 16 tests. `utils.lua` exactly matches the parent of `639747b`;
the window-position implementation and its tests retain `b51fee6`.

## Native API pass — baseline `7ac754d`

Preview highlighting now passes the complete position list to native
`matchaddpos()`. Neovim 0.10.4 already accepts more than eight positions, so the
three internal callers no longer need `utils.matchAddPos()` or its batching loop.
The exported helper is retained for external callers, including its validation,
eight-position batching and ID-list return contract. The internal native calls
change match grouping and IDs; highlight positions, window scope, priorities and
cleanup retain their behavior.

Four added preview tests passed against the previous implementation on 0.10.4
and 0.12.6 before the replacement. They cover quickfix, LSP and pattern ranges
spanning 257 lines, scrolling to the range end, cursor priority, source-window
isolation, whole-line fallback and cleanup when changing entries. A separate
before/after comparison on 0.12.6 matched positions, priorities and rendered text
and attributes in 192 snapshots, with range spans from 1 to 1024 lines.

Other apparent native replacements were excluded after checking semantics:
`vim.regex()` keyword classes depend on the current buffer and differ from the
existing byte classifier; `vim.text.indent()` does not reproduce fzf's tab
expansion; `vim.hl.range()` creates buffer decorations rather than window-local
matches.

Validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf
DEPS=/tmp/bqf-native-api-review` passed 135 tests plus real keyboard/mouse input
on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly, including real fzf with no skipped
tests. `make lint NVIM=/path/to/nvim DEPS=/tmp/bqf-native-api-review` passed at
Hint level on 0.12.0, 0.12.6 and nightly.

## Native scrollbar pass — baseline `1b129f4`

The borderless scrollbar now delegates its contiguous thumb highlight to one
multiline `nvim_buf_set_extmark()` range, using the complete multiline rendering
support available since Neovim 0.10. The per-row creation loop has been removed;
the scrollbar uses the retained `extmark.setHighlight()` driver helper to create
the range. Thumb size, position, clamping, empty one-row behavior and namespace
cleanup keep their previous rules; the bordered scrollbar still uses its existing
floating-window thumb.

Existing row-coverage assertions now accept native ranges instead of requiring
one mark per row. A new rendered-cell test checks scrolling, resizing, blank
thumbs and that highlighting stops after the first column. All three scrollbar
tests passed against the baseline on 0.10.4 and 0.12.6 before the replacement.
Separate before/after comparisons on both versions each matched 512 rendered
snapshots and normalized decorations, including other namespaces and overlapping
highlights of higher/lower priority. Extmark IDs and grouping are intentionally not
compared; displayed coverage and attributes are.

Validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf
DEPS=/tmp/bqf-scrollbar-native-review` passed 136 tests plus real keyboard/mouse
input on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly, including real fzf with no
skipped tests. `make lint NVIM=/path/to/nvim
DEPS=/tmp/bqf-scrollbar-native-review` passed at Hint level on 0.12.0, 0.12.6 and
nightly.

Exported driver/helper interfaces are preserved even without internal callers.
`extmark.setHighlight()` and `utils.matchAddPos()` have been restored exactly to
their pre-removal implementations. Restoration checks on 0.10.4 and 0.12.6 cover
returned IDs, ranges, priorities, defaults and validation; `make test` passes all
136 tests plus real fzf and keyboard/mouse input on both versions. `make lint`
passes at Hint level on 0.12.6.

## Timer handle lifecycle — baseline `076eb16`

Debounce and throttle cancellation used `has_ref()` as a prerequisite for closing
their native timers. Reference state controls loop liveness, not handle lifetime:
after a caller used `timer:unref()`, cancellation cleared the object's timer field
but left the native timer active. This reproduces on 0.10.4 and 0.12.6.

Cancellation now closes every owned timer that is not already closing. All
exported methods, argument handling, leading/trailing rules, explicit flushing and
already-scheduled callbacks retain their contracts. No timers are newly unreferenced.

Six normal-path tests passed against the baseline on 0.10.4 and 0.12.6. Two
additional cancellation regressions failed as expected on the 0.10.4 baseline;
all eight tests pass after the correction on both versions. Coverage includes
automatic expiry, latest arguments, explicit flush, repeated cancellation,
closing handles and unreferenced handles.

Validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf
DEPS=/tmp/bqf-timer-api-review` passed 144 tests plus real fzf and keyboard/mouse
input on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly, with no skipped tests.
`make lint NVIM=/path/to/nvim DEPS=/tmp/bqf-timer-api-review` passed at Hint level
on 0.12.0, 0.12.6 and nightly.

## Fzf dependency initialization — baseline `522a7c3`

The private `getVersion()` function called `fzf#exec()` and then synchronously
launched the resolved binary with `--version`. Its result was only type-checked;
no feature or version comparison used it. Initialization now calls `fzf#exec()`
directly, preserving executable discovery, installation prompts and the fzf
plugin's own cached validation. The private probe and unused local value are
removed; every exported bqf method is retained.

Before/after initialization checks on 0.10.4 and 0.12.6 each cover cold lookup,
cached lookup and dependency failure. Both implementations call `fzf#exec()` once,
preserve module exports and window/buffer context, and propagate dependency
errors. The extra `--version` subprocess drops from one to zero for successful
initialization, including when fzf has already cached its executable.

Validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf
DEPS=/tmp/bqf-fzf-init-review` passed 144 tests plus real fzf and keyboard/mouse
input on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly, with no skipped tests.
`make lint NVIM=/path/to/nvim DEPS=/tmp/bqf-fzf-init-review` passed at Hint level
on 0.12.0, 0.12.6 and nightly.

## Fzf watcher cleanup — baseline `b0977e1`

The file-event handler and terminal buffer wipeout both use the same watcher
release function. A retained `postHandle` callback could close the same native
watcher again and raise `handle ... is already closing`. A direct regression
reproduces the error on 0.10.4 and 0.12.6. The release function itself also lacked
a repeat guard in the pre-migration `c282a62` snapshot.

Each watcher now records whether release has started, so repeated cleanup calls
do not close its watcher/file descriptor or remove its temporary file again.
Both cleanup entrypoints and all exported methods remain. No preview timing,
candidate formatting or normal exit behavior is changed.

Two regression tests cover retained callbacks called repeatedly, including after
native closure, and a real fzf terminal exiting after early watcher release with
its quickfix window and statusline restored. `make test NVIM=/path/to/nvim
FZF_RTP=/path/to/fzf DEPS=/tmp/bqf-fzf-cleanup-review` passes 146 tests plus real
fzf and keyboard/mouse input on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly, with
no skips. `make lint NVIM=/path/to/nvim DEPS=/tmp/bqf-fzf-cleanup-review` passes at
Hint level on 0.12.0, 0.12.6 and nightly.

## Fzf exit window sizes — baseline `af32783`

With mouse-enabled previews, fzf's `winrestcmd()` snapshot includes a preview
float. Its numbered resize commands can target the non-focusable scrollbar
instead, expanding a one-column thumb into a large blank rectangle. Without a
scrollbar, the same restoration can shrink the preview width. The rectangle
reproduces with the local user configuration on 0.12.6 and survives `:redraw!`.

Buffer wipeout now schedules a preview-size restoration after fzf finishes its
native layout restoration. The preview session reapplies its stored width/height
and existing scrollbar layout. It retains window IDs, content, highlights and
mouse configuration, and skips closed previews. Temporarily making the preview
non-focusable was insufficient on 0.10.4, whose snapshot still included it.

Four real-fzf regression tests cover quickfix and location lists with and without
a scrollbar, checking complete floating-window configurations before/during/after
Esc and checking that closing the list leaves no floats. All four fail against
the baseline on 0.12.6 and pass after the fix on 0.10.4 and 0.12.6.

Validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf
DEPS=/tmp/bqf-fzf-escape-review` passes 150 tests plus real keyboard/mouse input
on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly, with no skips. `make lint` passes
at Hint level on 0.12.0, 0.12.6 and nightly. Separate real-keyboard Esc checks on
0.12.6 preserve window IDs and geometry with rounded borders, no borders and the
complete local user configuration.

## Embedded fzf rendering options — baseline `0bc6167`

The minimum fzf version is now 0.56.3. Initialization passes this requirement to
`fzf#exec()` and uses its cached, non-interactive optional checks for 0.58 and
0.66; no additional version subprocess or parser is introduced.

| Runtime | Default | Purpose |
| --- | --- | --- |
| All supported versions | `--no-wrap --gap 0 --margin 0 --padding 0` | Retain one candidate per quickfix row within the embedded window |
| Up to 1000 items | `--sync` | Render after the initial filtering and startup actions settle |
| Over 1000 items | `--no-sync` | Keep the existing headless source responsive while input streams in |
| 0.58+ | `--style default`, literal `--delimiter` | Reset global section borders before applying bqf's inline info/layout; use native string splitting |
| 0.66+ | `--gutter ' '` | Restore the blank gutter after upstream changed its default to a visible bar |

The 1000-item source threshold, ANSI source projection, preview notification
command, transition timers and exported interfaces retain their existing rules.
The final bqf `extra_opts` still override defaults. Initial selection behavior is
retained, including custom startup queries.

References: [0.54 sync behavior](https://junegunn.github.io/fzf/releases/0.54.0/#improved-sync-behavior),
[0.58 options](https://junegunn.github.io/fzf/releases/0.58.0/), and
[0.66 gutter change](https://junegunn.github.io/fzf/releases/0.66.0/#hiding-the-gutter-column).

A baseline reproduction with global `--style full --wrap --gap 1` showed only two
candidate labels in an 11-row terminal. Updated options display all six candidates
on consecutive rows, retain the inline prompt, and keep the non-current gutter
blank. Real integration checks also verify querying a partial input stream before
EOF, explicit bqf layout overrides, and optional-version boundaries and minimum
version rejection.

A local fzf 0.74.5 CLI filter benchmark over 100,000 ANSI-colored rows alternated
the regex and literal delimiters. Six measured runs per delimiter, after warmup,
had medians of 416.2 ms and 347.0 ms respectively (16.6% lower). This measures
field preparation/filtering, rather than end-to-end editor latency or frame rate.

Validation: `make test NVIM=/path/to/nvim FZF_RTP=/path/to/fzf` passes 158 tests
plus real keyboard/mouse input on Neovim 0.10.4, 0.11.0, 0.12.0, 0.12.6 and
nightly with fzf 0.74.5. The fzf 0.56.3 binary and its original Vim runtime also
pass all 158 tests on Neovim 0.10.4 and 0.12.6. No integration tests are skipped.
`make lint` passes at Hint level on 0.12.0, 0.12.6 and nightly. CI now tests both
fzf versions for every Neovim version; its YAML parses and matrix values validate.

## Audit correctness fixes — 2026-11-05

- List reads synchronize cache invalidation at the observed changedtick. Index
  changes address the owning list, invalidate prior external edits, and retain
  valid caches/selections for their own index-only mutation.
- Delayed labels and fzf focus notifications reject disabled, closed, replaced or
  released owners. Checks also run after a pending read has reached the scheduler.
- Headless fzf uses native runtime lookup for both quickfix syntax scripts per
  directory, retaining per-script error isolation and parent highlight colors.
- The small Vimscript callback bridge retains actual Funcrefs; it preserves bound
  arguments, dictionary identity and lambda lifetime after source history expires.
  Collected Lua wrappers schedule release of the native references.
- Count labels use their own namespace; projected highlight refreshes retain them,
  and buffer resets clear both decoration namespaces. Explicit sign rows and
  terminating reverse LRU traversal have separate regression checks.

All 30 added regression tests pass on Neovim 0.10.4 and 0.12.6. Each runtime executes
182 spec tests (177 pass, five pre-existing failures), eight passing lazy-loading
checks, and passing real keyboard/mouse input. The remaining failures are four
fzf optional-version call-order expectations and one global `--style full` layout
case; user rendering options and those tests are unchanged. LuaLS formatting checks
all 68 Lua files against `.editorconfig`; Hint-level lint is clean on 0.12.6.

Parser reuse/cache policy, file-transfer noautocmd scopes, exported module methods,
named sign definitions and the 1000-item fzf threshold retain their existing design.
The count-label group scan is unchanged; the audit did not justify another cache.
