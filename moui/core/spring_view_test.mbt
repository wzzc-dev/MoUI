///|
/// App-facing spring property animation: frame ticks advance a slot-owned
/// `SpringState`, target changes hand the current velocity to the new target,
/// paint samples the slot, and settled/reduced-motion plans stay static.

///|
struct SpringTestLeaf {}

///|
impl @core.ViewNode for SpringTestLeaf with fn identity(_self) {
  @core.ViewIdentity::new(kind="spring-test-leaf")
}

///|
impl @core.ViewNode for SpringTestLeaf with fn layout(_self, ctx) {
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(@core.Size::new(width=100.0, height=100.0)),
  )
}

///|
fn spring_test_leaf() -> @core.View[Unit] {
  @core.View::from_node(SpringTestLeaf::{ })
}

///|
fn spring_test_state() -> @core.ViewStateContext {
  {
    focused: false,
    hovered: false,
    pressed: false,
    selected: false,
    checked: false,
    expanded: false,
    disabled: false,
    slots: @core.ViewStateSlots::empty(),
  }
}

///|
fn spring_test_paint_ctx(
  state~ : @core.ViewStateContext,
  now_ms~ : Double,
) -> @core.ViewPaintContext {
  {
    frame: @core.Rect::new(x=0.0, y=0.0, width=100.0, height=100.0),
    child_frames: [@core.Rect::new(x=0.0, y=0.0, width=100.0, height=100.0)],
    focused: false,
    state,
    text_control: {
      caret: 0,
      selection: None,
      text_selection_anchor: None,
      goal_column: None,
      reveal: None,
      text_selection_origin: None,
      composition: None,
      composition_cursor: None,
      undo_stack: [],
      redo_stack: [],
    },
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
    now_ms,
  }
}

///|
fn spring_test_event_ctx(
  state~ : @core.ViewStateContext,
  now_ms~ : Double,
) -> @core.ViewEventContext {
  {
    frame: @core.Rect::new(x=0.0, y=0.0, width=100.0, height=100.0),
    child_frames: [@core.Rect::new(x=0.0, y=0.0, width=100.0, height=100.0)],
    event: @core.FrameTick(@core.Frame::new(time_ms=now_ms, delta_ms=16.0)),
    phase: @core.EventPhase::Target,
    focused: false,
    state,
    text_control: {
      caret: 0,
      selection: None,
      text_selection_anchor: None,
      goal_column: None,
      reveal: None,
      text_selection_origin: None,
      composition: None,
      composition_cursor: None,
      undo_stack: [],
      redo_stack: [],
    },
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
    now_ms,
  }
}

///|
fn spring_test_advance(
  view~ : @core.View[Unit],
  state~ : @core.ViewStateContext,
  now_ms~ : Double,
) -> @core.ViewStateContext {
  let result = view.event(spring_test_event_ctx(state~, now_ms~))
  match result.state {
    Some(state) => state
    None => state
  }
}

///|
fn spring_test_offset(plan : @core.ViewPaintPlan) -> (Double, Double) {
  let mut x = 0.0
  let mut y = 0.0
  for command in plan.commands {
    match command {
      @core.PushTransform(transform) => {
        x = transform.tx
        y = transform.ty
      }
      _ => ()
    }
  }
  (x, y)
}

///|
fn spring_test_scale(plan : @core.ViewPaintPlan) -> (Double, Double) {
  let mut x = 1.0
  let mut y = 1.0
  for command in plan.commands {
    match command {
      @core.PushTransform(transform) => {
        x = transform.a
        y = transform.d
      }
      _ => ()
    }
  }
  (x, y)
}

///|
fn spring_test_opacity(plan : @core.ViewPaintPlan) -> Double {
  let mut opacity = -1.0
  for command in plan.commands {
    match command {
      @core.PushOpacity(value) => opacity = value
      _ => ()
    }
  }
  opacity
}

///|
fn spring_test_layout_ctx(
  state~ : @core.ViewStateContext,
) -> @core.ViewLayoutContext {
  {
    constraints: @core.Constraints::loose(
      @core.Size::new(width=100.0, height=100.0),
    ),
    child_sizes: [@core.Size::new(width=100.0, height=100.0)],
    child_flex_weights: [0.0],
    state,
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
  }
}

