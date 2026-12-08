///|
fn display_response(extra : String) -> String {
  "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"Primary\",\"is_primary\":true,\"width\":2560,\"height\":1440,\"scale_percent\":150,\"refresh_millihz\":165000,\"work_area\":{\"x\":-1920,\"y\":0,\"width\":2560,\"height\":1400}}" +
  extra +
  "]}"
}

///|
test "display.list payload accepts only empty or empty object" {
  for payload in ["", "{}", "{ }"] {
    match @services.decode_display_list_payload(payload) {
      Ok(_) => ()
      Err(message) => fail("expected a valid display payload: " + message)
    }
  }
  for payload in ["null", "[]", "42", "{\"extra\":1}", "{"] {
    match @services.decode_display_list_payload(payload) {
      Ok(_) => fail("expected display payload to fail: " + payload)
      Err(message) => assert_true(message.contains("display.list"))
    }
  }
}

///|
test "display.list response decodes exact display fields and negative coordinates" {
  match @services.decode_display_list_response(display_response("")) {
    Ok(displays) => {
      assert_eq(displays.length(), 1)
      assert_eq(displays[0].id, "DP-1")
      assert_eq(displays[0].scale_percent, 150)
      assert_eq(displays[0].refresh_millihz, 165000)
      assert_eq(displays[0].work_area.x, -1920)
      assert_eq(displays[0].work_area.width, 2560)
    }
    Err(message) => fail("expected a valid display response: " + message)
  }
}

///|
test "display.list response rejects duplicates, empty ids, and bad extents" {
  let cases = [
    "{}", "{\"displays\":[]}", "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"A\",\"is_primary\":true,\"width\":1920,\"height\":1080,\"scale_percent\":100,\"refresh_millihz\":60000,\"work_area\":{\"x\":0,\"y\":0,\"width\":1920,\"height\":1080}},{\"id\":\"DP-1\",\"name\":\"B\",\"is_primary\":false,\"width\":1920,\"height\":1080,\"scale_percent\":100,\"refresh_millihz\":60000,\"work_area\":{\"x\":0,\"y\":0,\"width\":1920,\"height\":1080}}]}",
    "{\"displays\":[{\"id\":\"\",\"name\":\"A\",\"is_primary\":true,\"width\":1920,\"height\":1080,\"scale_percent\":100,\"refresh_millihz\":60000,\"work_area\":{\"x\":0,\"y\":0,\"width\":1920,\"height\":1080}}]}",
    "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"A\",\"is_primary\":true,\"width\":0,\"height\":1080,\"scale_percent\":100,\"refresh_millihz\":60000,\"work_area\":{\"x\":0,\"y\":0,\"width\":1920,\"height\":1080}}]}",
    "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"A\",\"is_primary\":true,\"width\":1920,\"height\":1080,\"scale_percent\":0,\"refresh_millihz\":60000,\"work_area\":{\"x\":0,\"y\":0,\"width\":1920,\"height\":1080}}]}",
    "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"A\",\"is_primary\":true,\"width\":1920,\"height\":1080,\"scale_percent\":100,\"refresh_millihz\":60000,\"work_area\":{\"x\":0,\"y\":0,\"width\":0,\"height\":1080}}]}",
    "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"A\",\"is_primary\":true,\"width\":1920,\"height\":1080,\"scale_percent\":100,\"refresh_millihz\":60000,\"work_area\":{\"x\":0,\"y\":0,\"width\":1920,\"height\":1080},\"extra\":1}]}",
  ]
  for response in cases {
    match @services.decode_display_list_response(response) {
      Ok(_) => fail("expected display response to fail: " + response)
      Err(message) => assert_true(message != "")
    }
  }
}

///|
test "display.list dispatch returns the validated native response" {
  let response = display_response("")
  match
    @services.dispatch_display_info_operation("display.list", "{}", () => {
      Ok(response)
    }) {
    @backend_host.Ok(value) => assert_eq(value, response)
    _ => fail("expected a valid display response")
  }
  match
    @services.dispatch_display_info_operation("display.list", "{}", () => {
      Err("no display server")
    }) {
    @backend_host.Unavailable(message) =>
      assert_eq(message, "no display server")
    _ => fail("expected a failing native reader to be unavailable")
  }
  match
    @services.dispatch_display_info_operation("display.list", "{}", () => {
      Ok("{\"displays\":[]}")
    }) {
    @backend_host.Error(message) =>
      assert_true(message.contains("display.list"))
    _ => fail("expected an empty native display list to fail")
  }
}
