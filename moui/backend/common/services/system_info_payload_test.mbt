///|
fn system_info_valid_response(platform : String) -> String {
  let os_name = match platform {
    "macos" => "macOS"
    "windows" => "Windows"
    _ => "Linux"
  }
  "{\"platform\":\"" +
  platform +
  "\",\"os_name\":\"" +
  os_name +
  "\",\"os_version\":\"1.2.3\",\"architecture\":\"arm64\",\"locale\":\"zh-CN\"}"
}

///|
test "system-info read payload accepts only empty or empty object" {
  for payload in ["", "   ", "{}", "{ }"] {
    match @services.decode_system_info_read_payload(payload) {
      Ok(_) => ()
      Err(message) => fail("expected a valid system-info payload: " + message)
    }
  }
  let cases = ["null", "[]", "42", "\"query\"", "{\"extra\":1}", "{", "}"]
  for payload in cases {
    match @services.decode_system_info_read_payload(payload) {
      Ok(_) => fail("expected system-info payload to fail: " + payload)
      Err(message) => assert_true(message.contains("system-info.read"))
    }
  }
}

///|
test "system-info response decodes exactly five required string fields" {
  for platform in ["macos", "windows", "linux"] {
    let response = system_info_valid_response(platform)
    match @services.decode_system_info_response(response) {
      Ok(info) => {
        assert_eq(info.os_version, "1.2.3")
        assert_eq(info.architecture, "arm64")
        assert_eq(info.locale, "zh-CN")
        assert_true(info.is_valid())
      }
      Err(message) => fail("expected a valid system-info response: " + message)
    }
  }
}

///|
test "system-info response rejects malformed, missing, extra, and mistyped fields" {
  let cases = [
    "", "not-json", "null", "[]", "{}", "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\"}",
    "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\",\"extra\":\"x\"}",
    "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":42,\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
    "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
    "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"   \",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
    "{\"platform\":\"freebsd\",\"os_name\":\"FreeBSD\",\"os_version\":\"14\",\"architecture\":\"x86_64\",\"locale\":\"C\"}",
    "{\"platform\":\"macos\",\"os_name\":\"Windows\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
    "{\"platform\":42,\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
  ]
  for response in cases {
    match @services.decode_system_info_response(response) {
      Ok(_) => fail("expected system-info response to fail: " + response)
      Err(message) => assert_true(message.contains("system-info"))
    }
  }
}

///|
test "system-info native bytes require non-empty strict UTF-8" {
  let valid = @utf8.encode(system_info_valid_response("macos")[:], bom=false)
  match @services.decode_system_info_native_bytes(valid) {
    Ok(text) => assert_true(text.contains("\"platform\":\"macos\""))
    Err(message) => fail("expected valid native bytes: " + message)
  }
  match
    @services.decode_system_info_native_bytes(Bytes::from_array([b'\xff'])) {
    Ok(_) => fail("expected invalid UTF-8 to fail")
    Err(message) => assert_true(message.contains("UTF-8"))
  }
  match @services.decode_system_info_native_bytes(Bytes::from_array([])) {
    Ok(_) => fail("expected empty native bytes to fail")
    Err(message) => assert_true(message.contains("no response"))
  }
}

///|
test "system-info dispatch rejects unknown operations and failing readers" {
  assert_true(
    @services.dispatch_system_info_operation("system-info.other", "", () => {
      Ok("")
    })
    is @backend_host.Unavailable(_),
  )
  match
    @services.dispatch_system_info_operation(
      "system-info.read",
      "{\"extra\":1}",
      () => Ok(""),
    ) {
    @backend_host.Error(message) =>
      assert_true(message.contains("system-info.read"))
    _ => fail("expected an invalid request payload to fail")
  }
  match
    @services.dispatch_system_info_operation("system-info.read", "{}", () => {
      Err("native query failed")
    }) {
    @backend_host.Error(message) => assert_eq(message, "native query failed")
    _ => fail("expected a failing native reader to fail")
  }
}

///|
test "system-info dispatch returns the validated native response" {
  let response = system_info_valid_response("windows")
  match
    @services.dispatch_system_info_operation("system-info.read", "{}", () => {
      Ok(response)
    }) {
    @backend_host.Ok(value) => assert_eq(value, response)
    _ => fail("expected a valid system-info response")
  }
  match
    @services.dispatch_system_info_operation("system-info.read", "{}", () => {
      Ok("{\"platform\":\"windows\"}")
    }) {
    @backend_host.Error(message) =>
      assert_true(message.contains("exactly platform"))
    _ => fail("expected a partial native response to fail")
  }
}
