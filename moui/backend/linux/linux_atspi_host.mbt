///|
priv struct LinuxAtspiWindowBinding {
  window_id : @host.WindowId
  mut cursor : @core.SemanticsGeneration?
  mut root : UInt64?
  mut attached : Bool
  /// Last published synthetic CSD titlebar tree for this window.
  mut titlebar_fingerprint : String?
  mut titlebar_nodes_published : Bool
  mut titlebar_root : UInt64?
  mut titlebar_reserved_committed_ids : Array[UInt64]
}

///|
priv struct LinuxAtspiHostState {
  mut bindings : Array[LinuxAtspiWindowBinding]
}

///|
fn LinuxAtspiHostState::new() -> LinuxAtspiHostState {
  { bindings: [], }
}

///|
fn LinuxAtspiHostState::binding(
  self : LinuxAtspiHostState,
  window_id : @host.WindowId,
) -> LinuxAtspiWindowBinding {
  for binding in self.bindings {
    if binding.window_id == window_id {
      return binding
    }
  }
  let binding = {
    window_id,
    cursor: None,
    root: None,
    attached: false,
    titlebar_fingerprint: None,
    titlebar_nodes_published: false,
    titlebar_root: None,
    titlebar_reserved_committed_ids: [],
  }
  self.bindings.push(binding)
  binding
}

///|
fn LinuxAtspiHostState::remove(
  self : LinuxAtspiHostState,
  window_id : @host.WindowId,
) -> Unit {
  self.bindings = self.bindings.filter(binding => binding.window_id != window_id)
}

///|
extern "C" fn linux_atspi_attach_native() -> Int32 = "moui_linux_atspi_attach"

///|
extern "C" fn linux_atspi_set_active_native(
  window_id : UInt64,
  active : Int32,
) -> Int32 = "moui_linux_atspi_set_active"

///|
extern "C" fn linux_x11_window_active_native(
  display : UInt64,
  window : UInt64,
) -> Int32 = "moui_linux_x11_window_active"

///|
extern "C" fn linux_atspi_begin_native(
  window_id : UInt64,
  full : Int32,
  generation : UInt64,
  root : UInt64,
  focused : UInt64,
  semantic_focused : UInt64,
) -> Int32 = "moui_linux_atspi_begin"

///|
#borrow(semantic_id, role, name, value, description, children, labelled_by, described_by, controls, error_message, active_descendant)
extern "C" fn linux_atspi_upsert_native(
  window_id : UInt64,
  node_id : UInt64,
  generation : UInt64,
  semantic_id : Bytes,
  role : Bytes,
  name : Bytes,
  value : Bytes,
  description : Bytes,
  state : UInt32,
  checked : Int32,
  numeric_flags : Int32,
  current : Double,
  minimum : Double,
  maximum : Double,
  increment : Double,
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
  actions : UInt32,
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
) -> Unit = "moui_linux_atspi_upsert"

///|
extern "C" fn linux_atspi_remove_native(
  window_id : UInt64,
  node_id : UInt64,
) -> Unit = "moui_linux_atspi_remove"

///|
extern "C" fn linux_atspi_link_child_native(
  window_id : UInt64,
  parent_id : UInt64,
  child_id : UInt64,
  linked : Int32,
) -> Unit = "moui_linux_atspi_link_child"

///|
extern "C" fn linux_atspi_set_window_state_native(
  window_id : UInt64,
  minimized : Int32,
  maximized : Int32,
) -> Unit = "moui_linux_atspi_set_window_state"

///|
extern "C" fn linux_atspi_end_native(window_id : UInt64) -> Unit = "moui_linux_atspi_end"

///|
#borrow(text)
extern "C" fn linux_atspi_announce_native(
  window_id : UInt64,
  node_id : UInt64,
  live : Int32,
  is_atomic : Int32,
  text : Bytes,
) -> Unit = "moui_linux_atspi_announce"

