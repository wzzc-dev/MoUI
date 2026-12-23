# Project Invariants

This file collects every structural constraint in MoUI in a single,
scannable table. When you write or review a change, check the relevant rows.
If you must break an invariant, open an RFC first (see `GOVERNANCE.md`).

Agent map: `AGENTS.md`. Doc catalog: `docs/INDEX.md`. Package sketch:
`docs/architecture-map.md`. Taste rules: `docs/golden-principles.md`.
Mechanization batch1 (done): `docs/plans/done/harness-mechanize-invariants-batch1.md`.

## Package Ownership

| # | Constraint | Detection | Exemption |
|---|-----------|-----------|-----------|
| P1 | App logic goes in `examples/<name>/app`; platform entrypoints are thin wiring, discovered from `checks/platform-matrix.json`, contain at most two production `.mbt` files, with Native `main.mbt` at most 50 lines and Web/WeChat at most 40 lines. The repository allows up to 38 UI composition roots. Because Moon exports only `#export_name` definitions owned by a foreign-library package, Web/WeChat may use the second file solely for validator-closed ABI callbacks that delegate directly to their backend; Web roots with platform views may additionally expose the fixed `web_dispatch_platform_view_event` callback. | `validate-harness-invariants.mjs` + `validate-platform-matrix.mjs` (pr) | root `app.mbt` demos without `app/` package (e.g. agent_counter) |
| P2 | New built-in controls go in `moui/views` as concrete `@core.ViewNode` implementations constructed with `@core.View::from_node`; do not add core enum variants | `validate-harness-invariants.mjs` (pr) | devtools-only controls |
| P3 | Cross-runtime protocols + value types go in `moui/core`. Core carries no control vocabulary (ADR 0017); control theme tokens (`ButtonTheme`, `ControlStateTokens`, …) live in `moui/views` as `ControlThemeSet`. | `validate-core-theme-no-control-surface.mjs` (pr) | allowlist entry in that script plus an ADR superseding 0017 |
| P4 | Runtime lifecycle, element/layout/render tree execution, neutral semantics, UI computation, and damage go in `moui/runtime`. Runtime production imports only `moui/core`; host event/render orchestration lives in `moui/apphost` (ADR 0059). Runtime must not import AccessKit or name AppKit, UIAutomation, AT-SPI, or another platform accessibility API. | `validate-runtime-state-render-ownership.mjs` + `validate-api-surface.mjs` (pr) | none |
| P5 | App-facing capabilities live in `moui/services`; neutral backend protocols/DTOs live in root `moui/backend`; lifecycle, frame, image-task, input, service, and embedded-session state live in their matching `moui/backend/common/*` owner. Backend image state owns cancellable I/O tasks only, not renderer resource status, cache, residency, or repaint revision. Root common is stateless shared conversion/workflow code, and platform behavior stays in concrete backends. Root backend must not import common, runtime, render, or apphost. `backend/common` imports `apphost` (which re-exports the runtime values it needs) and must not import `runtime` directly. | `validate-host-import-baseline.mjs` + `validate-api-surface.mjs` + `validate-backend-common-boundary.mjs` + ownership validator | none |
| P6 | Renderer protocols/DTOs live in root `moui/render`; `RendererProvider` and `RendererSession` are its only creation/live lifecycle contracts. Provider selection, fallback, workers, and shared drawing algorithms live in `moui/render/common`; concrete implementations, image decode/resources, retained-cache admission/residency/eviction, surface-route policy, and native bindings live in `moui_*_renderer` modules. Root render must not name a platform/graphics-API surface type, and backends must not import a concrete renderer. | `validate-api-surface.mjs` + `validate-backend-renderer-boundary.mjs` + `validate-renderer-provider-open-extension.mjs` + ownership validator | none |
| P10 | Neutral close/focus/resize/scale/redraw/surface lifecycle and logical-coordinate conversion go through `moui/backend/common`; native pointer/keyboard/IME/drag decode stays platform-local | `validate-backend-common-boundary.mjs` (pr) | WeChat `direct-canvas-callback`, validated without a `WindowEvent` import |
| P7 | Native Skia binding ownership + FFI borrow rules go in `moui_skia` | code review | none |
| P8 | App packages import `wzzc-dev/moui` + domain facades (`geometry`/`graphics`/`animation`/`text`/`state`) + `views` + `services` only | `validate-api-surface.mjs` | `for "test"` / `for "wbtest"` imports |
| P9 | App production dependencies must not include `moui/runtime`, `moui/backend/*`, `moui/render/*`, platform objects, renderer providers, or `moui_theme/*` (unless a design-system preview). Showcase diagnostics belong in its module-root integration package. | `validate-api-surface.mjs` + `validate-maintenance-baseline.mjs` | none |
| P13 | Business `Model` values are plain data. `init`/`update`/`view`/`subscriptions`/`commands` are the only app state and effect entrypoints; services, timers, routes, shortcuts, system menus, and context menus re-enter through typed `Msg`. Apps may not use framework mutable state holders, component lifecycle contexts, arbitrary setters, or low-level view-state slots. Element-owned hover/pressed/drag/caret/selection/IME and uncontrolled scroll state use runtime-owned typed slots; controlled values emit typed messages. | `validate-runtime-state-render-ownership.mjs` (pr) + reducer tests | low-level custom controls in their owning package; reusable `examples/*/widgets` sources may consume the typed text-control context but not persistent-state holders |
| P15 | Frame submissions carry a surface-generation/sequence token. Backend frame owners accept completion only for the current token; backend image owners only schedule/cancel I/O for opaque renderer requests. Runtime/backend must not mirror renderer cache residency, image resource revision, or resource status. | backend/render ownership validator + focused tests | none |
| P16 | Retained layers carry their complete declaration and payload every frame. Renderer sessions uniquely decide hit, update, and eviction; `DrawCachedLayer`, host command-cache fallback, and runtime cache admission/residency mirrors are forbidden. | backend/render ownership validator + renderer contract tests | none |
| P17 | Every stored field of a `ViewNode` struct is referenced by that node's `declaration()`/`identity()` body (paired per package, so generated `declarations.generated.mbt` impls count) or carries a `// declaration-exempt: <reason>` marker on its struct line; waivers live in `checks/viewnode-declaration-coverage.json` and are ratchet-checked (stale waivers fail). In `moui/views` the `declaration()` bodies themselves are generated from `checks/viewnode-declarations.json` (ADR 0034 Option B); a field missing from the manifest therefore fails this gate. A stored field absent from every declaration key can silently miss layout/paint/semantics cache invalidation (ADR 0034). | `validate-viewnode-declaration-coverage.mjs` (pr) | `declaration-exempt` marker or baselined waiver |
| P11 | Renderer provider/session budgets shrink-or-stay: growth in `RendererProvider` / `RendererSession` provider-ID or capability surface requires an RFC allowlist entry (ADR 0027) | `validate-renderer-provider-open-extension.mjs` + `validate-renderer-provider-manifests.mjs` | RFC allowlist entry |
| P14 | `wzzc-dev/moui` must not import concrete renderer modules, renderer bindings, WGPU/Cosmic/Swash/image stacks, or integration-test dependencies. Each `moui_*_renderer` module depends inward on `wzzc-dev/moui` and may not import another renderer module. Test harnesses, fixtures, and cross-renderer tests live under the unpublished `moui_tests/` module rather than a public release module. | `validate-release-module-closures.mjs` (pr/daily) | RFC-required |

