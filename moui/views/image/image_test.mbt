///|
fn image_test_paint_context(frame : @core.Rect) -> @core.ViewPaintContext {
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
test "image corner radius emits a rounded clip" {
  let view : @core.View[Unit] = @image.image(
    "https://example.com/a.png",
    width=64.0,
    height=64.0,
    corner_radius=12.0,
  )
  let plan = view.paint(
    image_test_paint_context(
      @core.Rect::new(x=0.0, y=0.0, width=64.0, height=64.0),
    ),
  )
  assert_eq(plan.commands.length(), 3)
  match plan.commands[0] {
    @core.PushRoundedClip(rounded) => assert_eq(rounded.radius, 12.0)
    _ => abort("expected a rounded clip before DrawImage")
  }
  match plan.commands[2] {
    @core.PopRoundedClip => ()
    _ => abort("expected PopRoundedClip after DrawImage")
  }
}

///|
test "image without a corner radius emits no clip" {
  let view : @core.View[Unit] = @image.image(
    "https://example.com/a.png",
    width=64.0,
    height=64.0,
  )
  let plan = view.paint(
    image_test_paint_context(
      @core.Rect::new(x=0.0, y=0.0, width=64.0, height=64.0),
    ),
  )
  assert_eq(plan.commands.length(), 1)
  match plan.commands[0] {
    @core.DrawImage(_) => ()
    _ => abort("expected a single DrawImage command")
  }
}
