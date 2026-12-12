# ADR 0081: TUI Output Stack Externalization

- **Date**: 2026-12-12
- **Status**: Accepted
- **Deciders**: Repo owner; agent-assisted implementation
- **Related**: ADR 0023, ADR 0080;
  [wzzc-dev/MoUI-TUI#1](https://github.com/wzzc-dev/MoUI-TUI/pull/1)

## Context

The experimental TUI output stack had accumulated an ANSI cell renderer, a
POSIX raw-mode host, acceptance apps, a real-PTY gate, capability metadata, and
release/workspace ownership inside MoUI. That work is useful and reusable, but
it is not a product renderer and it does not belong in the main repository's
release closure.

The boundary is not the whole terminal story. `moui_terminal` is a
renderer-independent domain used by the featured `examples/terminal` Skia
terminal emulator. Both must remain main-repository code and keep their own
tests. Only the MoUI-semantics-to-ANSI output stack moves.

The Sun externalization (ADR 0080) established the pattern: a public external
repository, a sibling checkout pinned to a MoUI SHA, external CI, and a
main-repository isolation guard that preserves only the public compatibility
shell. The TUI migration applies the same pattern with a smaller, explicitly
bounded scope.

## Decision

Create the public Apache-2.0 repository
[`wzzc-dev/MoUI-TUI`](https://github.com/wzzc-dev/MoUI-TUI) with default branch
`main` and move:

- `moui_tui_renderer/` and `moui_tui_host/`, keeping module names and versions
  `wzzc-dev/moui_tui_renderer@0.10.7` and `wzzc-dev/moui_tui_host@0.10.7`;
- `examples/tui_layers/`, the `examples/counter/terminal/` entrypoint, and the
  minimal `examples/counter/app/` fixture it needs;
- `moui_tests/tui_pty_smoke/`, a copied `tests/pty_host/` helper, and the
  compatibility contract test;
- `scripts/tui-pty-smoke.sh`, adapted to the external workspace and CI; and
- the TUI acceptance/PTY documentation and workflow.

Keep in MoUI:

- `moui_terminal/` as the main-repository terminal domain;
- `examples/terminal/`, including its main-owned `pty_host/` PTY helper; and
- the public compatibility surface:
  `RendererBackendKind::TerminalAnsiNative`, label
  `terminal-ansi-native`, family `Terminal`, short label `tui`, and the
  existing family mapping.

The external workspace depends on the sibling MoUI checkout for
`wzzc-dev/moui@0.10.7` and `wzzc-dev/moui_terminal@0.10.7`. It must not create
a second copy of the terminal domain. Its initial pinned MoUI SHA is
`0df75b6d909d1d42229fc25105f9446ec81bb979`; advancing the pin after the MoUI
removal PR merges is a deliberate follow-up.

`moui_tests/tui_spike/` is retired rather than moved. It depends on the full
Showcase app, which is intentionally not copied. Equivalent projection
coverage already exists in the moved `moui_tui_renderer` tests.

MoUI removes the moved paths from `moon.work`, `checks/release-modules.json`,
`checks/portfolio-governance.json`, `examples/catalog.json`,
`moui_tests/moon.mod`, `tools_product/moon.mod`, and check/profile references.
`scripts/validate-tui-isolation.mjs` fails closed if the output modules,
acceptance app, implementation imports, stale PTY paths, or release-catalog
registration return. The renderer capability validator no longer imports the
external renderer, and the main capability report links to the external
repository instead of duplicating its TUI column.

There is no `--renderer tui` CLI mapping to preserve, and none is invented.

## Ownership Boundary

| Surface | Owner |
|---|---|
| ANSI semantics projection, POSIX TTY loop, `tui-ansi` provider, acceptance apps, PTY smoke | `wzzc-dev/MoUI-TUI` |
| Terminal cell model, VT parser, scrollback, selection, `encode_key` | `wzzc-dev/moui_terminal` in MoUI |
| Skia terminal emulator and its own PTY helper | `examples/terminal` in MoUI |
| Public enum, labels, family mapping, API freeze | `moui/render` in MoUI |

The external repository owns its TUI capability catalog and release metadata
beyond this migration. MoUI keeps only the public compatibility shell needed by
callers and diagnostics.

## Release Boundary

This migration does not publish, tag, or create a release. The existing
`moui_tui_renderer` / `moui_tui_host@0.10.7` registry artifacts remain valid.
Future release ownership moves to `MoUI-TUI` only after the owner decides the
release line. The external README states the publish/tag rule without
contradicting an active package publication.

## Options Considered

### Option A: Keep the TUI stack in MoUI

- Pros: one checkout and no external pin/CI maintenance.
- Cons: keeps an experimental output stack and its acceptance/PTY ownership in
  the main workspace and release catalog, contrary to the established Sun
  externalization boundary.

### Option B: Externalize the output stack and retain the terminal domain

- Pros: MoUI keeps its reusable terminal domain and featured Skia emulator,
  while the experimental ANSI/host/acceptance surface has a clear owner; the
  public compatibility surface remains available.
- Cons: TUI work needs a sibling MoUI checkout at a pinned SHA, and the
  external repository must maintain its own CI and PTY evidence.

### Option C: Remove the TUI surface entirely

- Pros: smallest advertised surface.
- Cons: breaks the public enum/label surface and API freeze, and discards the
  reusable renderer/host work instead of giving it an explicit owner.

## Rationale

Option B preserves the useful TUI implementation while enforcing the ownership
boundary. It also keeps the renderer-independent terminal domain and the
featured Skia terminal emulator in MoUI, where they are maintained as part of
the product repository. The public compatibility shell is small and continues
to compile and test in the main repository.

## Consequences

- **Easier**: MoUI root workspace, release closure, and PR checks no longer
  compile or publish the experimental TUI output stack.
- **Harder**: external TUI contributors need a sibling `MoUI` checkout at the
  pinned SHA; the pin advances deliberately after the removal PR merges.
- **Compatibility**: `TerminalAnsiNative`, `terminal-ansi-native`, `tui`, the
  `Terminal` family, and `checks/api-freeze.json` remain unchanged.
- **Evidence**: real-PTY interaction evidence is external CI evidence from
  Linux and macOS runners. It is behavior evidence from a POSIX PTY, not
  physical-device L3 evidence, and it is not a pixel-fidelity claim.

## Evidence

- External migration PR:
  [wzzc-dev/MoUI-TUI#1](https://github.com/wzzc-dev/MoUI-TUI/pull/1), branch
  `migration/tui-output-stack`.
- External CI: Linux and macOS jobs in run `48994240159` are green at
  `de1dbb720d7b8e4e594e11ef2fd20537fcb2a3f6`; they run the sibling pin check,
  `moon fmt --check`, `moon check --target native`, renderer tests, host tests,
  the compatibility contract test, and the moved PTY smoke.
- Main PR:
  [wzzc-dev/MoUI#111](https://github.com/wzzc-dev/MoUI/pull/111), opened from
  `wzzc-dev/moui-tui-external` against `main`.
- Main CI at code head `b3e45c48052a039340cff03625725768ccc292a9`: all 26
  non-skipped required checks passed, including `MoUI CI` run `48994840289`
  (PR profile gate and static guards), `MoUI External Consumer` run
  `48994840304`, `MoUI Renderer Real Skia CI` run `48994840230`, `MoUI Skia
  Provider Fallback CI` run `48994840253`, and `MoUI Linux RISC-V64 Cross
  Build` run `48994840241`. The PR profile gate runs on macOS and covers the
  capability validator that cannot link its Metal stubs on Linux. This head
  precedes the evidence-only documentation update; final head checks are
  recorded on the PR.
- Main evidence: `moui_terminal` and `examples/terminal` build/test; moved TUI
  paths are absent from the workspace; `TerminalAnsiNative` labels compile;
  the isolation guard rejects a synthetic reintroduction; and the capability
  validator no longer imports the external renderer.

## References

- [MoUI-TUI](https://github.com/wzzc-dev/MoUI-TUI)
- [ADR 0080](0080-sun-renderer-externalization.md)
- `scripts/validate-tui-isolation.mjs`
- `checks/tui-compatibility.json` in `wzzc-dev/MoUI-TUI`
- `checks/api-freeze.json`
