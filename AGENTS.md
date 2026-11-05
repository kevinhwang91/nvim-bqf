# Repository Guide

- Follow the repository's `.editorconfig` for formatting, including table layout,
  spacing, indentation and quotes.
- Write Lua conditionals across multiple lines. Put branch bodies and `end` on
  separate lines from `if ... then`, `elseif ... then` and `else`.
- Preserve exported module functions, including utility, adapter and driver-layer
  helpers. No internal callers does not establish that an interface is unused.
- Do not delete or rename these interfaces without explicit user authorization.
  API migrations must preserve their signatures, return values and side effects.
