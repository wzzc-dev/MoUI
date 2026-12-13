# Plan: TUI Output Stack Externalization

- **Status**: active · `repo/architecture`, `external/mo-ui-tui`
- **Last reviewed**: 2026-12-12
- **Goal**: Move the experimental TUI output stack to
  `moui-mbt/moui_tui` while keeping `moui_terminal`, `examples/terminal`,
  and `TerminalAnsiNative` compatibility in MoUI.
- **Non-goals**: publish/tag/release, move terminal/Skia code, change the API
  freeze, or invent `--renderer tui`.

## Status

The external public repository, bounded workspace, sibling pin check,
compatibility contract, Linux/macOS CI, and migration branch exist. MoUI
removed the TUI output modules, acceptance apps, PTY tests/script, and
release/workspace/catalog registrations; `validate-tui-isolation.mjs` and its
synthetic reintroduction tests pass. External CI `48994240159` is green;
MoUI removal code head `b3e45c48` passed all required checks and is ready for
owner review. A follow-up deliberately advances the external pin after merge.

## Decisions

Use a plain copy rather than `git filter-repo` because the external workspace
restructures paths. Retire `tui_spike` instead of copying Showcase; projection
coverage already exists in renderer tests. Keep `moui_terminal` and
`examples/terminal` in MoUI; external tests use a copied small PTY helper. The
concurrent p5 ADR was renumbered to 0082 so this required ADR remains 0081.
