# Architecture Map

One-page map for agents and humans. Deep narrative: `docs/architecture.md`.
Constraints: `docs/invariants.md`. App imports: `docs/moui-app-package-boundary.md`.

## Runtime pipeline

```text
ViewDeclaration -> ElementTree
                       |-> LayoutTree -> RenderTree -> DrawCommand -> renderer
                       |-> SemanticsTree -> committed snapshot / Agent / accessibility
                       `-> PlatformTree -> platform-view host
```

## Package layers (dependency direction)

```text
examples/<app>/app          # platform-neutral product logic, strict TEA
        │
        ▼
wzzc-dev/moui + geometry/graphics/animation/text/state + views + services
        │
        ▼
moui/core                      # contracts & value types only
                               # (no control vocab, no runtime, no renderer)
        │
        ├──────────────────────┬────────────────────────┐
        ▼                      ▼                        ▼
moui/runtime             moui/backend              moui/render
trees, effects,          neutral event/window/     surface/frame/image/provider
semantics                input/service protocols   protocols and DTOs
        │                      │                        │
        └──────────┬───────────┴────────────┬───────────┘
                   ▼                        │
             moui/apphost                   │
       AppBuilder / run_app /               │
       HostRuntimeDriver / RedrawScheduler  │
                   │                        │
                   ▼                        ▼
          moui/backend/common        moui/render/common
          moui/backend/common                  provider selection, fallback,
          stateless host workflows                GPU worker,
                   │                            shared drawing algorithms
       ┌───────────┼───────────┬───────────┐           │
       ▼           ▼           ▼           ▼           │
   lifecycle     frame       image       input          │
       │           │           │           │           │
       └───────────┼───────────┴─────┬─────┘           │
                   ▼                 ▼                 │
               services          embedded             │
             /    │    \       session assembly        │
       desktop embedded native                          │
                   │                                   │
                   ▼                                   │
          backend/<platform>                           │
          native decode, presenter, I/O                 │
                   │ supplies opaque HostSurface         │
                   └──────────────────┬─────────────────┘
                                      ▼
                         ordered provider binding
                                      │
        │
        ├───────────────┬───────────────┐
        ▼               ▼
moui_skia_renderer  moui_web_renderer
        │               │
        ▼               ├─ root: WebGPU host
   moui_skia            └─ canvas2d: fallback
```

Native WGPU diagnostics live out of tree in [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu) and add no workspace edge. It is an external diagnostic, not a current product route; ADR 0084 permits it only as a possible future independent provider, not a supported product claim.

`moui_terminal` remains the renderer-independent terminal domain consumed by
`examples/terminal` and the external TUI stack; it is not a renderer branch.

The former direct-GPU route (ADR 0045) moved to
[`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun) as the internal
`sun_metal` backend behind the one public `sun-raster` provider. It is no longer
a MoUI module or composition-root provider and adds no edge to this workspace.

