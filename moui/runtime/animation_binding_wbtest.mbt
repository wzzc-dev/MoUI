///|
/// Element bindings for clock consumers that never report
/// `ViewPaintPlan.animating`. A bound target damages locally on timeline
/// ticks; an unbound consumer keeps the fail-closed full-root fallback,
/// and `frame_pump` delivers ticks to every own-paint owner, not just the
/// deepest one.

///|
/// A 100x40 cell whose paint never reports `animating`: it reads the
/// clock only through the driver, the shape a layout- or state-driven
/// consumer takes. Keyed so a binding can name it.
fn animation_binding_quiet_cell(key : String) -> @core.View[Unit] {
  runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(kind="AnimationBindingCell", key=Some(key))
    },
    declaration=() => @core.ViewDeclaration::constant(),
    layout=ctx => {
      @core.ViewLayoutResult::new(
        size=ctx.constraints.constrain(
          @core.Size::new(width=100.0, height=40.0),
        ),
      )
    },
    paint=_ctx => {
      @core.ViewPaintPlan::commands([
        FillRect(
          @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
          @core.Color::blue(),
        ),
      ])
    },
  )
}

///|
test "bound target damages locally without a paint_animating owner" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_binding_quiet_cell("bound-target"),
      damage_classification_paint_cell("static", false),
    ])
  })
  // The consumer never reports `animating`, so the previous render tree
  // has no owner; only the binding can localize the tick.
  assert_eq(runtime.render_tree.animating_element_ids().length(), 0)
  runtime.animfocus.animation_bindings["consumer"] = "bound-target"
  let rects_before = runtime.stats.element_damage_frames
  let full_before = runtime.stats.element_damage_full_frames
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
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
      fail("bound target must localize, got full: \{reason}")
    Empty => fail("bound target must damage its bounds")
  }
  assert_eq(runtime.stats.element_damage_frames, rects_before + 1)
  assert_eq(runtime.stats.element_damage_full_frames, full_before)
}

///|
test "binding to an unknown key falls back to the full root" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_binding_quiet_cell("quiet"),
      damage_classification_paint_cell("static", false),
    ])
  })
  runtime.animfocus.animation_bindings["consumer"] = "missing-key"
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
  let frame = runtime.build_draw_frame()
  assert_true(frame.damage is FullSurface(_))
  assert_eq(
    frame.damage.full_reason(),
    "timeline driver has no animating elements",
  )
}

///|
test "unbinding restores the full-root fallback" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_binding_quiet_cell("bound-target"),
      damage_classification_paint_cell("static", false),
    ])
  })
  runtime.animfocus.animation_bindings["consumer"] = "bound-target"
  runtime.animfocus.animation_bindings.remove("consumer")
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
  let frame = runtime.build_draw_frame()
  assert_true(frame.damage is FullSurface(_))
}

///|
test "paint_animating owners take precedence over bindings" {
  let ticks = Ref(0)
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      animation_damage_animating_cell("leaf", 0.0, settle_ms=1000.0),
      animation_binding_quiet_cell("bound-target"),
      damage_classification_paint_cell("static", false),
    ])
  })
  // The binding names the quiet cell, but the animating leaf already
  // carries evidence; the tick must damage the leaf only.
  runtime.animfocus.animation_bindings["consumer"] = "bound-target"
  runtime.animfocus.timeline_driver = Some(
    animation_damage_driver(ticks, remaining=1),
  )
  runtime.advance_time(16.0)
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
      fail("animating leaf must localize, got full: \{reason}")
    Empty => fail("animating leaf must damage its bounds")
  }
}

///|
test "frame pump delivers ticks to parent and child own-paint owners" {
  // A parent whose own paint animates while a child animates too: both
  // own pixels and both consume the clock, so both must receive the
  // dispatched FrameTick, not only the deepest node.
  let parent_ticks = Ref(0)
  let parent = runtime_wb_fixture_view(
    identity=() => @core.ViewIdentity::new(kind="FramePumpParent"),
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
    event=ctx => {
      match ctx.event {
        FrameTick(_) => {
          parent_ticks.val = parent_ticks.val + 1
          {
            ..@core.ViewEventResult::ignored(),
            changed: true,
            dirty: ViewPaintDirty,
          }
        }
        _ => @core.ViewEventResult::ignored()
      }
    },
  )
  let runtime = animation_damage_tick_runtime(() => {
    animation_damage_stage([
      parent,
      damage_classification_paint_cell("static", false),
    ])
  })
  // The previous tree records both owners, so the pump must target both.
  let targets = runtime.render_tree.animating_element_ids()
  assert_eq(targets.length(), 2)
  // The priming tick already delivered once; a further tick while
  // animations are active must deliver to the parent again, and the
  // frame must stay localized.
  let ticks_before = parent_ticks.val
  let full_before = runtime.stats.element_damage_full_frames
  runtime.advance_time(16.0)
  assert_eq(parent_ticks.val, ticks_before + 1)
  let frame = runtime.build_draw_frame()
  assert_true(frame.damage is Rects(_))
  assert_eq(runtime.stats.element_damage_full_frames, full_before)
}
