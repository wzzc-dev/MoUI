///|
/// 占位叶节点：`container_box` 的 layout 只读 `child_sizes`，不触碰子视图本身。
fn fill_test_leaf() -> @core.View[Unit] {
  @core.View::from_node(FillTestLeaf::{ })
}

///|
priv struct FillTestLeaf {}

///|
impl @core.ViewNode for FillTestLeaf with fn identity(_self) {
  @core.ViewIdentity::new(kind="FillTestLeaf")
}

///|
impl @core.ViewNode for FillTestLeaf with fn layout(_self, ctx) {
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(@core.Size::new(width=0.0, height=0.0)),
  )
}

///|
/// 白盒：`container_box(fill=true)` 的契约。place 期父节点用 tight 帧重排,
/// 所以盒子拿到的是自己的最终尺寸；`fill` 必须把整块矩形交给子节点（而不是
/// 按子节点尺寸居中），并标 `child_frames_tight` 让子树按该矩形重新测量,
/// 否则内容仍会停在「剩余宽度的一半」处。measure 期约束是 loose,盒子按内容
/// hugging,交出的矩形等于子节点自身尺寸——填充只在父节点已经定尺寸时才生效。

///|
test "fill container hands the child its whole placed rect" {
  let child : @core.View[Unit] = fill_test_leaf()
  let view = container_box(child=Some(child), fill=true)
  let result = view.layout(
    direction_test_context(
      child_sizes=[@core.Size::new(width=10.0, height=10.0)],
      constraints=@core.Constraints::tight(
        @core.Size::new(width=200.0, height=200.0),
      ),
      direction=LeftToRight,
    ),
  )
  assert_eq(result.size.width, 200.0)
  assert_eq(result.size.height, 200.0)
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=0.0, y=0.0, width=200.0, height=200.0),
  )
  assert_true(result.child_frames_tight)
}

///|
test "fill container keeps hugging when the constraints are loose" {
  let child : @core.View[Unit] = fill_test_leaf()
  let view = container_box(child=Some(child), fill=true)
  let result = view.layout(
    direction_test_context(
      child_sizes=[@core.Size::new(width=60.0, height=20.0)],
      constraints=@core.Constraints::loose(
        @core.Size::new(width=200.0, height=200.0),
      ),
      direction=LeftToRight,
    ),
  )
  // 测量期没有可继承的尺寸,盒子报内容尺寸,子帧与子节点等大(位移为零)。
  assert_eq(result.size.width, 60.0)
  assert_eq(result.size.height, 20.0)
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=0.0, y=0.0, width=60.0, height=20.0),
  )
}

///|
test "container without fill still centres its child" {
  let child : @core.View[Unit] = fill_test_leaf()
  let view = container_box(child=Some(child))
  let result = view.layout(
    direction_test_context(
      child_sizes=[@core.Size::new(width=60.0, height=20.0)],
      constraints=@core.Constraints::tight(
        @core.Size::new(width=200.0, height=100.0),
      ),
      direction=LeftToRight,
    ),
  )
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=70.0, y=40.0, width=60.0, height=20.0),
  )
  assert_false(result.child_frames_tight)
}

///|
test "padding still hugs its child and insets" {
  let child : @core.View[Unit] = fill_test_leaf()
  let view = padding_layout(child~, insets=@core.Insets::all(8.0))
  let result = view.layout(
    direction_test_context(
      child_sizes=[@core.Size::new(width=10.0, height=10.0)],
      constraints=@core.Constraints::loose(
        @core.Size::new(width=300.0, height=300.0),
      ),
      direction=LeftToRight,
    ),
  )
  assert_eq(result.size.width, 26.0)
  assert_eq(result.size.height, 26.0)
  assert_true(
    result.child_frames[0] ==
    @core.Rect::new(x=8.0, y=8.0, width=10.0, height=10.0),
  )
}