The experimental Sun CPU raster implementation is external opt-in in
[`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun), adding no workspace
edge; MoUI retains only the public compatibility surface. ADR 0084 keeps Skia
supported/default and treats Sun qualification as evidence-gated maturity, not a
flip or retirement clock.

Composition: an executable entrypoint builds an `AppBuilder` with
`@apphost.run_app`, supplies ordered `RendererProvider` values with
`.render`/`.render_all`, supplies a platform `PlatformEntry` with `.backend`,
and calls `.run`. The backend creates an opaque `HostSurface` after its
window exists; providers bind in registration order and the first
`Bound(RendererSession)` wins. No
backend imports or constructs a concrete renderer. Renderer selection is
**provider negotiation** (`@render_common.resolve_renderer`), never a central switch.
ADR 0084 fixes explicit precedence with current default Skia and fail-closed providers.
`RendererBackendKind` is diagnostic metadata only (ADR 0019, invariant P6).
The terminal output stack is external (ADR 0081): `moui_tui_renderer`,
`moui_tui_host`, its acceptance apps, and the real-PTY evidence live in
[`moui-mbt/moui_tui`](https://github.com/moui-mbt/moui_tui). MoUI keeps only the
public enum/label compatibility surface; `moui_terminal` and
`examples/terminal` stay here.

**Non-windowed output paths** is the category name for hosts that run a MoUI
program on a surface that is neither a window nor a pixel device. The terminal
member (`moui_tui_host` + `moui_tui_renderer`, whose output is an ANSI byte
stream through a composition-root sink) is maintained externally in
`moui-mbt/moui_tui`; the in-repo member is the agent path (`moui_agent`, an
apphost `HostRuntimeDriver` pump with no present target at all). They share the
shape — drive the runtime through `HostRuntimeDriver`,
declare the output composition explicitly, and stay outside the canonical
platform matrix, which describes windowed hosts. A future headless snapshot
or semantic-dump renderer belongs to this category, not to the platform
matrix: classifying it here is what keeps the 14-route governance contract
intact (the Linux RISC-V64 and ADR 0021 precedents vary or extend routes, this
category is orthogonal to them). The category changes nothing else: renderer
selection stays provider negotiation, and release-closure rules are unchanged.
Extension cost (2026-08-03 audit): `moui/core` has ~210 enum variants of
which ~2 are platform-related (~1%); adding a renderer costs one
`RendererBackendKind` diagnostic variant plus a provider package — no core
or host contract changes. Root render exposes only opaque native surface and
display handles; renderer-local policies such as Skia's
`NativeGpuPlatform`/`SkiaSurfaceRoute` interpret them. Renderer preference
(`NativeRendererMode`) stays a renderer-local closed enum by design.

**Cross-layer edges (imports, beyond the tree above):**

- `moui/apphost` → `moui/runtime`, root `moui/backend`, and `moui/render`; it owns `AppBuilder`/`run_app`, `HostRuntimeDriver`, `RedrawScheduler`, and the host event adapters
- `moui/backend/common` → root `backend`, `core`, `services`, `apphost`, neutral `render`, and `render/common`; it does not import `moui/runtime` directly (apphost re-exports the runtime values it needs)
- `moui/render/common` → root `render` + `core`; root `render` never imports common
- `backend/<platform>` → root/common backend layers, apphost, services, neutral render layers, and its matching `wzzc-dev/window` package; never a concrete renderer

**Domain facades (ADR 0003 / 0014):** `geometry`/`graphics`/`animation`/`text`/`state` re-export curated `@core` types only; `core` never imports them.

**Allowed direction:** app and views depend inward on facades/core; platform
backends normalize lifecycle facts through `backend/common` into
host contracts and expose neutral surfaces; application entrypoints compose
renderer providers with platform entries;
renderers consume `DrawCommand` only.

**Forbidden (high frequency):**

| From | Must not depend on |
|---|---|
| `examples/*/app` | `moui/runtime`, `moui/backend/*`, `moui/render/*`, concrete backends, providers |
| `moui/core` | `views`, runtime, backends, renderers |
| `moui/backend` (root) | `moui/runtime`, `moui/render`, `moui/apphost`, or `moui/backend/common` |
| `moui/backend` | `moui/backend/common` (no reverse dependency, Phase F gate) |
| `moui/render` | `moui/backend` (renderers consume `DrawCommand` only) |
| view constructors | renderer fallback decisions, platform hosts |
| platform backends | mutating element/render trees directly |
| platform backends | duplicating lifecycle transforms (must go through `backend/common`) |
| platform backends | concrete renderer packages, renderer FFI/native libraries, decode logic, or provider construction |

## Ownership cheat sheet

| Area | Owner path |
|---|---|
| Public controls / themes helpers | `moui/views` |
| App-facing files/clipboard/URL/settings/menu tasks, timer/route sources, and `RemoteImageService` completion/cancellation | `moui/services` |
| Cross-runtime protocols | `moui/core` |
| AppRuntime / trees / effects / semantics | `moui/runtime` |
| AppBuilder / run_app / HostRuntimeDriver / RedrawScheduler / host event adapters | `moui/apphost` |
| HostWallClock | `moui/runtime` |
| Backend protocols and DTOs (Event/HostCmd/HostServiceBridge/WindowRequests/platform channel) | `moui/backend` |
| Stateless cross-owner window-host workflows and DTO conversion | `moui/backend/common` |
| Registry, request queue, runtime slots, platform ID map, phase/generation, exactly-once close | `moui/backend/common/lifecycle` |
| Per-window renderer session, redraw, resize, present completion, IME frame hook | `moui/backend/common/frame` |
| Image loading, repaint revision, completion, callback detach, cancellation | `moui/backend/common/image` |
| Input conversion and pointer/text/IME session state | `moui/backend/common/input` |
| Service facade, async completion, and bridge lifetime | `moui/backend/common/services` |
| Desktop/embedded/native service implementations (including the native remote-image loader) | `moui/backend/common/services/{desktop,embedded,native}` |
| Native filesystem image-byte source | `moui/backend/common/image/native` |
| Shared mobile session assembly (transport, renderer attach, IME, semantics, platform views) | `moui/backend/common/embedded` |
| Physical Android/iOS/HarmonyOS callback dispatch | `wzzc-dev/window/internal/embedded_dispatch` |
| Native host backends (native decode + capability decl + neutral presenter/surface kit) | `moui/backend/{macos,windows,linux}` |
| Embedded runtime backends | `moui/backend/{android,ios,harmonyos}` |
| Web host backend | `moui/backend/web` |
| Opaque HostSurface/NativeSurface + RendererProvider/RendererSession/image protocols | `moui/render` |
| Provider selection, fallback, workers, image lifecycle, shared drawing algorithms | `moui/render/common` |
| Renderer implementations, providers, and platform policies | Current Skia/Web modules live in `moui_skia_renderer` and `moui_web_renderer` (`moui_web_renderer/canvas2d` for Canvas2D); external Sun opt-in (including internal `sun_metal`), current diagnostic WGPU, and TUI live in `moui-mbt/moui_sun`, `moui-mbt/moui_wgpu`, and `moui-mbt/moui_tui`; ADR 0084 keeps provider composition explicit |
| Renderer-neutral native text providers and their shared payload protocol | `moui_text_providers` (`coretext`, `directwrite`, `fontconfig`, `cosmic_text`, `text_protocol`) |
| Renderer-independent terminal domain (cell buffer, VT/ANSI parser, damage, selection, CJK double width) | `moui_terminal` |
| TTY raw mode, SGR mouse modes, input decode, cell→logical geometry, explicit `tui-ansi` composition | external `moui-mbt/moui_tui` (`moui_tui_host`, experimental) |
| Application/platform composition | `examples/*/<platform>/main.mbt` through `@apphost.run_app` |
| Skia FFI / native capability | `moui_skia` |
| CPU raster stack (experimental, external) | `moui-mbt/moui_sun` (`moui_sun`) |
| Embedded-runtime templates, native payload adapters, and nominal event loops/windows | `wzzc-dev/window/{android,ios,harmonyos}` |
| Rich text domain (engine) | `moui_richtext` |
| Markdown chrome addon (find/replace, outline, format palette, document info, HTML export) | `moui_markdown` (not an app default dep) |
| Design-system addons | `moui_theme` (not an app default dep) |
| Repo validators | `tools/moui/*` via `scripts/*.mjs` shells |

## Product classification (short)

| Track | Status |
|---|---|
| Native Skia | **Current supported mainline/default** — ADR 0084 schedules no retirement |
| Native WGPU | **External experimental diagnostic, not a current product route** — [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu) owns `wzzc-dev/moui_wgpu_renderer` and `wzzc-dev/moui_3d_wgpu_renderer`; runnable/testable, no product commitment, not in this workspace or release catalog; possible future independent provider only (ADR 0084) |
| Sun CPU raster (`moui_sun_renderer` + `moui_sun`, external MoUI-Sun lab) | **External opt-in / experimental** (ADR 0023, ADR 0080, ADR 0084) — no current product claim or default membership, capability freeze by default; six-platform qualification is evidence-gated, not a flip or retirement clock |
| TUI output stack (`moui_tui_renderer` + `moui_tui_host`, external `moui-mbt/moui_tui`) | **External experimental lab** (ADR 0081) — no pixel claim; `moui_terminal` and `examples/terminal` stay in MoUI; interaction proof lives in the external PTY gate, not a host-window route |
| Web `wasm-gc` + browser WebGPU imports | Main web path, with Canvas2D provider fallback |
| Embedded runtime backend routes | Android/iOS/HarmonyOS are `committed` on recorded matching-target R6 evidence (ADR 0066 / ADR 0067 / ADR 0046); iOS records device rotation as an evidence limitation, not an R6 gap |
| Product `auto` renderer | Prefer `SkiaGpuNative` when host GPU surface exists; `SkiaRasterNative` explicit/recovery |

## Workspace note

- Active members: `moon.work` (see generated `docs/repository-facts.md`).
- Do not list `./openseek` in `moon.work` by default.
- Local `./window/modules/window*` members: enable local source only when
  intentionally editing `window` (`sh scripts/window-dev-mode.sh on`).
  Outside that window, keep `./window` out of `moon.work`.

## Release module closures

`wzzc-dev/moui` publishes only the neutral framework, runtime, platform
backends, renderer protocols, and shared renderer algorithms. Concrete
renderers are independent `wzzc-dev/moui_*_renderer` modules; ADR 0084 keeps
current Skia modules in-tree and external Sun/WGPU providers explicit; dedicated
integration tests and renderer smokes live in unpublished
`moui_tests/`. Composition-root modules declare both the base module
and their selected renderer module.

`checks/release-modules.json` is the release directory/stage catalog. The
required `node scripts/validate-release-module-closures.mjs` gate checks module
names, dependency direction, workspace pins, base closure exclusions, and the
unpublished `moui_tests/` boundary. Release stage order is base and bindings,
then renderers, addons/agent, and finally agent MCP and CLI. Stage order
does not require equal module versions after the 0.2 migration release.

## Where to go next

| Need | Doc |
|---|---|
| Full package narrative | `docs/architecture.md` |
| Invariants table | `docs/invariants.md` |
| Validation commands | `docs/testing.md` |
| Embedded-runtime route | `docs/window-hosted-moui.md` |
| Doc catalog | `docs/INDEX.md` |
