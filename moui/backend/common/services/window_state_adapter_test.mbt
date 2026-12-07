///|
fn window_state_read_service_result(
  response : @backend_host.PlatformChannelResponse,
) -> @app_services.ServiceTaskResult[String?] {
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(_) => PlatformChannel(response)
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let result : Ref[@app_services.ServiceTaskResult[String?]?] = Ref(None)
  ignore(
    services
    .platform()
    .window_state()
    .read("main")
    .start(value => result.val = Some(value)),
  )
  match result.val {
    Some(value) => value
    None => abort("window-state read did not complete")
  }
}

///|
test "window-state adapter maps JSON null and string responses" {
  assert_eq(window_state_read_service_result(Ok("null")), Success(None))
  assert_eq(
    window_state_read_service_result(Ok("\"snapshot\"")),
    Success(Some("snapshot")),
  )
  assert_eq(window_state_read_service_result(Ok("\"\"")), Success(Some("")))
}

///|
test "window-state adapter rejects non-string JSON and malformed responses" {
  let cases = ["42", "true", "{}", "[]", "not-json", ""]
  for response in cases {
    match window_state_read_service_result(Ok(response)) {
      Failure(error) => assert_eq(error.code, "invalid-platform-response")
      _ => fail("expected an invalid platform response to fail: " + response)
    }
  }
}

///|
test "window-state adapter preserves platform unavailable and error responses" {
  match window_state_read_service_result(Unavailable("store offline")) {
    Failure(error) => {
      assert_eq(error.code, "unavailable")
      assert_eq(error.message, "store offline")
    }
    _ => fail("expected an unavailable window-state read to fail")
  }
  match window_state_read_service_result(Error("store rejected key")) {
    Failure(error) => {
      assert_eq(error.code, "platform-error")
      assert_eq(error.message, "store rejected key")
    }
    _ => fail("expected an error window-state read to fail")
  }
}
