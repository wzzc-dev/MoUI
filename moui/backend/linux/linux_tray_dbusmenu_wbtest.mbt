///|
#borrow(actions_blob)
extern "C" fn linux_tray_test_parse_actions(actions_blob : Bytes) -> Bytes = "moui_linux_tray_test_parse_actions"

///|
#borrow(actions_blob)
extern "C" fn linux_tray_test_node_lookup(
  actions_blob : Bytes,
  node_id : Int32,
) -> Bytes = "moui_linux_tray_test_node_lookup"

///|
#borrow(initial_blob, update_blob, invalid_blob)
extern "C" fn linux_tray_test_menu_lifecycle(
  initial_blob : Bytes,
  update_blob : Bytes,
  invalid_blob : Bytes,
) -> Bytes = "moui_linux_tray_test_menu_lifecycle"

///|
fn tray_test_encode_actions(actions : Array[(String, String)]) -> Bytes {
  let buffer = @buffer.Buffer()
  for action in actions {
    let id = @utf8.encode(action.0[:], bom=false)
    let label = @utf8.encode(action.1[:], bom=false)
    buffer.write_int_le(id.length())
    buffer.write_bytesview(id[:])
    buffer.write_int_le(label.length())
    buffer.write_bytesview(label[:])
  }
  buffer.to_bytes()
}

///|
fn tray_test_json(bytes : Bytes, label : String) -> @json.Json {
  if bytes.length() == 0 {
    abort("Linux tray white-box helper is unavailable for " + label)
  }
  @json.parse(@utf8.decode_lossy(bytes[:], ignore_bom=false)) catch {
    _ => abort("Linux tray white-box helper returned invalid JSON for " + label)
  }
}

///|
fn tray_test_object(
  json : @json.Json,
  label : String,
) -> Map[String, @json.Json] {
  match json {
    Object(fields) => fields
    _ => abort("expected JSON object for " + label)
  }
}

///|
fn tray_test_field(
  fields : Map[String, @json.Json],
  key : String,
) -> @json.Json {
  match fields.get(key) {
    Some(value) => value
    None => abort("missing JSON field " + key)
  }
}

///|
fn tray_test_bool(fields : Map[String, @json.Json], key : String) -> Bool {
  match tray_test_field(fields, key) {
    True => true
    False => false
    _ => abort("expected boolean JSON field " + key)
  }
}

///|
fn tray_test_int(fields : Map[String, @json.Json], key : String) -> Int32 {
  match tray_test_field(fields, key) {
    Number(value, repr=_) => value.to_int()
    _ => abort("expected number JSON field " + key)
  }
}

///|
fn tray_test_string(fields : Map[String, @json.Json], key : String) -> String {
  match tray_test_field(fields, key) {
    String(value) => value
    _ => abort("expected string JSON field " + key)
  }
}

///|
fn tray_test_nodes(
  fields : Map[String, @json.Json],
) -> Array[(Int32, String, String)] {
  let values = match tray_test_field(fields, "nodes") {
    Array(values) => values
    _ => abort("expected nodes array")
  }
  let nodes : Array[(Int32, String, String)] = []
  for value in values {
    let node = tray_test_object(value, "node")
    nodes.push(
      (
        tray_test_int(node, "node_id"),
        tray_test_string(node, "action_id"),
        tray_test_string(node, "label"),
      ),
    )
  }
  nodes
}

///|
fn tray_test_parse(
  blob : Bytes,
  label : String,
) -> (Map[String, @json.Json], Map[String, @json.Json]) {
  let root = tray_test_object(
    tray_test_json(linux_tray_test_parse_actions(blob), label),
    label,
  )
  if !tray_test_bool(root, "supported") {
    abort("Linux tray white-box helper is unsupported for " + label)
  }
  (root, tray_test_object(tray_test_field(root, "parse"), label + " parse"))
}

///|
fn tray_test_lookup(
  blob : Bytes,
  node_id : Int32,
  label : String,
) -> Map[String, @json.Json] {
  let root = tray_test_object(
    tray_test_json(linux_tray_test_node_lookup(blob, node_id), label),
    label,
  )
  if !tray_test_bool(root, "supported") {
    abort("Linux tray white-box helper is unsupported for " + label)
  }
  root
}

///|
fn tray_test_host_supported() -> Bool {
  // The non-Linux stub returns empty bytes, so these white-box checks only
  // run where the real GLib-backed tray helper is compiled in.
  linux_tray_test_parse_actions(b"").length() > 0
}

///|
test "Linux dbusmenu action blob maps stable node ids in action order" {
  if !tray_test_host_supported() {
    return
  }
  let (_, parsed) = tray_test_parse(
    tray_test_encode_actions([("open", "Open"), ("quit", "Quit")]),
    "valid",
  )
  assert_true(tray_test_bool(parsed, "ok"))
  let nodes = tray_test_nodes(parsed)
  assert_eq(nodes.length(), 2)
  assert_eq(nodes[0].0, 1)
  assert_eq(nodes[0].1, "open")
  assert_eq(nodes[0].2, "Open")
  assert_eq(nodes[1].0, 2)
  assert_eq(nodes[1].1, "quit")
  assert_eq(nodes[1].2, "Quit")
}

