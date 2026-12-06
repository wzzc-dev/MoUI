///|
fn linux_association_test_identity() -> @services.AppIdentity {
  @services.AppIdentity::new(
    logical_id="dev.example.moui-associations-test",
    linux_desktop_id=Some("dev.example.moui-associations-test"),
  )
}

///|
test "Linux association channel rejects malformed payloads" {
  for
    (operation, payload) in [
      ("association.protocol.register", "{}"),
      (
        "association.protocol.register", "{\"scheme\":\"Demo\",\"handler\":\"dev.example.moui-associations-test\"}",
      ),
      (
        "association.file.register", "{\"extension\":\".md\",\"mimeType\":\"text/markdown\",\"handler\":\"dev.example.moui-associations-test\"}",
      ),
      (
        "association.file.register", "{\"extension\":\"md\",\"mimeType\":\"text\",\"handler\":\"dev.example.moui-associations-test\"}",
      ),
      ("association.protocol.unregister", "{}"),
      ("association.file.unregister", "\"\""),
      ("association.remove", "\"md\""),
    ] {
    let response = @linux.dispatch_linux_platform_channel(
      @host.PlatformChannelRequest::new(
        channel="moui.platform",
        operation~,
        payload~,
      ),
    )
    match response {
      Error(message) => assert_true(message != "")
      _ => fail("expected Linux association payload rejection: " + payload)
    }
  }
}

///|
test "Linux association channel rejects handler identity mismatches" {
  let identity = linux_association_test_identity()
  let response = @linux.dispatch_linux_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="association.protocol.register",
      payload="{\"scheme\":\"moui-p2a\",\"handler\":\"com.other.app\"}",
    ),
    identity=Some(identity),
  )
  match response {
    Error(message) => assert_true(message.contains("rejected"))
    _ => fail("expected Linux handler mismatch rejection")
  }
}

///|
test "Linux association registration is unavailable outside a desktop session" {
  let identity = linux_association_test_identity()
  let response = @linux.dispatch_linux_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="association.file.register",
      payload="{\"extension\":\"moui-p2a\",\"mimeType\":\"text/plain\",\"handler\":\"dev.example.moui-associations-test\"}",
    ),
    identity=Some(identity),
  )
  match response {
    Unavailable(message) =>
      assert_true(message.contains("XDG") || message.contains("/proc/self/exe"))
    _ => fail("expected Linux association registration to be unavailable")
  }
}

///|
test "Linux explicit and compatibility unregister are unavailable outside a desktop session" {
  let identity = linux_association_test_identity()
  for
    (operation, payload) in [
      ("association.protocol.unregister", "\"moui-p2a\""),
      ("association.file.unregister", "\"moui-p2a\""),
      ("association.remove", "\"scheme:moui-p2a\""),
      ("association.remove", "\"file:moui-p2a\""),
    ] {
    let response = @linux.dispatch_linux_platform_channel(
      @host.PlatformChannelRequest::new(
        channel="moui.platform",
        operation~,
        payload~,
      ),
      identity=Some(identity),
    )
    match response {
      Unavailable(message) => assert_true(message != "")
      _ =>
        fail(
          "expected Linux association unregistration unavailable: " + operation,
        )
    }
  }
}