///|
test "spring offset advances, carries velocity, and retargets without reset" {
  let spec = @core.SpringSpec::bouncy()
  let view : @core.View[Unit] = spring_test_leaf().spring_offset(
    dx=0.0,
    dy=0.0,
    spec~,
    key="hero",
  )
  let mut state = spring_test_state()
  let initial = view.paint(spring_test_paint_ctx(state~, now_ms=0.0))
  assert_false(initial.animating)
  assert_eq(spring_test_offset(initial).0, 0.0)
  let target : @core.View[Unit] = spring_test_leaf().spring_offset(
    dx=1.0,
    dy=0.0,
    spec~,
    key="hero",
  )
  let start = target.paint(spring_test_paint_ctx(state~, now_ms=0.0))
  assert_true(start.animating)
  assert_eq(spring_test_offset(start).0, 0.0)
  for index in 0..<6 {
    state = spring_test_advance(
      view=target,
      state~,
      now_ms=(index + 1).to_double() * 16.0,
    )
  }
  let mid = target.paint(spring_test_paint_ctx(state~, now_ms=96.0))
  assert_true(mid.animating)
  let mid_x = spring_test_offset(mid).0
  assert_true(mid_x > 0.0 && mid_x < 1.0)
  // Reverse toward 0.2 while the spring is still moving: the next sample must
  // keep the old momentum, so the value does not collapse back to zero.
  let reverse : @core.View[Unit] = spring_test_leaf().spring_offset(
    dx=0.2,
    dy=0.0,
    spec~,
    key="hero",
  )
  let pending = reverse.paint(spring_test_paint_ctx(state~, now_ms=96.0))
  assert_true(pending.animating)
  assert_eq(spring_test_offset(pending).0, mid_x)
  state = spring_test_advance(view=reverse, state~, now_ms=112.0)
  let after = reverse.paint(spring_test_paint_ctx(state~, now_ms=112.0))
  let after_x = spring_test_offset(after).0
  assert_true(after_x > mid_x - 0.01)
  // The reversed spring eventually settles exactly at the new target.
  let mut peak = after_x
  for index in 1..<300 {
    state = spring_test_advance(
      view=reverse,
      state~,
      now_ms=112.0 + index.to_double() * 16.0,
    )
    let sample = spring_test_offset(
        reverse.paint(spring_test_paint_ctx(state~, now_ms=112.0 + 16.0)),
      ).0
    peak = peak.max(sample)
  }
  let settled = reverse.paint(spring_test_paint_ctx(state~, now_ms=5_000.0))
  assert_false(settled.animating)
  assert_eq(spring_test_offset(settled).0, 0.2)
  assert_true(peak > 0.2)
}

///|
test "spring offset settles to a static plan" {
  let spec = @core.SpringSpec::snappy()
  let view : @core.View[Unit] = spring_test_leaf().spring_offset(
    dx=240.0,
    dy=-40.0,
    spec~,
    key="settle",
  )
  let mut state = spring_test_state()
  for index in 0..<200 {
    state = spring_test_advance(
      view~,
      state~,
      now_ms=(index + 1).to_double() * 16.0,
    )
  }
  let plan = view.paint(spring_test_paint_ctx(state~, now_ms=3_200.0))
  assert_false(plan.animating)
  let (x, y) = spring_test_offset(plan)
  assert_eq(x, 240.0)
  assert_eq(y, -40.0)
  // A settled spring at the same target produces no further motion.
  let again = view.paint(spring_test_paint_ctx(state~, now_ms=4_000.0))
  assert_false(again.animating)
  assert_eq(spring_test_offset(again), (240.0, -40.0))
}

///|
test "spring opacity samples clamped values and settles static" {
  let spec = @core.SpringSpec::gentle()
  let view : @core.View[Unit] = spring_test_leaf().spring_opacity(
    target=1.0,
    spec~,
    key="fade",
  )
  let mut state = spring_test_state()
  let start = view.paint(spring_test_paint_ctx(state~, now_ms=0.0))
  assert_true(start.animating)
  assert_eq(spring_test_opacity(start), 0.0)
  for index in 0..<8 {
    state = spring_test_advance(
      view~,
      state~,
      now_ms=(index + 1).to_double() * 16.0,
    )
  }
  let mid = view.paint(spring_test_paint_ctx(state~, now_ms=128.0))
  assert_true(mid.animating)
  let mid_opacity = spring_test_opacity(mid)
  assert_true(mid_opacity > 0.0 && mid_opacity < 1.0)
  for index in 8..<200 {
    state = spring_test_advance(
      view~,
      state~,
      now_ms=(index + 1).to_double() * 16.0,
    )
  }
  let settled = view.paint(spring_test_paint_ctx(state~, now_ms=3_200.0))
  assert_false(settled.animating)
  assert_eq(spring_test_opacity(settled), 1.0)
}