///|
extern "C" fn linux_atspi_take_action_native(window_id : UInt64) -> Bytes = "moui_linux_atspi_take_action"

///|
extern "C" fn linux_atspi_dispose_native(window_id : UInt64) -> Unit = "moui_linux_atspi_dispose"

///|
extern "C" fn linux_atspi_evidence_enabled_native() -> Int32 = "moui_linux_atspi_evidence_enabled"

///|
#borrow(message)
extern "C" fn linux_atspi_record_evidence_native(message : Bytes) -> Unit = "moui_linux_atspi_record_evidence"

///|
fn linux_atspi_state_flags(
  state : @core.SemanticsState,
  text : @core.SemanticsTextValue?,
) -> UInt32 {
  let mut flags = 0U
  if state.disabled {
    flags = flags | 1U
  }
  if state.focused {
    flags = flags | 2U
  }
  if state.selected {
    flags = flags | 4U
  }
  if state.pressed {
    flags = flags | 8U
  }
  if state.expanded {
    flags = flags | 16U
  }
  if state.read_only {
    flags = flags | 32U
  }
  if text.map(value => value.editable).unwrap_or(false) {
    flags = flags | 64U
  }
  if state.multiline {
    flags = flags | 128U
  }
  if state.password {
    flags = flags | 256U
  }
  if state.invalid {
    flags = flags | 512U
  }
  if state.required {
    flags = flags | 1024U
  }
  if state.busy {
    flags = flags | 2048U
  }
  if state.modal {
    flags = flags | 4096U
  }
  flags
}

///|
fn linux_atspi_action_flag(action : @core.SemanticsActionKind) -> UInt32 {
  match action {
    Activate => 1U
    Focus => 2U
    SetText => 4U
    Submit => 8U
    Scroll => 16U
    Select => 32U
    Expand => 64U
    Collapse => 128U
    Dismiss => 256U
    Increment => 512U
    Decrement => 1024U
    SetNumericValue => 2048U
    SetSelection => 4096U
    ShowMenu => 8192U
  }
}

///|
fn linux_atspi_action_flags(
  actions : Array[@core.SemanticsActionKind],
) -> UInt32 {
  actions.fold(init=0U, (flags, action) => {
    flags | linux_atspi_action_flag(action)
  })
}

///|
fn linux_atspi_role_code(role : @core.SemanticsRole) -> String {
  match role {
    Button => "push button"
    Checkbox => "check box"
    Switch => "check box"
    Radio => "radio button"
    Slider => "slider"
    Progress => "progress bar"
    TextField => "entry"
    List => "list"
    ListItem => "list item"
    Grid => "table"
    Table => "table"
    Row => "table row"
    Cell => "table cell"
    Tree => "tree"
    TreeItem => "tree item"
    Dialog => "dialog"
    Image => "image"
    Separator => "separator"
    Link => "link"
    Heading => "heading"
    Alert => "alert"
    Status => "status"
    ScrollView => "scroll pane"
    _ => "panel"
  }
}

///|
fn linux_atspi_optional(value : Int32?) -> Int32 {
  value.unwrap_or(-1)
}

///|
fn linux_atspi_ids(ids : Array[@core.SemanticsNodeId]) -> Bytes {
  @utf8.encode(ids.map(id => id.to_wire()).join(","), bom=false)
}

