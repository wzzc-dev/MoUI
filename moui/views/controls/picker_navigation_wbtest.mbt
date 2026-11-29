///|
/// Pure navigation/reveal helpers behind the picker popup. They are split from
/// the runtime tests so wrapping, disabled skipping, paging, and scroll math
/// stay directly assertable.
fn picker_nav_items() -> Array[PickerOption] {
  [
    PickerOption::new(id="a", label="Apple"),
    PickerOption::new(id="b", label="Banana", disabled=true),
    PickerOption::new(id="c", label="Cherry"),
    PickerOption::new(id="d", label="Date", disabled=true),
    PickerOption::new(id="e", label="Elderberry"),
  ]
}

///|
test "picker next/previous skips disabled rows and wraps" {
  let items = picker_nav_items()
  assert_eq(picker_next_enabled(items, Some(0), 1, true), Some(2))
  assert_eq(picker_next_enabled(items, Some(2), 1, true), Some(4))
  assert_eq(picker_next_enabled(items, Some(4), 1, true), Some(0))
  assert_eq(picker_next_enabled(items, Some(2), -1, true), Some(0))
  assert_eq(picker_next_enabled(items, Some(0), -1, true), Some(4))
  assert_eq(picker_next_enabled(items, Some(4), 1, false), None)
  assert_eq(picker_first_enabled(items), Some(0))
  assert_eq(picker_last_enabled(items), Some(4))
}

///|
test "picker page steps stay enabled" {
  let items = picker_nav_items()
  assert_eq(picker_page_target(items, Some(0), 1, 2, false), Some(4))
  assert_eq(picker_page_target(items, Some(2), 1, 2, false), Some(4))
  assert_eq(picker_page_target(items, Some(4), -1, 2, false), Some(0))
  assert_eq(picker_page_target(items, Some(0), -1, 2, false), None)
}

///|
test "picker typeahead matches case-insensitively and skips disabled" {
  let items = picker_nav_items()
  assert_eq(picker_typeahead(items, "b", Some(0)), None)
  assert_eq(picker_typeahead(items, "C", Some(4)), Some(2))
  assert_eq(picker_typeahead(items, "e", Some(0)), Some(4))
  assert_eq(picker_typeahead(items, "date", Some(0)), None)
  assert_eq(picker_typeahead(items, "d", Some(0)), None)
}

///|
test "picker reveal keeps the active row inside the viewport" {
  let items : Array[PickerOption] = []
  for index in 0..<12 {
    items.push(PickerOption::new(id="row-\{index}", label="Row \{index}"))
  }
  let content = picker_popup_content_height(items)
  let viewport = 100.0
  let offset = picker_reveal_offset(0.0, viewport, content, 11)
  assert_true(offset > 0.0)
  let top = picker_popup_padding() + 11.0 * picker_item_height() - offset
  assert_true(top >= 0.0)
  assert_true(top + picker_item_height() <= viewport)
}

///|
test "picker hit testing accounts for scroll offset and padding" {
  let items = picker_nav_items()
  let frame = @core.Rect::new(x=10.0, y=40.0, width=200.0, height=200.0)
  let point = @core.Point::new(x=20.0, y=117.0)
  assert_eq(picker_item_index_at_position(frame, point, 0.0, items), Some(2))
  assert_eq(picker_item_index_at_position(frame, point, 36.0, items), Some(3))
  let padding_point = @core.Point::new(x=20.0, y=42.0)
  assert_eq(
    picker_item_index_at_position(frame, padding_point, 0.0, items),
    None,
  )
}
