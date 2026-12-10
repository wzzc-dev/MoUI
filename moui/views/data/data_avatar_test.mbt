///|
fn data_test_paint_context(frame : @core.Rect) -> @core.ViewPaintContext {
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
test "avatar image clips to a circle" {
  let root : @core.View[Unit] = @data.avatar(
    "Ada",
    image=Some("https://example.com/ada.png"),
    size=40.0,
  )
  // AvatarImage sits under the corner-radius/clip/accessibility modifier
  // wrappers; descend to the leaf that owns the clip commands.
  let mut leaf = root
  while true {
    let children = leaf.children()
    if children.length() == 0 {
      break
    }
    leaf = children[0]
  }
  let plan = leaf.paint(
    data_test_paint_context(
      @core.Rect::new(x=0.0, y=0.0, width=40.0, height=40.0),
    ),
  )
  let mut clipped_radius = -1.0
  for command in plan.commands {
    match command {
      @core.PushRoundedClip(rounded) => clipped_radius = rounded.radius
      _ => ()
    }
  }
  assert_eq(clipped_radius, 20.0)
}
