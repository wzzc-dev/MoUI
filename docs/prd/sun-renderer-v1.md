# PRD: Sun Renderer v1

- **Status**: v1 scope accepted for planning under ADR 0084
- **Version**: v1, release-line relative (no calendar date promised); reconciled 2026-12-23
- **Owner**: wzzc-dev
- **Related**: [ADR 0084](../decisions/0084-renderer-repositories-compose-explicitly-no-skia-retirement.md),
  [ADR 0083](../decisions/0083-sun-renderer-opt-in-and-skia-retirement.md)
  (superseded history), [ADR 0023](../decisions/0023-sun-experimental-renderer.md),
  [ADR 0044](../decisions/0044-no-third-party-graphics-library-gpu-route.md), [ADR 0080](../decisions/0080-sun-renderer-externalization.md)

## 1. Summary

Sun v1 develops the external Sun raster lab into an independently selectable
renderer that can mature into a qualified provider across six native platforms.
Applications opt in explicitly; Skia stays supported as the current native
default/mainline. Sun qualification neither flips a default nor schedules Skia
removal, and ADR 0083's retirement policy is historical.

The promise is narrow: 17 draw-command capabilities on six platforms with
measured visual, presentation, performance, stability, and closure evidence—not
pixel-exact parity, new renderer identities, or GPU on every platform.

## 2. Current Baseline And Problem

- Native Skia is supported 0.11.x mainline/default, including matching-host GPU
  presentation with sticky raster recovery.
