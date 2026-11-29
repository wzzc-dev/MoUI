# Plan: Terminal domain split — retire `moui_tui`, migrate the terminal app, rename the TUI host

- **Status**: active
- **RFC**: none (`moui_terminal` already follows the domain-facade pattern; all touched modules are `lab`/`experimental`)
- **Goal**: `moui_terminal` is the only terminal-domain implementation — cell model, VT parser/emulator (`TerminalEmulator`), selection, and the behavioural tests; `examples/terminal/app` consumes `TerminalEmulator` instead of keeping a second parser/selection/scroll state; `moui_tui` is retired; `moui_terminal_host` is renamed `moui_tui_host` so the path reads `moui_terminal` → `moui_tui_renderer` → `moui_tui_host`.
- **Non-goals**: changing cell-model/ANSI projection semantics; touching `moui/core`, `moui/runtime`, `moui/render`; new terminal features (search, hyperlinks, sixel); renaming `moui_tui_renderer`; publishing a release in this slice.

## Acceptance

- [x] `moui_tui` is gone from `checks/release-modules.json`, `checks/portfolio-governance.json`, `moon.work`, and every `moon.mod`; its `pub using` façade could not re-export enum constructors (`@moui_tui.Indexed(1)` fails to compile), so no compatibility shim is kept.
- [x] `moon test moui_terminal moui_tui_renderer moui_tui_host examples/terminal/app --target native` green (115/115).
- [x] `examples/terminal/app` has no `VtParser`/`Selection` definitions; the PTY smoke and `tui_layers`/counter entries still build.
- [x] `moui_tui_host` is the only TTY host name and its `releaseStage` stays `addons`.
- [x] Nine pre-push validators green; `moon fmt --check` and `node scripts/generate-repo-docs.mjs --check` clean.

## Decision log

| Date | Decision |
|---|---|
| 2026-11-29 | `moui_terminal` owns cell model + parser + emulator + selection; no compatibility re-exports from a second module. |
| 2026-11-29 | The app migrates in the same slice; `app/vt_parser.mbt` and `app/selection.mbt` are deleted, not kept as wrappers. |
| 2026-11-29 | `moui_tui` is retired from the catalogs; published versions stay on mooncakes and the name is not reused. |
| 2026-11-29 | `moui_terminal_host` → `moui_tui_host` (same content, `addons` stage, alias `@tui_host`); `moui_tui_renderer` keeps its name. |
| 2026-11-29 | `ESC c` in the emulator bumps `screen_epoch` so RIS clears scroll offset and selection through the existing epoch-reset path. |

## Progress

| Date | Note |
|---|---|
| 2026-11-29 | All workstreams landed and verified on the working tree. Stays active until the change is committed and a PR opens; then move to `done/` and sync `docs/plans/README.md`. |
