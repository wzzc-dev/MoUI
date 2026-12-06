///|
test "macOS autostart set fails closed on malformed payloads" {
  for
    payload in [
      "{}", "{\"enabled\":\"true\"}", "{\"enabled\":1}", "{\"enabled\":true,\"extra\":false}",
      "{",
    ] {
    let response = @macos.dispatch_macos_platform_channel(
      @host.PlatformChannelRequest::new(
        channel="moui.platform",
        operation="autostart.set",
        payload~,
      ),
    )
    match response {
      Error(message) => assert_true(message != "")
      _ => fail("expected macOS autostart payload rejection: " + payload)
    }
  }
}

///|
test "macOS autostart status is unavailable outside an app bundle" {
  let response = @macos.dispatch_macos_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.status",
      payload="{}",
    ),
  )
  match response {
    Unavailable(message) =>
      assert_true(message.contains("main-thread") || message.contains(".app"))
    _ => fail("expected macOS autostart to be unavailable in a test binary")
  }
}

///|
test "macOS autostart disable outside a bundle is unavailable" {
  let response = @macos.dispatch_macos_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.set",
      payload="{\"enabled\":false}",
    ),
  )
  match response {
    Unavailable(message) =>
      assert_true(message.contains("main-thread") || message.contains(".app"))
    _ =>
      fail(
        "expected macOS autostart disable to be unavailable in a test binary",
      )
  }
}
