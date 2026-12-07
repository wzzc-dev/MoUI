///|
test "windows window-state channel fails closed on malformed payloads" {
  let cases = [
    ("window-state.read", ""),
    ("window-state.read", "\"\""),
    ("window-state.read", "42"),
    ("window-state.write", "{}"),
    ("window-state.write", "{\"windowId\":\"main\"}"),
    ("window-state.write", "{\"windowId\":\"\",\"snapshot\":\"\"}"),
    ("window-state.write", "{\"windowId\":\"main\",\"snapshot\":42}"),
    (
      "window-state.write", "{\"windowId\":\"main\",\"snapshot\":\"\",\"extra\":true}",
    ),
    ("window-state.remove", ""),
    ("window-state.remove", "\"   \""),
    ("window-state.remove", "null"),
  ]
  for pair in cases {
    let (operation, payload) = pair
    let request = @host.PlatformChannelRequest::new(
      channel="moui.platform",
      operation~,
      payload~,
    )
    match @windows.dispatch_windows_platform_channel(request) {
      Error(message) => assert_true(message.contains("window-state"))
      _ =>
        fail(
          "expected a Windows window-state payload error for " +
          operation +
          " " +
          payload,
        )
    }
  }
}