- Sun is external opt-in in [`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun);
  CI covers macOS/Linux/Windows; iOS, Android, and HarmonyOS have no route yet.
- Lab evidence: 15 rows supported, Text shaping/Emoji partial; 60-cell parity is
  Linux/Windows, not six platforms; Linux `runtimeL3` stays failed with no status upgrade without matching-host evidence.

Sun needs explicit fail-closed selection, platform qualification gates, and
reversible opt-in rollout while Skia stays untouched—ADR 0084 provider maturity, not migration.

## 3. Goals

- Resolve renderer explicitly: `CLI --renderer > MOUI_RENDERER > manifest.renderer > current default Skia`.
- Let applications opt into Sun without silent fallback.
- Keep Skia supported, selectable, and default throughout Sun maturity.
- Qualify Sun per platform on matching-host evidence; never flip defaults or retire Skia.
- Keep Sun's closure permanently Skia-free via a Mooncakes pin with no vendored MoUI source.
- Include HarmonyOS in six-platform scope; accept platform text bridges and system-only GPU APIs.

## 4. Non-Goals

- Web, WeChat Mini Program, TUI, 3D/XR, and Linux RISC-V64; existing owners stay
  and RISC-V64 remains an experimental Skia lab variant.
- Default flips, Skia retirement/removal, forced migration, removal clocks, or
  post-removal rollback.
- WGPU inside Sun or a current WGPU product claim; WGPU is a separate external
  repository and diagnostic today.
- Pixel-exact parity, new public renderer identities (`sun-raster` is the sole
  provider), or calendar-date promises.
- Windows D3D12/Linux Vulkan in v1; authorized future backends remain deferred.
- New third-party text engines or graphics libraries, or platform-status/product-class changes without evidence.

## 5. Target Platforms

Six platforms are in v1; each gates independently, and Android/HarmonyOS stay
separate decisions. The route column is a qualification target, not a current
claim. A failing platform keeps supported Skia and stays unqualified.

| Platform | Host route | v1 Sun route (target) | Text path | Current Sun baseline |
|---|---|---|---|---|
| macOS | Native desktop | `sun_metal` with `sun_cpu` recovery | CoreText | CPU/Metal implemented; visual parity measured |
| iOS | Window-hosted | `sun_metal` required; `sun_cpu` recovery only | CoreText | No route; internal Metal backend must be ported |
| Windows | Native desktop | `sun_cpu` | DirectWrite | CPU implemented; 60-cell parity measured |
| Android | Window-hosted | `sun_cpu` via host CPU presenter | `android.text`/Minikin via JNI; Sun stack fallback | No route |
| HarmonyOS | Window-hosted | `sun_cpu` via host CPU presenter | OHOS/ArkUI via NAPI; Sun stack fallback | No route; v1 cannot drop it |
| Linux | Native desktop | `sun_cpu` | fontconfig+HarfBuzz | CPU implemented; `runtimeL3` currently failed |

## 6. Users And User-Visible Behavior

### 6.1 Selection

The effective renderer comes from the first source with a value: CLI
`--renderer skia|sun`, environment `MOUI_RENDERER=skia|sun`, manifest
`"renderer": "skia"|"sun"`, then current default `skia`. Legacy `auto` resolves
to the current default and is not a fourth source. `moui run` and diagnostics
report the effective renderer and source; no GPU-availability or previous-frame
heuristic overrides explicit selection.

### 6.2 Failure And Recovery

- Explicitly requested missing providers/backends fail before a frame, naming
  selection source, missing module, and supported alternatives.
- Sun selection never builds/launches Skia as silent fallback.
- Bound Sun sessions may recover internally to `sun_cpu` and report
  `FallbackToCpu`; that is same-renderer recovery, never a switch to Skia.
- Skia remains supported; no platform removes it or requires a migration pointer.

### 6.3 Diagnostics

`moui run`, `moui describe`, and `moui inspect` expose selected family, source,
provider id, and same-renderer recovery separated from renderer switches.

## 7. Scope: Capabilities

The 17 rows in [`docs/renderer-capability-report.md`](../renderer-capability-report.md):
Rect, Rounded rect, Gradient, Shadow, Text, Image, Clip, Transform, Opacity,
Layer compositing, Blend mode, Filter effect, Path/vector, Shader effect, Text
shaping, Emoji text, and Async image.

Every row must be `supported` on all six platforms for qualification. Text
shaping and Emoji text are currently partial; mobile routes are absent. New
`DrawCommand` capabilities added after v1 are not automatic obligations under
ADR 0023's freeze unless a later decision widens it.

## 8. Scope: Text And GPU Boundaries

### 8.1 Text

Sun v1 accepts CoreText (macOS/iOS), DirectWrite (Windows), fontconfig+HarfBuzz
(Linux), `android.text`/Minikin via JNI (Android), and OHOS/ArkUI via NAPI
(HarmonyOS). Its bounded text stack remains fallback; gates judge measured
output, not engine purity. No new third-party text engine is authorized.

### 8.2 GPU

Sun GPU work uses only OS APIs: Metal (Apple), D3D12 (Windows), Vulkan
(Linux/Android), and EGL/GLES where required. Third-party graphics libraries
(Skia, wgpu, ANGLE, bgfx) are excluded from Sun's closure; system Vulkan/EGL
libraries remain inside. Declared GPU routes present to a native drawable or
swapchain with zero readback; CPU handoff on such a route fails, and CPU routes
claim no GPU. D3D12/Vulkan are deferred; future backends keep the single
`sun-raster` provider and gates. ADR 0083's third-party graphics exclusion is
Sun-specific: a separate future WGPU renderer repository never enters Sun's closure, `moon.work`, artifact, or provider.

## 9. Qualification Gates

Sun is recorded as qualified per platform only when all six gates pass on
matching hardware with repository evidence:

| Gate | Threshold | Evidence |
|---|---|---|
| Capability | 17 rows × 6 platforms; every cell `supported` | Provider tests and capability report |
| Visual | 60-cell matrix average error ≤3%, worst cell ≤10% | ADR 0023 metric and Showcase inspection |
| GPU presentation | Zero readback on a declared GPU route | Presentation instrumentation and artifact inspection |
| Performance | `frameMs` p95 ≤1.1× Skia on like host/scenarios | Interleaved benchmarks; hidden `presentMs` regression blocks qualification separately |
| Stability | 72-hour soak, no crash/leak/device loss/dropped present | Soak log with end-of-run p95 in gate |
| Closure | No Skia in Sun-selected artifact or closure | Release-closure validator, scan, artifact inspection |

These gates determine evidence-backed qualification, not default-flip or
retirement clocks; failure leaves Skia supported and Sun unqualified. Supporting
metrics: renderer-source distribution, fail-closed diagnostics, recovery counts,
and per-platform visual/performance deltas.

## 10. Risks And Mitigations

| Risk | Mitigation |
|---|---|
| Mobile routes absent | Keep Skia; add external routes and evidence before qualification |
| Text shaping/emoji partial | Use platform bridges; close rows before qualification |
| Perceptual or performance regression | Blocking 60-cell/benchmark gates; tune Sun only |
| GPU driver variance/device loss | `sun_cpu` recovery, 72-hour soak, reversible opt-in |
| Registry pin drift or selection/governance ambiguity | Mooncakes pin + closure validator; explicit fail-closed selection and RFC-only reclassification |

## 11. Rollout And Rollback

The rollout unit is one renderer/platform qualification, with Skia unchanged.

1. **Selection and closure:** implement explicit precedence/fail-closed diagnostics, Mooncakes pin flow, and Sun closure gate.
2. **Opt-in maturity:** enable Sun opt-in as each external route lands; publish
   diagnostics and collect six gates. Desktop targets may opt in early, but no
   platform is advertised qualified before evidence passes.
3. **Qualification:** record Sun as a qualified explicit provider per platform
   when gates pass; keep Skia default and registered, never removing/flipping it.
4. **Rollback:** withdraw qualification on a failed capability, visual,
   presentation, performance, soak, or closure gate. Revert opt-in wiring/claims,
   keep Skia, and retain Sun lab artifacts. A new launch fails closed or selects
   Skia explicitly/by default; report rollback in release notes.

No stage removes Skia, so Sun qualification can be absent or rolled back without
consumers re-adding a deleted renderer.

## 12. Open Items Requiring Owner Calibration

- Whether Windows D3D12 or Linux Vulkan are priced into a later Sun line.
- The release line on which each external Sun route becomes opt-in and qualified.
- Whether a separate WGPU provider repository is pursued later; outside Sun v1,
  requiring its own qualification evidence.
- Future invariant reclassification follows RFC; ADR 0084 fixes Skia support.

## 13. Acceptance Checklist

- [ ] ADR 0084 and this PRD are indexed and pass documentation checks.
- [ ] CLI precedence and fail-closed behavior work without silent Skia fallback.
- [ ] Each platform has a declared Sun route and matching-host evidence.
- [ ] 17×6 capability has no `partial`/`gap` cell; all six evidence gates pass.
- [ ] Sun's closure has no Skia or WGPU import/link edge; Skia remains supported/default.
- [ ] No platform status is upgraded before its evidence lands.

## References

- [ADR 0084](../decisions/0084-renderer-repositories-compose-explicitly-no-skia-retirement.md)
- [ADR 0083 (superseded history)](../decisions/0083-sun-renderer-opt-in-and-skia-retirement.md)
- [ADR 0023](../decisions/0023-sun-experimental-renderer.md)
- [ADR 0044](../decisions/0044-no-third-party-graphics-library-gpu-route.md)
- [ADR 0080](../decisions/0080-sun-renderer-externalization.md)
- [Renderer capability report](../renderer-capability-report.md)
- [Platform readiness declaration](../platform-readiness-declaration.md)
- [MoUI-Sun repository](https://github.com/moui-mbt/moui_sun)