///|
fn linux_atspi_publish_node(
  window_id : @host.WindowId,
  node : @core.SemanticsNode,
  generation : @core.SemanticsGeneration,
  root_id : UInt64?,
  window_title : String,
) -> Unit {
  let is_root = match root_id {
    Some(root) => node.node_id.value() == root
    None => false
  }
  // The window frame is the ordinary panel root. A focus-trapped modal can
  // become the committed semantics root, so only relabel a panel root; a
  // dialog root keeps its dialog role and label.
  let is_window_frame = is_root && (node.role is None || node.role is Group)
  let numeric = node.numeric.unwrap_or(@core.SemanticsNumericValue::new())
  let text = node.text.unwrap_or(@core.SemanticsTextValue::new())
  let collection = node.collection.unwrap_or(
    @core.SemanticsCollectionInfo::new(),
  )
  let numeric_flags = match node.numeric {
    Some(value) =>
      (if value.current is Some(_) { 1 } else { 0 }) |
      (if value.min is Some(_) { 2 } else { 0 }) |
      (if value.max is Some(_) { 4 } else { 0 }) |
      (if value.step is Some(_) { 8 } else { 0 })
    None => 0
  }
  linux_atspi_upsert_native(
    window_id.value.to_uint64(),
    node.node_id.value(),
    generation.value(),
    @utf8.encode(
      node.semantic_id.map(id => id.value()).unwrap_or(""),
      bom=false,
    ),
    @utf8.encode(
      if is_window_frame {
        "window"
      } else {
        linux_atspi_role_code(node.role)
      },
      bom=false,
    ),
    @utf8.encode(
      if is_window_frame {
        window_title
      } else {
        node.label
      },
      bom=false,
    ),
    @utf8.encode(node.value, bom=false),
    @utf8.encode(node.description, bom=false),
    linux_atspi_state_flags(node.state, node.text),
    match node.state.checked {
      Some(Unchecked) => 0
      Some(Checked) => 1
      Some(Mixed) => 2
      None => -1
    },
    numeric_flags,
    numeric.current.unwrap_or(0.0),
    numeric.min.unwrap_or(0.0),
    numeric.max.unwrap_or(0.0),
    numeric.step.unwrap_or(0.0),
    linux_atspi_optional(text.selection.map(range => range.start)),
    linux_atspi_optional(text.selection.map(range => range.end)),
    linux_atspi_optional(text.caret),
    linux_atspi_optional(collection.row_index),
    linux_atspi_optional(collection.row_count),
    linux_atspi_optional(collection.row_span),
    linux_atspi_optional(collection.column_index),
    linux_atspi_optional(collection.column_count),
    linux_atspi_optional(collection.column_span),
    linux_atspi_optional(collection.set_size),
    linux_atspi_optional(collection.set_position),
    linux_atspi_action_flags(node.actions),
    match node.live {
      Off => 0
      Polite => 1
      Assertive => 2
    },
    if node.live_atomic {
      1
    } else {
      0
    },
    node.frame.origin.x,
    node.frame.origin.y,
    node.frame.size.width,
    node.frame.size.height,
    linux_atspi_ids(node.children),
    linux_atspi_ids(node.relations.labelled_by),
    linux_atspi_ids(node.relations.described_by),
    linux_atspi_ids(node.relations.controls),
    linux_atspi_ids(node.relations.error_message),
    linux_atspi_ids(node.relations.active_descendant),
  )
}

///|
fn linux_titlebar_atspi_upsert_node(
  window_id : @host.WindowId,
  node : LinuxTitlebarAtspiNodePlan,
  generation : @core.SemanticsGeneration,
) -> Unit {
  linux_atspi_upsert_native(
    window_id.value.to_uint64(),
    node.node_id,
    generation.value(),
    @utf8.encode(node.semantic_id, bom=false),
    @utf8.encode(node.role, bom=false),
    @utf8.encode(node.name, bom=false),
    b"",
    b"",
    if node.enabled {
      0U
    } else {
      1U
    },
    -1,
    0,
    0.0,
    0.0,
    0.0,
    0.0,
    -1,
    -1,
    -1,
    -1,
    -1,
    -1,
    -1,
    -1,
    -1,
    -1,
    -1,
    if node.action is Some(_) && node.enabled {
      1U
    } else {
      0U
    },
    0,
    0,
    node.frame.origin.x,
    node.frame.origin.y,
    node.frame.size.width,
    node.frame.size.height,
    @utf8.encode(node.children.map(id => id.to_string()).join(","), bom=false),
    b"",
    b"",
    b"",
    b"",
    b"",
  )
}

