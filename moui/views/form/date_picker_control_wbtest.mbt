///|
/// White-box coverage for the date picker calendar: the real day-cell subtree,
/// per-day semantics, controlled visible-month rebuilds, keyboard movement,
/// range disabling, and pointer/keyboard parity.

///|
#derive(Eq, Debug)
enum DatePickerTestMsg {
  DateSelected(@core.DateValue)
  ViewMonthChanged(@core.DateValue)
  ExpandedChanged(Bool)
}

///|
struct DatePickerHostModel {
  selected : @core.DateValue
  view_month : @core.DateValue
  expanded : Bool
}

///|
fn datepicker_test_state(
  slots~ : @core.ViewStateSlots = @core.ViewStateSlots::empty(),
) -> @core.ViewStateContext {
  {
    focused: false,
    hovered: false,
    pressed: false,
    selected: false,
    checked: false,
    expanded: false,
    disabled: false,
    slots,
  }
}

///|
fn datepicker_test_text_control() -> @core.TextControlStateContext {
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
fn datepicker_test_panel_frame() -> @core.Rect {
  @core.Rect::new(
    x=0.0,
    y=0.0,
    width=datepicker_popup_width(0.0),
    height=datepicker_popup_height(),
  )
}

///|
fn datepicker_test_event_context(
  event~ : @core.AppEvent,
  state~ : @core.ViewStateContext = datepicker_test_state(),
  frame~ : @core.Rect = datepicker_test_panel_frame(),
) -> @core.ViewEventContext {
  {
    frame,
    child_frames: [],
    event,
    phase: @core.EventPhase::Target,
    focused: false,
    state,
    text_control: datepicker_test_text_control(),
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
    now_ms: 0.0,
  }
}

///|
fn datepicker_test_action_context(
  state~ : @core.ViewStateContext = datepicker_test_state(),
  frame~ : @core.Rect = datepicker_test_panel_frame(),
) -> @core.ViewSemanticsActionContext {
  {
    frame,
    child_frames: [],
    focused: true,
    state,
    text_control: datepicker_test_text_control(),
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
  }
}

///|
fn datepicker_test_paint_context(
  state~ : @core.ViewStateContext = datepicker_test_state(),
  frame~ : @core.Rect = datepicker_test_panel_frame(),
) -> @core.ViewPaintContext {
  {
    frame,
    child_frames: [],
    focused: true,
    state,
    text_control: datepicker_test_text_control(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
    text_system: @core.TextSystem::fallback(),
    now_ms: 0.0,
  }
}

///|
fn datepicker_test_layout_context(
  state~ : @core.ViewStateContext = datepicker_test_state(),
) -> @core.ViewLayoutContext {
  {
    constraints: @core.Constraints::tight(datepicker_test_panel_frame().size),
    child_sizes: [],
    child_flex_weights: [],
    state,
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
  }
}

///|
fn datepicker_test_key(key : String) -> @core.AppEvent {
  Keyboard(@core.KeyboardEvent::new(key~, pressed=true))
}

///|
fn datepicker_test_pointer(
  position~ : @core.Point,
  phase~ : @core.PointerPhase,
) -> @core.AppEvent {
  Pointer(@core.PointerEvent::new(position~, phase~))
}

///|
fn datepicker_test_day_position(
  frame : @core.Rect,
  view_date : @core.DateValue,
  day : Int32,
) -> @core.Point {
  let cell_frame = datepicker_day_frame(frame, view_date, day)
  @core.Point::new(
    x=cell_frame.origin.x + cell_frame.size.width / 2.0,
    y=cell_frame.origin.y + cell_frame.size.height / 2.0,
  )
}

///|
fn[Msg] datepicker_test_find_panel(view : @core.View[Msg]) -> @core.View[Msg]? {
  if view.identity().kind == "DatePickerPanel" {
    return Some(view)
  }
  for child in view.children() {
    match datepicker_test_find_panel(child) {
      Some(panel) => return Some(panel)
      None => ()
    }
  }
  None
}

///|
fn[Msg] datepicker_test_cell_by_label(
  panel : @core.View[Msg],
  label : String,
) -> @core.View[Msg]? {
  for cell in panel.children() {
    if cell.semantics().label == Some(label) {
      return Some(cell)
    }
  }
  None
}

///|
fn[Msg] datepicker_test_labels(panel : @core.View[Msg]) -> Array[String] {
  let labels : Array[String] = []
  for cell in panel.children() {
    match cell.semantics().label {
      Some(label) => labels.push(label)
      None => ()
    }
  }
  labels
}

///|
fn datepicker_test_host(
  model : Ref[DatePickerHostModel],
  min_date~ : @core.DateValue? = None,
  max_date~ : @core.DateValue? = None,
) -> @core.View[DatePickerTestMsg] {
  let snapshot = model.val
  datepicker(
    selected=snapshot.selected,
    on_select=date => DateSelected(date),
    expanded=snapshot.expanded,
    on_expanded_change=open => ExpandedChanged(open),
    view_month=snapshot.view_month,
    on_view_month_change=date => ViewMonthChanged(date),
    min_date~,
    max_date~,
  )
}

///|
fn datepicker_test_apply(
  model : Ref[DatePickerHostModel],
  message : DatePickerTestMsg,
) -> Unit {
  match message {
    DateSelected(date) =>
      model.val = { ..model.val, selected: date, expanded: false, }
    ViewMonthChanged(date) => model.val = { ..model.val, view_month: date, }
    ExpandedChanged(open) => model.val = { ..model.val, expanded: open, }
  }
}

///|
fn datepicker_test_apply_all(
  model : Ref[DatePickerHostModel],
  messages : Array[DatePickerTestMsg],
) -> Unit {
  for message in messages {
    datepicker_test_apply(model, message)
  }
}

///|
fn datepicker_test_date(
  year~ : Int32,
  month~ : Int32,
  day~ : Int32,
) -> @core.DateValue {
  @core.DateValue::new(year~, month~, day~)
}

///|
test "calendar panel exposes every current-month day as an accessible grid cell" {
  let model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=15),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let min_date = datepicker_test_date(year=2024, month=6, day=10)
  let max_date = datepicker_test_date(year=2024, month=6, day=20)
  let view = datepicker_test_host(
    model,
    min_date=Some(min_date),
    max_date=Some(max_date),
  )
  guard datepicker_test_find_panel(view) is Some(panel) else {
    fail("expected DatePickerPanel in the popup tree")
  }
  assert_true(panel.accepts_focus())
  let panel_semantics = panel.semantics()
  assert_eq(panel_semantics.role, Some(@core.SemanticsRole::Grid))
  assert_eq(panel_semantics.label, Some("2024-06 Calendar"))
  assert_eq(panel_semantics.value, Some("2024-06"))
  guard panel_semantics.collection is Some(panel_collection) else {
    fail("expected grid collection metadata")
  }
  assert_eq(panel_collection.row_count, Some(6))
  assert_eq(panel_collection.column_count, Some(7))
  let cells = panel.children()
  assert_eq(cells.length(), 30)
  let labels = datepicker_test_labels(panel)
  assert_eq(labels.length(), 30)
  assert_eq(labels[0], "2024-06-01")
  assert_eq(labels[29], "2024-06-30")
  let unique_labels : Array[String] = []
  let unique_keys : Array[String] = []
  let selected_labels : Array[String] = []
  let mut disabled_count = 0
  for cell in cells {
    let semantics = cell.semantics()
    assert_eq(semantics.role, Some(@core.SemanticsRole::Cell))
    guard semantics.label is Some(label) else {
      fail("every day cell needs an ISO label")
    }
    if !unique_labels.contains(label) {
      unique_labels.push(label)
    }
    let key = match cell.identity().key {
      Some(key) => key.value()
      None => fail("every day cell needs a stable key")
    }
    if !unique_keys.contains(key) {
      unique_keys.push(key)
    }
    if semantics.selected == Some(true) {
      selected_labels.push(label)
    }
    if semantics.disabled == Some(true) {
      disabled_count = disabled_count + 1
    }
    guard semantics.collection is Some(collection) else {
      fail("every day cell needs collection metadata")
    }
    assert_eq(collection.row_count, Some(6))
    assert_eq(collection.column_count, Some(7))
    assert_eq(collection.set_size, Some(30))
    guard collection.row_index is Some(row_index) else {
      fail("every day cell needs a row index")
    }
    guard collection.column_index is Some(column_index) else {
      fail("every day cell needs a column index")
    }
    assert_true(row_index >= 0 && row_index < 6)
    assert_true(column_index >= 0 && column_index < 7)
  }
  assert_eq(unique_labels.length(), 30)
  assert_eq(unique_keys.length(), 30)
  assert_eq(selected_labels, ["2024-06-15"])
  assert_eq(disabled_count, 19)
  let first_cell = cells[0]
  guard first_cell.semantics().collection is Some(first_collection) else {
    fail("expected first-day collection metadata")
  }
  assert_eq(first_collection.row_index, Some(0))
  assert_eq(first_collection.column_index, Some(6))
  let layout = panel.layout(datepicker_test_layout_context())
  assert_eq(layout.child_frames.length(), 30)
  assert_eq(layout.child_frames[0].origin.x, 240.0)
  assert_eq(layout.child_frames[0].origin.y, 86.0)
  assert_eq(layout.child_frames[0].size.width, 40.0)
  assert_eq(layout.child_frames[0].size.height, 36.0)
  assert_eq(
    datepicker_day_at_position(
      datepicker_test_panel_frame(),
      datepicker_test_day_position(
        datepicker_test_panel_frame(),
        datepicker_test_date(year=2024, month=6, day=1),
        15,
      ),
      datepicker_test_date(year=2024, month=6, day=1),
    ),
    Some(15),
  )
}

///|
test "day semantics activation and keyboard selection honor min and max" {
  let model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=1),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let view = datepicker_test_host(
    model,
    min_date=Some(datepicker_test_date(year=2024, month=6, day=5)),
    max_date=Some(datepicker_test_date(year=2024, month=6, day=20)),
  )
  guard datepicker_test_find_panel(view) is Some(panel) else {
    fail("expected DatePickerPanel in the popup tree")
  }
  let action_context = datepicker_test_action_context()
  guard datepicker_test_cell_by_label(panel, "2024-06-01")
    is Some(disabled_cell) else {
    fail("expected disabled first-day cell")
  }
  assert_eq(disabled_cell.semantics().disabled, Some(true))
  let disabled_result = disabled_cell.dispatch_semantics_action(
    action_context,
    @core.SemanticsAction::Activate,
  )
  assert_false(disabled_result.accepted)
  assert_eq(disabled_result.messages, [])
  guard datepicker_test_cell_by_label(panel, "2024-06-05") is Some(enabled_cell) else {
    fail("expected enabled fifth-day cell")
  }
  assert_eq(enabled_cell.semantics().disabled, Some(false))
  let enabled_result = enabled_cell.dispatch_semantics_action(
    action_context,
    @core.SemanticsAction::Activate,
  )
  assert_true(enabled_result.accepted)
  assert_eq(enabled_result.messages, [
    DateSelected(datepicker_test_date(year=2024, month=6, day=5)),
    ExpandedChanged(false),
  ])
  assert_eq(
    datepicker_test_cell_by_label(panel, "2024-06-21").unwrap().semantics().disabled,
    Some(true),
  )
  // The active date starts at the selected, out-of-range June 1. Enter/Space
  // must not select or close the popup.
  let enter = panel.event(
    datepicker_test_event_context(event=datepicker_test_key("Enter")),
  )
  assert_true(enter.changed)
  assert_eq(enter.messages, [])
  let space = panel.event(
    datepicker_test_event_context(event=datepicker_test_key("Space")),
  )
  assert_eq(space.messages, [])
  // Move into the allowed range, then Enter selects June 5.
  let mut state = datepicker_test_state()
  for _ in 0..<4 {
    let moved = panel.event(
      datepicker_test_event_context(
        event=datepicker_test_key("ArrowRight"),
        state~,
      ),
    )
    state = moved.state.unwrap()
  }
  assert_true(
    state.read_slot(datepicker_active_day_slot()) is ActiveDay(2024, 6, 5),
  )
  let selected = panel.event(
    datepicker_test_event_context(event=datepicker_test_key("Enter"), state~),
  )
  assert_eq(selected.messages, [
    DateSelected(datepicker_test_date(year=2024, month=6, day=5)),
    ExpandedChanged(false),
  ])
  let beyond_max = datepicker_test_state().with_slot(
    datepicker_active_day_slot(),
    ActiveDay(2024, 6, 25),
  )
  let rejected = panel.event(
    datepicker_test_event_context(
      event=datepicker_test_key("Enter"),
      state=beyond_max,
    ),
  )
  assert_true(rejected.changed)
  assert_eq(rejected.messages, [])
}