///|
test "spring scale samples both axes and honors reduced motion" {
  let spec = @core.SpringSpec::bouncy()
  let view : @core.View[Unit] = spring_test_leaf().spring_scale(
    sx=1.4,
    sy=0.8,
    spec~,
    key="scale",
  )
  let mut state = spring_test_state()
  for index in 0..<5 {
    state = spring_test_advance(
      view~,
      state~,
      now_ms=(index + 1).to_double() * 16.0,
    )
  }
  let mid = view.paint(spring_test_paint_ctx(state~, now_ms=160.0))
  assert_true(mid.animating)
  let (sx, sy) = spring_test_scale(mid)
  assert_true(sx > 0.0 && sx < 1.4)
  assert_true(sy > 0.0 && sy < 0.8)
  let reduced : @core.View[Unit] = spring_test_leaf().spring_scale(
    sx=1.4,
    sy=0.8,
    spec~,
    key="scale",
    reduced_motion=true,
  )
  let snapped = reduced.paint(
    spring_test_paint_ctx(state=spring_test_state(), now_ms=160.0),
  )
  assert_false(snapped.animating)
  assert_eq(spring_test_scale(snapped), (1.4, 0.8))
}

///|
test "reduced motion jumps to target without animating" {
  let view : @core.View[Unit] = spring_test_leaf().spring_opacity(
    target=0.75,
    spec=@core.SpringSpec::gentle(),
    key="reduced",
    reduced_motion=true,
  )
  let plan = view.paint(
    spring_test_paint_ctx(state=spring_test_state(), now_ms=0.0),
  )
  assert_false(plan.animating)
  assert_eq(spring_test_opacity(plan), 0.75)
}

///|
test "spring slots survive rebuilds and isolate caller keys" {
  let spec = @core.SpringSpec::snappy()
  let left : @core.View[Unit] = spring_test_leaf().spring_offset(
    dx=100.0,
    spec~,
    key="left",
  )
  let right : @core.View[Unit] = spring_test_leaf().spring_offset(
    dx=200.0,
    spec~,
    key="right",
  )
  let mut state = spring_test_state()
  for index in 0..<8 {
    state = spring_test_advance(
      view=left,
      state~,
      now_ms=(index + 1).to_double() * 16.0,
    )
  }
  let left_plan = left.paint(spring_test_paint_ctx(state~, now_ms=128.0))
  let left_x = spring_test_offset(left_plan).0
  assert_true(left_x > 0.0)
  // A sibling key has its own initial value even when it receives the same
  // runtime state context.
  let right_plan = right.paint(spring_test_paint_ctx(state~, now_ms=128.0))
  assert_true(right_plan.animating)
  assert_eq(spring_test_offset(right_plan).0, 0.0)
  let mut right_state = spring_test_advance(view=right, state~, now_ms=144.0)
  for index in 1..<8 {
    right_state = spring_test_advance(
      view=right,
      state=right_state,
      now_ms=144.0 + index.to_double() * 16.0,
    )
  }
  // A rebuilt view with the same key resumes the left slot, not the right
  // sibling's.
  let rebuilt : @core.View[Unit] = spring_test_leaf().spring_offset(
    dx=100.0,
    spec~,
    key="left",
  )
  let rebuilt_plan = rebuilt.paint(
    spring_test_paint_ctx(state=right_state, now_ms=256.0),
  )
  assert_eq(spring_test_offset(rebuilt_plan).0, left_x)
  // Layout does not reset the slot either.
  let layout = rebuilt.layout(spring_test_layout_ctx(state=right_state))
  assert_eq(layout.size.width, 100.0)
  let after_layout = rebuilt.paint(
    spring_test_paint_ctx(state=right_state, now_ms=256.0),
  )
  assert_eq(spring_test_offset(after_layout).0, left_x)
}
