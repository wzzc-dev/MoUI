///|
/// Structural vs sample revisions for repaint boundaries. A boundary whose
/// own paint wraps its content in `PushOpacity` is animating by sample only:
/// the flattened payload stays byte-identical across opacity samples, so the
/// structural `content_revision` must not advance and the damage must stay
/// localized. A content change inside the boundary is structural and bumps
/// the revision.

///|
/// A 100x40 repaint boundary at `x` whose paint emits `PushOpacity(o)` around
/// a black fill, reporting `animating` while `now_ms < settle_ms`. The opacity
/// sample is `0.25 + 0.75 * (now_ms / settle_ms)` clamped to 1.0.
fn structural_revision_boundary(
  key : String,
  _x : Double,
  settle_ms~ : Double,
  fill~ : @core.Color,
) -> @core.View[Unit] {
  runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(kind="StructuralRevisionBoundary", key=Some(key))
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
      let progress = (ctx.now_ms / settle_ms).clamp(min=0.0, max=1.0)
      let opacity = 0.25 + 0.75 * progress
      let moving = ctx.now_ms < settle_ms
      let overlay : Array[@core.DrawCommand] = []
      let plan : @core.ViewPaintPlan = {
        commands: [
          @core.PushOpacity(opacity),
          @core.FillRect(
            @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
            fill,
          ),
        ],
        child_layers: [],
        post_commands: [@core.PopOpacity],
        overlay_commands: overlay,
        repaint_boundary: true,
        animating: moving,
      }
      plan
    },
  )
}

///|
fn structural_revision_stage(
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
    identity=() => @core.ViewIdentity::new(kind="StructuralRevisionStage"),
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
fn structural_revision_runtime(build : () -> @core.View[Unit]) -> RuntimeState {
  let runtime = RuntimeState::new_view(
    root=build(),
    size=@core.Size::new(width=400.0, height=40.0),
  )
  runtime.set_root_builder(() => adapt_view_for_runtime(build(), _m => ()))
  ignore(runtime.layout())
  runtime.dispatch_event(Redraw(Explicit))
  ignore(runtime.build_draw_frame())
  runtime.advance_time(0.0)
  ignore(runtime.build_draw_frame())
  runtime.dispatch_event(Redraw(Explicit))
  runtime
}

///|
fn structural_revision_boundary_node(runtime : RuntimeState) -> RenderNode {
  let root = runtime.render_tree.root
  match root.children[0] {
    child => child
  }
}

///|
test "opacity samples keep the structural revision and localize damage" {
  let runtime = structural_revision_runtime(() => {
    structural_revision_stage([
      structural_revision_boundary(
        "fading",
        0.0,
        settle_ms=1000.0,
        fill=@core.Color::black(),
      ),
      damage_classification_paint_cell("static", false),
    ])
  })
  let node = structural_revision_boundary_node(runtime)
  assert_true(node.is_repaint_boundary)
  assert_eq(node.content_revision, 1)
  let spec = node.cached_layer_spec()
  guard spec is Some(first_spec) else {
    fail("repaint boundary must carry a retained layer spec")
  }
  // First paint: the sample is 0.25 (now_ms = 0), carried on the spec, not
  // baked into the payload.
  assert_eq(first_spec.sample_opacity, 0.25)
  match node.cached_draw_commands {
    Some(payload) =>
      assert_true(
        payload.iter().all(command => command is @core.FillRect(_, _)),
      )
    None => fail("repaint boundary must flatten a payload")
  }
  let rects_before = runtime.stats.element_damage_frames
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
      fail("opacity sample must localize, got full: \{reason}")
    Empty => fail("opacity sample must damage the boundary")
  }
  assert_eq(runtime.stats.element_damage_frames, rects_before + 1)
  // The sample advanced (opacity 0.25 -> 0.262) but the structural payload
  // did not change, so the revision stays at 1 and the spec carries the new
  // sample.
  let after = structural_revision_boundary_node(runtime)
  assert_eq(after.content_revision, 1)
  guard after.cached_layer_spec() is Some(second_spec) else {
    fail("repaint boundary must keep its retained layer spec")
  }
  assert_true(second_spec.sample_opacity > 0.25)
  assert_true(second_spec.sample_opacity < 1.0)
  assert_eq(second_spec.content_revision, 1)
}