## Platform and Renderer Status

Under ADR 0084, the rows below state current 0.11.x release constraints, not retirement or default-flip deadlines: Skia remains supported/default, Sun stays external opt-in, and native WGPU stays external diagnostic. Any reclassification still follows each row's exemption/RFC path.

| # | Constraint | Detection | Exemption |
|---|-----------|-----------|-----------|
| R1 | Native Skia is the mainline; native WGPU is an external diagnostic in `moui-mbt/moui_wgpu`, not a local module or release-catalog entry | code review + `validate-release-module-closures.mjs` | RFC-required to reclassify |
| R7 | Sun CPU raster (`moui_sun` + `moui_sun_renderer`) is an external experimental lab renderer in `moui-mbt/moui_sun`: no local implementation, product commitment, default composition-root membership, or `auto` selection; new Sun capabilities are exceptions requiring an external-lab ADR note (ADR 0023, ADR 0080) | `scripts/validate-sun-isolation.mjs` (pr) + code review | ADR 0023, ADR 0080 |
| R8 | The direct host-GPU route is owned by the Sun repository as an internal `sun_metal` backend behind the one public `sun-raster` provider; it is not a MoUI module, composition-root provider, or `auto` selection. MoUI's default composition roots register Skia only. | `scripts/validate-renderer-provider-manifests.mjs` + external Sun CI | ADR 0044, ADR 0045 |
| R9 | The TUI output stack (`moui_tui_renderer`, `moui_tui_host`, TUI acceptance apps, and its PTY gate) is external in `moui-mbt/moui_tui`: the main workspace, modules/examples, and release catalog must not reintroduce those implementations or imports. `moui_terminal`, `examples/terminal`, and the public `TerminalAnsiNative` / `terminal-ansi-native` / `tui` compatibility surface stay in MoUI. | `scripts/validate-tui-isolation.mjs` (pr) + external `MoUI-TUI` CI | ADR 0081 |
| R2 | `SkiaGpuNative` is the product `auto` default on all native Skia platforms when a host GPU surface is available; `SkiaRasterNative` remains the explicit mode and sticky recovery fallback | `validate-renderer-provider-manifests.mjs` | none |
| R3 | Desktop entrypoints honor `--renderer auto\|skia-gpu\|skia-raster` (or `MOUI_SKIA_RENDERER`). Embedded-runtime entrypoints use `*_window_hosted`, import `wzzc-dev/window/<platform>`, construct `*EmbeddedRuntimeBackend`, and call `EventLoop.run_app`; the platform event loop is the only lifecycle, surface, and input path. | `validate-harness-invariants.mjs` (provider + window-hosted entrypoint + prepare support) | none |
| R4 | `moon.work` must not list `./window/modules/window` or `./window/modules/windowing` by default; use `sh scripts/window-dev-mode.sh on/off` | `validate-window-dependency.mjs` (daily CI) | none |
| R5 | `moon.work` must not list `./openseek`; `examples/mo_workbench` uses registry pin | `validate-maintenance-baseline.mjs` | none |
| R6 | Do not claim mobile runtime support as `passed` without matching-device evidence (pixels changed, input received, detach, IME, clipboard, accessibility, async image) recorded in `checks/platforms/*.json`. | code review + platform-status schema validation | fallback APK builds are packaging evidence only |

