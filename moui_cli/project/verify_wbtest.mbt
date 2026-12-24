// Whitebox tests for `verify.mbt`.
//
// Tests focus on `parse_verify_args` (pure), `verify_manifest_to_json`
// (pure), `is_accepted_generated_by` (pure), and `verify_status_from_probe`
// (pure). Real probe / manifest writes are exercised by integration tests
// with hardware attached.

///|
fn test_verify_device(
  platform : String,
  id : String,
  state : String,
  kind : String,
) -> Device {
  {
    platform,
    id,
    name: id,
    state,
    kind,
    os_version: "test-os",
    model: "test-model",
    serial: id,
    transport: "test",
    discovery: "test fixture",
  }
}

///|
test "test_parse_verify_args_basic" {
  let parsed = parse_verify_args(
    ["android", "showcase"],
    "/tmp",
    detect_host_platform(),
  )
  match parsed {
    Ok(value) => {
      assert_false(value.help)
      assert_false(value.json)
      inspect(value.platform, content="android")
      guard value.options is Some(options) else {
        fail("expected options")
        return
      }
      assert_false(options.require_passed)
    }
    Err(message) => fail("parse_verify_args failed: " + message)
  }
}

///|
test "test_parse_verify_args_options" {
  let parsed = parse_verify_args(
    [
      "ios", "demo", "--device", "UUID-DEAD", "--build-dir", "/tmp/build", "--output",
      "/tmp/manifest.json", "--require-passed", "--json",
    ],
    "/tmp",
    detect_host_platform(),
  )
  match parsed {
    Ok(value) => {
      assert_true(value.json)
      guard value.options is Some(options) else {
        fail("expected options")
        return
      }
      debug_inspect(options.device, content="Some(\"UUID-DEAD\")")
      debug_inspect(options.build_dir, content="Some(\"/tmp/build\")")
      debug_inspect(options.output_path, content="Some(\"/tmp/manifest.json\")")
      assert_true(options.require_passed)
    }
    Err(message) => fail("parse_verify_args failed: " + message)
  }
}

///|
test "test_parse_verify_args_help_flag" {
  let parsed = parse_verify_args(["--help"], "/tmp", detect_host_platform())
  match parsed {
    Ok(value) => {
      assert_true(value.help)
      assert_true(value.options is None)
    }
    Err(message) => fail("parse_verify_args failed: " + message)
  }
}

///|
test "test_parse_verify_args_rejects_missing_positional" {
  let parsed = parse_verify_args(["android"], "/tmp", detect_host_platform())
  match parsed {
    Ok(_) => fail("expected parse error for missing app")
    Err(message) => assert_true(message.contains("usage"))
  }
}

///|
test "test_parse_verify_args_rejects_desktop_and_web_platforms" {
  let parsed = parse_verify_args(
    ["web", "demo"],
    "/tmp",
    detect_host_platform(),
  )
  match parsed {
    Ok(_) => fail("expected parse error for unknown platform")
    Err(message) => {
      assert_true(message.contains("desktop/web runtime verification"))
      assert_true(message.contains("moui agent inspect"))
      assert_true(message.contains("moui agent validate"))
    }
  }
  match parse_verify_args(["linux", "demo"], "/tmp", detect_host_platform()) {
    Err(message) => assert_true(message.contains("does not cover desktop/web"))
    Ok(_) => fail("expected parse error for Linux")
  }
  match parse_verify_args(["plan9", "demo"], "/tmp", detect_host_platform()) {
    Err(message) => assert_true(message.contains("unsupported platform"))
    Ok(_) => fail("expected parse error for unknown platform")
  }
}

///|
test "test_parse_verify_args_rejects_unknown_option" {
  let parsed = parse_verify_args(
    ["android", "demo", "--bogus"],
    "/tmp",
    detect_host_platform(),
  )
  match parsed {
    Ok(_) => fail("expected parse error for unknown option")
    Err(message) => assert_true(message.contains("unknown option"))
  }
}

