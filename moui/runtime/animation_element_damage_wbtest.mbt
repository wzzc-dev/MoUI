///|
/// Element-granular damage for animation ticks. A `FrameTick` used to mark
/// the root dirty, so every animation frame damaged the whole surface even
/// when only one leaf was moving. These fixtures pin the narrower contract:
/// the previous render tree's `paint_animating` owners carry the damage, a
/// consumer with no animating owner falls back to the full root, and a
/// settled timeline paints once and goes idle.

///|
/// A 100x40 cell at `x` whose paint reads the clock and reports
/// `animating` while `now_ms < settle_ms`, then paints statically.
fn animation_damage_animating_cell(
  key : String,
  _x : Double,
  settle_ms~ : Double,
) -> @core.View[Unit] {
  runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(kind="AnimationDamageCell", key=Some(key))
    },
    declaration=() => @core.ViewDeclaration::constant(),
    layout=ctx => {
      @core.ViewLayoutResult::new(
        size=ctx.constraints.constrain(
          @core.Size::new(width=100.0, height=40.0),
        ),
      )
    },
    paint=ctx => {
      let moving = ctx.now_ms < settle_ms
      let color = if moving {
        @core.Color::rgba(r=1.0, g=0.0, b=0.0)
      } else {
        @core.Color::blue()
      }
      if moving {
        @core.ViewPaintPlan::animating_commands([
          FillRect(
            @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
            color,
          ),
        ])
      } else {
        @core.ViewPaintPlan::commands([
          FillRect(
            @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
            color,
          ),
        ])
      }
    },
  )
}

///|
fn animation_damage_stage(
  children : Array[@core.View[Unit]],
) -> @core.View[Unit] {
  let frames : Array[@core.Rect] = []
  for index, _child in children {
    frames.push(
      @core.Rect::new(
        x=100.0 * index.to_double(),
        y=0.0,
        width=100.0,
        height=40.0,
      ),
    )
  }
  runtime_wb_fixture_view(
    identity=() => @core.ViewIdentity::new(kind="AnimationDamageStage"),
    declaration=() => @core.ViewDeclaration::constant(),
    children=() => children.copy(),
    child_constraints=_constraints => {
      @core.Constraints::tight(@core.Size::new(width=100.0, height=40.0))
    },
    layout=ctx => {
      @core.ViewLayoutResult::new(
        size=ctx.constraints.constrain(
          @core.Size::new(width=400.0, height=40.0),
        ),
        child_frames=frames,
      )
    },
  )
}

///|
fn animation_damage_runtime(build : () -> @core.View[Unit]) -> RuntimeState {
  let runtime = RuntimeState::new_view(
    root=build(),
    size=@core.Size::new(width=400.0, height=40.0),
  )
  runtime.set_root_builder(() => adapt_view_for_runtime(build(), _m => ()))
  runtime
}

///|
/// Build the initial frame, prime the clock, and present once so the
/// runtime starts the test settled: no pending paint or redraw, the last
/// damage is the initial full frame, and the previous render tree records
/// which elements reported an animating sample.
fn animation_damage_tick_runtime(
  build : () -> @core.View[Unit],
) -> RuntimeState {
  let runtime = animation_damage_runtime(build)
  ignore(runtime.layout())
  runtime.dispatch_event(Redraw(Explicit))
  ignore(runtime.build_draw_frame())
  // Prime the clock so the first tick carries a real delta. The tick itself
  // re-dirties the animating leaves, so consume that pass and present it.
  runtime.advance_time(0.0)
  ignore(runtime.build_draw_frame())
  runtime.dispatch_event(Redraw(Explicit))
  runtime
}

