# Plan: Runtime and binding error boundaries

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Replace recoverable production aborts in apphost assembly,
  renderer binding, the runtime render pipeline, and CLI/session boundaries
  with typed, diagnosable failures that degrade safely or exit non-zero.
- **Non-goals**: eliminate programmer-contract aborts, change successful API
  semantics, add dependencies, or modify Sun/generated bindings.

## Acceptance and decisions

- [x] Audited production aborts outside tests/benchmarks by owning contract.
- [x] Layer-owned `AppHostError` / `SkiaRendererError` / `RuntimeRenderError`
      expose stage, message, recoverability, diagnostic, and code.
- [x] Apphost composition rejects missing/duplicate/capability-incomplete
      providers before launch and exposes checked and exit-code entries.
- [x] Skia factory failures become provider rejections or typed errors; the
      empty-layer-cache eviction abort is gone.
- [x] Layout-fixpoint aborts become `RuntimeRenderError`; unchecked frames
      degrade to the last committed tree with a diagnostic and retry, checked
      frames propagate.
- [x] WeChat attach and screenshot sessions report failures; unknown
      screenshot modes exit `1`.
- [x] Fault injection covers provider/backend/capability failures, Skia
      binding, non-convergence, degradation/retry, and checked propagation.

One small typed error family per layer avoids a global enum. Unchecked
`draw_frame` remains the safe degradation path; `draw_frame_checked` is for
hosts with a failure boundary. Programmer-contract aborts in semantics,
scaffold-plan invariants, doctor post-validation, smoke/benchmarks, and the
external `window` submodule remain.

## Evidence

PR #113. 2026-12-12: apphost 19/19, runtime 289/289, backend 29/29, CLI 12/12,
WeChat 6/6, Skia 177/177. Bare Skia native linking used a `libvulkan.so`
LIBRARY_PATH shim; installed `libvulkan.so.1` was unchanged. 2026-12-13:
`screenshot --mode bad` printed the typed session failure and exited `1`.
