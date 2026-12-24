///|
test "linux clipboard event routing forces explicit unavailable" {
  let injected = @services.ClipboardChangeEventSource::available()
  let routed = linux_clipboard_change_event_source(Some(injected))
  match routed.availability() {
    Unavailable(reason) =>
      assert_true(reason.contains("Linux clipboard change notifications"))
    Available =>
      fail("expected Linux clipboard change events to be unavailable")
  }
  assert_eq(injected.availability(), routed.availability())
  let subscription = routed.subscription(map=event => event)
  match subscription.runtime_sources()[0].start(event => ignore(event)) {
    None => ()
    Some(_) => fail("unavailable Linux clipboard source installed a handler")
  }
  assert_eq(routed.active_handler_count(), 0)
  assert_eq(routed.publish(@services.ClipboardChangeEvent::new(kind=Text)), 0)
  let default_source = linux_clipboard_change_event_source(None)
  match default_source.availability() {
    Unavailable(reason) =>
      assert_true(reason.contains("compositor selection-change listener"))
    Available =>
      fail("expected unwired Linux clipboard change events to be unavailable")
  }
}
