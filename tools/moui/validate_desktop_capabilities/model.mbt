///|
struct DesktopCapabilityRow {
  platform : String
  capability : String
  status : String
  phase : String
  note : String
}

///|
struct DesktopCapabilityManifest {
  platforms : Array[String]
  capabilities : Array[String]
  entries : Array[DesktopCapabilityRow]
}

///|
fn required_platforms() -> Array[String] {
  ["macos", "windows", "linux"]
}

///|
fn required_capabilities() -> Array[String] {
  [
    "tray", "notifications", "global_shortcuts", "autostart", "file_associations",
    "protocol_handler", "share", "print", "window_state", "system_info", "window_management",
    "clipboard", "file_dialog", "system_menu", "system_volume", "display_info", "power_management",
  ]
}

///|
fn allowed_statuses() -> Array[String] {
  ["available", "degraded", "unsupported", "planned"]
}

///|
fn allowed_phases() -> Array[String] {
  ["P0", "P1", "P2", "P3", "P4", "P5"]
}

///|
fn json_object(value : Json) -> Map[String, Json]? {
  match value {
    Object(fields) => Some(fields)
    _ => None
  }
}

///|
fn required_string(
  fields : Map[String, Json],
  key : String,
  label : String,
  failures : Array[String],
) -> String {
  match fields.get(key) {
    Some(String(value)) if value.trim().to_owned() != "" => value
    _ => {
      failures.push(label + "." + key + " must be a non-empty string")
      ""
    }
  }
}

///|
fn required_string_array(
  fields : Map[String, Json],
  key : String,
  label : String,
  failures : Array[String],
) -> Array[String] {
  let values = match fields.get(key) {
    Some(Array(values)) => values
    _ => {
      failures.push(label + "." + key + " must be a non-empty string array")
      return []
    }
  }
  let result : Array[String] = []
  for value in values {
    match value {
      String(text) if text.trim().to_owned() != "" => result.push(text)
      _ =>
        failures.push(
          label + "." + key + " must contain only non-empty strings",
        )
    }
  }
  if result.is_empty() {
    failures.push(label + "." + key + " must not be empty")
  }
  result
}

///|
fn parse_entry(
  value : Json,
  index : Int32,
  failures : Array[String],
) -> DesktopCapabilityRow? {
  let label = "entries[" + index.to_string() + "]"
  let fields = match json_object(value) {
    Some(fields) => fields
    None => {
      failures.push(label + " must be an object")
      return None
    }
  }
  Some({
    platform: required_string(fields, "platform", label, failures),
    capability: required_string(fields, "capability", label, failures),
    status: required_string(fields, "status", label, failures),
    phase: required_string(fields, "phase", label, failures),
    note: required_string(fields, "note", label, failures),
  })
}

///|
fn parse_desktop_capabilities(
  text : String,
) -> Result[DesktopCapabilityManifest, Array[String]] {
  let failures : Array[String] = []
  let parsed = @json.parse(text) catch {
    _ => return Err(["checks/desktop-capabilities.json: invalid JSON"])
  }
  let root = match json_object(parsed) {
    Some(fields) => fields
    None => return Err(["checks/desktop-capabilities.json must be an object"])
  }
  match root.get("schemaVersion") {
    Some(Number(value, repr=_)) if value == 1.0 => ()
    _ => failures.push("schemaVersion must be 1")
  }
  let platforms = required_string_array(root, "platforms", "matrix", failures)
  let capabilities = required_string_array(
    root, "capabilities", "matrix", failures,
  )
  let entry_values = match root.get("entries") {
    Some(Array(values)) => values
    _ => {
      failures.push("entries must be an array")
      []
    }
  }
  let entries : Array[DesktopCapabilityRow] = []
  for index, value in entry_values {
    match parse_entry(value, index, failures) {
      Some(entry) => entries.push(entry)
      None => ()
    }
  }
  if failures.is_empty() {
    Ok({ platforms, capabilities, entries, })
  } else {
    Err(failures)
  }
}

///|
fn string_array_equal(left : Array[String], right : Array[String]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  let mut index = 0
  while index < left.length() {
    if left[index] != right[index] {
      return false
    }
    index += 1
  }
  true
}

///|
fn validate_desktop_capabilities(
  manifest : DesktopCapabilityManifest,
) -> Array[String] {
  let failures : Array[String] = []
  let platforms = required_platforms()
  let capabilities = required_capabilities()
  let statuses = allowed_statuses()
  let phases = allowed_phases()
  if !string_array_equal(manifest.platforms, platforms) {
    failures.push("platforms must be exactly " + @tools.comma_join(platforms))
  }
  if !string_array_equal(manifest.capabilities, capabilities) {
    failures.push(
      "capabilities must be exactly " + @tools.comma_join(capabilities),
    )
  }
  let seen : Map[String, Bool] = Map([])
  for index, entry in manifest.entries {
    let label = "entries[" + index.to_string() + "]"
    if !platforms.contains(entry.platform) {
      failures.push(label + ".platform is not a supported desktop platform")
    }
    if !capabilities.contains(entry.capability) {
      failures.push(label + ".capability is not a supported capability")
    }
    if !statuses.contains(entry.status) {
      failures.push(
        label + ".status must be one of " + @tools.comma_join(statuses),
      )
    }
    if !phases.contains(entry.phase) {
      failures.push(
        label + ".phase must be one of " + @tools.comma_join(phases),
      )
    }
    if entry.note.trim().to_owned() == "" {
      failures.push(label + ".note must not be empty")
    }
    let key = entry.platform + "/" + entry.capability
    if seen.get(key) is Some(_) {
      failures.push(
        "duplicate desktop capability row: " +
        entry.platform +
        "/" +
        entry.capability,
      )
    } else {
      seen.set(key, true)
    }
  }
  for platform in platforms {
    for capability in capabilities {
      let key = platform + "/" + capability
      if seen.get(key) is None {
        failures.push("missing desktop capability row: " + key)
      }
    }
  }
  let expected = platforms.length() * capabilities.length()
  if manifest.entries.length() != expected {
    failures.push(
      "entries must contain exactly " +
      expected.to_string() +
      " platform/capability rows",
    )
  }
  failures
}

///|
pub fn summary_lines(manifest : DesktopCapabilityManifest) -> Array[String] {
  let lines : Array[String] = []
  for platform in required_platforms() {
    let counts : Map[String, Int32] = Map([])
    for entry in manifest.entries {
      if entry.platform == platform {
        let count = match counts.get(entry.status) {
          Some(value) => value
          None => 0
        }
        counts.set(entry.status, count + 1)
      }
    }
    let fields : Array[String] = []
    for status in allowed_statuses() {
      match counts.get(status) {
        Some(count) if count > 0 =>
          fields.push(status + "=" + count.to_string())
        _ => ()
      }
    }
    lines.push("  " + platform + ": " + @tools.comma_join(fields))
  }
  lines
}
