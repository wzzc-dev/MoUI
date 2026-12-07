///|
test "window-state read decoder accepts only non-empty JSON strings" {
  match @services.decode_window_state_read_payload("\"main\"") {
    Ok(window_id) => assert_eq(window_id, "main")
    Err(message) => fail("expected a valid read payload: " + message)
  }
  let cases = ["", "   ", "\"\"", "\"   \"", "42", "null", "{}", "{", "\"main"]
  for payload in cases {
    match @services.decode_window_state_read_payload(payload) {
      Ok(_) => fail("expected read payload to fail: " + payload)
      Err(message) => assert_true(message.contains("window-state.read"))
    }
  }
}

///|
test "window-state write decoder accepts exactly windowId and snapshot strings" {
  match
    @services.decode_window_state_write_payload(
      "{\"windowId\":\"main\",\"snapshot\":\"{\\\"x\\\":1}\"}",
    ) {
    Ok(value) => {
      let (window_id, snapshot) = value
      assert_eq(window_id, "main")
      assert_eq(snapshot, "{\"x\":1}")
    }
    Err(message) => fail("expected a valid write payload: " + message)
  }
  match
    @services.decode_window_state_write_payload(
      "{\"windowId\":\"main\",\"snapshot\":\"\"}",
    ) {
    Ok(value) => {
      let (window_id, snapshot) = value
      assert_eq(window_id, "main")
      assert_eq(snapshot, "")
    }
    Err(message) =>
      fail("expected an empty snapshot to remain valid: " + message)
  }
}

///|
test "window-state write decoder rejects missing, extra, and mistyped fields" {
  let cases = [
    "", "{", "[]", "null", "{}", "{\"windowId\":\"main\"}", "{\"snapshot\":\"\"}",
    "{\"windowId\":\"\",\"snapshot\":\"\"}", "{\"windowId\":\"   \",\"snapshot\":\"\"}",
    "{\"windowId\":42,\"snapshot\":\"\"}", "{\"windowId\":\"main\",\"snapshot\":42}",
    "{\"windowId\":\"main\",\"snapshot\":null}", "{\"windowId\":\"main\",\"snapshot\":\"\",\"extra\":true}",
    "{\"windowId\":\"main\",\"snapshot\":\"\",\"windowId2\":\"other\"}",
  ]
  for payload in cases {
    match @services.decode_window_state_write_payload(payload) {
      Ok(_) => fail("expected write payload to fail: " + payload)
      Err(message) => assert_true(message.contains("window-state.write"))
    }
  }
}

///|
test "window-state remove decoder accepts only non-empty JSON strings" {
  match @services.decode_window_state_remove_payload("\"main\"") {
    Ok(window_id) => assert_eq(window_id, "main")
    Err(message) => fail("expected a valid remove payload: " + message)
  }
  let cases = ["", "   ", "\"\"", "\"   \"", "42", "null", "{}", "{", "\"main"]
  for payload in cases {
    match @services.decode_window_state_remove_payload(payload) {
      Ok(_) => fail("expected remove payload to fail: " + payload)
      Err(message) => assert_true(message.contains("window-state.remove"))
    }
  }
}

///|
test "window-state storage keys are stable, namespaced, and collision-free" {
  let first = match
    @services.window_state_storage_key("com.example.app", "main") {
    Ok(value) => value
    Err(message) => fail("expected a valid storage key: " + message)
  }
  assert_eq(
    first, "moui.window-state.v1.636f6d2e6578616d706c652e617070.6d61696e",
  )
  let repeated = match
    @services.window_state_storage_key("com.example.app", "main") {
    Ok(value) => value
    Err(message) => fail("expected a repeated valid storage key: " + message)
  }
  assert_eq(first, repeated)
  let dotted_left = match @services.window_state_storage_key("a", "b.c") {
    Ok(value) => value
    Err(message) => fail("expected a valid dotted window key: " + message)
  }
  let dotted_right = match @services.window_state_storage_key("a.b", "c") {
    Ok(value) => value
    Err(message) => fail("expected a valid dotted app key: " + message)
  }
  assert_true(dotted_left != dotted_right)
  match @services.window_state_storage_key("", "main") {
    Ok(_) => fail("expected an empty stable id to fail")
    Err(message) => assert_true(message.contains("stable id"))
  }
  match @services.window_state_storage_key("app", " ") {
    Ok(_) => fail("expected a whitespace window id to fail")
    Err(message) => assert_true(message.contains("window id"))
  }
}

///|
test "window-state storage keys fail closed instead of truncating" {
  let stable_id = "a".repeat(30)
  let window_id = "b".repeat(30)
  match @services.window_state_storage_key(stable_id, window_id) {
    Ok(_) => fail("expected an overlong storage key to fail")
    Err(message) => assert_true(message.contains("exceeds"))
  }
}

///|
test "window-state storage keys accept the atomic-write filename boundary" {
  let stable_id = "a".repeat(20)
  let window_id = "b".repeat(29)
  let key = match @services.window_state_storage_key(stable_id, window_id) {
    Ok(value) => value
    Err(message) => fail("expected a boundary storage key: " + message)
  }
  assert_eq(key.length(), 120)
  let overlong = match
    @services.window_state_storage_key(stable_id, window_id + "b") {
    Ok(_) => fail("expected a key above the boundary to fail")
    Err(message) => message
  }
  assert_true(overlong.contains("120"))
}

///|
test "window-state identity fallback is stable" {
  assert_eq(
    @services.window_state_identity_stable_id(
      None,
      @app_services.DesktopHostPlatform::Macos,
    ),
    "moui",
  )
  let identity = @app_services.AppIdentity::new(
    logical_id="com.example.app",
    macos_bundle_id=Some("com.example.app.mac"),
  )
  assert_eq(
    @services.window_state_identity_stable_id(
      Some(identity),
      @app_services.DesktopHostPlatform::Macos,
    ),
    "com.example.app.mac",
  )
  assert_eq(
    @services.window_state_identity_stable_id(
      Some(identity),
      @app_services.DesktopHostPlatform::Windows,
    ),
    "com.example.app",
  )
}
