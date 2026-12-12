///|
fn responsive_grid_node(
  columns : Array[GridTrack],
  items : Array[GridItem],
  column_gap~ : Double = 0.0,
  row_gap~ : Double = 0.0,
) -> GridTemplateLayout {
  let template = grid_normalize_template(
    GridTemplate::new(columns~, column_gap~, row_gap~),
  )
  GridTemplateLayout::{
    template,
    items: grid_normalize_items(items, items.length()),
    kind: "Grid",
    key: None,
  }
}

///|
fn responsive_grid_layout(
  node : GridTemplateLayout,
  sizes : Array[@core.Size],
  constraints : @core.Constraints,
) -> @core.ViewLayoutResult {
  @core.ViewNode::layout(
    node,
    direction_test_context(
      child_sizes=sizes,
      constraints=constraints,
      direction=LeftToRight,
    ),
  )
}

///|
fn responsive_approx(left : Double, right : Double) -> Bool {
  (left - right).abs() < 0.001
}

///|
test "grid_template 1fr 1fr divides bounded width evenly" {
  let node = responsive_grid_node(
    [GridTrack::fr(1.0), GridTrack::fr(1.0)],
    [GridItem::new(), GridItem::new()],
  )
  let result = responsive_grid_layout(
    node,
    [size_of(10.0, 10.0), size_of(10.0, 10.0)],
    @core.Constraints::loose(size_of(200.0, 200.0)),
  )
  assert_eq(result.size.width, 200.0)
  assert_eq(result.size.height, 10.0)
  assert_eq(result.child_frames[0].origin.x, 0.0)
  assert_eq(result.child_frames[0].size.width, 100.0)
  assert_eq(result.child_frames[1].origin.x, 100.0)
  assert_eq(result.child_frames[1].size.width, 100.0)
}

///|
test "grid_template mixes fixed and fr tracks with gaps" {
  let node = responsive_grid_node(
    [GridTrack::fixed(80.0), GridTrack::fr(1.0)],
    [GridItem::new(), GridItem::new(), GridItem::new()],
    column_gap=10.0,
    row_gap=5.0,
  )
  let result = responsive_grid_layout(
    node,
    [size_of(10.0, 10.0), size_of(10.0, 10.0), size_of(10.0, 10.0)],
    @core.Constraints::loose(size_of(200.0, 200.0)),
  )
  assert_eq(result.size.width, 200.0)
  assert_eq(result.child_frames[0].size.width, 80.0)
  assert_eq(result.child_frames[1].origin.x, 90.0)
  assert_eq(result.child_frames[1].size.width, 110.0)
  assert_eq(result.child_frames[2].origin.y, 15.0)
}

///|
test "grid_template column span covers track plus internal gap" {
  let node = responsive_grid_node(
    [GridTrack::fr(1.0), GridTrack::fr(1.0), GridTrack::fr(1.0)],
    [GridItem::new(column_span=2), GridItem::new()],
    column_gap=6.0,
  )
  let result = responsive_grid_layout(
    node,
    [size_of(10.0, 10.0), size_of(10.0, 10.0)],
    @core.Constraints::loose(size_of(200.0, 200.0)),
  )
  // free = 200 - 12 = 188; each fr track is 188 / 3.
  let track = 188.0 / 3.0
  assert_true(responsive_approx(result.child_frames[0].size.width, track * 2.0 + 6.0))
  assert_true(responsive_approx(result.child_frames[1].origin.x, track * 2.0 + 12.0))
  assert_true(responsive_approx(result.size.width, 200.0))
}

///|
test "grid_template row span distributes auto height across rows" {
  let node = responsive_grid_node(
    [GridTrack::fr(1.0)],
    [
      GridItem::new(row_span=2),
      GridItem::new(),
      GridItem::new(),
    ],
  )
  let result = responsive_grid_layout(
    node,
    [size_of(10.0, 50.0), size_of(10.0, 10.0), size_of(10.0, 10.0)],
    @core.Constraints::loose(size_of(100.0, 200.0)),
  )
  assert_eq(result.child_frames[0].size.height, 50.0)
  assert_eq(result.child_frames[1].origin.y, 50.0)
  assert_eq(result.child_frames[2].origin.y, 60.0)
  assert_eq(result.size.height, 70.0)
}

