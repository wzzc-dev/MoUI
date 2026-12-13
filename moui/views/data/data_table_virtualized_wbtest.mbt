///|
fn virtual_table_columns() -> Array[TableColumn] {
  [
    table_column(id="name", label="Name", width=120.0),
    table_column(id="value", label="Value", width=80.0),
  ]
}

///|
fn virtual_table_rows(count : Int32) -> Array[Array[String]] {
  let rows : Array[Array[String]] = []
  for index in 0..<count {
    rows.push(["row-\{index}", "value-\{index}"])
  }
  rows
}

///|
fn[Msg] virtual_table_find_scroll(view : @core.View[Msg]) -> @core.View[Msg]? {
  if view.semantics().role == Some(ScrollView) {
    return Some(view)
  }
  for child in view.children() {
    match virtual_table_find_scroll(child) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
fn[Msg] virtual_table_find_key(
  view : @core.View[Msg],
  key~ : String,
) -> @core.View[Msg]? {
  match view.identity().key {
    Some(identity_key) => if identity_key.value() == key { return Some(view) }
    None => ()
  }
  for child in view.children() {
    match virtual_table_find_key(child, key~) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
fn[Msg] virtual_table_find_on_tap(view : @core.View[Msg]) -> @core.View[Msg]? {
  // A keyed wrapper inherits its child's identity kind; skip it and target
  // the actual OnTap modifier element that owns the gesture.
  if view.identity().kind.contains("OnTap") && view.identity().key == None {
    return Some(view)
  }
  for child in view.children() {
    match virtual_table_find_on_tap(child) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
fn[Msg] virtual_table_body_rows(
  scroll : @core.View[Msg],
) -> Array[@core.View[Msg]] {
  scroll.children()[0].children()
}

///|
fn[Msg] virtual_table_body_row_count(rows : Array[@core.View[Msg]]) -> Int32 {
  let mut count = 0
  for row in rows {
    if row.identity().kind != "Spacer" {
      count = count + 1
    }
  }
  count
}

///|
fn[Msg] virtual_table_row_key(row : @core.View[Msg]) -> String? {
  row.identity().key.map(key => key.value())
}

///|
fn int32_array_contains(values : Array[Int32], target : Int32) -> Bool {
  for value in values {
    if value == target {
      return true
    }
  }
  false
}

///|
fn virtual_table_state() -> @core.ViewStateContext {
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
fn virtual_table_text_control() -> @core.TextControlStateContext {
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
fn virtual_table_event_context(
  event~ : @core.AppEvent,
  frame~ : @core.Rect,
  state~ : @core.ViewStateContext = virtual_table_state(),
) -> @core.ViewEventContext {
  {
    frame,
    child_frames: [],
    event,
    phase: @core.EventPhase::Target,
    focused: false,
    state,
    text_control: virtual_table_text_control(),
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
    now_ms: 0.0,
  }
}

///|
fn click_virtual_table_row(tap_target : @core.View[Int32]) -> Array[Int32] {
  let frame = @core.Rect::new(x=0.0, y=0.0, width=200.0, height=30.0)
  let down = tap_target.event(
    virtual_table_event_context(
      event=Pointer(
        @core.PointerEvent::new(
          position=@core.Point::new(x=10.0, y=10.0),
          phase=Down,
        ),
      ),
      frame~,
    ),
  )
  let state = match down.state {
    Some(state) => state
    None => virtual_table_state()
  }
  let up = tap_target.event(
    virtual_table_event_context(
      event=Pointer(
        @core.PointerEvent::new(
          position=@core.Point::new(x=10.0, y=10.0),
          phase=Up,
        ),
      ),
      frame~,
      state~,
    ),
  )
  up.messages
}

///|
test "table_virtualized builds only the top window for 10k rows" {
  let rows = virtual_table_rows(10000)
  let view : @core.View[Unit] = table_virtualized(
    virtual_table_columns(),
    rows,
    viewport_height=300.0,
    row_height=30.0,
    offset=@core.Point::new(x=0.0, y=0.0),
    on_scroll=_ => (),
    overscan=2,
  )
  assert_eq(rows.length(), 10000)
  let collection = view.semantics().collection
  match collection {
    Some(info) => {
      assert_eq(info.row_count, Some(10001))
      assert_eq(info.column_count, Some(2))
    }
    None => fail("expected table grid semantics")
  }
  let scroll = match virtual_table_find_scroll(view) {
    Some(scroll) => scroll
    None => fail("expected a table body scroll view")
  }
  let body = virtual_table_body_rows(scroll)
  // Viewport rows 0..9 plus two overscan rows -> 0..12, then a spacer.
  assert_eq(body.length(), 14)
  assert_eq(virtual_table_body_row_count(body), 13)
  assert_eq(virtual_table_row_key(body[0]), Some("table-virtualized-row-0"))
  assert_eq(virtual_table_row_key(body[12]), Some("table-virtualized-row-12"))
  assert_eq(body[13].identity().kind, "Spacer")
  assert_eq(
    body[13].identity().key.map(key => key.value()),
    Some("table-virtualized-after"),
  )
  let header = match
    virtual_table_find_key(view, key="table-virtualized-header") {
    Some(header) => header
    None => fail("expected a fixed header")
  }
  assert_eq(header.semantics().role, Some(Row))
  match header.semantics().collection {
    Some(info) => assert_eq(info.row_index, Some(0))
    None => fail("expected header row semantics")
  }
  assert_true(
    virtual_table_find_key(scroll, key="table-virtualized-header") is None,
  )
  // 13 data rows plus the header stay bounded well below the 10k logical rows.
  assert_eq(virtual_table_body_row_count(body) + 1, 14)
  assert_true(virtual_table_body_row_count(body) + 1 < 32)
}

///|
test "table_virtualized mid-scroll keeps original indices and semantics" {
  let rows = virtual_table_rows(10000)
  let rendered_indices : Array[Int32] = []
  let view : @core.View[Int32] = table_virtualized(
    virtual_table_columns(),
    rows,
    selected_row=Some(5000),
    on_row_select=Some(row_index => row_index),
    cell=Some((row_index, _column, value) => {
      rendered_indices.push(row_index)
      @text.text(value)
    }),
    viewport_height=300.0,
    row_height=30.0,
    // Row stride 30: 150000 is row 5000's top.
    offset=@core.Point::new(x=0.0, y=150000.0),
    on_scroll=_ => 0,
    overscan=2,
  )
  let scroll = match virtual_table_find_scroll(view) {
    Some(scroll) => scroll
    None => fail("expected a table body scroll view")
  }
  let body = virtual_table_body_rows(scroll)
  // Rows 4998..5012: two overscan rows plus the ten visible rows.
  assert_eq(body.length(), 17)
  assert_eq(virtual_table_row_key(body[0]), Some("table-virtualized-before"))
  assert_eq(virtual_table_row_key(body[1]), Some("table-virtualized-row-4998"))
  assert_eq(virtual_table_row_key(body[3]), Some("table-virtualized-row-5000"))
  assert_eq(virtual_table_row_key(body[15]), Some("table-virtualized-row-5012"))
  assert_eq(virtual_table_row_key(body[16]), Some("table-virtualized-after"))
  assert_eq(virtual_table_body_row_count(body), 15)
  assert_eq(virtual_table_body_row_count(body) + 1, 16)
  assert_eq(rendered_indices.length(), 30)
  assert_true(int32_array_contains(rendered_indices, 5000))
  assert_false(int32_array_contains(rendered_indices, 4997))
  let selected = match
    virtual_table_find_key(view, key="table-virtualized-row-5000") {
    Some(row) => row
    None => fail("expected row 5000")
  }
  assert_eq(selected.semantics().selected, Some(true))
  match selected.semantics().collection {
    Some(info) => {
      assert_eq(info.row_index, Some(5001))
      assert_eq(info.row_count, Some(10001))
    }
    None => fail("expected row semantics")
  }
  let tap_target = match virtual_table_find_on_tap(selected) {
    Some(target) => target
    None => fail("expected the selected row tap target")
  }
  assert_eq(click_virtual_table_row(tap_target), [5000])
  match view.semantics().collection {
    Some(info) => assert_eq(info.row_count, Some(10001))
    None => fail("expected table grid semantics")
  }
}

///|
test "table_virtualized tail window selects and clicks the last data row" {
  let rows = virtual_table_rows(10000)
  let view : @core.View[Int32] = table_virtualized(
    virtual_table_columns(),
    rows,
    selected_row=Some(9999),
    on_row_select=Some(row_index => row_index),
    viewport_height=300.0,
    row_height=30.0,
    // Maximum scroll offset: 10000 * 30 - 300.
    offset=@core.Point::new(x=0.0, y=299700.0),
    on_scroll=_ => 0,
    overscan=2,
  )
  let scroll = match virtual_table_find_scroll(view) {
    Some(scroll) => scroll
    None => fail("expected a table body scroll view")
  }
  let body = virtual_table_body_rows(scroll)
  // Rows 9988..9999 plus a leading spacer.
  assert_eq(body.length(), 13)
  assert_eq(virtual_table_row_key(body[0]), Some("table-virtualized-before"))
  assert_eq(virtual_table_row_key(body[1]), Some("table-virtualized-row-9988"))
  assert_eq(virtual_table_row_key(body[12]), Some("table-virtualized-row-9999"))
  assert_eq(virtual_table_body_row_count(body), 12)
  assert_eq(virtual_table_body_row_count(body) + 1, 13)
  let last_row = match
    virtual_table_find_key(view, key="table-virtualized-row-9999") {
    Some(row) => row
    None => fail("expected the last data row")
  }
  assert_eq(last_row.semantics().selected, Some(true))
  match last_row.semantics().collection {
    Some(info) => assert_eq(info.row_index, Some(10000))
    None => fail("expected row semantics")
  }
  let tap_target = match virtual_table_find_on_tap(last_row) {
    Some(target) => target
    None => fail("expected the last row tap target")
  }
  assert_eq(click_virtual_table_row(tap_target), [9999])
  match view.semantics().collection {
    Some(info) => {
      assert_eq(info.row_count, Some(10001))
      assert_eq(info.column_count, Some(2))
    }
    None => fail("expected table grid semantics")
  }
}
