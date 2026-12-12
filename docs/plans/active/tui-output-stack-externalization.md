# Plan: TUI Output Stack Externalization

- **Status**: active · `repo/architecture`, `external/mo-ui-tui`
- **Last reviewed**: 2026-12-12
- **Goal**: Move the experimental TUI output stack to `wzzc-dev/MoUI-TUI`
  while keeping `moui_terminal`, `examples/terminal`, and the public
  `TerminalAnsiNative` compatibility surface in MoUI.
- **Non-goals**: publishing, tagging, or creating a release; moving the
  renderer-independent terminal domain; moving the Skia terminal emulator;
  changing `checks/api-freeze.json`; inventing a `--renderer tui` CLI mapping.

## Acceptance

- [x] External public repository, bounded workspace, sibling pin check,
  compatibility contract, Linux/macOS CI, and migration branch exist.
- [x] MoUI removes the TUI output modules, acceptance apps, PTY tests/script,
  and release/workspace/catalog registrations.
- [x] `scripts/validate-tui-isolation.mjs` and its focused tests pass, including
  a synthetic reintroduction case.
- [x] External CI is green on Linux and macOS and the migration PR is ready
  (`MoUI-TUI` run `48994240159`).
- [x] MoUI removal PR required checks are green at code head
  `b3e45c48052a039340cff03625725768ccc292a9`, and the PR is mergeable and
  ready for owner review.
- [ ] A deliberate follow-up advances the external sibling pin after the MoUI
  removal PR merges.

## Decision log

| Date | Decision |
|---|---|
| 2026-12-12 | Use a plain copy rather than `git filter-repo` because the external workspace restructures paths; record that in the external PR. |
| 2026-12-12 | Retire `tui_spike` instead of copying Showcase; projection coverage already exists in renderer tests. |
| 2026-12-12 | Keep `moui_terminal` and `examples/terminal` in MoUI; external tests use a copied small PTY helper. |

## Progress

| Date | Note |
|---|---|
| 2026-12-12 | External migration branch and PR opened; local checks passed. |
| 2026-12-12 | Main removal work and R9 isolation guard landed locally; evidence run pending. |
| 2026-12-12 | Main code head `b3e45c48` passed all required PR checks after merging `origin/main`; the concurrent p5 ADR was renumbered to 0082 so the required TUI ADR remains 0081. |
