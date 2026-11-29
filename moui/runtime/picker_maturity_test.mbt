///|
/// End-to-end maturity checks for the built-in picker: focus trap, keyboard
/// active-row navigation that skips disabled options, type-ahead, Tab
/// dismissal, pointer selection, and scroll reveal/drag.

///|
priv enum PickerMaturityMessage {
  PickerMaturityExpanded(Bool)
  PickerMaturitySelected(String)
}

///|
priv struct PickerMaturityModel {
  expanded : Bool
  selected : String
}

///|
fn picker_maturity_runtime(
  item_count~ : Int32,
  selected~ : String,
  max_height~ : Double = 200.0,
  disabled~ : Bool = false,
  invalid~ : Bool = false,
) -> @runtime.AppRuntime {
  let items : Array[@views.PickerItem] = []
  for index in 0..<item_count {
    let disabled_row = index == 1
    items.push(
      @views.picker_item("row-\{index}", "Row \{index}", disabled=disabled_row),
    )
  }
  let program = @core.Program::simple(
    init={ expanded: false, selected, },
    update=(model, message) => {
      match message {
        PickerMaturityExpanded(expanded) => { ..model, expanded, }
        PickerMaturitySelected(selected) => { selected, expanded: false, }
      }
    },
    view=model => {
      @views.column(
        [
          @views.frame(
            @views.picker(
              items,
              selected=model.selected,
              on_select=id => PickerMaturitySelected(id),
              expanded=model.expanded,
              on_expanded_change=open => PickerMaturityExpanded(open),
              placeholder="Pick",
              disabled~,
              invalid~,
              max_height~,
            ),
            width=200.0,
            height=40.0,
          ),
        ],
        spacing=0.0,
      )
    },
  )
  @runtime.AppRuntime::new_program(
    program~,
    size=@core.Size::new(width=240.0, height=400.0),
  )
}

///|
fn picker_maturity_snapshot(
  runtime : @runtime.AppRuntime,
) -> @runtime.SemanticsSnapshot {
  match runtime.read_semantics() {
    Ok(Full(snapshot)) => snapshot
    _ => abort("expected a full semantics snapshot")
  }
}

///|
fn picker_maturity_node_by_role(
  snapshot : @runtime.SemanticsSnapshot,
  role : @core.SemanticsRole,
) -> @core.SemanticsNode? {
  for node in snapshot.nodes() {
    if node.role == role {
      return Some(node)
    }
  }
  None
}

///|
fn picker_maturity_option(
  snapshot : @runtime.SemanticsSnapshot,
  label : String,
) -> @core.SemanticsNode? {
  for node in snapshot.nodes() {
    if node.role == @core.SemanticsRole::Option && node.label == label {
      return Some(node)
    }
  }
  None
}

///|
fn picker_maturity_focused_role(
  snapshot : @runtime.SemanticsSnapshot,
) -> @core.SemanticsRole? {
  match snapshot.focused() {
    Some(id) => {
      for node in snapshot.nodes() {
        if node.node_id == id {
          return Some(node.role)
        }
      }
      None
    }
    None => None
  }
}

///|
fn picker_maturity_pointer(
  runtime : @runtime.AppRuntime,
  phase : @core.PointerPhase,
  x : Double,
  y : Double,
  wheel_y~ : Double = 0.0,
) -> Unit {
  ignore(
    runtime.dispatch_event(
      Pointer(
        @core.PointerEvent::new(
          position=@core.Point::new(x~, y~),
          phase~,
          wheel_delta=@core.Point::new(x=0.0, y=wheel_y),
        ),
      ),
    ),
  )
}

///|
fn picker_maturity_click(
  runtime : @runtime.AppRuntime,
  x : Double,
  y : Double,
) -> Unit {
  picker_maturity_pointer(runtime, Down, x, y)
  picker_maturity_pointer(runtime, Up, x, y)
  ignore(runtime.draw_frame())
}

///|
fn picker_maturity_key(
  runtime : @runtime.AppRuntime,
  key : String,
  text~ : String? = None,
) -> Unit {
  ignore(
    runtime.dispatch_event(Keyboard(@core.KeyboardEvent::new(key~, text~))),
  )
  ignore(runtime.draw_frame())
}

///|
fn picker_maturity_selected(runtime : @runtime.AppRuntime) -> String {
  let snapshot = picker_maturity_snapshot(runtime)
  match picker_maturity_node_by_role(snapshot, @core.SemanticsRole::ComboBox) {
    Some(node) => node.value
    None => abort("expected picker ComboBox semantics")
  }
}

///|
test "picker keyboard skips disabled rows, closes on Enter, and restores focus" {
  let runtime = picker_maturity_runtime(item_count=5, selected="row-0")
  picker_maturity_click(runtime, 20.0, 20.0)

  let open_snapshot = picker_maturity_snapshot(runtime)
  assert_true(
    picker_maturity_node_by_role(open_snapshot, @core.SemanticsRole::Menu)
    is Some(_),
  )
  assert_eq(
    picker_maturity_focused_role(open_snapshot),
    Some(@core.SemanticsRole::Menu),
  )
  let banana = picker_maturity_option(open_snapshot, "Row 1")
  guard banana is Some(disabled_row) else {
    fail("expected the disabled row semantics")
  }
  assert_true(disabled_row.state.disabled)

  // Row 1 is disabled, so ArrowDown lands on Row 2.
  picker_maturity_key(runtime, "ArrowDown", text=None)
  picker_maturity_key(runtime, "Enter", text=None)
  assert_eq(picker_maturity_selected(runtime), "Row 2")
  let closed_snapshot = picker_maturity_snapshot(runtime)
  assert_eq(
    picker_maturity_focused_role(closed_snapshot),
    Some(@core.SemanticsRole::ComboBox),
  )
  guard picker_maturity_node_by_role(
      closed_snapshot,
      @core.SemanticsRole::ComboBox,
    )
    is Some(closed_combo) else {
    fail("expected picker trigger semantics after close")
  }
  assert_false(closed_combo.state.expanded)
}

