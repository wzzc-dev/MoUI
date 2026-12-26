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