///|
/// A timeline driver that stays `Active` for `active_ticks` ticks and then
/// reports `Completed` once. Counting ticks in a Ref keeps the driver a pure
/// clock, the same shape real callers use with a `TimelinePlayer`.
fn animation_damage_driver(
  active_ticks : Ref[Int32],
  remaining~ : Int32,
) -> (Frame) -> TimelineTick {
  fn(_frame) {
    if active_ticks.val < remaining {
      active_ticks.val = active_ticks.val + 1
      Active
    } else {
      Completed
    }
  }
}

///|
test "timeline tick damages only the animating leaf" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_damage_animating_cell("leaf", 0.0, settle_ms=1000.0),
      damage_classification_paint_cell("static-a", false),
      damage_classification_paint_cell("static-b", false),
    ])
  })
  let rects_before = runtime.stats.element_damage_frames
  let full_before = runtime.stats.element_damage_full_frames
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=2),
  )
  runtime.advance_time(16.0)
  let frame = runtime.build_draw_frame()
  match frame.damage {
    Rects(rects) => {
      let leaf = @core.Point::new(x=50.0, y=20.0)
      let static_a = @core.Point::new(x=150.0, y=20.0)
      let static_b = @core.Point::new(x=250.0, y=20.0)
      assert_true(rects.any(rect => rect.inflate(1.0).contains(leaf)))
      assert_false(rects.any(rect => rect.inflate(1.0).contains(static_a)))
      assert_false(rects.any(rect => rect.inflate(1.0).contains(static_b)))
    }
    FullSurface(reason) =>
      fail(
        "expected element damage for the animating leaf, got full: \{reason}",
      )
    Empty => fail("an active timeline tick must damage the animating leaf")
  }
  assert_eq(runtime.stats.element_damage_frames, rects_before + 1)
  assert_eq(runtime.stats.element_damage_full_frames, full_before)
}

///|
test "timeline tick falls back to the full root without an animating owner" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      damage_classification_paint_cell("quiet-a", false),
      damage_classification_paint_cell("quiet-b", false),
    ])
  })
  let full_before = runtime.stats.element_damage_full_frames
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
  let frame = runtime.build_draw_frame()
  assert_true(frame.damage is FullSurface(_))
  assert_eq(runtime.stats.element_damage_full_frames, full_before + 1)
  assert_eq(
    frame.damage.full_reason(),
    "timeline driver has no animating elements",
  )
}

///|
test "timeline completion paints the terminal sample once and goes idle" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_damage_animating_cell("leaf", 0.0, settle_ms=32.0),
      damage_classification_paint_cell("static", false),
    ])
  })
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  // First tick: Active, the leaf is damaged and still moving.
  runtime.advance_time(16.0)
  let active = runtime.build_draw_frame()
  assert_true(active.damage is Rects(_))
  assert_true(runtime.animfocus.timeline_active)
  // Present the active frame before the terminal tick.
  runtime.dispatch_event(Redraw(Explicit))
  // Second tick: Completed, and `now_ms` reaches the settle point, so the
  // terminal sample paints statically and the animation latches off.
  runtime.advance_time(32.0)
  let terminal = runtime.build_draw_frame()
  assert_true(terminal.damage is Rects(_))
  assert_false(runtime.animfocus.timeline_active)
  assert_false(runtime.animfocus.active_animations)
  // Present the terminal frame; a further Idle tick must not re-damage.
  runtime.dispatch_event(Redraw(Explicit))
  runtime.animfocus.timeline_driver = Some(fn(_frame) { Idle })
  runtime.advance_time(48.0)
  assert_false(runtime.dirty.needs_paint)
  assert_false(runtime.dirty.needs_redraw)
}

///|
test "idle timeline driver never dirties the frame" {
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([damage_classification_paint_cell("idle", false)])
  })
  runtime.animfocus.timeline_driver = Some(fn(_frame) { Idle })
  runtime.advance_time(16.0)
  assert_false(runtime.dirty.needs_paint)
  assert_false(runtime.dirty.needs_redraw)
  assert_false(runtime.animfocus.timeline_active)
  let frame = runtime.build_draw_frame()
  assert_true(frame.damage is Empty)
}

