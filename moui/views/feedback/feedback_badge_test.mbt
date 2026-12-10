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
