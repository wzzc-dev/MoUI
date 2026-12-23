# 0083: Sun renderer opt-in and Skia retirement

- **Date**: 2026-12-18
- **Status**: Superseded by [ADR 0084](0084-renderer-repositories-compose-explicitly-no-skia-retirement.md). Historical record; the migration policy below is no longer active. Previously: Accepted — the migration policy is decided; Phase 0's RFC only reclassifies R1 (Native Skia mainline) and the Sun product class, is a pre-first-flip gate, and does not change this ADR's migration policy.
- **Deciders**: wzzc-dev (owner); agent-assisted (Codex)
- **Related**: ADR 0023, ADR 0026, ADR 0044, ADR 0065, ADR 0080; the
  parallel CLI renderer axis (no PR number pinned); the product requirements
  in [PRD: Sun renderer v1](../prd/sun-renderer-v1.md)

## Context

MoUI's native mainline is Skia (R1). Sun is an external experimental CPU
raster renderer in `moui-mbt/moui_sun` (ADR 0023, ADR 0080); MoUI keeps only
the public `RendererFamily::Sun` / `RendererBackendKind::SunRasterNative`
labels, the CLI module mapping, and the desktop `sun` target suffix. The owner
has now decided to make Sun the default native renderer through a bounded,
evidence-gated migration, keep Skia as an explicit opt-in fallback for two
release lines per platform, and then retire Skia platform by platform.

The current facts that bound the decision:

- Sun has one public provider, `sun-raster` (id `sun-raster`), which selects
  the CPU backend `sun_cpu` and, on macOS, the internal Metal backend
  `sun_metal` at bind time. Linux and Windows currently bind CPU only.
  Windows/Linux GPU backends (D3D12/Vulkan) are deferred and not implemented.
- Sun's current CI and product evidence cover macOS, Linux, and Windows. There
  is no Sun route yet for iOS, Android, or HarmonyOS.
- The shared 17-row draw-command capability table records Sun Text shaping
  and Emoji text as `partial`; the other 15 rows are `supported` for the Sun
  CPU raster lab. The 60-cell visual parity baseline is Linux and Windows
  evidence, not six-platform evidence.
- Linux `runtimeL3` is currently `failed` in
  [`checks/platforms/linux.json`](../../checks/platforms/linux.json) because
  the 2026-12-05 host had no GPU render node and no matching Wayland route.
  This ADR does not upgrade any platform status; it only records the plan that
  must be satisfied before a platform can flip.
- The parallel CLI renderer axis makes renderer selection explicit and
  defaults to Skia. This ADR consumes that contract; it does not duplicate or
  modify the CLI implementation.

The owner also fixed four boundaries for v1:

1. Text v1 accepts platform text bridges: CoreText (macOS/iOS), DirectWrite
   (Windows), fontconfig+HarfBuzz (Linux), the Android system text stack
   (`android.text`/Minikin) via JNI, and the OHOS/ArkUI text API via NAPI.
   Sun's existing bounded text stack remains the fallback when a bridge is
   unavailable; this ADR does not authorize a new third-party text engine.
2. GPU work uses only OS-provided APIs: Metal, D3D12, Vulkan, and EGL/GLES.
   Skia, wgpu, ANGLE, bgfx, and any other third-party graphics library remain
   excluded, extending ADR 0044's boundary.
3. HarmonyOS is in v1. It cannot be dropped from the six-platform target.
4. Sun's production closure is permanently Skia-free. MoUI-Sun consumes MoUI
   from Mooncakes at a published release pin and never commits MoUI source.
   Its root `moon.work` never lists `moui_skia*` members; a git submodule is
   the last resort for a source pin, recording the commit, not the code.

## Decision

### 1. Renderer selection contract

The effective renderer is chosen by the first source that supplies a value:

```text
CLI --renderer  >  MOUI_RENDERER  >  manifest.renderer  >  default skia
```

`manifest.renderer` is the optional `renderer` field in the app's
`moui.project.json`. The v1 axis accepts `skia` and `sun`. If the CLI retains
the existing `auto` spelling for compatibility, it resolves to the platform
default, which is Skia during the opt-in window; it is not a fourth source.
The effective renderer and the source of that choice (CLI, environment,
manifest, or default) must be reported by `moui run` / diagnostics so a user
never has to infer why a route was chosen.

No ambient heuristic (GPU availability, host type, or a previous frame) may
override an explicit selection.