///|
test "arrow keys move active across days and weeks without selecting it" {
  let model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=15),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let view = datepicker_test_host(model)
  guard datepicker_test_find_panel(view) is Some(panel) else {
    fail("expected DatePickerPanel in the popup tree")
  }
  let right = panel.event(
    datepicker_test_event_context(event=datepicker_test_key("ArrowRight")),
  )
  assert_eq(right.messages, [])
  let right_state = right.state.unwrap()
  assert_true(
    right_state.read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 6, 16),
  )
  assert_eq(
    datepicker_test_cell_by_label(panel, "2024-06-16").unwrap().semantics().selected,
    Some(false),
  )
  assert_eq(
    datepicker_test_cell_by_label(panel, "2024-06-15").unwrap().semantics().selected,
    Some(true),
  )
  let active_paint = panel.paint(
    datepicker_test_paint_context(state=right_state),
  )
  assert_eq(active_paint.post_commands.length(), 1)
  assert_true(
    active_paint.post_commands[0]
    is @core.DrawCommand::StrokeRoundedRect(_, _, 2.0),
  )
  let down = panel.event(
    datepicker_test_event_context(
      event=datepicker_test_key("ArrowDown"),
      state=right_state,
    ),
  )
  assert_true(
    down.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 6, 23),
  )
  let space = panel.event(
    datepicker_test_event_context(
      event=datepicker_test_key("Space"),
      state=down.state.unwrap(),
    ),
  )
  assert_eq(space.messages, [
    DateSelected(datepicker_test_date(year=2024, month=6, day=23)),
    ExpandedChanged(false),
  ])
}

