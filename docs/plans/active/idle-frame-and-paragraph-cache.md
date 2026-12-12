# Plan: Idle-frame presenting and paragraph-cache bounds

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Stop the shared window-host path from rebuilding and presenting a
  frame when the runtime has no pending work, while preserving first frames and
  input/animation/resize redraws; prove the shared paragraph cache's byte
  budget is an on-demand upper bound rather than an allocation.
- **Non-goals**: renderer drawing changes, partial-damage policy changes, or
  changing the paragraph cache defaults without measured over-retention.

## Acceptance

- [x] Native host workflows skip render/present on a clean tick, but present
  the first frame, input-driven frames, animation frames, resize frames, and
  explicit redraw requests.
- [x] Embedded hosted rendering uses the same presentation decision and clears
  a clean redraw request without spinning the host.
- [x] Paragraph-cache tests lock lazy allocation, the 4096-entry/16 MiB defaults,
  byte-budget eviction, and oversized-text rejection.
- [x] `moon test moui/apphost`, `moui/backend/common`, `moui/runtime`, and
  `moui/render/common` pass; affected PR guards pass.

## Decision log

| Date | Decision |
|------|----------|
| 2026-12-12 | Put the dirty decision in runtime/apphost, not individual renderers; keep renderer semantics unchanged. |

## Progress

| Date | Note |
|------|------|
| 2026-12-12 | Read the redraw scheduler, window-host workflows, embedded frame path, and paragraph-cache accounting. |
| 2026-12-12 | Added a runtime presentation predicate, apphost request generations, and the shared clean-tick gate; native tests pass. |
| 2026-12-12 | Paragraph-cache tests confirm the budget is a lazy upper bound on source text, not a reserved 16 MiB allocation; defaults unchanged. |