### 2. Explicit Sun must fail closed

If `sun` is selected explicitly and the Sun provider or its target backend is
missing, the build or launch fails before a frame is presented with an
actionable diagnostic that names the selection source, the missing module,
and the supported alternatives. It must never silently fall back to Skia.

- Missing dependency at selection/build time: fail with the Sun module and
  target in the message. Do not build a Skia binary under a `sun` request.
- Runtime failure inside an already-bound Sun session: Sun may recover to its
  own CPU backend (`FallbackToCpu`) and report that recovery. That is a
  same-renderer recovery, not a renderer-selection fallback, and it must never
  switch to Skia.
- Skia is selected only by an explicit `skia` value, by the default when no
  source names a renderer, or by a platform route whose declared default is
  still Skia.

### 3. Two-release-line opt-in window

A release cycle is one synchronized minor release line under ADR 0065; patch
releases inside a line do not start or extend a cycle. Dates are deliberately
not fixed here.

**Window A — Sun opt-in (two consecutive release lines).** The Sun selection
surface is enabled on every target platform as its route lands, but Skia
remains the default and remains fully supported. The window starts on the
first release line after Phase 0 (the CLI axis, the registry/closure flow, and
the Phase 0 RFC, whose scope is only R1 and the Sun product class) is on
`main`; that RFC does not change this ADR's migration policy.

Window A closes only when all six platforms satisfy the gates in section 4 for
two consecutive lines. A platform that is not ready keeps Skia as its default
and extends its own clock line by line; the global window never forces an
unready platform to flip.

### 4. Platform retirement order

After Window A, the default flips in this order:

1. macOS
2. iOS
3. Windows
4. Android
5. HarmonyOS
6. Linux

The order front-loads the strongest existing Sun evidence and the narrowest
blast radius, and keeps Skia available longest on the widest desktop surface.
Android and HarmonyOS are separate gates; HarmonyOS is not optional.

Each platform has its own **Window B — Skia opt-in (two consecutive release
lines)**. The flip PR makes Sun the platform default and keeps Skia built,
published, and explicitly selectable on that platform. Skia is removed from
that platform's default composition root, capability gate, and release
artifact only after two clean lines with no rollback.

Window A and Window B are separate clocks. Window B is a per-platform
two-release-line Skia opt-in window — the owner's requested two-cycle
rollback window — not one global clock: the earliest a platform can remove
Skia is after Window A plus its own Window B, and the last platform retires
later. Window A proves Sun before any default changes. If a shorter total is
wanted, Window B is the calibration knob; the gates do not shrink.

Per-platform exit conditions:

| Stage | Default after flip | Exit condition for this stage | If the condition fails |
|---|---|---|---|
| macOS | Sun (`sun_metal`, `sun_cpu` recovery) | All six gates below on a matching Mac; Metal presentation has no readback; CoreText text evidence | Keep Skia default; extend Window A for macOS |
| iOS | Sun (`sun_metal`; `sun_cpu` recovery only) | All six gates on a matching simulator/device; Metal presentation has zero readback; CoreText text evidence; surface detach/recreate and resize evidence | Keep Skia default; extend Window A for iOS |
| Windows | Sun CPU | All six gates on a matching Windows host; DirectWrite; host CPU present; no D3D12 claim unless that backend lands | Keep Skia default; extend Window A for Windows |
| Android | Sun CPU | All six gates on a matching emulator/device; host CPU present; embedded-runtime lifecycle evidence; the `android.text`/Minikin bridge via JNI | Keep Skia default; extend Window A for Android |
| HarmonyOS | Sun CPU | All six gates on a matching device; host CPU present; embedded-runtime lifecycle evidence; the OHOS/ArkUI text API via NAPI | Keep Skia default; extend Window A for HarmonyOS |
| Linux | Sun CPU | All six gates on a matching desktop; fontconfig+HarfBuzz; Linux `runtimeL3` passes; no Vulkan claim unless that backend lands | Keep Skia default; Linux stays last |

The six gates are:

1. **17×6 capability matrix.** Every one of the 17 draw-command rows is
   `supported` on all six platforms, with matching-platform evidence. A
   `partial`, `gap`, or `host-forwarded` cell fails the gate; evidence copied
   from another host does not count.
