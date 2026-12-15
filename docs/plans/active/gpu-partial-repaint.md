# Plan: GPU inter-frame partial repaint

- **Status**: active
- **Last reviewed**: 2026-12-13
- **Goal**: Present only damaged GPU regions per frame with per-renderer swapchain ownership, instead of full-surface redraws.
- **Prerequisite**: matching-host GPU surfaces (macOS Metal, Windows D3D12/Vulkan, Linux Wayland Vulkan) for L2 evidence; host-independent MoonBit slices land first.

## Contract

`SurfaceDamageCapability` was a contract enum without a presenter. Damage is structural: `DamageRegion`/`DamageIndex` reach the renderer as `DrawFrame.damage`, but no GPU route composes pixels outside it. PR #48 added Skia partial redraw and retained backing, yet `partial_present()` stayed false while the fresh drawable is a complete copy. `@render.PartialPresentCapability` is now `Unsupported(reason)` or `DamagedRects`, defaulting safely to `Unsupported` via `RendererSession::new(partial_present=...)`; `supports_partial_present()` / `partial_present_capability()` are the per-route query, while `surface_damage_capability()` keeps its redraw/retention meaning.

`resolve_frame(...)` allows `PresentDamagedRects` only with `DamagedRects`, an initialized surface at the current size, retained pixels, no scope fallback, and non-empty `Rects` damage; first frame, resize, incomplete/full/empty damage, missing retention, and scope fallback return `PresentFull(reason)`. A `DamagedRects` declaration is not evidence by itself: the matched host presenter must honor and prove it.

| Route | Damage / retained / redraw | Present | Blocker |
|---|---|---|---|
| Skia raster CPU / CPU fallback | `SubRect` / raster / yes | `DamagedRects` when the host opts in | Host presenter must consume packed damaged-rect frames |
| Skia GPU Metal backing | `SubRect` / offscreen / yes | `Unsupported` | Full backing blit; no drawable/swapchain damage |
| Skia GPU Vulkan/D3D/EGL, Sun Metal backend, WGPU, WebGPU/Canvas2D | `FullSurfaceOnly` / none / no | `Unsupported` | Full drawable/destination or full canvas |

The macOS CPU presenter and the Skia raster CPU route are the first matched pair:
the presenter opts in, the session negotiates `SubRect`, and the renderer presents
damage rectangles. Linux, Windows, mobile backends, and GPU routes retain the
full-frame fallback; macOS cost evidence is `未实测`, so this is not a perf claim.

## Progress

Damage resolves per target: retained CPU raster and Metal backing accept `SubRect` after the first full draw; fresh GPU drawables stay full. Resize, incomplete frames, flush/copy failure, backing invalidation, and push/pop scope fallback force full with a reason. Metal backing updates only the damage region, flushes, and copies fully; the Sun Metal backend and other fresh GPU routes stay full.

`SkiaDamageReport` records requested/effective damage, fallback reason, target, presented, and phase microseconds; `SkiaPartialRepaintReport` separates advertised damage, retention, backing, partial redraw, and partial present; `renderer.damage_fallback` reaches `RenderFrameResult.diagnostics`. Raster wiring advertises `SubRect` only when the host `PresentTarget` declares `supports_partial_present`; Metal keeps its GPU backing rule and all other routes stay `FullSurfaceOnly`.

`skia_renderer_partial_repaint_wbtest.mbt` covers move, delete, transparent background, HiDPI, scope fallback, resize/incomplete recovery, default raster, and Metal backing; CPU cases compare exact bytes to a full reference. Linux x86_64 CPU raster (2026-11-26, 120 frames, 20 warmup, one run): partial overlay draw/copy/present 0.770/0.333/0.00025 ms versus full-damage 19.284/0.642/0.00034 and full dashboard 20.030/0.730/0.00050; the final frame differed by 52 bytes (max channel delta 5 of 2,304,000), bounded by clip-edge antialiasing. Cached-layer hits fall back due to scope commands; this host reports `metal=false vulkan=false`, so no GPU phase timing is claimed.

## Slices

1. **Contract (landed 2026-12-13)**: fail-closed `PartialPresentCapability`, frame gates, all routes `Unsupported`; presenter evidence open.
2. **Skia raster (landed 2026-12-15)**: pass accumulated damage rects to the CPU presenter's invalidation path. `PresentTarget::present_partial` defines the packed-rect contract; Skia reads each rect with `Surface::read_pixels(bounds=...)`, presents the packed rows, and falls back to a full readback/present on refusal. macOS keeps one resident BGRA IOSurface for partial updates, seeds it from the last full frame, and marks it purgeable after idle/occlusion.
3. **SkiaGpuNative worker**: carry damage through the control handoff and apply it per platform worker, macOS Metal first.
4. **Evidence**: matching-host frame time and present-rect observation via the seven-gate manifests; extend `benchmarks/app_cached_layer` with a present-rect budget.

## Acceptance

- [x] `PartialPresentCapability` defaults to `Unsupported`, is explicit per route, and is independent of `SurfaceDamageCapability`.
- [x] Frame gates and every full-fallback reason have L1 coverage; no route claims partial present.
- [x] At least one presenter implements damaged-rect submission; macOS real-host cost evidence remains open.
- [ ] macOS Metal worker presents damage only; present-rect area < full surface for partial updates.
- [ ] Windows/Linux GPU routes honor the contract or report `unsupported`.
- [ ] Capability report and GPU promotion manifests carry matching-host evidence.

Validation: `moon test moui/render`, `moon test moui_skia_renderer`, `sh scripts/check.sh --profile pr-static --skip-submodule-init`, and `sh scripts/check.sh --profile platform`.
