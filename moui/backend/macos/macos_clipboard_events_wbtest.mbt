///|
test "macOS clipboard event routing forces explicit unavailable" {
  let injected = @services.ClipboardChangeEventSource::available()
  let routed = macos_clipboard_change_event_source(Some(injected))
  match routed.availability() {
    Unavailable(reason) => {
      assert_true(reason.contains("NSPasteboard exposes changeCount"))
      assert_true(reason.contains("no change notification API"))
    }
    Available =>
      fail("expected macOS clipboard change events to be unavailable")
  }
  assert_eq(injected.availability(), routed.availability())
  let subscription = routed.subscription(map=event => event)
  match subscription.runtime_sources()[0].start(event => ignore(event)) {
    None => ()
    Some(_) => fail("unavailable macOS clipboard source installed a handler")
  }
  assert_eq(routed.active_handler_count(), 0)
  assert_eq(routed.publish(@services.ClipboardChangeEvent::new(kind=Image)), 0)
  let default_source = macos_clipboard_change_event_source(None)
  match default_source.availability() {
    Unavailable(reason) => assert_true(reason.contains("macOS NSPasteboard"))
    Available =>
      fail("expected unwired macOS clipboard change events to be unavailable")
  }
}
