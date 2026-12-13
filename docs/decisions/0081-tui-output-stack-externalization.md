# ADR 0081: TUI Output Stack Externalization

- **Date**: 2026-12-12
- **Status**: Accepted
- **Deciders**: Repo owner; agent-assisted implementation
- **Related**: ADR 0023, ADR 0080; [moui-mbt/moui_tui#1](https://github.com/moui-mbt/moui_tui/pull/1)

## Context

The experimental TUI output stack (ANSI cell renderer, POSIX raw-mode host, acceptance apps, real-PTY gate, capability metadata, and release ownership) is useful but is not a product renderer and does not belong in MoUI's release closure. `moui_terminal` is a renderer-independent domain used by the featured `examples/terminal` Skia emulator, so both stay in MoUI with their tests. Only the MoUI-semantics-to-ANSI output stack moves, following the Sun externalization pattern (ADR 0080).

## Decision

Create public Apache-2.0 `moui-mbt/moui_tui` and move `moui_tui_renderer/`, `moui_tui_host/` (module names/versions `0.10.7`), `examples/tui_layers/`, the `examples/counter/terminal/` entrypoint plus its minimal `examples/counter/app/` fixture, `moui_tests/tui_pty_smoke/`, a copied `tests/pty_host/` helper, the compatibility contract test, `scripts/tui-pty-smoke.sh`, and the TUI acceptance/PTY docs and workflow.

MoUI keeps `moui_terminal/`, `examples/terminal/` with its own PTY helper, and the public compatibility shell: `RendererBackendKind::TerminalAnsiNative`, label `terminal-ansi-native`, family `Terminal`, short label `tui`, and the family mapping. The external workspace uses the sibling MoUI checkout for `wzzc-dev/moui@0.10.7` and `wzzc-dev/moui_terminal@0.10.7`, with no second copy of the terminal domain; its initial pin is `0df75b6d909d1d42229fc25105f9446ec81bb979`. `moui_tests/tui_spike/` is retired rather than moved because it depends on the full Showcase app; equivalent projection coverage exists in the moved renderer tests.

MoUI removes moved paths from `moon.work`, `checks/release-modules.json`, `checks/portfolio-governance.json`, `examples/catalog.json`, `moui_tests/moon.mod`, `tools_product/moon.mod`, and check/profile references. `scripts/validate-tui-isolation.mjs` fails closed if the output modules, acceptance app, implementation imports, stale PTY paths, or release-catalog registration return. The capability validator no longer imports the external renderer and the report links to MoUI-TUI instead of duplicating its column. There is no `--renderer tui` CLI mapping, and none is invented.

## Ownership boundary

| Surface | Owner |
|---|---|
| ANSI projection, POSIX TTY loop, `tui-ansi`, acceptance apps, PTY smoke | `moui-mbt/moui_tui` |
| Terminal cell model, VT parser, scrollback, selection, `encode_key` | `moui_terminal` in MoUI |
| Skia terminal emulator and PTY helper | `examples/terminal` in MoUI |
| Public enum, labels, family mapping, API freeze | `moui/render` in MoUI |

## Release and evidence

This migration does not publish, tag, or create a release; existing `moui_tui_renderer` / `moui_tui_host@0.10.7` registry artifacts remain valid. Future release ownership moves to MoUI-TUI after the owner decides the release line.

External PR [MoUI-TUI#1](https://github.com/moui-mbt/moui_tui/pull/1) branch `migration/tui-output-stack` passed Linux and macOS CI run `48994240159` at `de1dbb720d7b8e4e594e11ef2fd20537fcb2a3f6`: sibling pin, `moon fmt --check`, native check, renderer/host tests, compatibility contract, and moved PTY smoke. Main PR [MoUI#111](https://github.com/wzzc-dev/MoUI/pull/111) at code head `b3e45c48052a039340cff03625725768ccc292a9` passed all 26 non-skipped checks, including MoUI CI `48994840289`, External Consumer `48994840304`, Renderer Real Skia `48994840230`, Skia Provider Fallback `48994840253`, and Linux RISC-V64 `48994840241`. Real-PTY evidence is external CI behavior evidence, not physical L3 or pixel-fidelity evidence.

## Options and consequences

Keeping the stack in MoUI preserves one checkout but leaves an experimental output stack and acceptance/PTY ownership in the main release closure. Externalizing preserves the useful work with a clear owner but requires a sibling pinned checkout and external CI. Removing it entirely would break the public enum/label surface and discard reusable work. **Chosen:** externalize the output stack and retain the terminal domain; MoUI's root workspace/release closure no longer compile or publish the experimental stack, while `TerminalAnsiNative`, `terminal-ansi-native`, `tui`, the `Terminal` family, and `checks/api-freeze.json` stay unchanged.

## References

- [MoUI-TUI](https://github.com/moui-mbt/moui_tui)
- [ADR 0080](0080-sun-renderer-externalization.md)
- `scripts/validate-tui-isolation.mjs`
- `checks/tui-compatibility.json` in `moui-mbt/moui_tui`
