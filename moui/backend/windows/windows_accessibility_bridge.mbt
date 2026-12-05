///|
priv struct WindowsAccessibilityBinding {
  window_id : @host.WindowId
  mut cursor : @core.SemanticsGeneration?
  mut attached : Bool
}

///|
priv struct WindowsAccessibilityState {
  mut bindings : Array[WindowsAccessibilityBinding]
}

///|
fn WindowsAccessibilityState::new() -> WindowsAccessibilityState {
  { bindings: [], }
}

///|
fn WindowsAccessibilityState::binding(
  self : WindowsAccessibilityState,
  window_id : @host.WindowId,
) -> WindowsAccessibilityBinding {
  for binding in self.bindings {
    if binding.window_id == window_id {
      return binding
    }
  }
  let binding = { window_id, cursor: None, attached: false, }
  self.bindings.push(binding)
  binding
}

///|
fn WindowsAccessibilityState::remove(
  self : WindowsAccessibilityState,
  window_id : @host.WindowId,
) -> Unit {
  self.bindings = self.bindings.filter(binding => binding.window_id != window_id)
}

///|
extern "C" fn windows_accessibility_attach_native(hwnd : UInt64) -> Int32 = "moui_windows_accessibility_attach"

///|
extern "C" fn windows_accessibility_begin_native(
  hwnd : UInt64,
  full : Int32,
  generation : UInt64,
  root : UInt64,
  focused : UInt64,
  semantic_focused : UInt64,
) -> Int32 = "moui_windows_accessibility_begin"

///|
extern "C" fn windows_accessibility_remove_native(
  hwnd : UInt64,
  node_id : UInt64,
) -> Unit = "moui_windows_accessibility_remove"

///|
#borrow(semantic_id, role, label, value, description, children, labelled_by, described_by, controls, error_message, active_descendant)
extern "C" fn windows_accessibility_upsert_native(
  hwnd : UInt64,
  node_id : UInt64,
  generation : UInt64,
  semantic_id : Bytes,
  role : Bytes,
  label : Bytes,
  value : Bytes,
  description : Bytes,
  state_flags : UInt64,
  checked : Int32,
  numeric_flags : Int32,
  numeric_current : Double,
  numeric_min : Double,
  numeric_max : Double,
  numeric_step : Double,
  text_flags : Int32,
  selection_start : Int32,
  selection_end : Int32,
  caret : Int32,
  row_index : Int32,
  row_count : Int32,
  row_span : Int32,
  column_index : Int32,
  column_count : Int32,
  column_span : Int32,
  set_size : Int32,
  set_position : Int32,
  action_flags : UInt64,
  live : Int32,
  live_atomic : Int32,
  frame_x : Double,
  frame_y : Double,
  frame_width : Double,
  frame_height : Double,
  children : Bytes,
  labelled_by : Bytes,
  described_by : Bytes,
  controls : Bytes,
  error_message : Bytes,
  active_descendant : Bytes,
) -> Unit = "moui_windows_accessibility_upsert"

///|
extern "C" fn windows_accessibility_end_native(hwnd : UInt64) -> Unit = "moui_windows_accessibility_end"

///|
#borrow(text)
extern "C" fn windows_accessibility_announce_native(
  hwnd : UInt64,
  node_id : UInt64,
  live : Int32,
  is_atomic : Int32,
  text : Bytes,
) -> Unit = "moui_windows_accessibility_announce"

///|
extern "C" fn windows_accessibility_take_action_native(hwnd : UInt64) -> Bytes = "moui_windows_accessibility_take_action"

///|
extern "C" fn windows_accessibility_dispose_native(hwnd : UInt64) -> Unit = "moui_windows_accessibility_dispose"

///|
#borrow(message)
extern "C" fn windows_accessibility_record_evidence_native(
  message : Bytes,
) -> Unit = "moui_windows_accessibility_record_evidence"

///|
fn windows_accessibility_evidence(message : String) -> Unit {
  windows_accessibility_record_evidence_native(@utf8.encode(message, bom=false))
}