///|
test "test_is_accepted_generated_by_recognizes_canonical" {
  assert_true(is_accepted_generated_by("moui_cli"))
}

///|
test "test_is_accepted_generated_by_rejects_unknown" {
  assert_false(is_accepted_generated_by("unknown-tool"))
  assert_false(is_accepted_generated_by(""))
}

///|
test "test_verify_status_from_probe_passed" {
  let probe : ProbeResult = { ok: true, observations: [], }
  inspect(verify_status_from_probe(probe), content="passed")
}

///|
test "test_verify_status_from_probe_failed" {
  let probe : ProbeResult = {
    ok: false,
    observations: [
      { kind: "stability", name: "crash_free", value: "fail", passed: false, },
    ],
  }
  inspect(verify_status_from_probe(probe), content="failed")
}

///|
test "test_verify_manifest_to_json_emits_schema_and_generated_by" {
  let probe : ProbeResult = {
    ok: false,
    observations: [
      { kind: "lifecycle", name: "app_start", value: "ok", passed: true, },
      { kind: "stability", name: "crash_free", value: "fail", passed: false, },
    ],
  }
  let json = verify_manifest_to_json(
    "android",
    "demo",
    "/tmp/demo.apk",
    "failed",
    probe,
    Some(false),
    "build-manifest",
  )
  let text = json.stringify(indent=2)
  assert_true(text.contains("\"schemaVersion\": 1"))
  assert_true(text.contains("\"mode\": \"window-hosted-runtime-verify\""))
  assert_true(text.contains("\"generatedBy\": \"moui_cli\""))
  assert_true(text.contains("\"platform\": \"android\""))
  assert_true(text.contains("\"app\": \"demo\""))
  assert_true(text.contains("\"status\": \"failed\""))
  assert_true(text.contains("\"artifact\": \"/tmp/demo.apk\""))
  assert_true(text.contains("\"evidenceBoundary\""))
  // Observations are nested under "observations" array.
  assert_true(text.contains("\"app_start\""))
  assert_true(text.contains("\"crash_free\""))
  assert_true(text.contains("\"passed\": true"))
  assert_true(text.contains("\"passed\": false"))
}

///|
test "test_verify_manifest_to_json_emits_passed_when_ok" {
  let probe : ProbeResult = { ok: true, observations: [], }
  let json = verify_manifest_to_json(
    "ios",
    "demo",
    "/tmp/demo.app",
    "passed",
    probe,
    Some(false),
    "build-manifest",
  )
  let text = json.stringify(indent=2)
  assert_true(text.contains("\"status\": \"passed\""))
}

///|
test "test_verify_manifest_reports_unknown_provenance_without_false_claim" {
  let probe : ProbeResult = { ok: true, observations: [], }
  let json = verify_manifest_to_json(
    "android",
    "demo",
    "/tmp/demo.apk",
    "passed",
    probe,
    None,
    "unknown",
  )
  let text = json.stringify(indent=2)
  assert_true(text.contains("\"provenance\": \"unknown\""))
  assert_true(text.contains("\"fallbackSkia\": null"))
  assert_true(text.contains("build provenance unknown"))
}

///|
test "test_verify_manifest_marks_simulator_as_unverified_physical" {
  let probe : ProbeResult = {
    ok: true,
    observations: [
      { kind: "stability", name: "first_frame", value: "ok", passed: true, },
    ],
  }
  let device = test_verify_device("ios", "simulator", "Booted", "emulator")
  let json = verify_manifest_to_json(
    "ios",
    "demo",
    "/tmp/demo.app",
    "passed",
    probe,
    Some(false),
    "build-manifest",
    device~,
  )
  let text = json.stringify(indent=2)
  assert_true(text.contains("\"physicalDevice\""))
  assert_true(text.contains("\"status\": \"unverified\""))
  assert_true(
    text.contains(
      "simulator/emulator evidence does not satisfy physical-device evidence",
    ),
  )
}

