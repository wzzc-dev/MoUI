///|
fn windows_system_info_test_response() -> String {
  "{\"platform\":\"windows\",\"os_name\":\"Windows\",\"os_version\":\"10.0.22631\",\"architecture\":\"x86_64\",\"locale\":\"zh-CN\"}"
}

///|
test "Windows system-info dispatch validates payload before native read" {
  let called = Ref(false)
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="{\"extra\":1}",
  )
  match
    dispatch_windows_system_info_operation(request, () => {
      called.val = true
      Ok(windows_system_info_test_response())
    }) {
    @host.Error(message) => assert_true(message.contains("system-info.read"))
    _ => fail("expected an invalid system-info payload to fail")
  }
  assert_false(called.val)
}

///|
test "Windows system-info dispatch returns only validated native responses" {
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="{}",
  )
  match
    dispatch_windows_system_info_operation(request, () => {
      Ok(windows_system_info_test_response())
    }) {
    @host.Ok(value) => assert_eq(value, windows_system_info_test_response())
    _ => fail("expected a valid Windows system-info response")
  }
  match
    dispatch_windows_system_info_operation(request, () => {
      Ok("{\"platform\":\"windows\"}")
    }) {
    @host.Error(message) => assert_true(message.contains("exactly platform"))
    _ => fail("expected a partial Windows system-info response to fail")
  }
}

///|
test "Windows system-info dispatch preserves native read failures" {
  let request = @host.PlatformChannelRequest::new(
    channel="moui.platform",
    operation="system-info.read",
    payload="",
  )
  match
    dispatch_windows_system_info_operation(request, () => {
      Err("GetUserDefaultLocaleName failed")
    }) {
    @host.Error(message) =>
      assert_eq(message, "GetUserDefaultLocaleName failed")
    _ => fail("expected a native Windows system-info failure")
  }
}
