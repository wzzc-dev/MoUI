// Unit tests for `center` in moui/views/container/container.mbt.
//
// `center` builds a custom-children-layout view whose `measure` and `place`
// callbacks position a single child at the center of the available frame.
// These tests drive the view layout directly with synthetic layout contexts
// (no renderer required) so the centering math is verified deterministically.
//
// Note: `Size`/`Rect` derive `Eq` but not `Show`, so they are compared with
// `assert_true(actual == expected)` rather than `assert_eq`.

///|
/// A leaf view that reports a fixed intrinsic size and paints nothing.
fn center_test_rect(width~ : Double, height~ : Double) -> @core.View[Unit] {
  @core.View::from_node(CenterTestRect::{ width, height, })
}

///|
priv struct CenterTestRect {
  width : Double
  height : Double
}

///|
impl @core.ViewNode for CenterTestRect with fn identity(_self) {
  @core.ViewIdentity::new(kind="CenterTestRect")
}

///|
impl @core.ViewNode for CenterTestRect with fn declaration(self) {
  @core.ViewDeclaration::channels(
    layout=Exact(
      @core.DeclarationKey::record(type_tag="CenterTestRect", fields=[
        ("width", @core.DeclarationKey::double(self.width)),
        ("height", @core.DeclarationKey::double(self.height)),
      ]),
    ),
    paint=Constant,
    semantics=Constant,
    platform=Constant,
  )
}

///|
impl @core.ViewNode for CenterTestRect with fn layout(self, ctx) {
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(
      @core.Size::new(width=self.width, height=self.height),
    ),
  )
}

///|
/// Build a layout context for the single-child `center` view. `child_size`
/// is the size `center` should read for its only child.
fn center_layout_context(
  constraints~ : @core.Constraints,
  child_size~ : @core.Size,
) -> @core.ViewLayoutContext {
  {
    constraints,
    child_sizes: [child_size],
    child_flex_weights: [0.0],
    state: center_test_state(),
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
  }
}

///|
/// Neutral view state for paint contexts.
fn center_test_state() -> @core.ViewStateContext {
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
/// Empty text control state for paint contexts.
fn center_test_text_control() -> @core.TextControlStateContext {
  {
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
  }
}

///|
/// Build a paint context centered on `frame`.
fn center_paint_context(frame~ : @core.Rect) -> @core.ViewPaintContext {
  {
    frame,
    child_frames: [],
    focused: false,
    state: center_test_state(),
    text_control: center_test_text_control(),
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
    now_ms: 0.0,
  }
}

///|
test "center measures to bounded constraints when no explicit size is given" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child)
  let ctx = center_layout_context(
    constraints=@core.Constraints::loose(
      @core.Size::new(width=300.0, height=200.0),
    ),
    child_size=@core.Size::new(width=100.0, height=50.0),
  )
  let result = view.layout(ctx)
  // No explicit width/height and the constraint maximum is finite, so the
  // measured size fills the available bounds.
  assert_true(result.size == @core.Size::new(width=300.0, height=200.0))
  assert_eq(result.child_frames.length(), 1)
  // The 100x50 child is centered inside the 300x200 frame.
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=100.0, y=75.0, width=100.0, height=50.0),
  )
}

///|
test "center honors explicit width and height" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child, width=400.0, height=300.0)
  let ctx = center_layout_context(
    constraints=@core.Constraints::loose(
      @core.Size::new(width=500.0, height=400.0),
    ),
    child_size=@core.Size::new(width=100.0, height=50.0),
  )
  let result = view.layout(ctx)
  // Explicit size wins over the constraint maximum.
  assert_true(result.size == @core.Size::new(width=400.0, height=300.0))
  // The 100x50 child is centered inside the 400x300 frame.
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=150.0, y=125.0, width=100.0, height=50.0),
  )
}

///|
test "center falls back to child size under unbounded constraints" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child)
  let ctx = center_layout_context(
    constraints=@core.Constraints::unbounded(),
    child_size=@core.Size::new(width=100.0, height=50.0),
  )
  let result = view.layout(ctx)
  // Unbounded (max >= 1e9) means the measured size tracks the child size.
  assert_true(result.size == @core.Size::new(width=100.0, height=50.0))
  // Centered in a frame exactly its own size => origin (0, 0).
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=0.0, y=0.0, width=100.0, height=50.0),
  )
}

///|
test "center clamps child origin to zero when child exceeds the frame" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child)
  let ctx = center_layout_context(
    constraints=@core.Constraints::loose(
      @core.Size::new(width=60.0, height=30.0),
    ),
    child_size=@core.Size::new(width=100.0, height=50.0),
  )
  let result = view.layout(ctx)
  // Measured size is clamped to the (60x30) constraint maximum.
  assert_true(result.size == @core.Size::new(width=60.0, height=30.0))
  // The child overflows the frame, so its origin is clamped to (0, 0).
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=0.0, y=0.0, width=100.0, height=50.0),
  )
}

///|
test "center with background wraps the content in a container" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child, background=@core.Color::blue())
  assert_eq(view.identity().kind, "Container")
  // The centered child is preserved inside the container wrapper.
  let children = view.children()
  assert_eq(children.length(), 1)
  // The inner center node remains semantics-transparent through the container
  // and padding wrappers.
  let inner = children[0].children()
  assert_eq(inner.length(), 1)
  assert_eq(inner[0].semantics().composition, Transparent)
  assert_eq(inner[0].semantics().label, None)
  // Driving the wrapper layout with a pretend child size confirms the
  // container reports the child's measured size.
  let ctx = center_layout_context(
    constraints=@core.Constraints::loose(
      @core.Size::new(width=500.0, height=400.0),
    ),
    child_size=@core.Size::new(width=300.0, height=200.0),
  )
  let result = view.layout(ctx)
  assert_true(result.size == @core.Size::new(width=300.0, height=200.0))
}