///|
test "test_verify_manifest_blocks_offline_physical_device" {
  let probe : ProbeResult = {
    ok: false,
    observations: [
      {
        kind: "stability",
        name: "first_frame",
        value: "unobserved",
        passed: false,
      },
    ],
  }
  let device = test_verify_device(
    "ios", "00008150-001E43AE2688401C", "unavailable", "physical",
  )
  let json = verify_manifest_to_json(
    "ios",
    "demo",
    "/tmp/demo.app",
    "failed",
    probe,
    Some(false),
    "build-manifest",
    device~,
  )
  let text = json.stringify(indent=2)
  assert_true(text.contains("\"status\": \"blocked\""))
  assert_true(text.contains("transport is not online"))
  assert_true(text.contains("\"firstFrameMarkers\": []"))
}

///|
test "test_verify_manifest_requires_passed_first_frame_for_physical" {
  let without_marker : ProbeResult = { ok: true, observations: [], }
  let device = test_verify_device(
    "ios", "00008150-001E43AE2688401C", "connected", "physical",
  )
  let json = verify_manifest_to_json(
    "ios",
    "demo",
    "/tmp/demo.app",
    "passed",
    without_marker,
    Some(false),
    "build-manifest",
    device~,
  )
  let text = json.stringify(indent=2)
  assert_true(text.contains("no passed first-frame marker"))
  assert_true(text.contains("\"firstFrameMarkers\": []"))
}

///|
test "test_verify_manifest_keeps_physical_status_unverified_without_routes" {
  let probe : ProbeResult = {
    ok: true,
    observations: [
      { kind: "stability", name: "first_frame", value: "ok", passed: true, },
    ],
  }
  let device = test_verify_device(
    "ios", "00008150-001E43AE2688401C", "connected", "physical",
  )
  let json = verify_manifest_to_json(
    "ios",
    "demo",
    "/tmp/demo.app",
    "passed",
    probe,
    Some(false),
    "build-manifest",
    device~,
  )
  let text = json.stringify(indent=2)
  assert_true(text.contains("stability:first_frame=ok"))
  assert_true(text.contains("\"status\": \"unverified\""))
  assert_true(text.contains("\"runtimeProbeStatus\": \"passed\""))
  assert_true(
    text.contains(
      "presenter/surface routes are not asserted by this manifest, so physical-device evidence remains unverified",
    ),
  )
  assert_true(text.contains("\"presenterRoute\": \"unverified\""))
  assert_true(text.contains("\"surfaceRoute\": \"unverified\""))
  assert_true(text.contains("devicectl device process launch"))
  assert_true(text.contains("\"os\": \"test-os\""))
  assert_true(text.contains("\"transport\": \"test\""))
}

///|
test "test_find_verify_artifact_returns_platform_suffix" {
  inspect(
    find_verify_artifact("android", "/tmp/build", "demo"),
    content="/tmp/build/demo.apk",
  )
  inspect(
    find_verify_artifact("ios", "/tmp/build", "demo"),
    content="/tmp/build/demo.app",
  )
  inspect(
    find_verify_artifact("harmonyos", "/tmp/build", "demo"),
    content="/tmp/build/demo.hap",
  )
  inspect(find_verify_artifact("unknown", "/tmp", "demo"), content="")
}

///|
test "test_verify_usage_mentions_platforms" {
  let text = verify_usage()
  assert_true(text.contains("android"))
  assert_true(text.contains("ios"))
  assert_true(text.contains("harmonyos"))
  assert_true(text.contains("--require-passed"))
  assert_true(text.contains("--device"))
  assert_true(text.contains("desktop/web"))
  assert_true(text.contains("moui agent inspect"))
}

///|
test "test_parent_dir_extracts_directory" {
  // `parent_dir` is defined in path_fs.mbt and returns "." for bare names.
  inspect(parent_dir("/tmp/build/manifest.json"), content="/tmp/build")
  inspect(parent_dir("relative/path/file.json"), content="relative/path")
  inspect(parent_dir("bare.json"), content=".")
}

