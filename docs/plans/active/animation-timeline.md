# Plan: Timeline animation system

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Extend core motion with caller-owned keyframe timelines,
  composition, playback control, scalar/point/color tracks, and a redraw hook
  that goes idle when no timeline is active.
- **Non-goals**: renderer-side animation, compositor layers, global mutable
  singletons, control/Sun changes, or replacing transition/spring behavior.

## Acceptance and decisions

- [x] `Keyframe`, `TimelineClip`, `Sequence`, `Parallel`, and `Stagger`
      interpolate deterministically, including boundaries, duplicate offsets,
      and zero/negative durations.
- [x] Tracks reuse `animated_value` / `animated_point` / `animated_color`;
      `EasingCurve` adds cubic-bezier and back curves.
- [x] `TimelinePlayer` supports play/pause/resume/cancel/seek/advance and
      freezes the sample on pause/cancel.
- [x] `set_timeline_driver` uses `TimelineTick::{Idle, Active, Completed}`;
      idle does not damage, active holds redraws, and completion paints once.
- [x] Runtime/apphost tests prove idle/paused/cancelled behavior and return to
      `RedrawIdle`; existing pressable/overlay/transition/spring tests pass.
- [x] API/check gates and native package tests pass; semantics and frame
      budget are documented.

Legacy `Easing` stays unchanged, with `EasingCurve` for keyframes. State is
caller-owned: the runtime gets one driver closure and a tri-state latch, not
a global registry.

## Progress

2026-12-12: core timeline/player/tracks and easing, runtime latch, apphost
scheduler coverage, docs, API budget, release note, and validation recorded.
