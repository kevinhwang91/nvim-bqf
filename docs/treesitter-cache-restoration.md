# Tree-sitter design restoration

Historical restoration: its text snapshots and parser views are superseded by
[the buffer-parser restoration](treesitter-buffer-cache.md), which restores the
`c282a62` cache-hit path after direct performance comparisons.

Baseline: `c282a62` (before the API refactor). Minimum runtime: Neovim 0.10.4.

## Plan and acceptance

1. Restore source-parser reuse, unloaded-file LRU caching (48 entries), closing-time
   shrinking (12 recent valid unloaded sources), and legacy nvim-treesitter highlight
   enable/disable policy. Check parser/tree identity, empty-filetype existing parsers,
   cache eviction, invalidation, disabled syntax and disabled language configuration.
2. Keep cached unloaded-file trees independent of the temporary preview buffer's
   unload/reset. Use immutable text parsers with exact content/name validation so a
   warm cache really retains its syntax tree and changed files cannot reuse stale trees.
   Bind the native highlighter to a preview view of the parser without changing the
   source parser. Bound callback registration and detach preview listeners on stop.
   Check source isolation, repeated reopen, callback cleanup, injections and errors.
3. Audit the remaining migration against the baseline. Record confirmed regressions,
   previous fixes and unresolved differences separately. Do not change unrelated
   behavior while restoring Tree-sitter.
4. Run targeted checks after each implementation step, then full runtime suites on
   0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly; Hint-level lint on 0.12 and nightly.
   Compare cold and warm parser/tree creation directly; timing alone is insufficient.

Research: native highlighters require a numeric source but consume `source`, `lang`,
`parse`, `for_each_tree` and `register_cbs` methods. A preview view renders both a
borrowed buffer parser and an immutable text parser on 0.10.4 and 0.12.6 without
mutating `LanguageTree._source`. The native highlighter integration remains an
internal compatibility boundary; it must be covered on every tested version.

Completed: source-parser identity, empty-filetype parser reuse and bounded callback
registration are checked. Cache capacity, closing-time shrink, warm reuse, same-size
disk edits, loaded/renamed source invalidation, legacy policy/aliases, construction
failure cleanup and Markdown/Lua injections all pass. The
[design audit](refactor-design-audit.md) records the predefined-sign regression
and its subsequent compatibility fix.

Verification: make test with real fzf passes 102 tests plus keyboard/mouse checks
on 0.10.4, 0.11.0, 0.12.0, 0.12.6 and nightly. No tests are skipped. Hint-level
make lint passes on 0.12.0, 0.12.6 and nightly. Older runtimes lack the complete
bundled types used by lint and are verified through the runtime suites.

Performance acceptance checks tree identity and bounded native callback registration.
No timing/RSS equivalence to the original implementation is claimed. Cache entries
retain text snapshots and syntax trees; the restored 48/12 bounds count sources,
not bytes.
