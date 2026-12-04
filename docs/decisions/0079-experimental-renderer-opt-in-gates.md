# ADR 0079: Experimental renderer routes are opt-in gates, not default build work

- **Status**: Accepted
- **Date**: 2026-12-04
- **Related**: ADR 0023 (Sun), ADR 0044 / ADR 0045 (direct Metal), invariants R1, R7, R8, R9

## Context

MoUI already classifies one native renderer as mainline (Skia) and three
non-Skia routes as experimental: native WGPU (diagnostic engineering route),
Sun CPU raster (capability freeze, ADR 0023), and direct Metal (Apple-only,
ADR 0045). What was missing was enforcement in the build gates:

- `daily` compiled and ran `moui_sun_renderer` on every maintainer gate;
- `pr-native` ran `moui_tests/golden`, which is a Sun-only pixel gate;
- `platform` compiled Metal and ran two Metal smokes on every macOS PR;
- `visual` ran the Sun/Skia parity comparison as a blocking step;
- root `moon check` and the workspace test sweep still sync every `moon.work`
  member, so even Skia-only jobs pay for WGPU/Sun/Metal modules and the
  `wgpu_mbt` prebuild.

The first four are profile-level leaks and can be fixed without changing
package layout. The last two are workspace-level and need the staged module
split tracked in `docs/plans/active/renderer-convergence.md`.

## Decision

1. **Skia stays the only mainline native renderer.** Product `auto` remains
   `SkiaGpuNative` with `SkiaRasterNative` recovery; no non-Skia route enters a
   default composition root.
2. **Native WGPU stays published and experimental-diagnostic.** It remains a
   runnable engineering route with no product commitment and no `auto`
   selection. R1's "diagnostic" wording is unchanged; this ADR does not
   reclassify it.
3. **Sun stays experimental and capability-frozen.** `moui_sun` +
   `moui_sun_renderer` remain cross-platform CPU raster (macOS, Linux,
   Windows), not macOS-only. New Sun capabilities still require an ADR note.
4. **Direct Metal stays experimental, Apple-only.** `moui_metal_renderer`
   keeps its no-Skia/no-wgpu boundary and its macOS composition roots.
5. **Experimental suites are selected only by the `experimental` profile.**
   `pr`, `pr-native`, `daily`, `platform`, `visual`, and `full` must not select
   `moui_wgpu_renderer`, `moui_sun_renderer` / `moui_sun`, `moui_metal_renderer`,
   the Sun-only golden suite, or the Sun/Skia parity gate. R9 and
   `validate-check-profiles.mjs` enforce this mechanically.
6. **Workspace membership is phase 2.** Removing the renderer modules from
   default `moon.work` requires moving diagnostic composition roots and
   Sun/Metal/WGPU-dependent tests into lab modules first; removing members
   without that split breaks root `moon check`. The plan owns the exact file
   list, toggle mechanism, and verification.

## Consequences

- A default PR no longer runs a Sun suite in `pr-native`, a Metal suite in
  `platform`, or the Sun/Skia parity gate in `visual`; the `experimental`
  profile is the explicit opt-in.
- The `daily` maintainer gate is Skia-only at the profile level.
- Remaining default-build cost is explicit and bounded to phase 2: root
  `moon check` / the workspace sweep still compile every member, the
  capability-consistency validator still imports all renderers, and the visual
  control matrix still statically imports Sun for its fallback path.
- Published modules and their versions do not change. This ADR changes gates,
  not package API or release status.