///|
fn linux_titlebar_atspi_remove_node(
  window_id : @host.WindowId,
  node_id : UInt64,
) -> Unit {
  linux_atspi_remove_native(window_id.value.to_uint64(), node_id)
}

///|
fn linux_titlebar_atspi_link_root(
  window_id : @host.WindowId,
  root_id : UInt64,
  linked : Bool,
) -> Unit {
  linux_atspi_link_child_native(
    window_id.value.to_uint64(),
    root_id,
    LINUX_TITLEBAR_ATSPI_CONTAINER_ID,
    if linked {
      1
    } else {
      0
    },
  )
}

///|
/// Publish or refresh the synthetic CSD titlebar tree under the window root.
///
/// Returns true when the native tree changed and the caller must finish the
/// AT-SPI commit with `moui_linux_atspi_end`. The plan is stable across
/// repaints and maximize/restore; only changed names/frames/visibility are
/// rewritten. `full_commit` means `moui_linux_atspi_begin(..., full)` just
/// removed every native node, so the synthetic nodes must be recreated.
fn linux_atspi_sync_titlebar(
  window_id : @host.WindowId,
  binding : LinuxAtspiWindowBinding,
  plan : LinuxTitlebarAtspiPlan?,
  generation : @core.SemanticsGeneration,
  full_commit : Bool,
  relink_root : Bool,
) -> Bool {
  let root_id = binding.root
  match (plan, root_id) {
    (Some(plan), Some(root_id)) if binding.titlebar_reserved_committed_ids.length() ==
      0 => {
      let fingerprint = linux_titlebar_atspi_plan_fingerprint(plan)
      let root_changed = binding.titlebar_root != Some(root_id)
      let republish = full_commit ||
        !binding.titlebar_nodes_published ||
        binding.titlebar_fingerprint != Some(fingerprint)
      if republish {
        let visible : Array[UInt64] = []
        for button in plan.buttons {
          visible.push(button.node_id)
          linux_titlebar_atspi_upsert_node(window_id, button, generation)
        }
        for all_button in [Close, Minimize, Maximize] {
          let node_id = linux_titlebar_atspi_button_id(all_button)
          if !visible.contains(node_id) {
            linux_titlebar_atspi_remove_node(window_id, node_id)
          }
        }
        linux_titlebar_atspi_upsert_node(window_id, plan.container, generation)
      }
      if root_changed {
        match binding.titlebar_root {
          Some(previous_root) =>
            linux_titlebar_atspi_link_root(window_id, previous_root, false)
          None => ()
        }
      }
      if republish || root_changed || relink_root {
        linux_titlebar_atspi_link_root(window_id, root_id, true)
      }
      binding.titlebar_fingerprint = Some(fingerprint)
      binding.titlebar_nodes_published = true
      binding.titlebar_root = Some(root_id)
      republish || root_changed || relink_root
    }
    _ => {
      let changed = binding.titlebar_nodes_published ||
        binding.titlebar_root is Some(_)
      let cleanup = linux_titlebar_atspi_cleanup_plan(
        binding.titlebar_reserved_committed_ids,
      )
      if cleanup.unlink_container {
        match binding.titlebar_root {
          Some(previous_root) =>
            linux_titlebar_atspi_link_root(window_id, previous_root, false)
          None => ()
        }
      }
      for node_id in cleanup.remove_ids {
        linux_titlebar_atspi_remove_node(window_id, node_id)
      }
      binding.titlebar_fingerprint = None
      binding.titlebar_nodes_published = false
      binding.titlebar_root = None
      changed
    }
  }
}

