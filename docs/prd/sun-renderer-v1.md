# PRD: Sun Renderer v1

- **Status**: v1 scope accepted for planning; owner calibration items remain
- **Version**: v1, release-line relative (no calendar date is promised)
- **Date**: 2026-12-18
- **Owner**: wzzc-dev
- **Related**: [ADR 0083](../decisions/0083-sun-renderer-opt-in-and-skia-retirement.md),
  [ADR 0023](../decisions/0023-sun-experimental-renderer.md),
  [ADR 0044](../decisions/0044-no-third-party-graphics-library-gpu-route.md),
  [ADR 0080](../decisions/0080-sun-renderer-externalization.md)

## 1. Summary

Sun v1 turns the external Sun raster lab into MoUI's default native renderer
through a bounded migration. Skia stays the default during a two-release-line
opt-in window, remains an explicit opt-in for two release lines after each
platform flips, and is then removed from that platform. Sun's production
closure is permanently Skia-free.

The product promise is deliberately narrow: the same 17 draw-command
capabilities on six native platforms, with measured visual, performance,
stability, and closure evidence. It is not a promise of pixel-exact parity,
new renderer identities, or GPU on every platform.

## 2. Problem

MoUI currently has two native renderer families with different ownership
stories:

- Skia is the mainline product renderer and carries the default composition
  roots. It also brings a third-party graphics library into the product
  closure.
- Sun is a pure-MoonBit CPU raster stack with a direct-Metal internal backend
  on macOS. It is external and experimental, has no mobile route yet, and its
  text shaping/emoji rows are partial.

The owner wants Sun to become the default native renderer, retire Skia, and
keep the Sun production closure independent of Skia. A direct switch would be
unverifiable on mobile and would remove the only fallback before Sun has
matching-host evidence. The product therefore needs an explicit opt-in
contract, a two-release-line migration window, per-platform evidence gates,
and a rollback path.

## 3. Goals

- Make renderer selection explicit and predictable:
  `--renderer` > `MOUI_RENDERER` > `manifest.renderer` > default `skia`.
- Let users opt into Sun on every target platform without silent fallback.
- Keep Skia as the default and a working opt-in during the migration.
- Flip the default per platform only after matching-host evidence.
- Retire Skia from each platform after two clean release lines.
- Keep Sun's production closure permanently Skia-free through a pinned
  `vendor/MoUI` snapshot.
- Include HarmonyOS in v1.
- Accept platform text bridges and system-only GPU APIs.

## 4. Non-goals

- Web, WeChat Mini Program, TUI, 3D/XR, and Linux RISC-V64 support. These
  routes keep their existing renderer ownership; RISC-V64 remains an
  experimental Skia lab variant and is not one of the six product platforms.
- Pixel-exact Skia parity. Only the measured perceptual threshold is gated.
- New public renderer identities. Sun keeps one `sun-raster` provider; GPU
  backends remain internal.
- Windows D3D12 or Linux Vulkan in v1. Both are authorized future backends
  but are deferred and must not be assumed by a platform gate.
- A new third-party graphics library or text engine. The only authorized GPU
  APIs are system Metal, D3D12, Vulkan, and EGL/GLES; the named text bridges
  are CoreText, DirectWrite, fontconfig+HarfBuzz, Android's
  `android.text`/Minikin via JNI, and the OHOS/ArkUI text API via NAPI.
- Public API or package-boundary changes beyond the renderer selection
  surface and the Sun vendor flow.
- Calendar-date promises or platform-status upgrades without evidence.

## 5. Target Platforms

Six native platforms are in v1. Each platform has its own gate; Android and
HarmonyOS are separate decisions even though they share the embedded-runtime
shape.

| Platform | Host route | v1 Sun route (target) | Text path | Current Sun baseline |
|---|---|---|---|---|
| macOS | Native desktop | `sun_metal` with `sun_cpu` recovery | CoreText | CPU and Metal implemented; visual parity measured |
| iOS | Window-hosted | `sun_metal` required for v1; `sun_cpu` recovery only | CoreText | No Sun route yet; internal Metal backend must be ported |
| Windows | Native desktop | `sun_cpu` | DirectWrite | CPU implemented; 60-cell parity measured |
| Android | Window-hosted | `sun_cpu` through the host CPU presenter | `android.text`/Minikin via JNI; Sun text stack as fallback | No Sun route yet |
| HarmonyOS | Window-hosted | `sun_cpu` through the host CPU presenter | OHOS/ArkUI text API via NAPI; Sun text stack as fallback | No Sun route yet; v1 cannot drop it |
| Linux | Native desktop | `sun_cpu` | fontconfig+HarfBuzz | CPU implemented; `runtimeL3` currently failed |

The v1 route column is a target, not a claim that the route exists today. The
iOS v1 route is fixed to `sun_metal`; each platform flip PR must implement
its declared route and attach matching evidence. A platform that cannot meet
all six gates stays on Skia and extends its opt-in clock.

## 6. Users And User-Visible Behavior

### 6.1 Selecting a renderer

The effective renderer is the first source that supplies a value:

1. CLI `--renderer skia|sun`
2. Environment variable `MOUI_RENDERER=skia|sun`
3. `"renderer": "skia"|"sun"` in `moui.project.json`
4. Default `skia`

If the CLI retains the existing `auto` spelling for compatibility, it resolves
to the platform default (Skia during the opt-in window) and is not a fourth
source. The CLI and diagnostics report the effective renderer and the source
of the choice, so a user can tell whether the route came from the CLI,
environment, manifest, or default.

### 6.2 Failure behavior

- Requesting `sun` when the Sun provider or target backend is unavailable
  fails before launch with a message naming the selection source, the missing
  module, and the supported alternatives.
- The failure does not build or launch a Skia binary under a `sun` request.
- A bound Sun session may recover to `sun_cpu` after a device or presentation
  failure and must report that recovery. It never switches to Skia.
- Requesting `skia` after a platform has removed Skia fails closed with a
  migration pointer; it does not silently choose Sun.

### 6.3 Diagnostics

`moui run`, `moui describe`, and `moui inspect` should expose the same
effective-renderer record. The record includes the selected family, the
selection source, the concrete provider id, and any same-renderer recovery
(`FallbackToCpu`) without conflating it with a renderer switch.

## 7. Scope: Capabilities

The v1 capability surface is the 17-row table in
[`docs/renderer-capability-report.md`](../renderer-capability-report.md):

1. Rect
2. Rounded rect
3. Gradient
4. Shadow
5. Text
6. Image
7. Clip
8. Transform
9. Opacity
10. Layer compositing
11. Blend mode
12. Filter effect
13. Path/vector
14. Shader effect
15. Text shaping
16. Emoji text
17. Async image

Every row must be `supported` on all six platforms. The current Sun lab is
strong on the desktop CPU rows but records Text shaping and Emoji text as
`partial`; those are v1 work, not accepted exceptions. iOS (`sun_metal`),
Android, and HarmonyOS also need their routes before their gates can pass.

New `DrawCommand` capabilities added after v1 are not automatically a Sun
obligation. ADR 0023's capability-freeze rule still applies unless a later
decision explicitly widens it.

## 8. Scope: Text And GPU Boundaries

### 8.1 Text

v1 accepts platform text bridges as a compliant implementation:

- CoreText on macOS and iOS
- DirectWrite on Windows
- fontconfig+HarfBuzz on Linux
- `android.text`/Minikin on Android, through JNI
- the OHOS/ArkUI text API on HarmonyOS, through NAPI

Sun's existing bounded text stack remains the fallback when a bridge is
unavailable. The gate judges measured output, not engine purity. Android and
HarmonyOS use their system text stack for v1, so no bridge decision remains.

No new third-party text engine is authorized by this PRD.

### 8.2 GPU

GPU work may use only OS-provided APIs:

- Metal on Apple platforms
- D3D12 on Windows
- Vulkan on Linux and Android
- EGL/GLES where the platform surface requires it

Skia, wgpu, ANGLE, bgfx, and other third-party graphics libraries are outside
the boundary. The system Vulkan loader/driver and EGL/GLES libraries are
inside it. A GPU route must present to a native drawable or swapchain without
readback; a CPU pixel handoff on a declared GPU route fails the gate.

v1 does not require GPU on every platform. Windows D3D12 and Linux Vulkan are
deferred; those platforms can flip on `sun_cpu` if the CPU gates pass. A
future GPU backend must keep the same provider identity and gate.

## 9. Success Metrics

A platform is eligible for its default flip only when all six gates pass on
matching hardware and the evidence is recorded in the repository:

| Gate | Threshold | Evidence |
|---|---|---|
| Capability | 17 rows × 6 platforms; every cell `supported` | Platform-specific provider tests and capability report |
| Visual | 60-cell matrix average pixel error ≤3%, worst cell ≤10% | Same perceptual metric as ADR 0023; Showcase first-screen inspection |
| GPU | Zero readback on a declared GPU route | Presentation-path instrumentation plus code/artifact inspection |
| Performance | `frameMs` p95 ≤1.1× Skia on the same host and scenarios | Interleaved benchmark runs; `presentMs` reported separately |
| Stability | 72-hour soak with no crash, leak, device loss, or dropped presents | Platform soak log with end-of-run p95 inside the performance gate |
| Closure | No Skia in a Sun-selected artifact or Sun production closure | Release-closure validator, module scan, and platform artifact inspection |

Supporting metrics, reported but not substituted for the gates:

- Effective-renderer source distribution (CLI, env, manifest, default).
- Fail-closed diagnostics observed for missing Sun dependencies.
- Same-renderer recovery counts (`FallbackToCpu`) separated from renderer
  switches.
- Per-platform visual/performance deltas retained as release evidence.