## Embedded-Runtime Platform Specific

| # | Constraint | Detection | Exemption |
|---|-----------|-----------|-----------|
| M1 | Android: `window/android` owns Activity/JNI/CMake/Gradle template lifecycle and `HostCmd`; `backend/android` owns the typed adapter, neutral `ANativeWindow` surface/presenter, and host contracts; concrete renderer binding stays in `render/*` and the application entrypoint. | boundary validator + code review | none |
| M2 | Android frames paced by `Choreographer`; input/resize must request redraw, not present synchronously | code review | none |
| M3 | iOS: `window/ios` owns UIKit lifecycle and template glue; `backend/ios` owns the typed adapter, neutral UIKit/Metal surface presenter, and contracts; concrete renderer binding stays in `render/*` and the application entrypoint. | boundary validator + code review | none |
| M4 | iOS frames are paced by the platform event loop; keep `UILaunchScreen` and `UIApplicationSupportsMultipleScenes=false` in template Info.plists. | code review | none |
| M5 | HarmonyOS: `window/harmonyos` owns the ArkTS Stage Ability/XComponent/NAPI template at API 20; XComponent is the only pointer/surface/resize/detach source and ArkTS owns `displaySync`. | code review | none |
| M6 | `wzzc-dev/window/internal/embedded_dispatch` is stateless physical callback dispatch only. Android/iOS/HarmonyOS logical phase, surface generation, primary-window, detach, and exit state live in `backend/common/lifecycle::EmbeddedLifecycle`; `backend/common/embedded` composes that owner with shared frame/image/input/services state and must not implement a second lifecycle or frame loop. | `validate-window-lifecycle-boundary.mjs` (window-package half runs where the optional `window` submodule is checked out) + host-sim tests + code review | none |
| M6a | Root `backend` uniquely owns neutral `HostService*` contracts; shared bridge lifetime lives in `backend/common/services`, with concrete desktop, embedded, and native service implementations below it. Native image-byte sourcing lives under `backend/common/image/native`. | API surface + backend common boundary validators | none |
| M7 | Platform status uses `passed` (complete evidence), `partial` (useful but incomplete), or `failed` (no usable evidence). | platform-status schema validation | none |
| M8 | Mobile acceptance evidence requires clipboard write/read completion, two distinct surface sizes, accessibility tree/focus/action, async loading/ready logs | code review | none |
| M9 | `moui_cli` is the sole entry point for mobile build / run / verify; it stages and builds the matching `wzzc-dev/window` template. | code review | none |