///|
test "arrow keys cross month boundaries in both directions" {
  let june_model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=1),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let june_view = datepicker_test_host(june_model)
  guard datepicker_test_find_panel(june_view) is Some(june_panel) else {
    fail("expected June DatePickerPanel")
  }
  let june_first = datepicker_test_state().with_slot(
    datepicker_active_day_slot(),
    ActiveDay(2024, 6, 1),
  )
  let up = june_panel.event(
    datepicker_test_event_context(
      event=datepicker_test_key("ArrowUp"),
      state=june_first,
    ),
  )
  assert_eq(up.messages, [
    ViewMonthChanged(datepicker_test_date(year=2024, month=5, day=1)),
  ])
  assert_true(
    up.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 5, 25),
  )
  datepicker_test_apply_all(june_model, up.messages)
  assert_eq(
    datepicker_test_find_panel(datepicker_test_host(june_model))
    .unwrap()
    .semantics().label,
    Some("2024-05 Calendar"),
  )
  let july_model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=7, day=15),
    view_month: datepicker_test_date(year=2024, month=7, day=1),
    expanded: true,
  })
  let july_view = datepicker_test_host(july_model)
  guard datepicker_test_find_panel(july_view) is Some(july_panel) else {
    fail("expected July DatePickerPanel")
  }
  let july_first = datepicker_test_state().with_slot(
    datepicker_active_day_slot(),
    ActiveDay(2024, 7, 1),
  )
  let left = july_panel.event(
    datepicker_test_event_context(
      event=datepicker_test_key("ArrowLeft"),
      state=july_first,
    ),
  )
  assert_eq(left.messages, [
    ViewMonthChanged(datepicker_test_date(year=2024, month=6, day=1)),
  ])
  assert_true(
    left.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 6, 30),
  )
  datepicker_test_apply_all(july_model, left.messages)
  assert_eq(
    datepicker_test_find_panel(datepicker_test_host(july_model))
    .unwrap()
    .semantics().label,
    Some("2024-06 Calendar"),
  )
}

