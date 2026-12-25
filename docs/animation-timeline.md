# Animation timelines

Status: `canonical`. The additive timeline API lives in
`moui/core/animation_timeline.mbt`; it is renderer-neutral motion protocol
data. Timelines are caller-owned: apps create a `TimelinePlayer`, advance it
from `FrameTick`, and drop it when settled. There is no global registry;
`Easing`, `TransitionSpec`, `SpringSpec`, pressable transitions, and overlay
fades keep their existing semantics.

## Keyframes and tracks

`Keyframe[T]` carries a clamped, normalized `offset` in `[0, 1]`, a typed
value, and the `EasingCurve` for the segment ending there. Offsets are sorted
stably, equal offsets keep author order with the last winning, and values hold
the first/last endpoint without extrapolation; the destination keyframe's easing
shapes the segment. `ScalarTrack`, `PointTrack`, and `ColorTrack` reuse
`animated_value`, `animated_point`, and `animated_color`; each track has a
caller-chosen string key, and `TimelineSample::scalar` / `point` / `color`
resolves it by key.

## Easing and composition

`EasingCurve` mirrors the four legacy easings and adds CSS-style
`cubic_bezier(x1~, y1~, x2~, y2~)` with X clamped to `[0, 1]`, plus ease-out
`back(overshoot~ = 1.70158)` clamped to `[0, 5]`; both pin 0 to progress 0 and
1 to progress 1, and `Easing::to_curve` adapts the legacy enum. Overshooting
curves must be clamped by consumers of bounded properties such as opacity.

`Timeline::sequence` runs children back-to-back for the sum of durations,
`parallel` samples every child against one elapsed time for the longest
duration, and `stagger(timelines, stagger_ms)` starts child `i` at
`i * stagger_ms` and lasts `max(i * stagger_ms + child_i.duration)`. Samples
merge by key; the later active child wins, and the final child's value wins at
the end. Zero or negative clip duration samples its final values immediately.

## Playback

`TimelinePlayer` owns `elapsed_ms` and `TimelineStatus`: `Idle`, `Playing`,
`Paused`, `Completed`, or `Cancelled`. `play()` starts or restarts after a terminal
state; `pause()` and `resume()` act only in their matching state; `cancel()`
freezes the current sample and releases frame ownership; `seek(progress~)` clamps
to `[0, 1]`, completes at 1, and otherwise stays paused; `advance(frame~)`
ignores negative deltas and clamps at duration. `is_active()` is true only while
playing; `progress()` and `sample()` remain readable in every state. `Timeline::sample(progress)`,
`sample_elapsed(elapsed_ms)`, and `progress_at(elapsed_ms)` are the pure form.

## Reduced motion and frame budget

`reduced_motion=true` resolves progress to 1 and every track to its terminal
sample; callers should also avoid starting the player. `set_timeline_driver`
receives a `FrameTick` and returns `TimelineTick`:

- `Idle` advances nothing and requests no frame. Paused, cancelled, completed,
  and never-started players stay here.
- `Active` advances the player and keeps the redraw latch (`needs_presentation()` stays true).
- `Completed` paints the terminal sample once and releases the latch before that paint, so no follow-up frame is scheduled. `clear_timeline_driver()` drops the latch; damage localizes from the previous render tree (ADR 0085; ADR 0086 binds keyed elements for consumers without `animating`), falling back to full-root damage with reason `"timeline driver has no animating elements"` when none did. Opacity/transform samples on a retained boundary stay off the structural revision: they ride on `RetainedLayerSpec` as `sample_opacity`/`sample_transform` (ADR 0087, ADR 0088), so the cached raster replays at the new sample without re-rasterizing; nested boundaries propagate samples without bumping the outer revision.