2. **Visual parity.** The 60-cell control-state matrix (6 controls × 5 states
   × 2 schemes) meets average pixel error ≤3% and worst cell ≤10% under the
   existing perceptual metric. The Showcase first screen passes human
   inspection for text, clipping, and jaggies.
3. **GPU without readback.** Where the platform's v1 route is GPU, the
   presentation path presents to a native drawable or swapchain and performs
   zero readbacks. A CPU pixel handoff on a declared GPU route fails the gate.
   CPU-only platform routes satisfy this gate by not claiming GPU.
4. **Performance.** `frameMs` p95 is ≤1.1× Skia's p95 on the same host and
   committed benchmark scenarios, with interleaved runs; a hidden `presentMs`
   regression is reported separately and blocks the flip. A platform with no
   committed budget does not get a pass by default.
5. **72-hour soak.** A 72-hour continuous run of the product route shows no
   crash, no unbounded memory growth, no device loss, no dropped presents, and
   end-of-run p95 within the performance gate.
6. **Skia-free artifact and closure.** A Sun-selected build for the platform
   and Sun's production closure contain no Skia symbols, libraries, or module
   imports. After the platform flip, that Sun build is the default artifact.
   The checks include the Sun release-closure validator, a scan of the root
   `moon.work` and every production `moon.mod`/`moon.pkg`, and platform
   artifact inspection (`otool -L`/`nm`, `dumpbin /dependents`,
   `ldd`/`readelf -d`, or the platform-equivalent). The optional non-default
   Skia benchmark/reference package is outside the production closure and must
   not be linked into a product artifact.

### 5. Skia-free closure and registry flow

The Sun repository's production closure is permanently Skia-free. This is not
phase-scoped and is not relaxed after MoUI retires Skia.

The release flow is:

1. MoUI publishes the synchronized release to Mooncakes first.
2. MoUI-Sun upgrades its Mooncakes dependency pin to that published release;
   it does not vendor or commit MoUI source.
3. The root `moon.work` never names `moui_skia` or `moui_skia_renderer`.
4. The Sun release-closure validator scans the workspace and production
   modules; the platform artifact scan confirms no Skia symbols or libraries.
5. Only then may the Sun line publish.

A source pin is the last resort only when the published artifact cannot express
a required change. Then MoUI-Sun uses a git submodule, records the pinned MoUI
commit, and keeps the checkout read-only; no MoUI code is committed to the
MoUI-Sun repository. The closure validator still applies.

The registry pin keeps Sun's renderer, examples, and benchmark routes
reproducible without a sibling checkout. A submodule checkout may contain Skia
source, but the production workspace must not compile or link it. The optional
benchmark may keep a non-default Skia reference outside the workspace, never in
default CI or a product closure.

### 6. Text and GPU boundaries

- Text v1 accepts platform bridges: CoreText, DirectWrite, fontconfig+HarfBuzz,
  Android's `android.text`/Minikin via JNI, and OHOS/ArkUI via NAPI. Sun's
  existing bounded text stack is the fallback when a bridge is unavailable.
  The gates judge measured output; no new third-party text engine is authorized.
- GPU v1 and later work uses only system Metal, D3D12, Vulkan, or EGL/GLES.
  No Skia, wgpu, ANGLE, bgfx, or other third-party graphics library may enter
  a Sun production closure or artifact. The system Vulkan loader/driver and
  EGL/GLES libraries are inside the boundary.
- Sun keeps one public provider identity, `sun-raster`. GPU backends are
  internal implementation choices behind that provider and are selected once
  at bind time, never per frame.
- Web, WeChat, TUI, 3D/XR, and Linux RISC-V64 are outside this decision. The
  RISC-V64 variant is not one of the six product platforms; it may remain an
  experimental Skia lab route after the product retirement and is not evidence
  for a product closure.

## Options Considered

### Option A: Keep the status quo (Sun experimental, Skia mainline)

- Pros: no migration risk; existing platform status and release catalog stay
  unchanged.
- Cons: does not serve the owner's Skia-retirement decision, leaves the
  Skia-free closure as a lab-only property, and keeps paying for a second
  renderer without a product path.

### Option B: Two-line opt-in, then per-platform flips with a Skia opt-in window (chosen)

- Pros: every platform is evidence-gated; Skia remains a working rollback for
  two lines after each flip; the platform order keeps the weakest evidence
  last; the Sun closure stays honest and Skia-free throughout.
