# Animation timelines

Status: `canonical`. Timeline types live in `moui/core/animation_timeline.mbt`.
They are renderer-neutral motion protocol data: the runtime samples them and
renderers only see the resulting style or paint values.

## Scope

The timeline API is additive. Existing `Easing`, `TransitionSpec`,
`SpringSpec`, pressable transitions, and overlay fades keep their current
semantics. A timeline is caller-owned: create a `TimelinePlayer` in app or
framework state, advance it from `FrameTick`, and remove it when it settles.
There is no global mutable animation registry.

## Keyframes and property tracks

`Keyframe[T]` carries a normalized `offset` in `[0, 1]`, a typed `value`, and
the `EasingCurve` for the segment that ends at that keyframe.

- Offsets are clamped at construction; a NaN offset becomes `0`.
- Keyframes are sorted by offset, so authors may pass them in any order.
  Equal offsets keep author order and the last one wins.
- Values before the first offset and after the last offset hold the endpoint;
  there is no extrapolation.
- The first keyframe's easing is unused because no segment ends there.
- The destination keyframe's easing shapes the segment.

Three tracks reuse the existing property samplers rather than introducing a
parallel value model:

| Track | Value | Existing sampler |
|---|---|---|
| `ScalarTrack` | opacities, sizes, radii, rotation | `animated_value` |
| `PointTrack` | offsets, translations, anchors | `animated_point` |
| `ColorTrack` | background, foreground, border | `animated_color` |

Each track has a caller-chosen string `key`. `TrackSample` and
`TimelineSample::scalar` / `point` / `color` read the resolved value by key.

```moonbit
let fade = @core.Timeline::clip(
  duration_ms=180.0,
  tracks=[
    @core.Track::scalar(
      track=@core.ScalarTrack::new(
        key="opacity",
        keyframes=[
          @core.Keyframe::new(offset=0.0, value=0.0),
          @core.Keyframe::new(
            offset=1.0,
            value=1.0,
            easing=@core.EasingCurve::cubic_bezier(),
          ),
        ],
      ),
    ),
  ],
)
```

## Easing curves

`EasingCurve` mirrors the four legacy transition easings and adds:

- `EasingCurve::cubic_bezier(x1~, y1~, x2~, y2~)`: CSS-style control points.
  X coordinates are clamped to `[0, 1]` for a monotonic time mapping; Y
  coordinates may leave the range for overshoot.
- `EasingCurve::back(overshoot~ = 1.70158)`: ease-out-back. Overshoot is
  clamped to `[0, 5]`; `0` is a smooth cubic. It peaks above `1` before
  settling.

Both curves are pinned to `0` at progress `0` and `1` at progress `1`.
`Easing::to_curve` adapts the legacy enum without changing its variants.
Because these curves can overshoot, clamp bounded properties such as opacity
and alpha at the consumer.

## Composition and timing

`Timeline` is a clip or a composition. Durations are derived from children;
there is no second stored duration to drift:

| Composition | Total duration | Sampling |
|---|---|---|
| `sequence(timelines)` | sum of child durations | children run back-to-back; completed children hold their final value |
| `parallel(timelines)` | longest child duration | all children sample against the same elapsed time |
| `stagger(timelines, stagger_ms)` | `max(i * stagger_ms + child_i.duration)` | child `i` starts at `i * stagger_ms`; not-yet-started children contribute no tracks |

Composition merges samples by track key. When two children write the same key,
the later active child wins; at the end, the last child's final value wins.
A clip with zero or negative duration clamps to `0` and samples its final
values immediately.

## Playback

`TimelinePlayer` owns `elapsed_ms` and a `TimelineStatus`:

| Status | Meaning |
|---|---|
| `Idle` | created, not started |
| `Playing` | `advance` moves time |
| `Paused` | time is frozen; `resume` continues |
| `Completed` | reached the end; `seek(<1)` can move back |
| `Cancelled` | frozen at the cancellation sample; `play` restarts from zero |

- `play()` starts or resumes; called after `Completed` or `Cancelled`, it
  restarts at `0`.
- `pause()` only acts while playing. `resume()` only acts while paused.
- `cancel()` freezes `elapsed_ms` and releases frame ownership. It does not
  rewind or reset values.
- `seek(progress~)` clamps to `[0, 1]`; `1` completes, any smaller value
  leaves the player paused.
- `advance(frame~)` only moves while playing, ignores negative frame deltas,
  and clamps at the timeline duration.
- `is_active()` is true only while playing. `progress()` and `sample()` are
  readable in every state, so a paused or cancelled value can still be
  painted.

`Timeline::sample(progress)` is the pure form for callers that already own a
clock. `sample_elapsed(elapsed_ms)` converts time to progress, and
`progress_at(elapsed_ms)` exposes that conversion separately.

## Reduced motion

`Timeline::sample(..., reduced_motion=true)` and the track/player equivalents
resolve to the terminal sample immediately: progress is `1` and every track
holds its final value. A caller that honors reduced motion should also avoid
starting the player at all; the sampler flag is a deterministic safety net,
not a substitute for the preference decision.

## Frame budget

The runtime exposes a caller-owned driver hook:

```moonbit
runtime.set_timeline_driver(fn(frame) {
  if player.status() != @core.Playing {
    @runtime.TimelineTick::Idle
  } else {
    player.advance(frame=frame)
    if player.is_active() {
      @runtime.TimelineTick::Active
    } else {
      @runtime.TimelineTick::Completed
    }
  }
})
```

The tri-state result is the frame-budget boundary:

- `Idle`: the timeline did not advance. The runtime does not mark damage and
  does not request another frame. Paused, cancelled, completed, and
  never-started players stay here.
- `Active`: the timeline still needs frames. The runtime marks the root dirty
  and keeps the redraw latch.
- `Completed`: the terminal sample needs one paint, but the latch is released
  before that paint, so the host does not schedule a follow-up frame.

The driver runs once per `FrameTick`, which is itself driven by the host frame
pump. An active timeline keeps `needs_presentation()` true; once the timeline
settles, the scheduler returns to idle. Calling `clear_timeline_driver()`
drops the latch immediately. Explicit app state changes that alter the visible
sample should still request one redraw, exactly like any other model change.

## Boundaries and residual work

The runtime does not own track-to-element mapping, so an `Active` tick uses
full-root damage rather than a per-property damage rect. That is correct and
keeps tracks renderer-neutral, but a large tree pays more paint work than a
dedicated property animator would. Per-element animation bindings and
compositor-layer handoff remain follow-up work; this slice deliberately does
not add renderer-side animation or a global registry.
