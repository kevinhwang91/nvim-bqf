# Buffer-parser cache restoration

Baseline: `c282a62`. Replaces the snapshot/view implementation in `91fdfe5`.
Minimum Neovim remains 0.10.4.

## Reason and acceptance

The previous restoration retained source reuse and the 48/12 cache bounds, but
each unloaded cache hit copied and concatenated the preview text before comparing
it with a stored snapshot. A direct module-path benchmark on Neovim 0.12.6 measured
30 warm switches among three 10000-line Lua sources at 22.35 ms for `c282a62` and
41.34 ms for the snapshot implementation. This did not demonstrate an overall
performance improvement over the original design.

The work proceeds through parser/cache restoration, lifecycle regression checks,
and identical-workload timing against the original. Cache hits must not fetch the
preview's lines or construct string parsers. Runtime checks must retain unloaded
sources, native/legacy highlighting policy, injections, cache eviction/shrink,
source isolation, error cleanup and repeated reopen behavior.

## Implementation

- Loaded sources lend their existing parser. As in the baseline, `_source` is
  temporarily rebound during highlighter construction. Both `_source` and the
  instance's `register_cbs` override are restored even if construction fails.
- Unloaded files cache native buffer parsers obtained from the preview buffer.
  Cache entries keep parser objects and file metadata, with no text snapshots.
  Buffer unload may invalidate trees; warm reuse guarantees parser identity,
  rather than requiring the same `TSTree` to survive the first unload.
- Cache-hit checks compare the buffer binding, filename, known language and file
  metadata. Changes to device/inode, size, modification time or change time
  invalidate the tree. Edits that preserve all compared metadata are outside this
  check; it intentionally replaces byte-for-byte preview-text comparison.
- Native highlighters receive the actual parser. The temporary callback adapter
  retains shared dispatch and explicit listener removal, avoiding callback growth
  without creating parser views. Its return value lets Neovim 0.13 unregister
  the preview listener during highlighter destruction. Direct and recursive
  callback groups stay distinct.
- The exported `disableActive()` helper is restored. Before a buffer unload it
  drops active/listener references without running a separate highlighter destroy
  pass. Closing a preview still uses `stop()` for complete native cleanup.
- LRU capacity stays 48, shrinking to 12 recent valid unloaded sources on close.
  Legacy language aliases/highlight policy, plain-text behavior for loaded buffers
  without filetypes/parsers, and native parser/query fallback remain supported.
  As in the baseline, legacy `is_enabled()` is authoritative; its result does not
  trigger an additional native query check. Native-only highlighting still checks
  query availability.

## Performance method

Seven fresh-process samples per implementation, alternating execution order, use
1000/10000 generated Lua lines. Warm unloaded tests cycle three unchanged source
texts after two complete warmup cycles. Both implementations use real native
parsers/highlighters and identical minimal legacy policy/language adapters.

Timing includes clearing the previous preview, unloading/reloading its buffer,
copying supplied lines, attachment and synchronous full parsing. It excludes disk
reads, attached-UI rendering, window layout and source edits. Parser libraries
are preloaded and highlight queries are requested before measurement. Normal GC
and Neovim's weak query memoization stay enabled; holding a query object does not
keep its weakly cached result-wrapper table alive. These module-path measurements
do not establish full UI latency or peak-memory equivalence.

## Results

Final warm unloaded-source switching totals, median of seven samples:

| Neovim | Lines per source | Switches | `c282a62` | Restored implementation |
| --- | ---: | ---: | ---: | ---: |
| 0.10.4 | 1000 | 30 | 5.230 ms | 5.519 ms |
| 0.10.4 | 10000 | 30 | 21.179 ms | 21.348 ms |
| 0.12.6 | 1000 | 30 | 6.544 ms | 7.019 ms |
| 0.12.6 | 10000 | 30 | 22.362 ms | 22.153 ms |

This removes the text-size-dependent cache-hit regression. The 1000-line cases
still have about 0.010-0.016 ms extra per switch for metadata checks and lifecycle
bookkeeping. The 10000-line totals are within approximately one percent of the
baseline in this run. These figures establish comparable costs for the tested
module paths, not universal performance equivalence.

Verification runs all 160 checks on 0.10.4 and 0.12.6 plus real keyboard/mouse
input. Each version has 155 passing checks and five existing failures: four in
`fzf_options_spec.lua` and one global-layout case in `fzf_render_spec.lua`. All five
failures reproduce with the pre-change Tree-sitter module. Loading checks and
real input checks pass. The 19 targeted Tree-sitter/cache/syntax checks also pass
on 0.11.0, 0.12.0 and nightly.

`make format-check` and Hint-level `make lint` use LuaLS 3.14, selected through
`LUA_LS_BIN`. Cache tests assert native buffer-parser identity, 48/12 eviction,
repeated same-size disk edits, no preview-text reads/string parsers on cache hits,
callback bounds and restoration after constructor errors.
