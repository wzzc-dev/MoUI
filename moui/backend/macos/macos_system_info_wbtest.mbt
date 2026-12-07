///|
fn macos_system_info_test_response() -> String {
  "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}"
}

///|
test "macOS system-info dispatch validates payload before native read" {
  let called = Ref(false)
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="{\"extra\":1}",
  )
  match
    dispatch_macos_system_info_operation(request, () => {
      called.val = true
      Ok(macos_system_info_test_response())
    }) {
    @host.Error(message) => assert_true(message.contains("system-info.read"))
    _ => fail("expected an invalid system-info payload to fail")
  }
  assert_false(called.val)
}

///|
test "macOS system-info dispatch returns only validated native responses" {
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="{}",
  )
  match
    dispatch_macos_system_info_operation(request, () => {
      Ok(macos_system_info_test_response())
    }) {
    @host.Ok(value) => assert_eq(value, macos_system_info_test_response())
    _ => fail("expected a valid macOS system-info response")
  }
  match
    dispatch_macos_system_info_operation(request, () => {
      Ok("{\"platform\":\"macos\"}")
    }) {
    @host.Error(message) => assert_true(message.contains("exactly platform"))
    _ => fail("expected a partial macOS system-info response to fail")
  }
}

///|
test "macOS system-info dispatch preserves native read failures" {
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="",
  )
  match
    dispatch_macos_system_info_operation(request, () => {
      Err("NSProcessInfo unavailable")
    }) {
    @host.Error(message) => assert_eq(message, "NSProcessInfo unavailable")
    _ => fail("expected a native macOS system-info failure")
  }
}
