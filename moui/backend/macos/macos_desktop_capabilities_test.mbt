///|
fn desktop_capabilities_manifest_path_from_cwd() -> String raise {
  let candidates = [
    "checks/desktop-capabilities.json", "../checks/desktop-capabilities.json", "../../../checks/desktop-capabilities.json",
    "../../../../checks/desktop-capabilities.json", "../../../../../checks/desktop-capabilities.json",
    "../../../../../../checks/desktop-capabilities.json",
  ]
  for path in candidates {
    if @fs.path_exists(path) {
      return path
    }
  }
  fail(
    "could not locate checks/desktop-capabilities.json from test cwd " +
    @env.current_dir().unwrap_or("<unknown>"),
  )
}

///|
fn json_string_field(fields : Map[String, Json], name : String) -> String? {
  match fields.get(name) {
    Some(String(value)) => Some(value)
    _ => None
  }
}

///|
test "macos P5 desktop capability matrix matches manifest rows" {
  let matrix = @macos.macos_desktop_capability_matrix()
  for
    kind in [
      @services.DesktopCapabilityKind::SystemVolume,
      @services.DesktopCapabilityKind::DisplayInfo,
      @services.DesktopCapabilityKind::PowerManagement,
    ] {
    let entry = match matrix.get(kind) {
      Some(entry) => entry
      None => fail("macOS capability matrix is missing " + kind.key())
    }
    assert_eq(entry.status, @services.DesktopCapabilityStatus::Available)
    match entry.reason {
      Some(reason) => assert_true(reason.contains("docs/evidence/macos-p5-l3/"))
      None =>
        fail("macOS available capability " + kind.key() + " needs evidence")
    }
  }

  let path = desktop_capabilities_manifest_path_from_cwd()
  let text = @fs.read_file_to_string(path) catch {
    _ => fail("could not read " + path)
  }
  let root = @json.parse(text) catch {
    _ => fail("desktop capability manifest is not valid JSON")
  }
  let entries = match root {
    Object(fields) =>
      match fields.get("entries") {
        Some(Array(entries)) => entries
        _ => fail("desktop capability manifest is missing entries")
      }
    _ => fail("desktop capability manifest is not an object")
  }

  let matched = Ref(0)
  for entry in entries {
    let fields = match entry {
      Object(fields) => fields
      _ => continue
    }
    if json_string_field(fields, "platform") != Some("macos") {
      continue
    }
    let capability = match json_string_field(fields, "capability") {
      Some(value) => value
      None => continue
    }
    if capability != "system_volume" &&
      capability != "display_info" &&
      capability != "power_management" {
      continue
    }
    matched.val += 1
    assert_eq(json_string_field(fields, "status").unwrap_or(""), "available")
    let note = json_string_field(fields, "note").unwrap_or("")
    assert_true(note.contains("docs/evidence/macos-p5-l3/"))
  }
  assert_eq(matched.val, 3)
}
