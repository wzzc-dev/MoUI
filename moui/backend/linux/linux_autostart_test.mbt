///|
test "Linux autostart identity is required and stable ids are validated" {
  let status = @linux.dispatch_linux_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.status",
      payload="{}",
    ),
  )
  match status {
    Unavailable(message) => assert_true(message.contains("AppIdentity"))
    _ => fail("expected Linux autostart status to require identity")
  }
  let invalid = @linux.dispatch_linux_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.status",
      payload="{}",
    ),
    identity=Some(@services.AppIdentity::new(logical_id="../unsafe.desktop")),
  )
  match invalid {
    Error(message) =>
      assert_true(message.contains("autostart request rejected"))
    _ => fail("expected Linux autostart to reject an unsafe stable id")
  }
}

///|
test "Linux autostart set rejects malformed payloads before native access" {
  let identity = @services.AppIdentity::new(
    logical_id="moui.autostart.contract-test",
  )
  for
    payload in [
      "{}", "{\"enabled\":\"true\"}", "{\"enabled\":1}", "{\"enabled\":true,\"extra\":false}",
      "{",
    ] {
    let response = @linux.dispatch_linux_platform_channel(
      @host.PlatformChannelRequest::new(
        channel="moui.platform",
        operation="autostart.set",
        payload~,
      ),
      identity=Some(identity),
    )
    match response {
      Error(message) => assert_true(message != "")
      _ => fail("expected Linux autostart payload rejection: " + payload)
    }
  }
}

///|
test "Linux autostart status reports an absent desktop entry as disabled" {
  let identity = @services.AppIdentity::new(
    logical_id="moui.autostart.contract-test",
  )
  let response = @linux.dispatch_linux_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.status",
      payload="{}",
    ),
    identity=Some(identity),
  )
  match response {
    Ok("disabled") => ()
    Unavailable(message) => assert_true(message.contains("/proc/self/exe"))
    _ => fail("expected Linux autostart status to report disabled")
  }
}