## 10. Risks And Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| Mobile Sun routes do not exist yet | iOS/Android/HarmonyOS cannot flip | Keep Skia default; add routes before Window A closes; iOS is `sun_metal` only; HarmonyOS remains a required gate |
| Text shaping/emoji remain partial | Capability gate fails | Use accepted platform bridges; treat missing text rows as blocking work, not exceptions |
| Perceptual quality regresses | Visual gate fails | Keep the 60-cell gate blocking; do not tune Skia to match Sun |
| Performance regresses on one host | p95 gate fails | Interleaved benchmarks, per-platform budgets, optimize before flip |
| GPU driver variance or device loss | Instability | CPU fallback inside Sun, soak gate, keep Skia until clean |
| Vendor pin drifts from MoUI | Unreproducible closure | One vendor tag per MoUI release; closure validator blocks the pin update |
| Skia removal breaks consumers | Ecosystem breakage | Two-line Skia opt-in window per platform; migration notes; fail-closed message after removal |
| Governance drift | R1/product-class claims diverge from code | Phase 0 RFC only reclassifies R1/product class before the first flip; status docs stay evidence-only |

## 11. Rollback

The rollback unit is one platform. During that platform's Skia opt-in window:

1. Restore Skia as the platform default in the composition root and release
   notes.
2. Keep Sun selectable; do not delete Sun artifacts.
3. Re-open the platform gate; the next flip requires a fresh clean window.
4. If the regression happens after Skia removal, the platform cannot roll back
   without re-adding the Skia module; this is why removal requires two clean
   lines and no unresolved P0 regression.

Rollback triggers include a failed capability cell, a visual threshold breach,
readback on a declared GPU route, a p95 breach, a soak crash/leak, or a Skia
symbol in the platform artifact. A rollback is reported in release notes and
does not silently change the selection contract.

## 12. Release And Migration Steps

### Phase 0: Decisions and plumbing

- Land this PRD, ADR 0083, and the documentation index entries.
- Land the parallel CLI renderer axis with the selection precedence and
  fail-closed behavior. This PRD does not pin its PR number.
- Add the vendor-snapshot flow and the Sun release-closure gate.
- Open the lightweight RFC that only reclassifies R1 and the Sun product
  class and updates the invariant table; it is the pre-first-flip gate and
  does not change this ADR's migration policy.

Exit: selection contract, vendor flow, and the R1/product-class RFC are on
`main`; no default has changed, and the migration policy is unchanged.

### Phase 1: Sun opt-in window (two release lines)

- Enable the Sun selection surface on all six platforms as their routes land;
  Skia remains the default.
- Publish opt-in docs and diagnostics; keep Skia fully supported.
- Run the six gates per platform and record evidence; fix mobile/text/perf
  gaps without flipping defaults.

Exit: all six platforms meet the gates for two consecutive lines. Any
unready platform keeps Skia default and extends its own clock.

### Phase 2: Per-platform flip and Skia opt-in window

For each platform in the order macOS, iOS, Windows, Android, HarmonyOS,
Linux:

- Make Sun the platform default.
- Keep Skia built, published, and explicitly selectable for that platform's
  own two-line clock (a per-platform rollback window, not one global clock).
- Publish migration notes and the rollback trigger list.

Exit: two clean lines with no rollback. Then remove Skia from that platform's
default composition root, capability gate, and release artifact.

### Phase 3: Close the native Skia line

After Linux completes its opt-in window, no native product route lists Skia.
The `moui_skia*` modules leave the release catalog only after every platform
has completed its removal; the final catalog change is a separate release
step with its own migration note.

## 13. Open Items Requiring Owner Calibration

These are explicitly unresolved in this document and must be settled before
the affected platform gate:

- Whether Windows D3D12 or Linux Vulkan are priced into a later line rather
  than v1.
- The exact release line on which Window A starts. The document intentionally
  uses relative stages and does not invent a version or date.
- The final RFC wording for R1 and the Sun product class, limited to those
  clarifications; ADR 0083's migration policy is fixed.
- The Sun repository's replacement of its current registry-only dependency
  note with the `vendor/MoUI` flow.

## 14. Acceptance Checklist

- [ ] ADR 0083 and this PRD are indexed and pass documentation checks.
- [ ] The CLI renderer axis implements the precedence and fail-closed
  behavior without a silent Skia fallback.
- [ ] Each platform has a declared v1 route and matching-host evidence.
- [ ] The 17×6 capability matrix has no `partial` or `gap` cell.
- [ ] Visual, GPU, performance, soak, and closure gates pass per platform.
- [ ] Sun's production closure has no Skia import or link edge.
- [ ] Skia remains a working opt-in for two lines after each platform flip.
- [ ] No platform status is upgraded before its evidence lands.

## References

- [ADR 0083: Sun renderer opt-in and Skia retirement](../decisions/0083-sun-renderer-opt-in-and-skia-retirement.md)
- [ADR 0023: Sun CPU raster is an experimental renderer](../decisions/0023-sun-experimental-renderer.md)
- [ADR 0044: A GPU route with no external graphics library is authorized](../decisions/0044-no-third-party-graphics-library-gpu-route.md)
- [ADR 0080: Sun renderer externalization](../decisions/0080-sun-renderer-externalization.md)
- [Renderer capability report](../renderer-capability-report.md)
- [Platform readiness declaration](../platform-readiness-declaration.md)
- [Vendor workflow](../vendor-workflow.md)
- [MoUI-Sun repository](https://github.com/moui-mbt/moui_sun)