///|
/// A 100x40 repaint boundary whose own paint wraps its content in a
/// translation sample that advances with `now_ms` (x = `now_ms / 50`, i.e.
/// 0.32 at 16 ms, 0.64 at 32 ms) and reports `animating` while
/// `now_ms < settle_ms`. Optionally also wraps the content in a
/// `PushOpacity` sample, in the nesting order `PushTransform` outside
/// `PushOpacity`.
fn structural_revision_transform_boundary(
  key : String,
  settle_ms~ : Double,
  opacity_sample~ : Bool = false,
) -> @core.View[Unit] {
  runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(kind="StructuralRevisionTransform", key=Some(key))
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
      let progress = (ctx.now_ms / settle_ms).clamp(min=0.0, max=1.0)
      let shift = 32.0 * progress
      let moving = ctx.now_ms < settle_ms
      let fill = @core.FillRect(
        @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
        @core.Color::black(),
      )
      let (commands, post_commands) = if opacity_sample {
        (
          [
            @core.PushTransform(
              @core.Transform2D::translation(dx=shift, dy=0.0),
            ),
            @core.PushOpacity(0.25 + 0.75 * progress),
            fill,
          ],
          [@core.PopOpacity, @core.PopTransform],
        )
      } else {
        (
          [
            @core.PushTransform(
              @core.Transform2D::translation(dx=shift, dy=0.0),
            ),
            fill,
          ],
          [@core.PopTransform],
        )
      }
      let plan : @core.ViewPaintPlan = {
        commands,
        child_layers: [],
        post_commands,
        overlay_commands: [],
        repaint_boundary: true,
        animating: moving,
      }
      plan
    },
  )
}

///|
/// The `BeginRetainedLayer` spec for a boundary's layer cache key, or `None`
/// when the frame does not declare it.
fn frame_retained_spec(
  frame : @core.DrawFrame,
  key : String,
) -> @core.RetainedLayerSpec? {
  for command in frame.commands {
    match command {
      @core.BeginRetainedLayer(spec) => if spec.key == key { return Some(spec) }
      _ => ()
    }
  }
  None
}

///|
test "transform samples keep the structural revision and stay out of the payload" {
  let runtime = structural_revision_runtime(() => {
    structural_revision_stage([
      structural_revision_transform_boundary("shifting", settle_ms=1000.0),
      damage_classification_paint_cell("static", false),
    ])
  })
  let node = structural_revision_boundary_node(runtime)
  assert_true(node.is_repaint_boundary)
  assert_eq(node.content_revision, 1)
  guard node.cached_layer_spec() is Some(first_spec) else {
    fail("repaint boundary must carry a retained layer spec")
  }
  // First paint at now_ms = 0: identity sample, still carried on the spec.
  assert_true(first_spec.sample_transform.a == 1.0)
  assert_eq(first_spec.sample_transform.tx, 0.0)
  match node.cached_draw_commands {
    Some(payload) =>
      assert_true(
        payload.iter().all(command => command is @core.FillRect(_, _)),
        msg="payload must not embed the sample PushTransform/PopTransform",
      )
    None => fail("repaint boundary must flatten a payload")
  }
  runtime.advance_time(16.0)
  ignore(runtime.build_draw_frame())
  let after = structural_revision_boundary_node(runtime)
  assert_eq(after.content_revision, 1)
  guard after.cached_layer_spec() is Some(second_spec) else {
    fail("repaint boundary must keep its retained layer spec")
  }
  assert_eq(second_spec.content_revision, 1)
  assert_eq(second_spec.sample_transform.tx, 0.512)
  // The paint bounds fold the sample transform so damage stays sound.
  assert_eq(after.paint_bounds.origin.x, -0.488)
  assert_eq(after.paint_bounds.size.width, 102.0)
}

