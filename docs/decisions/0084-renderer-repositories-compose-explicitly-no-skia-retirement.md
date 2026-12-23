# 0084: Renderer repositories compose explicitly; Skia is not retired

- **Date**: 2026-12-23
- **Status**: Accepted
- **Deciders**: wzzc-dev (owner)
- **Related**: ADR 0023, ADR 0026, ADR 0044, ADR 0065, ADR 0080, ADR 0083;
  [Sun renderer v1 PRD](../prd/sun-renderer-v1.md)

## Context

ADR 0083 made Sun the default native renderer platform by platform and retired
Skia after an opt-in window; the Sun PRD repeated that migration. On 2026-12-23
the owner withdrew that policy: Skia will not be retired for now. Future
architecture is multi-repository composition, where applications compose and
explicitly choose Skia, Sun, or potentially WGPU; qualification does not force a
default change.

Current 0.11.x truth:

- Skia remains supported and is the current native default/mainline.
- Sun is external opt-in in [`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun);
  its six-platform v1 scope is a qualification target, not a product commitment.
- Native WGPU is an external diagnostic in [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu);
  it is runnable/testable but not a current product route.
- ADR 0083's third-party graphics exclusion is specific to Sun's GPU boundary
  and closure, not a global ban on a separate WGPU renderer repository.

## Decision

This ADR supersedes ADR 0083's default-flip and Skia-retirement policy. Window A,
Window B, the platform retirement order, Skia removal, post-removal rollback,
and final Skia closure are withdrawn. Skia is not scheduled for retirement and
has no forced migration deadline. ADR 0083 remains historical; ADR 0084 carries
forward explicit selection, fail-closed behavior, text/GPU boundaries, evidence
gates, and Skia-free Sun closure.

Renderer implementations live as independent repositories/modules:
`moui_skia_renderer` and `moui_web_renderer` stay in-tree; Sun and WGPU stay
external. Applications compose and explicitly select a renderer with:

```text
CLI --renderer > MOUI_RENDERER > manifest renderer > current default Skia
```

Legacy `auto` resolves to the current default and is not a fourth source.
Diagnostic-only spellings do not make external diagnostics product routes, and
no ambient heuristic (GPU availability or previous frame) overrides explicit
selection. Missing explicit providers/backends fail closed before a frame with
selection source, missing module, and alternatives; they never silently fall
back to Skia. Recovery inside a bound renderer, such as Sun's `FallbackToCpu`,
is same-renderer recovery reported separately.

Skia, Sun, and possibly WGPU can be selectable providers through multi-repo
composition. WGPU is a possible future independent provider, not a supported
product claim today; its repository stays separate from Sun and outside Sun's
production closure/artifact.

ADR 0083's evidence gates remain valid per renderer/platform for capability and
product claims, not default-flip or retirement clocks: **17×6 capability** (all
draw-command cells `supported` on matching evidence), **visual parity** (60-cell
average error ≤3%, worst cell ≤10%, Showcase inspection), **GPU presentation**
(native drawable/swapchain, zero readback; CPU routes claim no GPU),
**performance** (`frameMs` p95 ≤1.1× Skia on like hosts/scenarios; a hidden
`presentMs` regression blocks qualification separately), **72-hour soak** (no crash, unbounded memory growth, device loss, or
dropped presents; end p95 in gate), and **renderer-specific closure** (no Skia
symbols/libraries/imports in Sun build or closure; a future WGPU provider needs
its own closure gate). An unqualified Sun platform leaves Skia's support/default
unchanged; a future WGPU provider must pass its own capability, parity,
presentation, performance, soak, and closure evidence before any claim.

Sun's production closure remains permanently Skia-free. MoUI-Sun consumes MoUI
from a published Mooncakes pin without vendored source; its root `moon.work`
never lists `moui_skia*`, and closure validation plus artifact inspection enforce
the boundary. A source-pinned submodule is a recorded last resort that cannot
compile/link Skia. Sun's internal `sun_metal` stays behind the single
`sun-raster` provider; text uses accepted platform bridges or its bounded stack,
and GPU work uses only system Metal, D3D12, Vulkan, or EGL/GLES. WGPU/other
third-party graphics libraries cannot enter Sun; a separate WGPU repository owns
its closure and cannot be imported by Sun.

Rows R1, R2, R7, and R8 in `docs/invariants.md` stay enforced as current-release
constraints. This ADR changes no readiness, product class, release catalog, or
composition-root membership; reclassification still follows their RFC path.

## Options Considered

- **Retain ADR 0083:** one documented Sun-default path, but forces an
  unrequested migration and ties Skia availability to a deadline.
- **Explicit composition with Skia retained (chosen):** preserves the supported
  default, lets Sun mature independently, keeps qualification reversible, and
  permits a future separate WGPU repository without a current claim; cost is
  opt-in effort and provider-owned CI/evidence.

## Rationale

Explicit composition preserves the stable 0.11.x route while clarifying renderer
ownership: Sun can earn qualification platform by platform without changing
Skia's default or removing consumers' supported path.

## Consequences

- ADR 0083 becomes history; default-flip and retirement clocks no longer govern.
- The Sun PRD covers opt-in maturity, qualification, rollout, and rollback.
- Docs distinguish current Skia default, Sun opt-in, WGPU diagnostic, and future composition.
- No code, platform status, catalog, or generated block changes; qualification stays evidence-gated.

## Agent Notes

- **Session context**: owner clarification withdrawing Skia retirement and establishing explicit multi-repository composition.
- **Agent model**: OpenAI Codex
- **Key instruction**: keep Skia's default truthful, preserve Sun's Skia-free closure, and do not claim WGPU support.
- **Validation**: guidance consistency, doc references, doc budget, generated repository docs, and PR checks.

## References

- [ADR 0083: Sun renderer opt-in and Skia retirement](0083-sun-renderer-opt-in-and-skia-retirement.md)
- [ADR 0080: Sun renderer externalization](0080-sun-renderer-externalization.md)
- [ADR 0023: Sun CPU raster is an experimental renderer](0023-sun-experimental-renderer.md)
- [ADR 0044: A GPU route with no external graphics library is authorized](0044-no-third-party-graphics-library-gpu-route.md)
- [Sun renderer v1 PRD](../prd/sun-renderer-v1.md)
- [Renderer capability report](../renderer-capability-report.md)
