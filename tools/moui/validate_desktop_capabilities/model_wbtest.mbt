///|
fn valid_manifest_text() -> String {
  let rows : Array[String] = []
  for platform in ["macos", "windows", "linux"] {
    for
      capability in [
        "tray", "notifications", "global_shortcuts", "autostart", "file_associations",
        "protocol_handler", "share", "print", "window_state", "system_info", "window_management",
        "clipboard", "file_dialog", "system_menu", "system_volume", "display_info",
        "power_management",
      ] {
      let row =
        #|    {
        #|      "platform": "@PLATFORM@",
        #|      "capability": "@CAPABILITY@",
        #|      "status": "planned",
        #|      "phase": "P1",
        #|      "note": "No backend yet."
        #|    }
      rows.push(
        row
        .replace(old="@PLATFORM@", new=platform)
        .replace(old="@CAPABILITY@", new=capability),
      )
    }
  }
  (
    #|{
    #|  "schemaVersion": 1,
    #|  "platforms": ["macos", "windows", "linux"],
    #|  "capabilities": [
    #|    "tray",
    #|    "notifications",
    #|    "global_shortcuts",
    #|    "autostart",
    #|    "file_associations",
    #|    "protocol_handler",
    #|    "share",
    #|    "print",
    #|    "window_state",
    #|    "system_info",
    #|    "window_management",
    #|    "clipboard",
    #|    "file_dialog",
    #|    "system_menu",
    #|    "system_volume",
    #|    "display_info",
    #|    "power_management"
    #|  ],
    #|  "entries": [
    #|@ROWS@
    #|  ]
    #|}
  ).replace(old="@ROWS@", new=rows.join(","))
}

///|
fn parsed_valid_manifest() -> DesktopCapabilityManifest raise {
  match parse_desktop_capabilities(valid_manifest_text()) {
    Ok(manifest) => manifest
    Err(failures) =>
      fail("valid matrix failed to parse: " + failures.join("; "))
  }
}

///|
test "valid desktop capability matrix has all platform rows" {
  let manifest = parsed_valid_manifest()
  assert_true(validate_desktop_capabilities(manifest).is_empty())
  assert_eq(manifest.entries.length(), 51)
  let lines = summary_lines(manifest)
  assert_eq(lines.length(), 3)
  assert_true(lines[0].contains("planned=17"))
}

///|
test "desktop capability matrix rejects a missing row" {
  let manifest = parsed_valid_manifest()
  let trimmed = DesktopCapabilityManifest::{
    platforms: manifest.platforms,
    capabilities: manifest.capabilities,
    entries: manifest.entries[:50].to_owned(),
  }
  let failures = validate_desktop_capabilities(trimmed)
  assert_true(
    failures.contains("missing desktop capability row: linux/power_management"),
  )
  assert_true(
    failures.contains(
      "entries must contain exactly 51 platform/capability rows",
    ),
  )
}

///|
test "desktop capability matrix rejects duplicate rows" {
  let manifest = parsed_valid_manifest()
  let entries = manifest.entries.copy()
  entries.push(entries[0])
  let duplicated = DesktopCapabilityManifest::{
    platforms: manifest.platforms,
    capabilities: manifest.capabilities,
    entries,
  }
  let failures = validate_desktop_capabilities(duplicated)
  assert_true(failures.contains("duplicate desktop capability row: macos/tray"))
}

///|
test "desktop capability matrix rejects unknown status and phase" {
  let manifest = parsed_valid_manifest()
  let entries = manifest.entries.copy()
  entries[0] = DesktopCapabilityRow::{
    platform: "macos",
    capability: "tray",
    status: "ready-ish",
    phase: "P9",
    note: "Still explicit.",
  }
  let invalid = DesktopCapabilityManifest::{
    platforms: manifest.platforms,
    capabilities: manifest.capabilities,
    entries,
  }
  let failures = validate_desktop_capabilities(invalid)
  assert_true(
    failures.contains(
      "entries[0].status must be one of available, degraded, unsupported, planned",
    ),
  )
  assert_true(
    failures.contains("entries[0].phase must be one of P0, P1, P2, P3, P4, P5"),
  )
}

///|
test "desktop capability matrix parser rejects malformed entries" {
  let text =
    #|{
    #|  "schemaVersion": 1,
    #|  "platforms": ["macos", "windows", "linux"],
    #|  "capabilities": ["tray"],
    #|  "entries": [
    #|    {"platform": "macos", "capability": "tray", "status": "planned", "phase": "P1"}
    #|  ]
    #|}
  match parse_desktop_capabilities(text) {
    Ok(_) => fail("expected malformed entry to fail parsing")
    Err(failures) =>
      assert_true(
        failures.contains("entries[0].note must be a non-empty string"),
      )
  }
}
