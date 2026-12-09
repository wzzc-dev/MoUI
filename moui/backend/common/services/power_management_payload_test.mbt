///|
test "power.status payload accepts only empty or empty object" {
  for payload in ["", "{}", "{ }"] {
    match @services.decode_power_status_payload(payload) {
      Ok(_) => ()
      Err(message) => fail("expected a valid power payload: " + message)
    }
  }
  for payload in ["null", "[]", "42", "{\"extra\":1}", "{"] {
    match @services.decode_power_status_payload(payload) {
      Ok(_) => fail("expected power payload to fail: " + payload)
      Err(message) => assert_true(message.contains("power"))
    }
  }
}

///|
test "power set payload requires exactly one boolean inhibited field" {
  for payload in ["{\"inhibited\":true}", "{\"inhibited\":false}"] {
    match @services.decode_power_set_sleep_inhibited_payload(payload) {
      Ok(_) => ()
      Err(message) => fail("expected a valid inhibition payload: " + message)
    }
  }
  for
    payload in [
      "{}", "{\"inhibited\":1}", "{\"inhibited\":null}", "{\"inhibited\":true,\"extra\":1}",
      "null",
    ] {
    match @services.decode_power_set_sleep_inhibited_payload(payload) {
      Ok(_) => fail("expected inhibition payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
}

///|
test "power response accepts null or 0..100 battery and exact fields" {
  for
    pair in [
      (
        "{\"on_ac\":true,\"battery_percent\":null,\"sleep_inhibited\":false}",
        None,
      ),
      (
        "{\"on_ac\":false,\"battery_percent\":0,\"sleep_inhibited\":true}",
        Some(0),
      ),
      (
        "{\"on_ac\":false,\"battery_percent\":100,\"sleep_inhibited\":false}",
        Some(100),
      ),
    ] {
    let response = pair.0
    let battery = pair.1
    match @services.decode_power_status_response(response) {
      Ok(status) => assert_eq(status.battery_percent, battery)
      Err(message) => fail("expected a valid power response: " + message)
    }
  }
  for
    response in [
      "", "not-json", "{}", "{\"on_ac\":true,\"battery_percent\":null}", "{\"on_ac\":true,\"battery_percent\":null,\"sleep_inhibited\":false,\"extra\":1}",
      "{\"on_ac\":1,\"battery_percent\":null,\"sleep_inhibited\":false}", "{\"on_ac\":true,\"battery_percent\":-1,\"sleep_inhibited\":false}",
      "{\"on_ac\":true,\"battery_percent\":101,\"sleep_inhibited\":false}", "{\"on_ac\":true,\"battery_percent\":50.5,\"sleep_inhibited\":false}",
      "{\"on_ac\":true,\"battery_percent\":null,\"sleep_inhibited\":1}",
    ] {
    match @services.decode_power_status_response(response) {
      Ok(_) => fail("expected power response to fail: " + response)
      Err(message) => assert_true(message.contains("power"))
    }
  }
}

///|
test "power dispatch validates payloads and preserves unavailable readers" {
  assert_true(
    @services.dispatch_power_operation("power.other", "{}", () => Ok(""), _ => {
      Ok("")
    })
    is @backend_host.Unavailable(_),
  )
  match
    @services.dispatch_power_operation(
      "power.set-sleep-inhibited",
      "{\"inhibited\":1}",
      () => Ok(""),
      _ => Ok(""),
    ) {
    @backend_host.Error(message) => assert_true(message.contains("inhibited"))
    _ => fail("expected an invalid inhibition payload to fail")
  }
  match
    @services.dispatch_power_operation(
      "power.status",
      "{}",
      () => Err("no login1 session"),
      _ => Ok(""),
    ) {
    @backend_host.Unavailable(message) =>
      assert_eq(message, "no login1 session")
    _ => fail("expected a failing native reader to be unavailable")
  }
}
