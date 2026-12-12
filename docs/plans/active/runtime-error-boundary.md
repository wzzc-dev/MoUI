# Plan: Runtime and binding error boundaries

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Replace recoverable production aborts in apphost assembly, renderer
  binding, the runtime render pipeline, and CLI/session boundaries with typed,
  diagnosable failures that can degrade safely or exit non-zero.
- **Non-goals**: Eliminate every programmer-contract abort, change successful
  API semantics, add dependencies, or modify the Sun lab / generated bindings.

## Acceptance
- [x] Audit production aborts outside tests/benchmarks and classify the
  remaining ones by owning contract.
- [x] Add layer-owned `AppHostError` / `SkiaRendererError` / `RuntimeRenderError`
  models with stage, message, recoverability, diagnostic, and code accessors.
- [x] Reject missing, duplicate, or capability-incomplete apphost composition
  with typed errors before platform launch; expose checked and exit-code launch
  entries.
- [x] Convert Skia GPU/raster factory failures into provider rejections or
  typed renderer errors, and remove the empty-layer-cache eviction abort.
- [x] Replace the runtime layout-fixpoint abort with `RuntimeRenderError`;
  unchecked frame builds degrade to the last committed tree, record a
  diagnostic, and re-arm retry work; checked frames propagate the failure.
- [x] Report errors without swallowing them at WeChat surface attach and the
  generated screenshot CLI session boundary; screenshot failures exit `1`.
- [x] Add fault-injection coverage for missing/duplicate providers, missing
  backend/capability, all-provider rejection, Skia binding failure, layout
  non-convergence, degradation/retry, and checked propagation.
- [x] Open PR with the requested gate matrix and the remaining-abort rationale:
  https://github.com/wzzc-dev/MoUI/pull/113

## Decision log
| Date | Decision |
|------|----------|
| 2026-12-12 | Keep one small typed error family per owning layer instead of one global error enum, so callers branch by stage without a cross-layer dependency inversion. |
| 2026-12-12 | Preserve unchecked `draw_frame` as a safe degradation path; add `draw_frame_checked` for hosts that own a failure boundary. |
| 2026-12-12 | Keep programmer-contract aborts in semantics, scaffold-plan invariants, doctor post-validation invariants, smoke/benchmark harnesses, and the external `window` submodule. |

## Progress
| Date | Note |
|------|------|
| 2026-12-12 | Implemented apphost, runtime, Skia, WeChat, and screenshot boundaries. Verified apphost 19/19, runtime 289/289, backend 29/29, CLI 12/12, WeChat 6/6, and Skia 177/177. Bare Skia native linking needs a `libvulkan.so` dev symlink; the installed `libvulkan.so.1` works through a temporary `LIBRARY_PATH` shim. |
| 2026-12-13 | Exercised the generated screenshot session directly with `--mode bad`: stdout was `moui screenshot session failed [arguments]: unknown --mode bad` and the process exited `1`. |
| 2026-12-13 | Opened PR https://github.com/wzzc-dev/MoUI/pull/113 with gate evidence, replaced-abort inventory, remaining-abort rationale, and the local Vulkan linker shim note. |
