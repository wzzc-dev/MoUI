///|
fn linux_system_info_test_response() -> String {
  "{\"platform\":\"linux\",\"os_name\":\"Linux\",\"os_version\":\"6.8.0-45-generic\",\"architecture\":\"aarch64\",\"locale\":\"C.UTF-8\"}"
}

///|
test "Linux system-info dispatch validates payload before native read" {
  let called = Ref(false)
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="{\"extra\":1}",
  )
  match
    dispatch_linux_system_info_operation(request, () => {
      called.val = true
      Ok(linux_system_info_test_response())
    }) {
    @host.Error(message) => assert_true(message.contains("system-info.read"))
    _ => fail("expected an invalid system-info payload to fail")
  }
  assert_false(called.val)
}

///|
test "Linux system-info dispatch returns only validated native responses" {
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="{}",
  )
  match
    dispatch_linux_system_info_operation(request, () => {
      Ok(linux_system_info_test_response())
    }) {
    @host.Ok(value) => assert_eq(value, linux_system_info_test_response())
    _ => fail("expected a valid Linux system-info response")
  }
  match
    dispatch_linux_system_info_operation(request, () => {
      Ok("{\"platform\":\"linux\"}")
    }) {
    @host.Error(message) => assert_true(message.contains("exactly platform"))
    _ => fail("expected a partial Linux system-info response to fail")
  }
}

///|
test "Linux system-info dispatch preserves native read failures" {
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="",
  )
  match
    dispatch_linux_system_info_operation(request, () => Err("uname failed")) {
    @host.Error(message) => assert_eq(message, "uname failed")
    _ => fail("expected a native Linux system-info failure")
  }
}