///|
fn linux_atspi_parse_decimal_u64(value : String) -> UInt64? {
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
fn linux_atspi_json_string_field(
  fields : Map[String, Json],
  name : String,
) -> String? {
  match fields.get(name) {
    Some(String(value)) => Some(value)
    _ => None
  }
}

///|
fn linux_atspi_native_semantics_action(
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
              linux_atspi_parse_decimal_u64(start_text.to_owned()),
              linux_atspi_parse_decimal_u64(end_text.to_owned()),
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
fn linux_atspi_action_evidence_kind(action : @core.SemanticsAction) -> String {
  match action {
    Activate => "activate"
    Focus => "focus"
    SetText(_) => "set_text"
    Submit => "submit"
    Scroll(_) => "scroll"
    Select => "select"
    Expand => "expand"
    Collapse => "collapse"
    Dismiss => "dismiss"
    Increment => "increment"
    Decrement => "decrement"
    SetNumericValue(_) => "set_numeric_value"
    SetSelection(_) => "set_selection"
    ShowMenu => "show_menu"
  }
}

///|
fn linux_atspi_target_evidence_text(target : @core.SemanticsTarget) -> String {
  match target {
    ByNodeId(id) => "\{id.value()}"
    BySemanticId(id) => id.value()
    ByPath(_) => "path"
  }
}

///|
fn linux_atspi_decode_action(
  bytes : Bytes,
) -> @apphost.PerformSemanticsActionRequest? {
  if bytes.length() == 0 {
    return None
  }
  let parsed = @json.parse(@utf8.decode_lossy(bytes[:], ignore_bom=false)) catch {
    _ => return None
  }
  guard parsed is Object(fields) &&
    linux_atspi_json_string_field(fields, "node_id") is Some(node_text) &&
    linux_atspi_json_string_field(fields, "generation") is Some(generation_text) &&
    linux_atspi_json_string_field(fields, "kind") is Some(kind) &&
    linux_atspi_parse_decimal_u64(node_text) is Some(node_id) &&
    linux_atspi_parse_decimal_u64(generation_text) is Some(_) else {
    return None
  }
  let value = linux_atspi_json_string_field(fields, "value").unwrap_or("")
  guard linux_atspi_native_semantics_action(kind, value) is Some(action) else {
    return None
  }
  Some({
    target: ByNodeId(@core.SemanticsNodeId::new(node_id)),
    action,
    // Assistive-technology actions target the node as currently committed.
    // Any action can advance the generation between the payload that
    // advertised it and this enqueue, so an Exact check would reject
    // legitimate back-to-back AT-SPI DoAction calls with StaleGeneration.
    // Latest still fails honestly when the node no longer exists.
    precondition: Latest,
  })
}

///|
/// Route one decoded AT-SPI request. Reserved synthetic IDs belong to host
/// chrome and map to a titlebar button; every ordinary target stays on the
/// generation-checked runtime semantics path.
priv enum LinuxAtspiActionRoute {
  Runtime(@apphost.PerformSemanticsActionRequest)
  Titlebar(LinuxTitlebarButton)
  Ignore
}

///|
fn linux_atspi_route_action(
  request : @apphost.PerformSemanticsActionRequest,
  titlebar_active : Bool,
) -> LinuxAtspiActionRoute {
  match request.target {
    ByNodeId(node_id) if titlebar_active &&
      linux_titlebar_atspi_reserved_id(node_id.value()) =>
      match linux_titlebar_atspi_button_for_id(node_id.value()) {
        Some(button) =>
          if request.action is Activate {
            Titlebar(button)
          } else {
            Ignore
          }
        None => Ignore
      }
    _ => Runtime(request)
  }
}

///|
fn LinuxNativeHostBackend::dispatch_atspi_actions(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
  driver : @apphost.HostRuntimeDriver,
) -> Unit {
  let binding = self.atspi_state.binding(window_id)
  let titlebar_active = binding.titlebar_nodes_published &&
    binding.titlebar_reserved_committed_ids.length() == 0
  for ;; {
    let bytes = linux_atspi_take_action_native(window_id.value.to_uint64())
    if bytes.length() == 0 {
      return
    }
    match linux_atspi_decode_action(bytes) {
      Some(request) =>
        match linux_atspi_route_action(request, titlebar_active) {
          Titlebar(button) => {
            match request.target {
              ByNodeId(node_id) =>
                if linux_atspi_evidence_enabled_native() != 0 {
                  linux_atspi_record_evidence_native(
                    @utf8.encode(
                      "titlebar-action node=\{node_id.value()} button=\{Repr(button)}",
                      bom=false,
                    ),
                  )
                }
              _ => ()
            }
            self.activate_titlebar_button(window_id, button)
          }
          Runtime(request) =>
            match driver.perform_semantics_action(request) {
              Ok(receipt) =>
                if linux_atspi_evidence_enabled_native() != 0 {
                  linux_atspi_record_evidence_native(
                    @utf8.encode(
                      "action-receipt node=\{linux_atspi_target_evidence_text(request.target)} kind=\{linux_atspi_action_evidence_kind(request.action)} before=\{receipt.before.to_wire()} after=\{receipt.after.to_wire()} pending=\{receipt.pending_work}",
                      bom=false,
                    ),
                  )
                }
              Err(error) =>
                if linux_atspi_evidence_enabled_native() != 0 {
                  linux_atspi_record_evidence_native(
                    @utf8.encode(
                      "action-rejected node=\{linux_atspi_target_evidence_text(request.target)} kind=\{linux_atspi_action_evidence_kind(request.action)} error=\{Repr(error)}",
                      bom=false,
                    ),
                  )
                }
            }
          Ignore => ()
        }
      None => ()
    }
  }
}

///|
fn LinuxNativeHostBackend::sync_atspi_window(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  guard self.core.lifecycle.runtime_slots().lookup(window_id)
    is Some(runtime_slot) else {
    return
  }
  let binding = self.atspi_state.binding(window_id)
  if !binding.attached {
    binding.attached = linux_atspi_attach_native() != 0
  }
  if !binding.attached {
    return
  }
  let platform_slot = self.core.platform_slots.lookup_host(window_id)
  match platform_slot {
    Some(slot) =>
      linux_atspi_set_window_state_native(
        window_id.value.to_uint64(),
        if slot.window.is_minimized().unwrap_or(false) {
          1
        } else {
          0
        },
        if slot.window.is_maximized() {
          1
        } else {
          0
        },
      )
    None => ()
  }
  let active = match platform_slot {
    Some(slot) =>
      linux_atspi_window_active(
        linux_atspi_is_x11(slot.window.windowing_backend()),
        linux_atspi_native_focus(
          slot.window.windowing_backend(),
          slot.window.native_display_handle(),
          slot.window.native_window_handle(),
        ),
        slot.window.has_focus(),
      )
    None => false
  }
  let titlebar_plan = match platform_slot {
    Some(slot) =>
      linux_titlebar_atspi_window_plan(
        binding.attached,
        slot.extra.active,
        linux_window_surface_metrics(slot.window).logical_size.width,
        slot.extra.titlebar_height,
        runtime_slot.record.maximized,
      )
    _ => None
  }
  let active_changed = linux_atspi_set_active_native(
    window_id.value.to_uint64(),
    if active {
      1
    } else {
      0
    },
  )
  if active_changed != 0 {
    // Focus can change without a semantics commit. Flush the active-state
    // signal so AT-SPI clients such as Orca observe the transition.
    linux_atspi_end_native(window_id.value.to_uint64())
  }
  self.dispatch_atspi_actions(window_id, runtime_slot.driver)
  let read = match binding.cursor {
    Some(generation) => runtime_slot.driver.read_semantics(since=generation)
    None => runtime_slot.driver.read_semantics()
  }
  match read {
    Ok(Full(snapshot)) => {
      if linux_atspi_begin_native(
          window_id.value.to_uint64(),
          1,
          snapshot.generation().value(),
          snapshot.root().map(id => id.value()).unwrap_or(0UL),
          snapshot.focused().map(id => id.value()).unwrap_or(0UL),
          snapshot.semantic_focused().map(id => id.value()).unwrap_or(0UL),
        ) ==
        0 {
        return
      }
      let root_id = snapshot.root().map(id => id.value())
      binding.root = root_id
      let committed_ids = snapshot.nodes().map(node => node.node_id.value())
      binding.titlebar_reserved_committed_ids = linux_titlebar_atspi_reserved_committed_ids(
        committed_ids,
      )
      for node in snapshot.nodes() {
        linux_atspi_publish_node(
          window_id,
          node,
          snapshot.generation(),
          root_id,
          runtime_slot.record.title,
        )
      }
      ignore(
        linux_atspi_sync_titlebar(
          window_id,
          binding,
          titlebar_plan,
          snapshot.generation(),
          true,
          true,
        ),
      )
      linux_atspi_end_native(window_id.value.to_uint64())
      binding.cursor = Some(snapshot.generation())
    }
    Ok(Delta(delta)) => {
      if linux_atspi_begin_native(
          window_id.value.to_uint64(),
          0,
          delta.to().value(),
          delta.root().map(id => id.value()).unwrap_or(0UL),
          delta.focused().map(id => id.value()).unwrap_or(0UL),
          delta.semantic_focused().map(id => id.value()).unwrap_or(0UL),
        ) ==
        0 {
        return
      }
      let root_id = match delta.root() {
        Some(id) => {
          binding.root = Some(id.value())
          Some(id.value())
        }
        None => binding.root
      }
      for node_id in delta.removed() {
        linux_atspi_remove_native(window_id.value.to_uint64(), node_id.value())
      }
      for node in delta.upserted() {
        linux_atspi_publish_node(
          window_id,
          node,
          delta.to(),
          root_id,
          runtime_slot.record.title,
        )
      }
      binding.titlebar_reserved_committed_ids = linux_titlebar_atspi_merge_reserved_committed_ids(
        binding.titlebar_reserved_committed_ids,
        delta.removed().map(id => id.value()),
        delta.upserted().map(node => node.node_id.value()),
      )
      for announcement in delta.announcements() {
        linux_atspi_announce_native(
          window_id.value.to_uint64(),
          announcement.node_id.value(),
          match announcement.live {
            Off => 0
            Polite => 1
            Assertive => 2
          },
          if announcement.is_atomic {
            1
          } else {
            0
          },
          @utf8.encode(announcement.text, bom=false),
        )
      }
      ignore(
        linux_atspi_sync_titlebar(
          window_id,
          binding,
          titlebar_plan,
          delta.to(),
          false,
          true,
        ),
      )
      linux_atspi_end_native(window_id.value.to_uint64())
      binding.cursor = Some(delta.to())
    }
    Ok(Unchanged(generation)) => {
      let titlebar_changed = linux_atspi_sync_titlebar(
        window_id, binding, titlebar_plan, generation, false, false,
      )
      if titlebar_changed {
        linux_atspi_end_native(window_id.value.to_uint64())
      }
      binding.cursor = Some(generation)
    }
    Err(_) => ()
  }
}

///|
fn linux_atspi_native_focus(
  backend : @window_linux.WindowingBackend,
  display : UInt64,
  window : UInt64,
) -> Int32 {
  match backend {
    @window_linux.WindowingBackend::X11 =>
      linux_x11_window_active_native(display, window)
    @window_linux.WindowingBackend::Wayland => 0
  }
}

///|
fn linux_atspi_is_x11(backend : @window_linux.WindowingBackend) -> Bool {
  match backend {
    @window_linux.WindowingBackend::X11 => true
    @window_linux.WindowingBackend::Wayland => false
  }
}

///|
fn linux_atspi_window_active(
  is_x11 : Bool,
  native_focus : Int32,
  cached_focus : Bool,
) -> Bool {
  if is_x11 {
    native_focus != 0
  } else {
    cached_focus
  }
}

///|
fn LinuxNativeHostBackend::dispose_atspi_window(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  linux_atspi_dispose_native(window_id.value.to_uint64())
  self.atspi_state.remove(window_id)
}