///|
test "Linux dbusmenu node lookup maps clicked ids and rejects missing nodes" {
  if !tray_test_host_supported() {
    return
  }
  let blob = tray_test_encode_actions([("open", "Open"), ("quit", "Quit")])
  let first = tray_test_lookup(blob, 1, "first")
  assert_true(tray_test_bool(first, "ok"))
  assert_eq(tray_test_int(first, "node_id"), 1)
  assert_eq(tray_test_string(first, "action_id"), "open")
  let second = tray_test_lookup(blob, 2, "second")
  assert_true(tray_test_bool(second, "ok"))
  assert_eq(tray_test_string(second, "action_id"), "quit")
  let missing = tray_test_lookup(blob, 3, "missing")
  assert_false(tray_test_bool(missing, "ok"))
  assert_eq(tray_test_string(missing, "error"), "unknown node id")
  let root = tray_test_lookup(blob, 0, "root")
  assert_false(tray_test_bool(root, "ok"))
  assert_eq(tray_test_string(root, "error"), "unknown node id")
  let malformed = tray_test_lookup(b"\x01\x00", 1, "malformed")
  assert_false(tray_test_bool(malformed, "ok"))
  assert_eq(tray_test_string(malformed, "error"), "malformed actions blob")
}

///|
test "Linux dbusmenu action blob rejects malformed and duplicate actions" {
  if !tray_test_host_supported() {
    return
  }
  let malformed = [
    b"\x01\x00", b"\xff\xff\xff\xff\x00\x00\x00\x00", b"\x03\x00\x00\x00ab", b"\x00\x00\x00\x00\x01\x00\x00\x00A",
    b"\x01\x00\x00\x00\xff\x01\x00\x00\x00A", b"\x01\x00\x00\x00\x00\x01\x00\x00\x00A",
  ]
  let mut index = 0
  for blob in malformed {
    let (_, parsed) = tray_test_parse(blob, "malformed-\{index}")
    assert_false(tray_test_bool(parsed, "ok"))
    index = index + 1
  }
  let (_, duplicate) = tray_test_parse(
    tray_test_encode_actions([("open", "Open"), ("open", "Again")]),
    "duplicate",
  )
  assert_false(tray_test_bool(duplicate, "ok"))
  assert_eq(tray_test_string(duplicate, "error"), "duplicate action id")
}

///|
test "Linux dbusmenu empty action blob is a valid empty menu" {
  if !tray_test_host_supported() {
    return
  }
  let (_, parsed) = tray_test_parse(b"", "empty")
  assert_true(tray_test_bool(parsed, "ok"))
  assert_eq(tray_test_nodes(parsed).length(), 0)
}

///|
test "Linux dbusmenu model rebuilds on update and clears on remove" {
  if !tray_test_host_supported() {
    return
  }
  let lifecycle = tray_test_object(
    tray_test_json(
      linux_tray_test_menu_lifecycle(
        tray_test_encode_actions([("open", "Open"), ("quit", "Quit")]),
        tray_test_encode_actions([("save", "Save"), ("close", "Close")]),
        tray_test_encode_actions([("open", "Open"), ("open", "Again")]),
      ),
      "lifecycle",
    ),
    "lifecycle",
  )
  assert_true(tray_test_bool(lifecycle, "supported"))
  let initial = tray_test_object(
    tray_test_field(lifecycle, "initial"),
    "initial",
  )
  let update = tray_test_object(tray_test_field(lifecycle, "update"), "update")
  let invalid = tray_test_object(
    tray_test_field(lifecycle, "invalid"),
    "invalid",
  )
  let after_invalid = tray_test_object(
    tray_test_field(lifecycle, "after_invalid"),
    "after_invalid",
  )
  let cleared = tray_test_object(
    tray_test_field(lifecycle, "cleared"),
    "cleared",
  )
  assert_eq(tray_test_int(initial, "revision"), 1)
  assert_eq(tray_test_nodes(initial)[1].1, "quit")
  assert_eq(tray_test_int(update, "revision"), 2)
  assert_eq(tray_test_nodes(update)[0].1, "save")
  assert_eq(tray_test_nodes(update)[1].1, "close")
  assert_false(tray_test_bool(invalid, "ok"))
  assert_eq(tray_test_int(after_invalid, "revision"), 2)
  assert_eq(tray_test_nodes(after_invalid)[0].1, "save")
  assert_eq(tray_test_int(cleared, "revision"), 3)
  assert_eq(tray_test_nodes(cleared).length(), 0)
}
