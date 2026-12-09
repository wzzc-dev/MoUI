///|
test "system-volume get payload accepts only empty or empty object" {
  for payload in ["", "   ", "{}", "{ }"] {
    match @services.decode_system_volume_get_payload(payload) {
      Ok(_) => ()
      Err(message) => fail("expected a valid system-volume payload: " + message)
    }
  }
  for payload in ["null", "[]", "42", "\"query\"", "{\"extra\":1}", "{"] {
    match @services.decode_system_volume_get_payload(payload) {
      Ok(_) => fail("expected system-volume payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
}

///|
test "system-volume set payloads require exact typed fields" {
  for payload in ["{\"level_percent\":0}", "{\"level_percent\":100}"] {
    match @services.decode_system_volume_set_level_payload(payload) {
      Ok(_) => ()
      Err(message) => fail("expected a valid level payload: " + message)
    }
  }
  for
    payload in [
      "{}", "{\"level_percent\":-1}", "{\"level_percent\":101}", "{\"level_percent\":1.5}",
      "{\"level_percent\":\"50\"}", "{\"level_percent\":50,\"extra\":1}", "null",
    ] {
    match @services.decode_system_volume_set_level_payload(payload) {
      Ok(_) => fail("expected level payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
  for payload in ["{\"muted\":true}", "{\"muted\":false}"] {
    match @services.decode_system_volume_set_muted_payload(payload) {
      Ok(_) => ()
      Err(message) => fail("expected a valid muted payload: " + message)
    }
  }
  for
    payload in [
      "{}", "{\"muted\":1}", "{\"muted\":null}", "{\"muted\":true,\"extra\":1}",
      "null",
    ] {
    match @services.decode_system_volume_set_muted_payload(payload) {
      Ok(_) => fail("expected muted payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
}

///|
test "system-volume response requires exactly level_percent and muted" {
  match
    @services.decode_system_volume_response(
      "{\"level_percent\":42,\"muted\":true}",
    ) {
    Ok(state) => {
      assert_eq(state.level_percent, 42)
      assert_true(state.muted)
    }
    Err(message) => fail("expected a valid system-volume response: " + message)
  }
  for
    response in [
      "", "not-json", "{}", "{\"level_percent\":42}", "{\"level_percent\":42,\"muted\":true,\"extra\":1}",
      "{\"level_percent\":-1,\"muted\":true}", "{\"level_percent\":101,\"muted\":true}",
      "{\"level_percent\":42.5,\"muted\":true}", "{\"level_percent\":\"42\",\"muted\":true}",
      "{\"level_percent\":42,\"muted\":1}",
    ] {
    match @services.decode_system_volume_response(response) {
      Ok(_) => fail("expected system-volume response to fail: " + response)
      Err(message) => assert_true(message != "")
    }
  }
}

///|
test "system-volume dispatch validates payloads and native responses" {
  assert_true(
    @services.dispatch_system_volume_operation(
      "system-volume.other",
      "{}",
      () => Ok(""),
      _ => Ok(""),
      _ => Ok(""),
    )
    is @backend_host.Unavailable(_),
  )
  match
    @services.dispatch_system_volume_operation(
      "system-volume.set-level",
      "{\"level_percent\":101}",
      () => Ok(""),
      _ => Ok(""),
      _ => Ok(""),
    ) {
    @backend_host.Error(message) =>
      assert_true(message.contains("level_percent"))
    _ => fail("expected an invalid level payload to fail")
  }
  match
    @services.dispatch_system_volume_operation(
      "system-volume.get",
      "{}",
      () => Err("audio server is unavailable"),
      _ => Ok(""),
      _ => Ok(""),
    ) {
    @backend_host.Unavailable(message) =>
      assert_eq(message, "audio server is unavailable")
    _ => fail("expected a failing native reader to be unavailable")
  }
  let response = "{\"level_percent\":55,\"muted\":false}"
  match
    @services.dispatch_system_volume_operation(
      "system-volume.get",
      "{}",
      () => Ok(response),
      _ => Ok(""),
      _ => Ok(""),
    ) {
    @backend_host.Ok(value) => assert_eq(value, response)
    _ => fail("expected the validated native response")
  }
}