///|
test "controlled month rebuild refreshes every day cell after crossing a month" {
  let model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=30),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let view = datepicker_test_host(model)
  guard datepicker_test_find_panel(view) is Some(june_panel) else {
    fail("expected June DatePickerPanel")
  }
  let crossed = june_panel.event(
    datepicker_test_event_context(event=datepicker_test_key("ArrowRight")),
  )
  assert_eq(crossed.messages, [
    ViewMonthChanged(datepicker_test_date(year=2024, month=7, day=1)),
  ])
  assert_true(
    crossed.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 7, 1),
  )
  datepicker_test_apply_all(model, crossed.messages)
  let rebuilt = datepicker_test_host(model)
  guard datepicker_test_find_panel(rebuilt) is Some(july_panel) else {
    fail("expected rebuilt July DatePickerPanel")
  }
  assert_eq(july_panel.semantics().label, Some("2024-07 Calendar"))
  guard july_panel.semantics().collection is Some(july_collection) else {
    fail("expected July grid collection metadata")
  }
  assert_eq(july_collection.row_count, Some(5))
  assert_eq(july_collection.column_count, Some(7))
  let july_labels = datepicker_test_labels(july_panel)
  assert_eq(july_labels.length(), 31)
  assert_eq(july_labels[0], "2024-07-01")
  assert_eq(july_labels[30], "2024-07-31")
  assert_eq(
    july_panel.layout(datepicker_test_layout_context()).child_frames.length(),
    31,
  )
  let july_cell = match
    datepicker_test_cell_by_label(july_panel, "2024-07-01") {
    Some(cell) => cell
    None => fail("rebuilt July grid must expose July 1")
  }
  let selected = july_cell.dispatch_semantics_action(
    datepicker_test_action_context(),
    @core.SemanticsAction::Activate,
  )
  assert_true(selected.accepted)
  assert_eq(selected.messages, [
    DateSelected(datepicker_test_date(year=2024, month=7, day=1)),
    ExpandedChanged(false),
  ])
  datepicker_test_apply_all(model, selected.messages)
  assert_true(datepicker_test_find_panel(datepicker_test_host(model)) is None)
}

