# Refactor design audit

The Tree-sitter implementation described below is historical. The subsequent
[buffer-parser restoration](treesitter-buffer-cache.md) removes text snapshots
and parser views while retaining cache bounds and listener cleanup.

Comparison baseline: `c282a62`, before the Neovim API migration. This audit separates
confirmed design changes from migration-era bug reports whose original-version
behavior has not been independently reproduced. Passing deprecation checks or a
cold-preview timing does not establish design equivalence.

## Confirmed Tree-sitter design changes restored in this change

| Original behavior | Refactor changed it to | Restoration and verification |
| --- | --- | --- |
| Reuse a loaded source's parser and parsed trees | Create an independent preview parser | Preview borrows the same parsed tree; source parser and highlighter are unchanged |
| Reuse a preexisting parser even if filetype is empty | Empty filetype prevented Tree-sitter attachment | Existing parser is reused; empty filetype without a parser remains plain text |
| Cache parsers for up to 48 unloaded sources | Destroy the preview parser on every buffer reset | Restored 48-entry LRU; exact syntax-tree identity survives A/B/A switches |
| On preview close, keep 12 recent valid unloaded sources | No multi-file cache or close-time shrinking | Closing preview retains exactly 12 recent entries; evicted trees are collectable |
| Consult legacy nvim-treesitter highlight policy and filetype aliases | Consult only native parser/query availability | Restored highlight disable checks and ft_to_lang aliases, without requiring the plugin |

Unloaded-file parsers now use immutable text rather than the volatile preview buffer.
This retains their parsed trees across buffer resets. Exact text/name/language checks
invalidate changed entries, including same-size disk edits. A view binds the native
highlighter to the preview without changing `parser._source`. Weak callback dispatch
and explicit listener removal keep reopen cycles from accumulating native callbacks.
The highlighter integration remains an internal compatibility boundary, covered by
0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly tests.

## Predefined sign compatibility restored

**Predefined BqfSign definitions were ignored** after `26ea69b`.

The baseline calls `sign_define()` only when `sign_getdefined('BqfSign')` is empty.
It intentionally accepts a user's existing text and texthl definition. The
extmark-only implementation hardcoded `sign_text = ' ^'` and `sign_hl_group = 'BqfSign'`.
A probe predefined text `!` and texthl `ErrorMsg`; the placed extmark still used
` ^` and `BqfSign`. This was not a required API change.

The sign follow-up restores the native named-sign relationship using `sign_place()`.
Neovim itself backs these signs with extmarks, so the definition's text, texthl,
linehl, numhl and culhl apply without manual decoration copying or polling.
Existing marks follow runtime redefinitions and keep their IDs. The original
`BqfSignGroup` is restored, and namespace-scoped deletion/cleanup preserve other
plugins' marks. Default definitions are registered only when absent. Regression
checks cover predefinition, dynamic updates across buffers, optional-field removal,
text-free definitions, Unicode/width/padding, legacy group inspection and visible
quickfix gutter updates.

Sign follow-up validation: 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly each pass
111 tests plus real fzf/keyboard/mouse checks, with no skips. Hint-level lint is
clean on 0.12.0, 0.12.6 and nightly. Older runtimes are checked by running the suite;
their bundled type definitions are insufficient for the lint configuration.

## Previously introduced regressions already repaired

| Behavior affected | What changed | Repair |
| --- | --- | --- |
| First quickfix window under FileType-based lazy loading | Lua entrypoint migration could miss initial attachment | `fb817ca`; first-window loading, loader replay, disabled setup and focus-change tests |
| Preview file-transfer noautocmd scope | Direct buffer setters escaped the original noautocmd scope | `f82ab9c`; all three file mutations and memory-copy fallback scopes are checked |
| Preview line numbers and cursorline | Reapplying minimal float style reset options previously set only at creation | `7b527d1`; visible line-number and option checks after switches and resizing |
| Selection signs across filtered-list history | Extmark updates invalidated signs restored before quickfix finished rewriting text | `6db97d1`; deferred restoration and real zn/history input checks |

The 0.10.4 tab fallback also initially honored switchbuf's useopen/usetab, unlike
native new-tab creation. `3640826` repairs this and tests both focus modes and
option restoration on failure.

## Other migration-era reports, with attribution limits

The fzf >1000-item stream/highlight failures have fixes in `f609002` and `066bd08`.
Current tests cover optional syntax failures, dependent runtime modules, parent
colors and candidate availability. However, the baseline also selected a limited
runtimepath for its child process and wrapped the generated script in pcall. Those
facts alone do not prove every reported large-list failure was introduced by the
refactor. It would be inaccurate to label all of them confirmed design regressions.

Source/preview filetype detection does not need a forced FileType event for an
already loaded empty-filetype buffer. The restored parser-first path handles an
existing parser, and tests preserve plain text when none exists.

This audit does not certify equivalence for every personal configuration or external
plugin. Unreproduced differences are not reported as proven regressions.