- Cons: the migration spans several release lines; mobile work (especially
  Android/HarmonyOS text and iOS surface evidence) is on the critical path;
  two overlapping windows need careful release-note bookkeeping.

### Option C: Flip every platform to Sun immediately

- Pros: shortest path to the stated end state.
- Cons: Sun has no mobile route, Text shaping/Emoji text are partial, Linux
  `runtimeL3` is failed, and there is no rollback window. This would convert
  an evidence-gated migration into an unverified default change.

### Option D: Retire Skia now and keep Sun as the only native renderer

- Pros: smallest renderer surface and the fastest way to prove the Skia-free
  closure.
- Cons: no fallback for any platform, no time to close mobile/text/perf gaps,
  and it conflicts with the owner's explicit two-cycle opt-in instruction.

## Rationale

The chosen option converts a high-risk renderer swap into a sequence of
platform-sized, reversible steps. Each platform earns its default with
matching-host capability, visual, performance, soak, and closure evidence;
Skia remains a supported opt-in for two release lines after the flip, so a
regression can be rolled back without re-adding a module. The order puts macOS
first because it has the only current Sun GPU backend and the strongest
desktop evidence, and Linux last because its product route is the widest and
its current L3 evidence is failed. The Mooncakes pin keeps Sun's production
closure reproducible and Skia-free without a vendored MoUI source tree; a
submodule is the recorded last resort.

## Consequences

- **Easier**: the default renderer becomes an evidence decision rather than a
  standing claim; Skia-free distribution becomes testable in the Sun lab;
  users get one explicit selection contract with no silent fallback.
- **Harder**: MoUI and MoUI-Sun must coordinate a release tag per line; mobile
  Sun routes, text bridges, and (later) Windows/Linux GPU backends are real
  work; platform status docs must be updated only when evidence lands.
- **Follow-up work**:
  - Phase 0's RFC only reclassifies R1 and the Sun product class and updates
    the invariant table; it does not change this ADR's migration policy.
  - The parallel CLI renderer axis supplies the selection plumbing; this ADR
    only fixes the contract and precedence.
  - MoUI-Sun updates its registry-only dependency note with the release flow,
    records any submodule pin, and keeps its release-closure validator green.
  - iOS (`sun_metal` only), Android, and HarmonyOS Sun routes are added and
    evidenced; the named Android and HarmonyOS text bridges land before gates.
  - Windows D3D12 and Linux Vulkan remain deferred; the gates do not assume
    they land in v1.
  - Release notes and `docs/platform-readiness-declaration.md` change only
    after the matching evidence exists. No status is upgraded by this ADR.
  - Consumers of `moui_skia*` get a two-line migration window per platform
    before removal; an explicit `skia` request after removal fails closed with
    a migration pointer.

## Agent Notes

- **Session context**: owner-directed P0 decision documentation for the Sun
  opt-in and Skia-retirement program, written alongside a parallel CLI
  renderer-axis implementation.
- **Agent model**: Codex.
- **Key prompt or instruction**: record Sun as an optional renderer with Skia
  as the default, keep Skia as an opt-in for two release lines, retire it
  platform by platform, accept platform text bridges, keep GPU to system
  graphics APIs, include HarmonyOS in v1, and keep Sun's production closure
  permanently Skia-free through a Mooncakes release pin and no vendored source.
- **Validation**: decisions are grounded in the current ADR set, the external
  MoUI-Sun compatibility/closure docs, the 17-row renderer capability report,
  and the current platform readiness evidence. Documentation checks are run
  in the PR; no code, CLI, or platform status changes are made here.

## References

- [ADR 0023: Sun CPU raster is an experimental renderer](0023-sun-experimental-renderer.md)
- [ADR 0026: Release module dependency closures](0026-release-module-dependency-closures.md)
- [ADR 0044: A GPU route with no external graphics library is authorized](0044-no-third-party-graphics-library-gpu-route.md)
- [ADR 0065: The 0.4.x release line is synchronized](0065-zero-four-release-line.md)
- [ADR 0080: Sun renderer externalization](0080-sun-renderer-externalization.md)
- [PRD: Sun renderer v1](../prd/sun-renderer-v1.md)
- [Renderer capability report](../renderer-capability-report.md)
- [Platform readiness declaration](../platform-readiness-declaration.md)
- [MoUI-Sun compatibility boundary](https://github.com/moui-mbt/moui_sun/blob/main/docs/compatibility.md)