///|
test "Home and End clamp to the visible week and PageUp/PageDown clamp the day" {
  let june_model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=19),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let june_view = datepicker_test_host(june_model)
  guard datepicker_test_find_panel(june_view) is Some(june_panel) else {
    fail("expected June DatePickerPanel")
  }
  let home = june_panel.event(
    datepicker_test_event_context(event=datepicker_test_key("Home")),
  )
  assert_true(
    home.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 6, 16),
  )
  let end = june_panel.event(
    datepicker_test_event_context(
      event=datepicker_test_key("End"),
      state=home.state.unwrap(),
    ),
  )
  assert_true(
    end.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 6, 22),
  )
  let january_model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=1, day=31),
    view_month: datepicker_test_date(year=2024, month=1, day=1),
    expanded: true,
  })
  let january_view = datepicker_test_host(january_model)
  guard datepicker_test_find_panel(january_view) is Some(january_panel) else {
    fail("expected January DatePickerPanel")
  }
  let page_down = january_panel.event(
    datepicker_test_event_context(event=datepicker_test_key("PageDown")),
  )
  assert_eq(page_down.messages, [
    ViewMonthChanged(datepicker_test_date(year=2024, month=2, day=1)),
  ])
  assert_true(
    page_down.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 2, 29),
  )
  datepicker_test_apply_all(january_model, page_down.messages)
  guard datepicker_test_find_panel(datepicker_test_host(january_model))
    is Some(february_panel) else {
    fail("expected rebuilt February DatePickerPanel")
  }
  assert_eq(datepicker_test_labels(february_panel).length(), 29)
  let march_model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=3, day=31),
    view_month: datepicker_test_date(year=2024, month=3, day=1),
    expanded: true,
  })
  let march_view = datepicker_test_host(march_model)
  guard datepicker_test_find_panel(march_view) is Some(march_panel) else {
    fail("expected March DatePickerPanel")
  }
  let page_up = march_panel.event(
    datepicker_test_event_context(event=datepicker_test_key("PageUp")),
  )
  assert_eq(page_up.messages, [
    ViewMonthChanged(datepicker_test_date(year=2024, month=2, day=1)),
  ])
  assert_true(
    page_up.state.unwrap().read_slot(datepicker_active_day_slot())
    is ActiveDay(2024, 2, 29),
  )
}

