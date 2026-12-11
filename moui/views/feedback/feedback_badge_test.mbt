///|
fn feedback_test_paint_context(frame : @core.Rect) -> @core.ViewPaintContext {
  {
    frame,
    child_frames: [],
    focused: false,
    state: {
      focused: false,
      hovered: false,
      pressed: false,
      selected: false,
      checked: false,
      expanded: false,
      disabled: false,
      slots: @core.ViewStateSlots::empty(),
    },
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
    now_ms: 0.0,
  }
}

///|
test "badge paints the tone border" {
  let theme = @core.Theme::neutral()
  let style = @style.BadgeStyle::default(theme~)
  // The semantics and frame modifiers wrap the container; descend to the
  // node whose own paint owns the fill and border commands.
  let root : @core.View[Unit] = @feedback.badge(
    "New",
    tone=@style.BadgeTone::Neutral,
    theme~,
  )
  let mut node = root
  while node.identity().kind != "Container" {
    let children = node.children()
    if children.length() == 0 {
      abort("badge did not wrap a container node")
    }
    node = children[0]
  }
  let plan = node.paint(
    feedback_test_paint_context(
      @core.Rect::new(x=0.0, y=0.0, width=72.0, height=24.0),
    ),
  )
  let mut border_width = -1.0
  let mut border_color = @core.Color::transparent()
  for command in plan.commands {
    match command {
      @core.StrokeRoundedRectBrush(_, brush, width) => {
        border_width = width
        border_color = brush.fallback_color()
      }
      _ => ()
    }
  }
  assert_eq(border_width, 1.0)
  assert_true(border_color == style.neutral.border)
}

///|
fn feedback_test_layout_context(
  constraints~ : @core.Constraints,
  child_size~ : @core.Size,
) -> @core.ViewLayoutContext {
  {
    constraints,
    child_sizes: [child_size],
    child_flex_weights: [0.0],
    state: {
      focused: false,
      hovered: false,
      pressed: false,
      selected: false,
      checked: false,
      expanded: false,
      disabled: false,
      slots: @core.ViewStateSlots::empty(),
    },
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
  }
}

///|
/// Walk past the semantics/frame decorators to the node that measures the pill.
fn feedback_test_badge_container(root : @core.View[Unit]) -> @core.View[Unit] {
  let mut node = root
  while node.identity().kind != "Container" {
    let children = node.children()
    if children.length() == 0 {
      abort("badge did not wrap a container node")
    }
    node = children[0]
  }
  node
}

///|
test "badge hugs its label instead of a fixed default width" {
  // A 40 pt label plus the 8 pt horizontal inset on each side measures 56.
  // The pill must report that width — the old default pinned it to 72.
  let label_size = @core.Size::new(width=56.0, height=24.0)
  let hug = feedback_test_badge_container(
    @feedback.badge("Stable", tone=@style.BadgeTone::Success),
  )
  let hug_result = hug.layout(
    feedback_test_layout_context(
      constraints=@core.Constraints::loose(
        @core.Size::new(width=400.0, height=200.0),
      ),
      child_size=label_size,
    ),
  )
  assert_true(hug_result.size == label_size)
  // An explicit width still wins over the measured label.
  let pinned = feedback_test_badge_container(
    @feedback.badge("Stable", tone=@style.BadgeTone::Success, width=72.0),
  )
  let pinned_result = pinned.layout(
    feedback_test_layout_context(
      constraints=@core.Constraints::loose(
        @core.Size::new(width=400.0, height=200.0),
      ),
      child_size=label_size,
    ),
  )
  assert_true(pinned_result.size == @core.Size::new(width=72.0, height=24.0))
}

///|
test "badge horizontal inset is an 8 pt token" {
  let style = @style.BadgeStyle::default()
  assert_eq(style.padding_x, 8.0)
  assert_eq(style.padding, 3.0)
}
