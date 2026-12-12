///|
fn grid_facade_state() -> @core.ViewStateContext {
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
fn grid_facade_layout(
  view : @core.View[Unit],
  constraints : @core.Constraints,
) -> @core.ViewLayoutResult {
  let child_constraints = view.child_constraints(constraints)
  let children = view.children()
  let child_sizes = children.map(child => {
    grid_facade_layout(child, child_constraints).size
  })
  view.layout({
    constraints,
    child_sizes,
    child_flex_weights: children.map(child => child.flex_weight()),
    state: grid_facade_state(),
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
  })
}

///|
test "grid_template facade types and nested scroll layout are usable" {
  let left : @core.View[Unit] = @views.container(
    @views.empty(),
    width=50.0,
    height=20.0,
  )
  let right : @core.View[Unit] = @views.container(
    @views.empty(),
    width=50.0,
    height=30.0,
  )
  let inner : @core.View[Unit] = @views.grid_template(
    children=[left, right],
    template=@views.GridTemplate::new(
      columns=[@views.GridTrack::fr(1.0), @views.GridTrack::fr(1.0)],
      column_gap=8.0,
    ),
    items=[
      @views.GridItem::new(min_width=Some(20.0)),
      @views.GridItem::new(max_width=Some(80.0)),
    ],
  )
  let outer : @core.View[Unit] = @views.grid_template(
    children=[inner, @views.empty()],
    template=@views.GridTemplate::new(
      columns=[@views.GridTrack::fr(2.0), @views.GridTrack::fr(1.0)],
      row_gap=4.0,
    ),
  )
  let scroll : @core.View[Unit] = @views.scroll_view(
    outer,
    width=120.0,
    height=80.0,
  )
  let result = grid_facade_layout(
    scroll,
    @core.Constraints::loose(@core.Size::new(width=500.0, height=500.0)),
  )
  assert_eq(result.size.width, 120.0)
  assert_eq(result.size.height, 80.0)
  assert_true(result.child_frames.length() == 1)
  assert_true(result.child_frames[0].size.width >= 120.0)
}