///|
test "pointer and keyboard selection emit the same messages" {
  let model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=15),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let view = datepicker_test_host(model)
  guard datepicker_test_find_panel(view) is Some(panel) else {
    fail("expected June DatePickerPanel")
  }
  let frame = datepicker_test_panel_frame()
  let pointer_position = datepicker_test_day_position(
    frame,
    datepicker_test_date(year=2024, month=6, day=1),
    16,
  )
  let pointer = panel.event(
    datepicker_test_event_context(
      event=datepicker_test_pointer(position=pointer_position, phase=Up),
    ),
  )
  let moved = panel.event(
    datepicker_test_event_context(event=datepicker_test_key("ArrowRight")),
  )
  let keyboard = panel.event(
    datepicker_test_event_context(
      event=datepicker_test_key("Enter"),
      state=moved.state.unwrap(),
    ),
  )
  assert_eq(pointer.messages, keyboard.messages)
  assert_eq(pointer.messages, [
    DateSelected(datepicker_test_date(year=2024, month=6, day=16)),
    ExpandedChanged(false),
  ])
}

///|
test "month navigation stays open and pointer selection closes the popup" {
  let model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=15),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let view = datepicker_test_host(model)
  guard datepicker_test_find_panel(view) is Some(june_panel) else {
    fail("expected June DatePickerPanel")
  }
  let frame = datepicker_test_panel_frame()
  let left_nav = datepicker_left_nav_frame(frame)
  let previous = june_panel.event(
    datepicker_test_event_context(
      event=datepicker_test_pointer(
        position=@core.Point::new(
          x=left_nav.origin.x + left_nav.size.width / 2.0,
          y=left_nav.origin.y + left_nav.size.height / 2.0,
        ),
        phase=Up,
      ),
    ),
  )
  assert_true(previous.activated)
  assert_eq(previous.messages, [
    ViewMonthChanged(datepicker_test_date(year=2024, month=5, day=1)),
  ])
  datepicker_test_apply_all(model, previous.messages)
  let may_view = datepicker_test_host(model)
  guard datepicker_test_find_panel(may_view) is Some(may_panel) else {
    fail("month navigation must keep the popup presented")
  }
  assert_eq(may_panel.semantics().label, Some("2024-05 Calendar"))
  let day_position = datepicker_test_day_position(
    frame,
    datepicker_test_date(year=2024, month=5, day=1),
    20,
  )
  let selection = may_panel.event(
    datepicker_test_event_context(
      event=datepicker_test_pointer(position=day_position, phase=Up),
    ),
  )
  assert_eq(selection.messages, [
    DateSelected(datepicker_test_date(year=2024, month=5, day=20)),
    ExpandedChanged(false),
  ])
  datepicker_test_apply_all(model, selection.messages)
  assert_true(datepicker_test_find_panel(datepicker_test_host(model)) is None)
}

