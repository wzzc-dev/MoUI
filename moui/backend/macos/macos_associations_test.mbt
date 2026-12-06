///|
fn macos_association_test_identity() -> @services.AppIdentity {
  @services.AppIdentity::new(
    logical_id="dev.example.moui-associations-test",
    macos_bundle_id=Some("dev.example.moui-associations-test"),
  )
}

///|
test "macOS association channel rejects malformed payloads" {
  for
    (operation, payload) in [
      ("association.protocol.register", "{}"),
      (
        "association.protocol.register", "{\"scheme\":\"Demo\",\"handler\":\"dev.example.demo\"}",
      ),
      (
        "association.file.register", "{\"extension\":\".md\",\"mimeType\":\"text/markdown\",\"handler\":\"dev.example.demo\"}",
      ),
      (
        "association.file.register", "{\"extension\":\"md\",\"mimeType\":\"text\",\"handler\":\"dev.example.demo\"}",
      ),
      ("association.protocol.unregister", "{}"),
      ("association.file.unregister", "\"\""),
      ("association.remove", "\"md\""),
    ] {
    let response = @macos.dispatch_macos_platform_channel(
      @host.PlatformChannelRequest::new(
        channel="moui.platform",
        operation~,
        payload~,
      ),
    )
    match response {
      Error(message) => assert_true(message != "")
      _ => fail("expected macOS association payload rejection: " + payload)
    }
  }
}

///|
test "macOS association channel rejects handler identity mismatches" {
  let identity = macos_association_test_identity()
  let response = @macos.dispatch_macos_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="association.protocol.register",
      payload="{\"scheme\":\"moui-p2a\",\"handler\":\"com.other.app\"}",
    ),
    identity=Some(identity),
  )
  match response {
    Error(message) => assert_true(message.contains("rejected"))
    _ => fail("expected macOS handler mismatch rejection")
  }
}

///|
test "macOS association registration is unavailable outside a declared app bundle" {
  let identity = macos_association_test_identity()
  let response = @macos.dispatch_macos_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="association.file.register",
      payload="{\"extension\":\"moui-p2a\",\"mimeType\":\"text/plain\",\"handler\":\"dev.example.moui-associations-test\"}",
    ),
    identity=Some(identity),
  )
  match response {
    Unavailable(message) =>
      assert_true(message.contains("Info.plist") || message.contains(".app"))
    _ => fail("expected macOS association registration to be unavailable")
  }
}

///|
test "macOS explicit and compatibility unregister are unavailable outside a bundle" {
  let identity = macos_association_test_identity()
  for
    (operation, payload) in [
      ("association.protocol.unregister", "\"moui-p2a\""),
      ("association.file.unregister", "\"moui-p2a\""),
      ("association.remove", "\"scheme:moui-p2a\""),
      ("association.remove", "\"file:moui-p2a\""),
    ] {
    let response = @macos.dispatch_macos_platform_channel(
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
          "expected macOS association unregistration unavailable: " + operation,
        )
    }
  }
}
