///|
test "Windows autostart identity is required before touching the Run key" {
  let status = @windows.dispatch_windows_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.status",
      payload="{}",
    ),
  )
  match status {
    Unavailable(message) => assert_true(message.contains("AppIdentity"))
    _ => fail("expected Windows autostart status to require identity")
  }
  let set = @windows.dispatch_windows_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.set",
      payload="{\"enabled\":true}",
    ),
  )
  match set {
    Unavailable(message) => assert_true(message.contains("AppIdentity"))
    _ => fail("expected Windows autostart set to require identity")
  }
}

///|
test "Windows autostart set rejects malformed payloads before native access" {
  let identity = @services.AppIdentity::new(
    logical_id="moui.autostart.contract-test",
  )
  for
    payload in [
      "{}", "{\"enabled\":\"true\"}", "{\"enabled\":1}", "{\"enabled\":true,\"extra\":false}",
      "{",
    ] {
    let response = @windows.dispatch_windows_platform_channel(
      @host.PlatformChannelRequest::new(
        channel="moui.platform",
        operation="autostart.set",
        payload~,
      ),
      identity=Some(identity),
    )
    match response {
      Error(message) => assert_true(message != "")
      _ => fail("expected Windows autostart payload rejection: " + payload)
    }
  }
}

///|
test "Windows autostart status queries the current-user Run value" {
  let identity = @services.AppIdentity::new(
    logical_id="moui.autostart.contract-test",
  )
  let response = @windows.dispatch_windows_platform_channel(
    @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation="autostart.status",
      payload="{}",
    ),
    identity=Some(identity),
  )
  match response {
    Ok("enabled") | Ok("disabled") => ()
    Unavailable(message) =>
      assert_true(message.contains("current-user Run key"))
    _ => fail("expected Windows autostart status to query the Run key")
  }
}