///|
test "static siblings keep their render cache hits during an animation tick" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_damage_animating_cell("leaf", 0.0, settle_ms=1000.0),
      damage_classification_paint_cell("static-a", false),
      damage_classification_paint_cell("static-b", false),
    ])
  })
  let hits_before = runtime.element_tree.root.inspector_render_cache_hits()
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
  ignore(runtime.build_draw_frame())
  let hits_after = runtime.element_tree.root.inspector_render_cache_hits()
  // Both static siblings must be served from their render caches on the
  // animation frame; only the animating leaf repaints.
  assert_true(hits_after > hits_before)
}

///|
test "parent and child animations both enter the damage" {
  // A parent whose own paint animates while a child animates too: the
  // child's bounds alone would miss the parent's own pixels, so both ids
  // must be collected.
  let parent = runtime_wb_fixture_view(
    identity=() => @core.ViewIdentity::new(kind="AnimationDamageParent"),
    declaration=() => @core.ViewDeclaration::constant(),
    children=() => {
      [animation_damage_animating_cell("child", 0.0, settle_ms=1000.0)]
    },
    child_constraints=_constraints => {
      @core.Constraints::tight(@core.Size::new(width=100.0, height=40.0))
    },
    layout=ctx => {
      @core.ViewLayoutResult::new(
        size=ctx.constraints.constrain(
          @core.Size::new(width=100.0, height=40.0),
        ),
        child_frames=[@core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0)],
      )
    },
    paint=ctx => {
      @core.ViewPaintPlan::animating_commands([
        FillRect(ctx.frame, @core.Color::rgba(r=1.0, g=0.0, b=0.0)),
      ])
    },
  )
  let ticks = Ref(0)
  // A 200x40 surface with a static sibling keeps the 100x40 animation
  // union under the 0.6 surface-area threshold of `DamageRegion::from_rects`,
  // so a localized frame is representable at all.
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      parent,
      damage_classification_paint_cell("static", false),
    ])
  })
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
  let ids = runtime.render_tree.animating_element_ids()
  // The parent and its child are distinct elements; the previous tree must
  // expose both as animating owners.
  assert_eq(ids.length(), 2)
  let frame = runtime.build_draw_frame()
  match frame.damage {
    Rects(rects) => {
      assert_true(
        rects.any(rect => {
          rect.inflate(1.0).contains(@core.Point::new(x=50.0, y=20.0))
        }),
      )
      assert_false(
        rects.any(rect => {
          rect.inflate(1.0).contains(@core.Point::new(x=150.0, y=20.0))
        }),
      )
    }
    FullSurface(reason) =>
      fail("parent and child animation must localize, got full: \{reason}")
    Empty => fail("parent and child animation must damage their bounds")
  }
}

///|
test "element damage counters and DevTools summary expose localized frames" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_damage_animating_cell("leaf", 0.0, settle_ms=1000.0),
      damage_classification_paint_cell("static", false),
    ])
  })
  let rects_before = runtime.stats.element_damage_frames
  let full_before = runtime.stats.element_damage_full_frames
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
  ignore(runtime.build_draw_frame())
  assert_eq(runtime.stats.element_damage_frames, rects_before + 1)
  assert_eq(runtime.stats.element_damage_full_frames, full_before)
  let snapshot = runtime_inspector_snapshot_from_state(
    runtime,
    ProgramRuntimeSnapshot::empty(),
  )
  let dirty = snapshot.dirty_state()
  assert_eq(dirty.damage_kind(), "rects")
  assert_true(dirty.damage_rect_count() > 0)
  // The animating leaf is 100x40; the summed area must cover it and stay
  // well under the full 400x40 surface.
  assert_true(dirty.damage_area() >= 4000.0)
  assert_true(dirty.damage_area() < 16000.0)
  assert_eq(dirty.damage_full_reason(), "")
}
