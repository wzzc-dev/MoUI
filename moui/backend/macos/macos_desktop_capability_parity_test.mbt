///|
/// Runtime status and metadata drift guard. `checks/desktop-capabilities.json`
/// records the macOS evidence-backed status for each desktop capability, and
/// `macos_desktop_capability_matrix()` is what apps observe through
/// `PlatformServices::desktop_capabilities()`. A promotion must update both so
/// the runtime cannot silently claim a status the metadata does not record.
fn desktop_capabilities_manifest_path(start : String) -> String raise {
  let mut dir = if start == "" { "/" } else { start }
  for _ in 0..<24 {
    let base = if dir.has_suffix("/") { dir } else { dir + "/" }
    let candidate = base + "checks/desktop-capabilities.json"
    let exists = @fs.is_file(candidate) catch { _ => false }
    if exists {
      return candidate
    }
    let parent = desktop_capabilities_parent_dir(dir)
    if parent == dir || parent == "" {
      break
    }
    dir = parent
  }
  fail("checks/desktop-capabilities.json was not found above test cwd " + start)
}

///|
fn desktop_capabilities_parent_dir(path : String) -> String {
  let mut slash = -1
  for index in 0..<path.length() {
    if path[index] == '/' {
      slash = index
    }
  }
  if slash < 0 {
    "."
  } else if slash == 0 {
    "/"
  } else {
    path[:slash].to_owned()
  }
}

///|
fn json_object_fields(value : Json, label : String) -> Map[String, Json] raise {
  match value {
    Object(fields) => fields
    _ => fail(label + " must be a JSON object")
  }
}

///|
fn json_required_string(
  fields : Map[String, Json],
  key : String,
  label : String,
) -> String raise {
  match fields.get(key) {
    Some(String(value)) => value
    _ => fail(label + "." + key + " must be a string")
  }
}

///|
fn macos_metadata_statuses(text : String) -> Map[String, String] raise {
  let parsed = @json.parse(text) catch {
    _ => fail("checks/desktop-capabilities.json is not valid JSON")
  }
  let root = json_object_fields(parsed, "checks/desktop-capabilities.json")
  let entries = match root.get("entries") {
    Some(Array(values)) => values
    _ => fail("checks/desktop-capabilities.json.entries must be an array")
  }
  let statuses : Map[String, String] = Map([])
  for entry in entries {
    let fields = json_object_fields(entry, "desktop capability entry")
    let platform = json_required_string(fields, "platform", "entry")
    let capability = json_required_string(fields, "capability", "entry")
    let status = json_required_string(fields, "status", "entry")
    if platform == "macos" {
      if statuses.get(capability) is Some(_) {
        fail("duplicate macOS capability row: " + capability)
      }
      statuses.set(capability, status)
    }
  }
  statuses
}

///|
test "macOS runtime desktop capabilities match the metadata manifest" {
  let cwd = @env.current_dir().unwrap_or("")
  let manifest_path = desktop_capabilities_manifest_path(cwd)
  let manifest_text = @fs.read_file_to_string(manifest_path) catch {
    _ => fail("could not read " + manifest_path)
  }
  let metadata = macos_metadata_statuses(manifest_text)
  let matrix = @macos.macos_desktop_capability_matrix()
  assert_true(matrix.is_complete())
  for kind in @services.DesktopCapabilityKind::all() {
    let key = kind.key()
    let metadata_status = match metadata.get(key) {
      Some(value) => value
      None => fail("checks/desktop-capabilities.json is missing macOS/" + key)
    }
    let runtime_status = match matrix.get(kind) {
      Some(entry) => entry.status.key()
      None => fail("macOS runtime desktop capability matrix is missing " + key)
    }
    if runtime_status != metadata_status {
      fail(
        "macOS desktop capability " +
        key +
        ": runtime says " +
        runtime_status +
        " but checks/desktop-capabilities.json says " +
        metadata_status,
      )
    }
  }
  assert_eq(metadata.length(), @services.DesktopCapabilityKind::all().length())
}