///|
test "combined opacity and transform samples stay out of the payload" {
  let runtime = structural_revision_runtime(() => {
    structural_revision_stage([
      structural_revision_transform_boundary(
        "shifting-fading",
        settle_ms=1000.0,
        opacity_sample=true,
      ),
      damage_classification_paint_cell("static", false),
    ])
  })
  let node = structural_revision_boundary_node(runtime)
  assert_eq(node.content_revision, 1)
  guard node.cached_layer_spec() is Some(first_spec) else {
    fail("repaint boundary must carry a retained layer spec")
  }
  assert_eq(first_spec.sample_opacity, 0.25)
  assert_eq(first_spec.sample_transform.tx, 0.0)
  match node.cached_draw_commands {
    Some(payload) =>
      assert_true(
        payload.iter().all(command => command is @core.FillRect(_, _)),
        msg="payload must not embed sample scope commands",
      )
    None => fail("repaint boundary must flatten a payload")
  }
  runtime.advance_time(32.0)
  ignore(runtime.build_draw_frame())
  let after = structural_revision_boundary_node(runtime)
  assert_eq(after.content_revision, 1)
  guard after.cached_layer_spec() is Some(second_spec) else {
    fail("repaint boundary must keep its retained layer spec")
  }
  assert_eq(second_spec.content_revision, 1)
  assert_eq(second_spec.sample_transform.tx, 1.024)
  assert_eq(second_spec.sample_opacity, 0.274)
}

///|
test "inner sample changes do not bump the outer boundary structural revision" {
  // Outer boundary with a plain fill; inner boundary (child) animates by
  // opacity sample only. The outer payload embeds the inner
  // `BeginRetainedLayer`, whose spec must be stored sample-normalized so an
  // inner sample change is not an outer structural change.
  let inner = structural_revision_boundary(
    "inner-fading",
    0.0,
    settle_ms=1000.0,
    fill=@core.Color::blue(),
  )
  let outer = runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(kind="StructuralRevisionOuter", key=Some("outer"))
    },
    declaration=() => @core.ViewDeclaration::constant(),
    children=() => [inner],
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
    paint=_ctx => { ..@core.ViewPaintPlan::empty(), repaint_boundary: true, },
  )
  let runtime = structural_revision_runtime(() => {
    structural_revision_stage([
      outer,
      damage_classification_paint_cell("static", false),
    ])
  })
  let outer_node = structural_revision_boundary_node(runtime)
  assert_true(outer_node.is_repaint_boundary)
  assert_eq(outer_node.content_revision, 1)
  let inner_node = outer_node.children[0]
  assert_true(inner_node.is_repaint_boundary)
  assert_eq(inner_node.content_revision, 1)
  guard inner_node.cached_layer_spec() is Some(first_inner) else {
    fail("inner boundary must carry a retained layer spec")
  }
  assert_eq(first_inner.sample_opacity, 0.25)
  match outer_node.cached_draw_commands {
    Some(payload) => {
      let embedded = payload.filter(command => {
        command is @core.BeginRetainedLayer(_)
      })
      assert_eq(embedded.length(), 1)
      match embedded[0] {
        @core.BeginRetainedLayer(spec) => {
          assert_eq(spec.key, inner_node.layer_cache_key.unwrap_or(""))
          assert_eq(spec.content_revision, 1)
          assert_eq(spec.sample_opacity, 1.0)
        }
        _ => fail("embedded command must be BeginRetainedLayer")
      }
    }
    None => fail("outer boundary must flatten a payload")
  }
  runtime.advance_time(16.0)
  let frame = runtime.build_draw_frame()
  // The outer structural revision stays at 1, and the frame stream carries
  // the inner live sample (0.262) via the nested spec rewrite.
  let outer_after = structural_revision_boundary_node(runtime)
  assert_eq(outer_after.content_revision, 1)
  let inner_after = outer_after.children[0]
  assert_eq(inner_after.content_revision, 1)
  guard inner_after.cached_layer_spec() is Some(second_inner) else {
    fail("inner boundary must keep its retained layer spec")
  }
  assert_true(second_inner.sample_opacity > 0.25)
  let key = inner_after.layer_cache_key.unwrap_or("")
  guard frame_retained_spec(frame, key) is Some(live_spec) else {
    fail("frame must declare the nested retained layer")
  }
  assert_eq(live_spec.sample_opacity, second_inner.sample_opacity)
  assert_eq(live_spec.content_revision, 1)
}