## API and Code Discipline

| # | Constraint | Detection | Exemption |
|---|-----------|-----------|-----------|
| A1 | Verify API existence in the exact imported package before use (`moon ide doc <pkg>.<fn>`) | `moon check` | none |
| A2 | Update `moon.pkg` imports when introducing a new `@pkg` prefix | `moon check` | none |
| A3 | Study all target platforms before cross-platform fixes (macOS/Linux patterns ≠ Windows patterns) | code review | none |
| A4 | Prefer existing helpers over inventing new conventions (e.g. `skia_test_temp_dir()`) | code review | none |
| A5 | Use `moon ide doc/outline/peek-def/find-references` for API discovery | — | none |
| A6 | After publishing a new `window` version, update the pinned version in all three consumers (`moui/`, `moui_skia/`, and `moui_webview/`) and run `moon update` | `validate-window-dependency.mjs` (shared pin + Fix/A6 anchors) | none |

## Button Styling Pipeline

When changing button colors or styles, update `docs/button-styling-guide.md` in the same change. The pipeline is:

```
ColorPalette/from_seed → ButtonTheme/ControlStateTokens/StateLayerTokens →
minimal_control_theme_set/minimal_state_layer → ButtonVariant::style/to_token →
ButtonStyle::filled/tonal/outline/ghost/control_state → button/button_control paint
```

Files involved: `moui/core/theme.mbt` (neutral palette/spacing/typography only — no `components` field per ADR 0017), `moui/views/style/control_theme_tokens.mbt`, `moui/views/style/control_theme_set.mbt` (incl. `views_ambient_control_theme` resolver), `moui/views/style/style_api.mbt` (ButtonVariant::style), `moui/views/views.mbt` (@style re-export facade), `moui/views/style/control_style.mbt`, `moui/views/style/control_primitives.mbt`, `moui/views/button/button.mbt` (button/button_control).
Prefer app-level overrides over framework edits.

## Pre-push Validation

| Command | When |
|---------|------|
| `node scripts/validate-maintenance-baseline.mjs` | every commit |
| `node scripts/validate-api-surface.mjs` | every commit |
| `node scripts/validate-guidance-consistency.mjs` | every commit |
| `node scripts/validate-core-theme-no-control-surface.mjs` | every commit |
| `node scripts/validate-host-import-baseline.mjs` | every commit |
| `node scripts/validate-renderer-provider-open-extension.mjs` | renderer changes |
| `node scripts/validate-backend-renderer-boundary.mjs` | backend, renderer, or composition-root changes |
| `node scripts/validate-backend-common-boundary.mjs` | platform/backend changes |
| `node scripts/validate-release-module-closures.mjs` | module layout, dependency, release, or renderer changes |
| `moon check <package>` | during editing |
| `moon test <package> --target native` | during editing |
| `sh scripts/check.sh --profile daily` | before pushing core/view/render/backend changes |
| `sh scripts/check.sh --profile platform` | platform behavior changes |
| `sh scripts/check.sh --profile theme` | `moui_theme` or `design_systems` changes |
