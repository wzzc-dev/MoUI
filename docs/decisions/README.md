# Architecture Decision Records (ADR)

This directory stores formal decision records for MoUI development,
especially those made during AI-agent-assisted sessions.

## Naming Convention

```
NNNN-title-in-kebab-case.md
```

- `NNNN` is a zero-padded sequential number (start from `0001`).
- Title should be concise and descriptive.
- Example: `0001-view-generic-parameter-default.md`

## When to Create an ADR

- Choosing between two or more architectural approaches.
- Changing a public API contract or package boundary.
- Introducing a new dependency or external protocol.
- Changing renderer, backend, or runtime pipeline behavior.
- Decisions that affect how agents should work in this repo.

## Template

Copy `TEMPLATE.md` and fill in all sections. Keep it concise.

## Index

ADRs are grouped by theme; each original decision keeps its number as an
in-file section anchor (e.g. `## 0017: Theme layering ...` inside
`0017-theme-and-host-contract.md`).

| # | Title | Date | Status |
|---|-------|------|--------|
| 0017–0018 | [Theme and host contract](0017-theme-and-host-contract.md) | 2026-07-28 | Accepted |
| 0015–0016 | [Core protocols](0015-core-protocols.md) | 2026-07-26 | Accepted |
| 0011–0021 | [Platform class and convergence](0011-platform-class-and-convergence.md) | 2026-07-16 (amended 2026-08-02) | Accepted |
| 0008–0013 | [Tools and examples](0008-tools-and-examples.md) | 2026-07-13 | Accepted |
| 0007–0022 | [Renderer and Skia](0007-renderer-and-skia.md) | 2026-07-12 (amended 2026-08-02) | Accepted |
| 0005–0006 | [Mobile host and GPU](0005-mobile-host-and-gpu.md) | 2026-07-11 | Accepted |
| 0003–0014 | [Core package and API](0003-core-package-and-api.md) | 2026-07-04 | Accepted |
| 0001–0002 | [Editor and rich text](0001-editor-and-richtext.md) | 2026-06-28 | Accepted |
| 0023 | [Sun CPU raster is an experimental renderer](0023-sun-experimental-renderer.md) | 2026-08-02 (amended 2026-12-11: externalized) | Accepted |
| 0024 | [Unified MoUI window-host lifecycle owner](0024-unified-window-host-lifecycle.md) | 2026-08-05 | Accepted |
| 0025 | [Backend and render package convergence](0025-backend-render-package-convergence.md) | 2026-08-05 | Accepted |
| 0026 | [Release module dependency closures](0026-release-module-dependency-closures.md) | 2026-08-07 (amended 2026-12-11: Sun externalized) | Accepted |
| 0027 | [Backend ownership and renderer lifecycle convergence](0027-backend-renderer-lifecycle-convergence.md) | 2026-08-07 | Accepted |
| 0028 | [Runtime neutrality, state ownership, and render resources](0028-runtime-state-render-ownership-convergence.md) | 2026-08-07 | Accepted |
| 0032 | [Linux promoted to committed product class](0032-linux-committed-product-class.md) | 2026-08-30 | Accepted |
| 0031 | [Windows promoted to committed product class](0031-windows-committed-product-class.md) | 2026-08-29 | Accepted |
| 0030 | Overlay presentation host and neutral modal transport | 2026-08-25 | Accepted |
| 0033 | [Overlay placement pass, portal, and layer stack](0033-overlay-placement-and-portal.md) | 2026-09-03 | Accepted |
| 0034 | [ViewNode declaration-key coverage gate](0034-viewnode-declaration-coverage-gate.md) | 2026-09-04 | Accepted |
| 0035 | [Tight-fit child frames and place-time re-measure](0035-tight-fit-child-remeasure.md) | 2026-09-04 | Accepted |
| 0036 | [Ambient theme resolution at paint time](0036-ambient-theme-resolution.md) | 2026-09-29 | Accepted |
| 0039 | [Studio shell completion line and budget ratchet](0039-studio-shell-completion-line.md) | 2026-10-12 | Accepted |
| 0040 | [Studio shell completion stages (amends 0039)](0040-studio-shell-completion-stages.md) | 2026-10-12 | Accepted |
| 0041 | [Studio shell Msg structural floor (amends 0040 A-tier metrics)](0041-studio-shell-variant-structural-floor.md) | 2026-10-13 | Accepted |
| 0042 | [Studio editor-first workbench (workbench package and narrow extension points)](0042-studio-editor-first-workbench.md) | 2026-10-24 | Accepted |
| 0043 | [Metal-direct renderer is not adopted](0043-metal-direct-renderer-not-adopted.md) | 2026-10-26 | Superseded by 0044 |
| 0044 | [A GPU route with no external graphics library is authorized (Apple-first, experimental)](0044-no-third-party-graphics-library-gpu-route.md) | 2026-10-27 | Accepted — L0 executed and parked at its kill gate; owner directed L0.5 + L1 on 2026-10-27 |
| 0045 | [`moui_metal_renderer` is declared an experimental renderer at its L1 evidence frame](0045-direct-host-gpu-renderer-experimental.md) | 2026-10-27 | Superseded — moved to Sun as internal `sun_metal` |
| 0046 | [HarmonyOS product class raised to `committed`](0046-harmonyos-committed-with-gaps.md) | 2026-10-30 | Accepted |
| 0047 | [The 0.3.0 base release retires the lowering/mailbox and button-only helper surfaces](0047-zero-three-renderer-views-api-retirements.md) | 2026-11-04 | Accepted |
| 0048 | [Render cache key excludes the animation clock](0048-render-cache-key-contract.md) | 2026-11-05 | Accepted |
| 0049 | [View construction memoization uses explicit content keys](0049-explicit-view-memo.md) | 2026-11-05 | Accepted |
| 0050 | [Damage classification precedes partial-surface presentation](0050-damage-classification-and-surface-capability.md) | 2026-11-05 | Accepted |
| 0051 | [Scroll layout stays content-local behind a child transform](0051-content-coordinate-scroll-and-child-transforms.md) | 2026-11-05 | Accepted |
| 0052 | [Feature scope identity namespaces lifecycle keys](0052-feature-scope-lifecycle-identity.md) | 2026-11-05 | Accepted |
| 0053 | [Component state remains Feature-first](0053-feature-first-component-state-boundary.md) | 2026-11-05 | Accepted |
| 0054 | [Pointer gesture arbitration stays in transient runtime state](0054-pointer-gesture-arena.md) | 2026-11-05 | Accepted |
| 0055 | [The 0.3.x release line is synchronized](0055-synchronized-release-line.md) | 2026-11-05 | Superseded by 0065 |
| 0056 | [Devtools trace is caller-owned, sampled, and bounded](0056-bounded-read-only-devtools-trace.md) | 2026-11-05 | Accepted |
| 0057 | [Multi-entry view construction uses explicit builder and content keys](0057-explicit-builder-cache.md) | 2026-11-05 | Accepted |
| 0058 | [`View::map` keeps the recursive typed adapter](0058-recursive-view-map-boundary.md) | 2026-11-05 | Accepted |
| 0059 | [Host orchestration moves to `moui/apphost`](0059-apphost-orchestration-seam.md) | 2026-11-06 | Accepted |
| 0064 | [First-class AppShell is deferred beyond 0.4.0](0064-appshell-deferred.md) | 2026-11-06 | Accepted |
| 0065 | [The 0.4.x release line is synchronized](0065-zero-four-release-line.md) | 2026-11-06 | Accepted |
| 0066 | [Android product class raised to `committed`](0066-android-committed-with-gaps.md) | 2026-11-08 | Accepted |
| 0067 | [iOS product class raised to `committed`](0067-ios-committed-with-gaps.md) | 2026-11-08 | Accepted |
| 0068 | [Dev restart keeps framework-owned transient state, not in-process reload](0068-dev-transient-handoff.md) | 2026-11-10 | Accepted |
| 0069 | [macOS frames follow the display refresh, and paint-time editors own their live scroll](0069-macos-frame-pacing-and-transient-scroll.md) | 2026-11-12 | Accepted |
| 0070 | [Control popups are presentation surfaces, not layout children](0070-control-popups-are-presentation-surfaces.md) | 2026-11-12 | Accepted |
| 0071 | [Desktop visual preset and layout metrics](0071-desktop-visual-preset.md) | 2026-11-12 | Accepted |
| 0072 | [Native dev hot reload: bridge host + app plugin dylib](0072-native-dev-hot-reload.md) | 2026-11-22 | Accepted |
| 0073 | [Linux native dev hot reload: same bridge host, PIC plugin image](0073-linux-native-dev-hot-reload.md) | 2026-11-24 | Accepted |
| 0074 | [Native dev hot reload Phase 2A: any workspace app, full frame/event fidelity, live time](0074-native-dev-hot-reload-phase2a.md) | 2026-11-25 | Accepted |
| 0075 | [Windows native dev hot reload: MSVC plugin DLL over the same bridge host](0075-dev-hot-reload-windows.md) | 2026-11-25 | Accepted |
| 0076 | [Dev hot reload carries platform-owned state across the bridge](0076-dev-hot-reload-platform-state.md) | 2026-11-25 | Accepted |
| 0077 | [Dev hot reload resets source-keyed host renderer caches on swap](0077-dev-hot-reload-renderer-cache-reset.md) | 2026-11-25 | Accepted |
| 0078 | [Web dev hot reload keeps the page and hands state across a refresh](0078-web-dev-state-preserving-hot-reload.md) | 2026-11-25 | Accepted |
| 0079 | [Pre-1.0 public API freeze for tier entry packages](0079-pre-1.0-api-freeze.md) | 2026-12-04 | Accepted |
| 0080 | [Sun renderer externalization](0080-sun-renderer-externalization.md) | 2026-12-11 | Accepted |
| 0081 | [TUI output stack externalization](0081-tui-output-stack-externalization.md) | 2026-12-12 | Accepted |
| 0082 | [p5 creative coding moves to mo_creative](0082-p5-creative-coding-moved-to-mo-creative.md) | 2026-12-12 | Accepted |
| 0083 | [Sun renderer opt-in and Skia retirement](0083-sun-renderer-opt-in-and-skia-retirement.md) | 2026-12-18 | Superseded by 0084 |
| 0084 | [Renderer repositories compose explicitly; Skia is not retired](0084-renderer-repositories-compose-explicitly-no-skia-retirement.md) | 2026-12-23 | Accepted |
| 0085 | [Timeline frames damage only the elements that consume the clock](0085-element-granular-animation-damage.md) | 2026-12-25 | Accepted |
| 0086 | [Clock consumers can bind an animation to an element by key](0086-animation-element-bindings.md) | 2026-12-25 | Accepted |
| 0087 | [Structural vs sample revisions for retained layers](0087-structural-vs-sample-revisions.md) | 2026-12-25 | Accepted |
| 0088 | [Transform samples and nested-boundary sample propagation](0088-transform-samples-and-nested-boundary-propagation.md) | 2026-12-25 | Accepted |

<!-- Add new entries here: -->
<!-- | 0001 | [View generic parameter](0001-view-generic-parameter-default.md) | 2026-06-25 | Accepted | -->