///|
test "center applies explicit width and height together with a background" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(
    child,
    width=400.0,
    height=300.0,
    background=@core.Color::blue(),
  )
  // With a fixed width/height the wrapper is a frame around the container.
  assert_true(view.identity().kind.contains("Frame"))
  let ctx = center_layout_context(
    constraints=@core.Constraints::loose(
      @core.Size::new(width=500.0, height=400.0),
    ),
    child_size=@core.Size::new(width=400.0, height=300.0),
  )
  let result = view.layout(ctx)
  // The fixed width/height is reported regardless of the constraint maximum.
  assert_true(result.size == @core.Size::new(width=400.0, height=300.0))
}

///|
test "center is semantics-transparent" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child)
  assert_eq(view.semantics().composition, Transparent)
  assert_eq(view.semantics().label, None)
}

///|
test "center paints no commands for its custom layout" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child)
  let plan = view.paint(
    center_paint_context(
      frame=@core.Rect::new(x=0.0, y=0.0, width=300.0, height=200.0),
    ),
  )
  assert_eq(plan.commands.length(), 0)
}

///|
test "center accepts an explicit theme override without changing layout" {
  let child = center_test_rect(width=100.0, height=50.0)
  let view = @container.center(child, theme=@core.Theme::neutral())
  let ctx = center_layout_context(
    constraints=@core.Constraints::loose(
      @core.Size::new(width=300.0, height=200.0),
    ),
    child_size=@core.Size::new(width=100.0, height=50.0),
  )
  let result = view.layout(ctx)
  assert_true(result.size == @core.Size::new(width=300.0, height=200.0))
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=100.0, y=75.0, width=100.0, height=50.0),
  )
}

///|
/// Paint context with an explicit environment, for ambient-resolution tests.
fn themed_paint_context(
  frame~ : @core.Rect,
  theme~ : @core.Theme,
) -> @core.ViewPaintContext {
  {
    frame,
    child_frames: [],
    focused: false,
    state: center_test_state(),
    text_control: center_test_text_control(),
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral().with_theme(theme),
    style: @core.ViewStyle::empty(),
    now_ms: 0.0,
  }
}

///|
test "ambient container paints the environment theme's surface" {
  // Neither background nor theme pinned: surface chrome must resolve at
  // paint time from the environment theme (the button/text contract), so a
  // `.theme()` subtree drives the resolved colors.
  let child = center_test_rect(width=10.0, height=10.0)
  let view : @core.View[Unit] = @container.container(
    child,
    variant=@style.ContainerVariant::Raised,
  )
  let dark = @style.dark_theme()
  let frame = @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0)
  let plan = view.paint(themed_paint_context(frame~, theme=dark))
  // Raised carries elevation: the two shadow passes (ambient + key) land
  // before the fill, then the border.
  assert_eq(plan.commands.length(), 4)
  assert_true(plan.commands[0] is @core.DrawCommand::DrawShadow(_))
  assert_true(plan.commands[1] is @core.DrawCommand::DrawShadow(_))
  assert_true(
    plan.commands[2] ==
    @core.DrawCommand::FillRoundedRectBrush(
      @core.RoundedRect::new(rect=frame, radius=dark.radius_scale.lg),
      dark.surface_brush(@core.SurfaceLevel::Raised),
    ),
  )
  // The dark raised border is the faint white edge from the theme rule.
  assert_true(
    plan.commands[3] is @core.DrawCommand::StrokeRoundedRectBrush(_, _, 1.0),
  )
}

///|
test "ambient container tracks a light environment without rebuild" {
  let child = center_test_rect(width=10.0, height=10.0)
  let view : @core.View[Unit] = @container.container(
    child,
    variant=@style.ContainerVariant::Raised,
  )
  let light = @style.light_theme()
  let frame = @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0)
  let plan = view.paint(themed_paint_context(frame~, theme=light))
  assert_true(
    plan.commands[2] ==
    @core.DrawCommand::FillRoundedRectBrush(
      @core.RoundedRect::new(rect=frame, radius=light.radius_scale.lg),
      light.surface_brush(@core.SurfaceLevel::Raised),
    ),
  )
}

///|
test "pinned container background still wins over the environment" {
  let child = center_test_rect(width=10.0, height=10.0)
  let pinned : @core.View[Unit] = @container.container(
    child,
    background=@core.Color::blue(),
  )
  let dark = @style.dark_theme()
  let frame = @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0)
  let plan = pinned.paint(themed_paint_context(frame~, theme=dark))
  assert_eq(plan.commands.length(), 1)
  assert_true(
    plan.commands[0] ==
    @core.DrawCommand::FillRoundedRectBrush(
      @core.RoundedRect::new(rect=frame, radius=0.0),
      @core.Brush::Solid(@core.Color::blue()),
    ),
  )
}

///|
test "ambient container without a theme modifier keeps the neutral surface" {
  // Default environments carry the neutral light theme, so unthemed hosts
  // render exactly as before the ambient contract.
  let child = center_test_rect(width=10.0, height=10.0)
  let view : @core.View[Unit] = @container.container(child)
  let frame = @core.Rect::new(x=0.0, y=0.0, width=100.0, height=40.0)
  let neutral = @core.Theme::neutral()
  let plan = view.paint(themed_paint_context(frame~, theme=neutral))
  assert_true(
    plan.commands[0] ==
    @core.DrawCommand::FillRoundedRectBrush(
      @core.RoundedRect::new(rect=frame, radius=neutral.radius_scale.md),
      neutral.surface_brush(Base),
    ),
  )
}