///|
fn windows_semantics_role_code(role : @core.SemanticsRole) -> String {
  match role {
    None => "none"
    Text => "text"
    Link => "link"
    Heading => "heading"
    Navigation => "navigation"
    Main => "main"
    Button => "button"
    Checkbox => "checkbox"
    TextField => "text_field"
    List => "list"
    ListItem => "list_item"
    Grid => "grid"
    ScrollView => "scroll_view"
    Switch => "switch"
    Radio => "radio"
    Slider => "slider"
    Progress => "progress"
    Tab => "tab"
    Dialog => "dialog"
    Tooltip => "tooltip"
    Menu => "menu"
    ButtonGroup => "button_group"
    Form => "form"
    FormField => "form_field"
    Tree => "tree"
    TreeItem => "tree_item"
    Group => "group"
    WebView => "web_view"
    Image => "image"
    Alert => "alert"
    Status => "status"
    ComboBox => "combo_box"
    Option => "option"
    Table => "table"
    Row => "row"
    Cell => "cell"
    Separator => "separator"
    TabList => "tab_list"
    Toolbar => "toolbar"
    MenuItem => "menu_item"
  }
}

///|
fn windows_state_flags(state : @core.SemanticsState) -> UInt64 {
  let mut flags = 0UL
  if state.focused {
    flags = flags | 1UL
  }
  if state.disabled {
    flags = flags | 2UL
  }
  if state.selected {
    flags = flags | 4UL
  }
  if state.pressed {
    flags = flags | 8UL
  }
  if state.expanded {
    flags = flags | 16UL
  }
  if state.invalid {
    flags = flags | 32UL
  }
  if state.required {
    flags = flags | 64UL
  }
  if state.read_only {
    flags = flags | 128UL
  }
  if state.busy {
    flags = flags | 256UL
  }
  if state.multiline {
    flags = flags | 512UL
  }
  if state.password {
    flags = flags | 1024UL
  }
  if state.modal {
    flags = flags | 2048UL
  }
  flags
}

///|
fn windows_checked_code(value : @core.SemanticsCheckedState?) -> Int32 {
  match value {
    Some(Unchecked) => 0
    Some(Checked) => 1
    Some(Mixed) => 2
    None => -1
  }
}

///|
fn windows_action_flag(kind : @core.SemanticsActionKind) -> UInt64 {
  match kind {
    Activate => 1UL
    Focus => 2UL
    SetText => 4UL
    Submit => 8UL
    Scroll => 16UL
    Select => 32UL
    Expand => 64UL
    Collapse => 128UL
    Dismiss => 256UL
    Increment => 512UL
    Decrement => 1024UL
    SetNumericValue => 2048UL
    SetSelection => 4096UL
    ShowMenu => 8192UL
  }
}

///|
fn windows_action_flags(actions : Array[@core.SemanticsActionKind]) -> UInt64 {
  actions.fold(init=0UL, (flags, action) => flags | windows_action_flag(action))
}

///|
fn windows_live_code(value : @core.SemanticsLive) -> Int32 {
  match value {
    Off => 0
    Polite => 1
    Assertive => 2
  }
}

///|
fn windows_live_name(code : Int32) -> String {
  if code == 2 {
    "assertive"
  } else if code == 1 {
    "polite"
  } else {
    "off"
  }
}

///|
fn windows_node_ids_bytes(ids : Array[@core.SemanticsNodeId]) -> Bytes {
  @utf8.encode(ids.map(id => id.to_wire()).join(","), bom=false)
}

///|
fn windows_optional_int(value : Int32?) -> Int32 {
  value.unwrap_or(-1)
}

