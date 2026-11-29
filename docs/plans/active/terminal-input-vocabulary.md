# Plan: Terminal Input Vocabulary Relocation

- **Status**: active
- **Goal**: make `moui_terminal` the published owner of `encode_key`, so the
  decoder's documented 1:1 key vocabulary points at a real public module instead
  of an example-only file.
- **Non-goals**: no `pty_host`/selection/keyboard move; no decoder-table rewrite.

## Acceptance
- [x] `moui_terminal/input.mbt` owns the encoder and imports `wzzc-dev/moui/core`.
- [x] `examples/terminal/addon` drops the file; the composition root calls `@terminal.encode_key`.
- [x] `moui_tui_host/decode.mbt` points at the new home; a cross-module round-trip test locks the vocabulary.
- [x] fmt, `moon info`, domain/app/host tests and release/API/guidance/doc guards green.

## Progress
| Date | Note |
|------|------|
| 2026-11-29 | Moved encoder + tests; round-trip test lives in `moui_tests/tui_pty_smoke`. |