///|
test "picker typeahead selects an enabled matching option" {
  let runtime = picker_maturity_runtime(item_count=5, selected="row-0")
  picker_maturity_click(runtime, 20.0, 20.0)
  // Row 1 is disabled and also matches "R", so type-ahead must skip it.
  picker_maturity_key(runtime, "R", text=Some("R"))
  picker_maturity_key(runtime, "Enter", text=None)
  assert_eq(picker_maturity_selected(runtime), "Row 2")
}

///|
test "picker Tab closes without changing the selection" {
  let runtime = picker_maturity_runtime(item_count=5, selected="row-0")
  picker_maturity_click(runtime, 20.0, 20.0)
  picker_maturity_key(runtime, "Tab", text=None)
  assert_eq(picker_maturity_selected(runtime), "Row 0")
  let snapshot = picker_maturity_snapshot(runtime)
  guard picker_maturity_node_by_role(snapshot, @core.SemanticsRole::ComboBox)
    is Some(combo) else {
    fail("expected picker trigger semantics")
  }
  assert_false(combo.state.expanded)
}

///|
test "picker pointer skips disabled rows and selects enabled rows" {
  let runtime = picker_maturity_runtime(item_count=5, selected="row-0")
  picker_maturity_click(runtime, 20.0, 20.0)

  // Row 1 spans y=[80,116) and is disabled: the popup stays open and the
  // selection does not move.
  picker_maturity_click(runtime, 30.0, 96.0)
  let still_open = picker_maturity_snapshot(runtime)
  assert_true(
    picker_maturity_node_by_role(still_open, @core.SemanticsRole::Menu)
    is Some(_),
  )
  picker_maturity_key(runtime, "Tab", text=None)
  assert_eq(picker_maturity_selected(runtime), "Row 0")

  // Reopen and select Row 2, which spans y=[116,152).
  picker_maturity_click(runtime, 20.0, 20.0)
  picker_maturity_click(runtime, 30.0, 130.0)
  assert_eq(picker_maturity_selected(runtime), "Row 2")
}

///|
test "picker reveals the selected row and scrolls by wheel and drag" {
  let runtime = picker_maturity_runtime(
    item_count=12,
    selected="row-5",
    max_height=100.0,
  )
  picker_maturity_click(runtime, 20.0, 20.0)
  let opened = picker_maturity_snapshot(runtime)
  guard picker_maturity_node_by_role(opened, @core.SemanticsRole::Menu)
    is Some(menu) else {
    fail("expected picker popup semantics")
  }
  guard picker_maturity_option(opened, "Row 5") is Some(selected_row) else {
    fail("expected the selected row semantics")
  }
  assert_true(selected_row.frame.origin.y >= menu.frame.origin.y)
  assert_true(
    selected_row.frame.origin.y + selected_row.frame.size.height <=
    menu.frame.origin.y + menu.frame.size.height,
  )

  // Wheel up scrolls the content down by 20px.
  picker_maturity_pointer(runtime, Move, 30.0, 90.0, wheel_y=20.0)
  ignore(runtime.draw_frame())
  let after_wheel = picker_maturity_snapshot(runtime)
  guard picker_maturity_option(after_wheel, "Row 5") is Some(wheeled_row) else {
    fail("expected the selected row semantics after wheel")
  }
  assert_true(wheeled_row.frame.origin.y > selected_row.frame.origin.y)

  // Dragging up scrolls the content up; releasing after a drag must not select
  // the row under the pointer.
  picker_maturity_pointer(runtime, Down, 30.0, 90.0)
  picker_maturity_pointer(runtime, Move, 30.0, 50.0)
  picker_maturity_pointer(runtime, Up, 30.0, 50.0)
  ignore(runtime.draw_frame())
  let after_drag = picker_maturity_snapshot(runtime)
  guard picker_maturity_option(after_drag, "Row 5") is Some(dragged_row) else {
    fail("expected the selected row semantics after drag")
  }
  assert_true(dragged_row.frame.origin.y < wheeled_row.frame.origin.y)
  assert_true(
    picker_maturity_node_by_role(after_drag, @core.SemanticsRole::Menu)
    is Some(_),
  )
  picker_maturity_key(runtime, "Tab", text=None)
  assert_eq(picker_maturity_selected(runtime), "Row 5")
}

///|
test "disabled picker exposes disabled and invalid semantics and does not open" {
  let runtime = picker_maturity_runtime(
    item_count=3,
    selected="row-0",
    disabled=true,
    invalid=true,
  )
  picker_maturity_click(runtime, 20.0, 20.0)
  let snapshot = picker_maturity_snapshot(runtime)
  guard picker_maturity_node_by_role(snapshot, @core.SemanticsRole::ComboBox)
    is Some(combo) else {
    fail("expected picker trigger semantics")
  }
  assert_true(combo.state.disabled)
  assert_true(combo.state.invalid)
  assert_false(combo.state.expanded)
  assert_true(
    picker_maturity_node_by_role(snapshot, @core.SemanticsRole::Menu) is None,
  )
}