///|
fn windows_sync_native_node(
  hwnd : UInt64,
  generation : @core.SemanticsGeneration,
  node : @core.SemanticsNode,
) -> Unit {
  let numeric_flags = match node.numeric {
    Some(numeric) =>
      (if numeric.current is Some(_) { 1 } else { 0 }) |
      (if numeric.min is Some(_) { 2 } else { 0 }) |
      (if numeric.max is Some(_) { 4 } else { 0 }) |
      (if numeric.step is Some(_) { 8 } else { 0 })
    None => 0
  }
  let numeric = node.numeric.unwrap_or(@core.SemanticsNumericValue::new())
  let text_flags = match node.text {
    Some(text) => if text.editable { 1 } else { 0 }
    None => 0
  }
  let text = node.text.unwrap_or(@core.SemanticsTextValue::new())
  let collection = node.collection.unwrap_or(
    @core.SemanticsCollectionInfo::new(),
  )
  windows_accessibility_upsert_native(
    hwnd,
    node.node_id.value(),
    generation.value(),
    @utf8.encode(
      node.semantic_id.map(id => id.value()).unwrap_or(""),
      bom=false,
    ),
    @utf8.encode(windows_semantics_role_code(node.role), bom=false),
    @utf8.encode(node.label, bom=false),
    @utf8.encode(node.value, bom=false),
    @utf8.encode(node.description, bom=false),
    windows_state_flags(node.state),
    windows_checked_code(node.state.checked),
    numeric_flags,
    numeric.current.unwrap_or(0.0),
    numeric.min.unwrap_or(0.0),
    numeric.max.unwrap_or(0.0),
    numeric.step.unwrap_or(0.0),
    text_flags,
    windows_optional_int(text.selection.map(range => range.start)),
    windows_optional_int(text.selection.map(range => range.end)),
    windows_optional_int(text.caret),
    windows_optional_int(collection.row_index),
    windows_optional_int(collection.row_count),
    windows_optional_int(collection.row_span),
    windows_optional_int(collection.column_index),
    windows_optional_int(collection.column_count),
    windows_optional_int(collection.column_span),
    windows_optional_int(collection.set_size),
    windows_optional_int(collection.set_position),
    windows_action_flags(node.actions),
    windows_live_code(node.live),
    if node.live_atomic {
      1
    } else {
      0
    },
    node.frame.origin.x,
    node.frame.origin.y,
    node.frame.size.width,
    node.frame.size.height,
    windows_node_ids_bytes(node.children),
    windows_node_ids_bytes(node.relations.labelled_by),
    windows_node_ids_bytes(node.relations.described_by),
    windows_node_ids_bytes(node.relations.controls),
    windows_node_ids_bytes(node.relations.error_message),
    windows_node_ids_bytes(node.relations.active_descendant),
  )
}

///|
fn windows_optional_node_value(value : @core.SemanticsNodeId?) -> UInt64 {
  value.map(id => id.value()).unwrap_or(0UL)
}

///|
fn WindowsNativeHostBackend::publish_windows_accessibility_read(
  _self : WindowsNativeHostBackend,
  hwnd : UInt64,
  read : @apphost.SemanticsRead,
) -> Unit {
  match read {
    Full(snapshot) => {
      if windows_accessibility_begin_native(
          hwnd,
          1,
          snapshot.generation().value(),
          windows_optional_node_value(snapshot.root()),
          windows_optional_node_value(snapshot.focused()),
          windows_optional_node_value(snapshot.semantic_focused()),
        ) ==
        0 {
        return
      }
      for node in snapshot.nodes() {
        windows_sync_native_node(hwnd, snapshot.generation(), node)
      }
      windows_accessibility_evidence(
        "commit kind=full generation=\{snapshot.generation().to_wire()} root=\{windows_optional_node_value(snapshot.root())} nodes=\{snapshot.nodes().length()} removed=0 announcements=0",
      )
    }
    Delta(delta) => {
      if windows_accessibility_begin_native(
          hwnd,
          0,
          delta.to().value(),
          windows_optional_node_value(delta.root()),
          windows_optional_node_value(delta.focused()),
          windows_optional_node_value(delta.semantic_focused()),
        ) ==
        0 {
        return
      }
      for node_id in delta.removed() {
        windows_accessibility_remove_native(hwnd, node_id.value())
      }
      for node in delta.upserted() {
        windows_sync_native_node(hwnd, delta.to(), node)
      }
      for announcement in delta.announcements() {
        windows_accessibility_evidence(
          "announcement node=\{announcement.node_id.to_wire()} generation=\{announcement.generation.to_wire()} live=\{windows_live_name(windows_live_code(announcement.live))} atomic=\{announcement.is_atomic} text=\{announcement.text}",
        )
        windows_accessibility_announce_native(
          hwnd,
          announcement.node_id.value(),
          windows_live_code(announcement.live),
          if announcement.is_atomic {
            1
          } else {
            0
          },
          @utf8.encode(announcement.text, bom=false),
        )
      }
      windows_accessibility_evidence(
        "commit kind=delta generation=\{delta.to().to_wire()} root=\{windows_optional_node_value(delta.root())} nodes=\{delta.upserted().length()} removed=\{delta.removed().length()} announcements=\{delta.announcements().length()}",
      )
    }
    Unchanged(_) => return
  }
  windows_accessibility_end_native(hwnd)
}