///|
test "a child's own transform scope is not mistaken for a boundary sample" {
  // The child paints its own `PushTransform` around its fill; the boundary
  // itself paints no scope. The child pair must stay in the payload, not be
  // extracted as a boundary sample.
  let child = runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(
        kind="StructuralRevisionScopedChild",
        key=Some("scoped"),
      )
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
      let plan : @core.ViewPaintPlan = {
        commands: [
          @core.PushTransform(@core.Transform2D::translation(dx=4.0, dy=0.0)),
          @core.FillRect(
            @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
            @core.Color::black(),
          ),
        ],
        child_layers: [],
        post_commands: [@core.PopTransform],
        overlay_commands: [],
        repaint_boundary: false,
        animating: false,
      }
      plan
    },
  )
  let runtime = structural_revision_runtime(() => {
    structural_revision_stage([
      runtime_wb_fixture_view(
        identity=() => {
          @core.ViewIdentity::new(
            kind="StructuralRevisionPlainBoundary",
            key=Some("plain"),
          )
        },
        declaration=() => @core.ViewDeclaration::constant(),
        children=() => [child],
        child_constraints=_constraints => {
          @core.Constraints::tight(@core.Size::new(width=100.0, height=40.0))
        },
        layout=ctx => {
          @core.ViewLayoutResult::new(
            size=ctx.constraints.constrain(
              @core.Size::new(width=100.0, height=40.0),
            ),
            child_frames=[
              @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
            ],
          )
        },
        paint=_ctx => {
          ..@core.ViewPaintPlan::empty(),
          repaint_boundary: true,
        },
      ),
      damage_classification_paint_cell("static", false),
    ])
  })
  let node = structural_revision_boundary_node(runtime)
  assert_eq(node.content_revision, 1)
  guard node.cached_layer_spec() is Some(spec) else {
    fail("repaint boundary must carry a retained layer spec")
  }
  assert_eq(spec.sample_transform.tx, 0.0)
  match node.cached_draw_commands {
    Some(payload) =>
      assert_true(
        payload.iter().any(command => command is @core.PushTransform(_)),
        msg="child scope must stay baked into the payload",
      )
    None => fail("repaint boundary must flatten a payload")
  }
}

///|
test "content change inside a repaint boundary bumps the structural revision" {
  let fill = Ref(@core.Color::black())
  let boundary = runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(kind="StructuralRevisionFill", key=Some("fill"))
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
      // Animating paint bypasses the render cache so the Ref-driven fill
      // change reaches the boundary payload on the next paint pass.
      @core.ViewPaintPlan::animating_commands([
        @core.FillRect(
          @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
          fill.val,
        ),
      ])
    },
  )
  // The inner fill view is not itself a repaint boundary; the wrapper
  // around it is, so the fill change lands in the wrapper's payload.
  let runtime = structural_revision_runtime(() => {
    structural_revision_stage([
      runtime_wb_fixture_view(
        identity=() => {
          @core.ViewIdentity::new(
            kind="StructuralRevisionBoundaryFill",
            key=Some("boundary-fill"),
          )
        },
        declaration=() => @core.ViewDeclaration::constant(),
        children=() => [boundary],
        child_constraints=_constraints => {
          @core.Constraints::tight(@core.Size::new(width=100.0, height=40.0))
        },
        layout=ctx => {
          @core.ViewLayoutResult::new(
            size=ctx.constraints.constrain(
              @core.Size::new(width=100.0, height=40.0),
            ),
            child_frames=[
              @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0),
            ],
          )
        },
        paint=_ctx => {
          ..@core.ViewPaintPlan::empty(),
          repaint_boundary: true,
        },
      ),
      damage_classification_paint_cell("static", false),
    ])
  })
  let first = structural_revision_boundary_node(runtime)
  assert_true(first.is_repaint_boundary)
  assert_eq(first.content_revision, 1)
  fill.val = @core.Color::blue()
  runtime.dirty.needs_paint = true
  ignore(runtime.build_draw_frame())
  let second = structural_revision_boundary_node(runtime)
  assert_eq(second.content_revision, 2)
}