///|
test "grid_template min and max sizes overflow or leave slack" {
  let node = responsive_grid_node(
    [GridTrack::fr(1.0), GridTrack::fr(1.0)],
    [
      GridItem::new(
        min_width=Some(70.0),
        max_width=Some(70.0),
        min_height=Some(40.0),
        max_height=Some(40.0),
      ),
      GridItem::new(max_width=Some(30.0), max_height=Some(5.0)),
    ],
  )
  let result = responsive_grid_layout(
    node,
    [size_of(10.0, 10.0), size_of(10.0, 10.0)],
    @core.Constraints::loose(size_of(100.0, 100.0)),
  )
  assert_eq(result.size.width, 100.0)
  assert_eq(result.child_frames[0].origin.x, 0.0)
  assert_eq(result.child_frames[0].size.width, 70.0)
  assert_eq(result.child_frames[0].size.height, 40.0)
  assert_eq(result.child_frames[1].origin.x, 50.0)
  assert_eq(result.child_frames[1].size.width, 30.0)
  assert_eq(result.child_frames[1].size.height, 5.0)
  assert_eq(result.size.height, 40.0)
}

///|
test "grid_template auto rows use each row's content and gaps" {
  let node = responsive_grid_node(
    [GridTrack::fr(1.0), GridTrack::fr(1.0)],
    [GridItem::new(), GridItem::new(), GridItem::new(), GridItem::new()],
    column_gap=10.0,
    row_gap=5.0,
  )
  let result = responsive_grid_layout(
    node,
    [
      size_of(20.0, 20.0),
      size_of(20.0, 40.0),
      size_of(20.0, 10.0),
      size_of(20.0, 30.0),
    ],
    @core.Constraints::loose(size_of(200.0, 200.0)),
  )
  assert_eq(result.size.width, 200.0)
  assert_eq(result.size.height, 75.0)
  assert_eq(result.child_frames[0].size.width, 95.0)
  assert_eq(result.child_frames[1].origin.x, 105.0)
  assert_eq(result.child_frames[0].size.height, 40.0)
  assert_eq(result.child_frames[1].size.height, 40.0)
  assert_eq(result.child_frames[2].origin.y, 45.0)
  assert_eq(result.child_frames[3].origin.y, 45.0)
  assert_eq(result.child_frames[2].size.height, 30.0)
  assert_eq(result.child_frames[3].size.height, 30.0)
}

///|
test "grid_template intrinsic width follows each fr track's content" {
  let node = responsive_grid_node(
    [GridTrack::fr(1.0), GridTrack::fr(1.0)],
    [GridItem::new(), GridItem::new()],
  )
  let result = responsive_grid_layout(
    node,
    [size_of(30.0, 10.0), size_of(50.0, 10.0)],
    @core.Constraints::unbounded(),
  )
  assert_eq(result.size.width, 80.0)
  assert_eq(result.child_frames[0].size.width, 30.0)
  assert_eq(result.child_frames[1].size.width, 50.0)
}

///|
test "grid_template can be nested inside another template" {
  let inner = responsive_grid_node(
    [GridTrack::fr(1.0), GridTrack::fr(1.0)],
    [GridItem::new(), GridItem::new()],
  )
  let inner_result = responsive_grid_layout(
    inner,
    [size_of(10.0, 20.0), size_of(10.0, 30.0)],
    @core.Constraints::loose(size_of(120.0, 100.0)),
  )
  let outer = responsive_grid_node(
    [GridTrack::fr(1.0), GridTrack::fr(1.0)],
    [GridItem::new(), GridItem::new()],
  )
  let outer_result = responsive_grid_layout(
    outer,
    [inner_result.size, size_of(10.0, 10.0)],
    @core.Constraints::loose(size_of(240.0, 200.0)),
  )
  assert_eq(inner_result.size.width, 120.0)
  assert_eq(inner_result.size.height, 30.0)
  assert_eq(outer_result.size.width, 240.0)
  assert_eq(outer_result.child_frames[0].size.width, 120.0)
  assert_eq(outer_result.child_frames[1].origin.x, 120.0)
  assert_eq(outer_result.size.height, 30.0)
}
