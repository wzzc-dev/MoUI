# Plan: Spring physics for transitions and app-driven motion

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Give MoUI motion physical character and interruption continuity.
  The existing pipeline (`View::transition` / `View::presence` sampling a
  `TransitionSpec` into style modifiers, `ViewPaintPlan.animating` frame
  pumping) is time-eased only: four fixed `Easing` curves, no velocity, and an
  interruption restarts from zero. Apps need springs (underdamped bounce,
  critical settling) that survive target changes with velocity handoff.
- **Non-goals**: implicit per-property auto-tweening of arbitrary model fields
  (needs a runtime slot design + ADR), gesture-velocity wiring, timeline /
  keyframe system, renderer-side animation.

## Contract shape (`moui/core/animation.mbt`)

1. `SpringSpec` value type: `damping_ratio` (ζ; <1 underdamped, 1 critical,
   >1 overdamped) and `duration_ms` settle estimate, plus named presets
   (`gentle`, `snappy`, `bouncy`). Immutable, `Eq`/`Debug`/`ToJson` derived.
2. Closed-form curve: `spring_progress(spec, elapsed_ms) -> Double` —
   normalized unit-displacement spring solution; monotone for ζ ≥ 1, bounded
   overshoot for ζ < 1, exactly `1.0` at/after settle, respects reduced motion
   at the caller.
3. `TransitionSpec` gains an optional `spring : SpringSpec?` field with
   `TransitionSpec::with_spring(spring~)`; `sample_elapsed` and `presence`
   derive progress from the spring when present (falling back to duration +
   easing otherwise). `sample(progress)` keeps progress-based semantics.
4. Stateful interruptible solver for app-driven motion: `SpringState`
   (`value`, `velocity`) with `SpringState::new(value~)`,
   `advance(target~, frame~, spec~)` (semi-implicit Euler, velocity carries
   across target changes — the interruption handoff), and
   `settled(target~, spec~)`.
5. `moui/animation` facade re-exports `SpringSpec` / `SpringState`.

## Acceptance

- [x] Physics tests: ζ ≥ 1 curves are monotone and settle to exactly 1;
      ζ < 1 overshoots past 1 then returns; `advance` integrates deterministically
      for fixed frames and preserves velocity across a target change; settled
      detection holds at the target; `sample_elapsed` with a spring reaches
      the destination style and respects reduced motion.
- [x] `moui/animation` re-exports the new types.
- [x] `docs/canvas-and-custom-paint.md` animation section and the
      `View::transition` row in `docs/view-catalog.md` mention springs.
- [x] App-facing view-slot integration: `View::spring_offset`,
      `View::spring_opacity`, and `View::spring_scale` own their
      `SpringState` in a keyed `ViewStateSlot`; `FrameTick` advances by
      `now_ms - last_ms`; target changes keep velocity; paint samples offset /
      opacity / scale and reports `animating` only until settled; reduced
      motion jumps to the target with a static plan.
- [x] Deterministic view tests cover a 0 → 1 → 0.2 reversal, mid-flight
      sampling, velocity handoff, exact settling, static plans, reduced
      motion, rebuild survival, layout-pass survival, and per-key sibling
      isolation.
- [x] Runtime frame-pump test proves a settled spring stops requesting
      redraws and no later clock advance consumes a frame.
- [x] `docs/canvas-and-custom-paint.md` animation section and the modifier
      table in `docs/view-catalog.md` document the slot-owned spring path.
- [x] `moon info` + committed mbti diffs; api-surface budgets ratcheted with
      justification; static validators pass.

## Progress

| Date | Evidence |
|---|---|
| 2026-12-13 | P2 view-slot integration landed on `wzzc-dev/moui-spring-slot`: `moon test moui/core --target native` 235/235, `moon test moui/views --target native` 42/42, `moon test moui/runtime --target native` 287/287. New coverage: `core/spring_view_test.mbt` (deterministic reversal, settle/static plan, reduced motion, rebuild/key isolation) and `runtime/spring_frame_pump_test.mbt` (idle frame pump stops after settle). |
