///|
test "autostart adapter sends fixed status payload and maps every status" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let response : Ref[@backend_host.PlatformChannelResponse] = Ref(Ok("enabled"))
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) => {
            requests.push(value)
            PlatformChannel(response.val)
          }
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let results : Array[
    @app_services.ServiceTaskResult[@app_services.AutostartStatus],
  ] = []
  ignore(
    services
    .platform()
    .autostart()
    .status()
    .start(result => results.push(result)),
  )
  response.val = Ok("disabled")
  ignore(
    services
    .platform()
    .autostart()
    .status()
    .start(result => results.push(result)),
  )
  response.val = Ok("requires-approval")
  ignore(
    services
    .platform()
    .autostart()
    .status()
    .start(result => results.push(result)),
  )
  assert_eq(requests.length(), 3)
  for request in requests {
    assert_eq(request.operation, "autostart.status")
    assert_eq(request.payload, "{}")
  }
  assert_eq(results, [
    Success(Enabled),
    Success(Disabled),
    Success(RequiresApproval),
  ])
}

///|
test "autostart adapter serializes set as an enabled boolean object" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) => {
            requests.push(value)
            PlatformChannel(Ok("enabled"))
          }
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let results : Array[
    @app_services.ServiceTaskResult[@app_services.AutostartStatus],
  ] = []
  ignore(
    services
    .platform()
    .autostart()
    .set(true)
    .start(result => results.push(result)),
  )
  ignore(
    services
    .platform()
    .autostart()
    .set(false)
    .start(result => results.push(result)),
  )
  assert_eq(requests.length(), 2)
  assert_eq(requests[0].operation, "autostart.set")
  assert_eq(requests[0].payload, "{\"enabled\":true}")
  assert_eq(requests[1].payload, "{\"enabled\":false}")
  assert_eq(results, [Success(Enabled), Success(Enabled)])
}

///|
test "autostart adapter maps Error Unavailable and unknown responses" {
  let response : Ref[@backend_host.PlatformChannelResponse] = Ref(
    Error("native rejection"),
  )
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(_) => PlatformChannel(response.val)
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let results : Array[
    @app_services.ServiceTaskResult[@app_services.AutostartStatus],
  ] = []
  ignore(
    services
    .platform()
    .autostart()
    .status()
    .start(result => results.push(result)),
  )
  response.val = Unavailable("backend missing")
  ignore(
    services
    .platform()
    .autostart()
    .status()
    .start(result => results.push(result)),
  )
  response.val = Ok("approved")
  ignore(
    services
    .platform()
    .autostart()
    .status()
    .start(result => results.push(result)),
  )
  match results[0] {
    Failure(error) => {
      assert_eq(error.code, "platform-error")
      assert_eq(error.message, "native rejection")
    }
    _ => fail("expected platform error")
  }
  match results[1] {
    Failure(error) => {
      assert_eq(error.code, "unavailable")
      assert_true(error.message.contains("backend missing"))
    }
    _ => fail("expected unavailable failure")
  }
  match results[2] {
    Failure(error) => {
      assert_eq(error.code, "invalid-platform-response")
      assert_true(error.message.contains("unknown status"))
    }
    _ => fail("expected invalid platform response")
  }
}

///|
test "autostart payload decoder rejects missing extra and non-boolean fields" {
  for
    payload in [
      "{}", "{\"enabled\":\"true\"}", "{\"enabled\":1}", "{\"enabled\":true,\"extra\":false}",
      "{\"enabled\":false,\"extra\":true}", "{", "[]",
    ] {
    match @services.decode_autostart_set_payload(payload) {
      Ok(_) => fail("expected autostart payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
  assert_eq(
    @services.decode_autostart_set_payload("{\"enabled\":true}"),
    Ok(true),
  )
  assert_eq(
    @services.decode_autostart_set_payload("{\"enabled\":false}"),
    Ok(false),
  )
}