///|
fn windows_parse_decimal_u64(value : String) -> UInt64? {
  if value == "" {
    return None
  }
  let mut parsed = 0UL
  for character in value {
    let code = character.to_int()
    if code < '0' || code > '9' {
      return None
    }
    let digit = (code - ('0' : Int32)).to_uint64()
    if parsed > (18446744073709551615UL - digit) / 10UL {
      return None
    }
    parsed = parsed * 10UL + digit
  }
  Some(parsed)
}

///|
fn windows_json_string_field(
  fields : Map[String, Json],
  name : String,
) -> String? {
  match fields.get(name) {
    Some(String(value)) => Some(value)
    _ => None
  }
}

///|
fn windows_native_semantics_action(
  kind : String,
  value : String,
) -> @core.SemanticsAction? {
  match kind {
    "activate" => Some(Activate)
    "focus" => Some(Focus)
    "set_text" => Some(SetText(value))
    "submit" => Some(Submit)
    "scroll_forward" => Some(Scroll(Forward))
    "scroll_backward" => Some(Scroll(Backward))
    "scroll_up" => Some(Scroll(Up))
    "scroll_down" => Some(Scroll(Down))
    "scroll_left" => Some(Scroll(Left))
    "scroll_right" => Some(Scroll(Right))
    "select" => Some(Select)
    "expand" => Some(Expand)
    "collapse" => Some(Collapse)
    "dismiss" => Some(Dismiss)
    "increment" => Some(Increment)
    "decrement" => Some(Decrement)
    "set_numeric_value" =>
      Some(SetNumericValue(@string.parse_double(value))) catch {
        _ => None
      }
    "set_selection" =>
      match value.split(",").to_array() {
        [start_text, end_text] =>
          match
            (
              windows_parse_decimal_u64(start_text.to_owned()),
              windows_parse_decimal_u64(end_text.to_owned()),
            ) {
            (Some(start), Some(end)) if start <= 2147483647UL &&
              end <= 2147483647UL =>
              Some(
                SetSelection(
                  @core.TextRange::new(start=start.to_int(), end=end.to_int()),
                ),
              )
            _ => None
          }
        _ => None
      }
    "show_menu" => Some(ShowMenu)
    _ => None
  }
}

///|
fn windows_decode_accessibility_action(
  bytes : Bytes,
) -> @apphost.PerformSemanticsActionRequest? {
  if bytes.length() == 0 {
    return None
  }
  let parsed = @json.parse(@utf8.decode_lossy(bytes[:], ignore_bom=false)) catch {
    _ => return None
  }
  guard parsed is Object(fields) &&
    windows_json_string_field(fields, "node_id") is Some(node_text) &&
    windows_json_string_field(fields, "generation") is Some(generation_text) &&
    windows_json_string_field(fields, "kind") is Some(kind) &&
    windows_parse_decimal_u64(node_text) is Some(node_id) &&
    windows_parse_decimal_u64(generation_text) is Some(_) else {
    return None
  }
  let value = windows_json_string_field(fields, "value").unwrap_or("")
  guard windows_native_semantics_action(kind, value) is Some(action) else {
    return None
  }
  Some({
    target: ByNodeId(@core.SemanticsNodeId::new(node_id)),
    action,
    // Assistive-technology actions target the node as currently on screen.
    // A captured generation goes stale whenever another action commits
    // between the payload sync that produced the element and this enqueue.
    // Latest still resolves the node against committed state and fails
    // honestly when the node no longer exists.
    precondition: Latest,
  })
}

