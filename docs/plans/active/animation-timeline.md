# Plan: Timeline animation system

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Extend core motion from the four-easing tween/transition/spring
  baseline into a caller-owned timeline system with keyframes, composition,
  playback control, scalar/point/color tracks, and a redraw-latch hook that
  goes idle when no timeline is active.
- **Non-goals**: renderer-side animation, compositor layers, global mutable
  animation singletons, control or Sun-lab changes, and replacing existing
  transition/spring behaviour.

## Acceptance

- [x] `Keyframe`, `TimelineClip`, `Sequence`, `Parallel`, and `Stagger`
      interpolate and compose deterministically, including boundary offsets,
      duplicate offsets, and zero/negative durations.
- [x] Scalar, point, and color tracks reuse `animated_value` / `animated_point`
      / `animated_color`; `EasingCurve` adds cubic-bezier and back curves.
- [x] `TimelinePlayer` implements play/pause/resume/cancel/seek/advance and
      freezes the visible sample on pause and cancel.
- [x] `AppRuntime::set_timeline_driver` drives caller-owned players through
      `TimelineTick::{Idle, Active, Completed}`; active ticks hold redraws and
      completion paints once without a follow-up frame.
- [x] Runtime and apphost tests prove idle ticks do not advance, paused ticks
      do not request frames, cancellation stops future frames, and the
      scheduler returns to `RedrawIdle`.
- [x] Existing pressable, overlay-fade, transition, and spring tests pass.
- [x] API surface/freeze gates, `moon check`, and the three native package test
      gates pass; timeline semantics and frame-budget boundaries are documented.

## Decision log

| Date | Decision |
|------|----------|
| 2026-12-12 | Keep the legacy `Easing` enum unchanged; add `EasingCurve` for timeline keyframes so exhaustive matches in theme consumers do not break. |
| 2026-12-12 | Timeline state is caller-owned; the runtime gets one driver closure and a tri-state latch instead of a global player registry. |
| 2026-12-12 | `Idle` does not mark damage; only `Completed` paints a terminal sample once. |

## Progress

| Date | Note |
|------|------|
| 2026-12-12 | Core timeline/player/tracks and easing curves implemented with core tests. |
| 2026-12-12 | Runtime driver hook, redraw latch, and apphost scheduler tests added. |
| 2026-12-12 | Docs, API budget, release note, and validation evidence recorded. |