///|
test "trigger semantics expose ComboBox state and activate toggles expansion" {
  let model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=15),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: true,
  })
  let view = datepicker_test_host(model)
  let trigger = view.children()[0]
  let semantics = trigger.semantics()
  // The trigger used to expose Menu. ComboBox keeps the same activate
  // contract while also carrying the expanded/collapsed state consumers need.
  assert_eq(semantics.role, Some(@core.SemanticsRole::ComboBox))
  assert_eq(semantics.expanded, Some(true))
  assert_eq(semantics.label, Some("Select date"))
  assert_eq(semantics.value, Some("2024-6-15"))
  assert_true(trigger.accepts_focus())
  let result = trigger.dispatch_semantics_action(
    datepicker_test_action_context(
      frame=@core.Rect::new(x=0.0, y=0.0, width=200.0, height=40.0),
    ),
    @core.SemanticsAction::Activate,
  )
  assert_true(result.accepted)
  assert_eq(result.messages, [ExpandedChanged(false)])
  datepicker_test_apply_all(model, result.messages)
  assert_true(datepicker_test_find_panel(datepicker_test_host(model)) is None)
  let closed_model : Ref[DatePickerHostModel] = Ref({
    selected: datepicker_test_date(year=2024, month=6, day=15),
    view_month: datepicker_test_date(year=2024, month=6, day=1),
    expanded: false,
  })
  let closed_trigger = datepicker_test_host(closed_model).children()[0]
  let opened = closed_trigger.dispatch_semantics_action(
    datepicker_test_action_context(
      frame=@core.Rect::new(x=0.0, y=0.0, width=200.0, height=40.0),
    ),
    @core.SemanticsAction::Activate,
  )
  assert_eq(opened.messages, [ExpandedChanged(true)])
}

///|
test "legacy constructor still selects by pointer and documents slot fallback" {
  let selected : @core.DateValue = datepicker_test_date(
    year=2024,
    month=1,
    day=31,
  )
  let view : @core.View[DatePickerTestMsg] = datepicker(
    selected~,
    on_select=date => DateSelected(date),
    expanded=true,
    on_expanded_change=open => ExpandedChanged(open),
  )
  guard datepicker_test_find_panel(view) is Some(panel) else {
    fail("expected legacy DatePickerPanel")
  }
  assert_true(panel.accepts_focus())
  assert_eq(datepicker_test_labels(panel).length(), 31)
  let crossed = panel.event(
    datepicker_test_event_context(event=datepicker_test_key("ArrowRight")),
  )
  // Without a controlled view_month there is no callback, so the internal
  // slot is only the visual fallback. The static day-cell snapshot remains
  // January until the parent rebuilds the View.
  assert_true(
    crossed.state.unwrap().read_slot(datepicker_view_date_slot())
    is Month(2024, 2),
  )
  assert_eq(datepicker_test_labels(panel)[0], "2024-01-01")
  let frame = datepicker_test_panel_frame()
  let position = datepicker_test_day_position(
    frame,
    datepicker_test_date(year=2024, month=1, day=1),
    16,
  )
  let pointer = panel.event(
    datepicker_test_event_context(
      event=datepicker_test_pointer(position~, phase=Up),
    ),
  )
  assert_eq(pointer.messages, [
    DateSelected(datepicker_test_date(year=2024, month=1, day=16)),
    ExpandedChanged(false),
  ])
}