///|
fn windows_action_kind_name(kind : @core.SemanticsActionKind) -> String {
  match kind {
    Activate => "activate"
    Focus => "focus"
    SetText => "set_text"
    Submit => "submit"
    Scroll => "scroll"
    Select => "select"
    Expand => "expand"
    Collapse => "collapse"
    Dismiss => "dismiss"
    Increment => "increment"
    Decrement => "decrement"
    SetNumericValue => "set_numeric_value"
    SetSelection => "set_selection"
    ShowMenu => "show_menu"
  }
}

///|
fn windows_action_node_name(
  request : @apphost.PerformSemanticsActionRequest,
) -> String {
  match request.target {
    ByNodeId(id) => id.to_wire()
    BySemanticId(id) => id.value()
    ByPath(_) => "path"
  }
}

///|
fn WindowsNativeHostBackend::dispatch_windows_accessibility_actions(
  _self : WindowsNativeHostBackend,
  hwnd : UInt64,
  driver : @apphost.HostRuntimeDriver,
) -> Unit {
  for ;; {
    let bytes = windows_accessibility_take_action_native(hwnd)
    if bytes.length() == 0 {
      return
    }
    match windows_decode_accessibility_action(bytes) {
      Some(request) =>
        match driver.perform_semantics_action(request) {
          Ok(receipt) =>
            windows_accessibility_evidence(
              "action-receipt node=\{windows_action_node_name(request)} kind=\{windows_action_kind_name(request.action.kind())} before=\{receipt.before.to_wire()} after=\{receipt.after.to_wire()} pending=\{receipt.pending_work}",
            )
          Err(error) =>
            windows_accessibility_evidence(
              "action-rejected node=\{windows_action_node_name(request)} kind=\{windows_action_kind_name(request.action.kind())} error=\{Repr(error)}",
            )
        }
      None =>
        windows_accessibility_evidence(
          "action-rejected kind=decode error=invalid_request",
        )
    }
  }
}

///|
fn WindowsNativeHostBackend::sync_accessibility_window(
  self : WindowsNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  guard self.core.platform_slots.lookup_host(window_id) is Some(platform_slot) &&
    self.core.lifecycle.runtime_slots().lookup(window_id) is Some(runtime_slot) else {
    return
  }
  let hwnd = platform_slot.window.native_window_handle()
  let binding = self.accessibility_state.binding(window_id)
  if !binding.attached {
    binding.attached = windows_accessibility_attach_native(hwnd) != 0
  }
  if !binding.attached {
    return
  }
  self.dispatch_windows_accessibility_actions(hwnd, runtime_slot.driver)
  let read = match binding.cursor {
    Some(generation) => runtime_slot.driver.read_semantics(since=generation)
    None => runtime_slot.driver.read_semantics()
  }
  match read {
    Ok(value) => {
      self.publish_windows_accessibility_read(hwnd, value)
      binding.cursor = match value {
        Full(snapshot) => Some(snapshot.generation())
        Delta(delta) => Some(delta.to())
        Unchanged(generation) => Some(generation)
      }
    }
    Err(_) => ()
  }
}

///|
fn WindowsNativeHostBackend::sync_accessibility_windows(
  self : WindowsNativeHostBackend,
) -> Unit {
  for slot in self.core.lifecycle.runtime_slots().open_slots() {
    self.sync_accessibility_window(slot.id)
  }
}

///|
fn WindowsNativeHostBackend::dispose_accessibility_window(
  self : WindowsNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  match self.core.platform_slots.lookup_host(window_id) {
    Some(slot) =>
      windows_accessibility_dispose_native(slot.window.native_window_handle())
    None => ()
  }
  self.accessibility_state.remove(window_id)
}
