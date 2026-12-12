///|
fn tree_virtual_big_tree(count : Int32) -> Array[TreeItem] {
  let children : Array[TreeItem] = []
  for index in 0..<count {
    children.push(tree_item(id="node-\{index}", label="node-\{index}"))
  }
  [tree_item(id="root", label="root", children~)]
}

///|
fn tree_virtual_list(view : @core.View[Unit]) -> @core.View[Unit] {
  view.children()[0].children()[0]
}

///|
fn tree_virtual_measure(
  view : @core.View[Unit],
  constraints : @core.Constraints,
) -> @core.Size {
  let child_constraints = view.child_constraints(constraints)
  let children = view.children()
  let result = view.layout({
    constraints,
    child_sizes: children.map(child => {
      tree_virtual_measure(child, child_constraints)
    }),
    child_flex_weights: children.map(child => child.flex_weight()),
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
  })
  constraints.constrain(result.size)
}

///|
fn tree_virtual_layout_height(view : @core.View[Unit]) -> Double {
  tree_virtual_measure(
    view,
    @core.Constraints::loose(@core.Size::new(width=5000.0, height=1000000.0)),
  ).height
}

///|
fn tree_virtual_count_role(
  view : @core.View[Unit],
  role : @core.SemanticsRole,
) -> Int32 {
  let mut count = if view.semantics().role == Some(role) { 1 } else { 0 }
  // Count effective boundaries, not every modifier wrapper in a row's chain:
  // each wrapper overlays its child's semantics, so descending through a
  // matched row would count the same TreeItem several times.
  if count == 0 {
    for child in view.children() {
      count = count + tree_virtual_count_role(child, role)
    }
  }
  count
}

///|
test "tree virtualization builds only the viewport window for 10k rows" {
  let items = tree_virtual_big_tree(10000)
  let view : @core.View[Unit] = tree_view_virtualized(
    items,
    expanded=["root"],
    on_select=Some(_ => ()),
    on_toggle=Some(_ => ()),
    row_height=26.0,
    viewport_height=300.0,
    offset=@core.Point::new(x=0.0, y=0.0),
    overscan=2,
    on_scroll=Some(_ => ()),
  )
  let rows = tree_virtual_list(view).children()
  assert_eq(tree_visible_ids(items, expanded=["root"]).length(), 10001)
  assert_eq(view.semantics().role, Some(ScrollView))
  assert_eq(view.children()[0].semantics().role, Some(Tree))
  // row 0..12 fit the viewport plus two overscan rows, then the trailing
  // spacer. The 10k nodes behind it are never turned into row views.
  assert_eq(rows.length(), 14)
  assert_eq(tree_virtual_count_role(view, TreeItem), 13)
  assert_true(tree_virtual_count_role(view, TreeItem) < 32)
  assert_eq(rows[0].semantics().role, Some(TreeItem))
  assert_eq(rows[13].identity().kind, "Spacer")
}

///|
test "tree virtualization expands and collapses the row window" {
  let items = tree_virtual_big_tree(10000)
  let collapsed : @core.View[Unit] = tree_view_virtualized(
    items,
    expanded=[],
    row_height=26.0,
    viewport_height=300.0,
    offset=@core.Point::new(x=0.0, y=0.0),
    on_scroll=Some(_ => ()),
  )
  let collapsed_rows = tree_virtual_list(collapsed).children()
  assert_eq(collapsed_rows.length(), 1)
  assert_eq(tree_virtual_layout_height(tree_virtual_list(collapsed)), 26.0)

  let expanded : @core.View[Unit] = tree_view_virtualized(
    items,
    expanded=["root"],
    row_height=26.0,
    viewport_height=300.0,
    offset=@core.Point::new(x=0.0, y=0.0),
    on_scroll=Some(_ => ()),
  )
  let expanded_rows = tree_virtual_list(expanded).children()
  assert_eq(expanded_rows.length(), 14)
  assert_eq(tree_virtual_layout_height(tree_virtual_list(expanded)), 300026.0)

  let recollapsed : @core.View[Unit] = tree_view_virtualized(
    items,
    expanded=[],
    row_height=26.0,
    viewport_height=300.0,
    offset=@core.Point::new(x=0.0, y=0.0),
    on_scroll=Some(_ => ()),
  )
  assert_eq(tree_virtual_list(recollapsed).children().length(), 1)
}

///|
test "tree virtualization scrolls the window and keeps row semantics" {
  let items = tree_virtual_big_tree(10000)
  let view : @core.View[Unit] = tree_view_virtualized(
    items,
    expanded=["root"],
    selected="node-5000",
    active="node-5000",
    hovered="node-5011",
    indent_guides=true,
    row_height=26.0,
    viewport_height=300.0,
    // Row stride 30: offset 150000 is row 5000's top.
    offset=@core.Point::new(x=0.0, y=150000.0),
    overscan=2,
    on_scroll=Some(_ => ()),
  )
  let rows = tree_virtual_list(view).children()
  assert_eq(rows.length(), 17)
  assert_eq(rows[0].identity().kind, "Spacer")
  assert_eq(rows[1].semantics().label, Some("node-4997"))
  assert_eq(rows[4].semantics().label, Some("node-5000"))
  assert_eq(rows[4].semantics().selected, Some(true))
  assert_eq(rows[4].semantics().role, Some(TreeItem))
  assert_eq(rows[16].identity().kind, "Spacer")
  assert_eq(tree_virtual_layout_height(tree_virtual_list(view)), 300026.0)

  let down = tree_navigation_target(
    @core.KeyboardEvent::new(key="ArrowDown", pressed=true),
    items,
    expanded=["root"],
    active="node-4999",
  )
  assert_eq(down, Some({ id: "node-5000", effect: Focus, }))
}

///|
test "tree virtualization keeps small trees and the legacy path intact" {
  let items : Array[TreeItem] = [
    tree_item(id="src", label="src", children=[
      tree_item(id="src/a", label="a.mbt"),
      tree_item(id="src/b", label="b.mbt"),
    ]),
    tree_item(id="readme", label="README.md"),
  ]
  let legacy : @core.View[Unit] = tree_view(items, expanded=["src"])
  assert_eq(tree_virtual_count_role(legacy, TreeItem), 4)
  assert_eq(tree_virtual_count_role(legacy, ScrollView), 0)
  assert_eq(legacy.semantics().role, Some(Tree))

  let windowed : @core.View[Unit] = tree_view_virtualized(
    items,
    expanded=["src"],
    row_height=26.0,
    viewport_height=300.0,
    offset=@core.Point::new(x=0.0, y=0.0),
    on_scroll=Some(_ => ()),
  )
  assert_eq(tree_virtual_count_role(windowed, TreeItem), 4)
  assert_eq(tree_virtual_count_role(windowed, ScrollView), 1)
  assert_eq(tree_virtual_list(windowed).children().length(), 4)
  assert_eq(
    tree_virtual_layout_height(tree_virtual_list(windowed)),
    4.0 * 26.0 + 3.0 * 4.0,
  )
}
