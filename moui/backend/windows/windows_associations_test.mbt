///|
fn windows_association_test_identity() -> @services.AppIdentity {
  @services.AppIdentity::new(
    logical_id="dev.example.moui-associations-test",
    windows_aumid=Some("MoUI.AssociationTest_App!Id"),
  )
}

///|
test "Windows association channel rejects malformed payloads" {
  for
    (operation, payload) in [
      ("association.protocol.register", "{}"),
      (
        "association.protocol.register", "{\"scheme\":\"Demo\",\"handler\":\"MoUI.AssociationTest_App!Id\"}",
      ),
      (
        "association.file.register", "{\"extension\":\".md\",\"mimeType\":\"text/markdown\",\"handler\":\"MoUI.AssociationTest_App!Id\"}",
      ),
      (
        "association.file.register", "{\"extension\":\"md\",\"mimeType\":\"text\",\"handler\":\"MoUI.AssociationTest_App!Id\"}",
      ),
      ("association.protocol.unregister", "{}"),
      ("association.file.unregister", "\"\""),
      ("association.remove", "\"md\""),
    ] {
    let response = @windows.dispatch_windows_platform_channel(
      @host.PlatformChannelRequest::new(
        channel="moui.platform",
        operation~,
        payload~,
      ),
    )
    match response {
      Error(message) => assert_true(message != "")
      _ => fail("expected Windows association payload rejection: " + payload)
    }
  }
}

///|
test "Windows association channel rejects handler identity mismatches" {
  let identity = windows_association_test_identity()
  let response = @windows.dispatch_windows_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="association.protocol.register",
      payload="{\"scheme\":\"moui-p2a\",\"handler\":\"com.other.app\"}",
    ),
    identity=Some(identity),
  )
  match response {
    Error(message) => assert_true(message.contains("rejected"))
    _ => fail("expected Windows handler mismatch rejection")
  }
}

///|
#cfg(not(platform="windows"))
test "Windows association registration is unavailable outside Windows" {
  let identity = windows_association_test_identity()
  let response = @windows.dispatch_windows_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="association.file.register",
      payload="{\"extension\":\"moui-p2a\",\"mimeType\":\"text/plain\",\"handler\":\"MoUI.AssociationTest_App!Id\"}",
    ),
    identity=Some(identity),
  )
  match response {
    Unavailable(message) =>
      assert_true(message.contains("HKCU") || message.contains("executable"))
    _ => fail("expected Windows association registration to be unavailable")
  }
}

///|
#cfg(not(platform="windows"))
test "Windows explicit and compatibility unregister are unavailable outside Windows" {
  let identity = windows_association_test_identity()
  for
    (operation, payload) in [
      ("association.protocol.unregister", "\"moui-p2a\""),
      ("association.file.unregister", "\"moui-p2a\""),
      ("association.remove", "\"scheme:moui-p2a\""),
      ("association.remove", "\"file:moui-p2a\""),
    ] {
    let response = @windows.dispatch_windows_platform_channel(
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
          "expected Windows association unregistration unavailable: " +
          operation,
        )
    }
  }
}