///|
test "test_resolve_verify_device_uses_supplied_id" {
  let options : VerifyOptions = {
    device: Some("emulator-5554"),
    build_dir: None,
    output_path: None,
    require_passed: false,
  }
  let devices : Array[Device] = [
    test_verify_device("android", "emulator-5554", "device", "emulator"),
  ]
  match select_verify_device(options, "android", devices) {
    Ok(device) => {
      inspect(device.id, content="emulator-5554")
      inspect(device.platform, content="android")
    }
    Err(message) => fail("expected device, got: " + message)
  }
}

///|
test "test_select_verify_device_accepts_offline_explicit_physical" {
  let options : VerifyOptions = {
    device: Some("00008150-001E43AE2688401C"),
    build_dir: None,
    output_path: None,
    require_passed: false,
  }
  let devices : Array[Device] = [
    test_verify_device(
      "ios", "00008150-001E43AE2688401C", "unavailable", "physical",
    ),
    test_verify_device(
      "ios", "33E45CC1-A8C6-4245-B820-CAFBC9AB6E5C", "Booted", "emulator",
    ),
  ]
  match select_verify_device(options, "ios", devices) {
    Ok(device) => {
      inspect(device.id, content="00008150-001E43AE2688401C")
      inspect(device.state, content="unavailable")
      inspect(device.kind, content="physical")
    }
    Err(message) => fail("expected explicit offline device, got: " + message)
  }
}

///|
test "test_select_verify_device_rejects_unknown_explicit_id" {
  let options : VerifyOptions = {
    device: Some("not-observed"),
    build_dir: None,
    output_path: None,
    require_passed: false,
  }
  let devices : Array[Device] = [
    test_verify_device(
      "ios", "00008150-001E43AE2688401C", "unavailable", "physical",
    ),
  ]
  match select_verify_device(options, "ios", devices) {
    Ok(_) => fail("expected missing explicit device to fail closed")
    Err(message) => {
      assert_true(message.contains("matching `not-observed`"))
      assert_true(message.contains("unavailable(physical)"))
    }
  }
}

///|
test "test_select_verify_device_prefers_online_physical" {
  let options : VerifyOptions = {
    device: None,
    build_dir: None,
    output_path: None,
    require_passed: false,
  }
  let devices : Array[Device] = [
    test_verify_device("ios", "simulator", "Booted", "emulator"),
    test_verify_device("ios", "physical", "connected", "physical"),
  ]
  match select_verify_device(options, "ios", devices) {
    Ok(device) => inspect(device.id, content="physical")
    Err(message) => fail("expected online physical device, got: " + message)
  }
}

///|
test "test_select_verify_device_uses_online_simulator_when_physical_offline" {
  let options : VerifyOptions = {
    device: None,
    build_dir: None,
    output_path: None,
    require_passed: false,
  }
  let devices : Array[Device] = [
    test_verify_device(
      "ios", "00008150-001E43AE2688401C", "unavailable", "physical",
    ),
    test_verify_device("ios", "simulator", "Booted", "emulator"),
  ]
  match select_verify_device(options, "ios", devices) {
    Ok(device) => inspect(device.id, content="simulator")
    Err(message) => fail("expected online simulator, got: " + message)
  }
}

///|
test "test_select_verify_device_offline_only_fails_closed" {
  let options : VerifyOptions = {
    device: None,
    build_dir: None,
    output_path: None,
    require_passed: false,
  }
  let devices : Array[Device] = [
    test_verify_device(
      "ios", "00008150-001E43AE2688401C", "unavailable", "physical",
    ),
  ]
  match select_verify_device(options, "ios", devices) {
    Ok(_) => fail("expected offline-only inventory to fail closed")
    Err(message) => {
      assert_true(message.contains("no online ios device"))
      assert_true(message.contains("unavailable(physical)"))
      assert_true(message.contains("connect/trust a physical device"))
    }
  }
}
