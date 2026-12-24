///|
test "windows clipboard event decoder maps kind and optional metadata flags" {
  assert_eq(windows_clipboard_event_kind(0), Text)
  assert_eq(windows_clipboard_event_kind(1), Image)
  assert_eq(windows_clipboard_event_kind(2), Other)
  assert_eq(windows_clipboard_event_kind(7), Other)

  let text_only = windows_clipboard_event_from_callback(
    0, 1, b"hello", b"ignored",
  )
  assert_eq(text_only.kind, Text)
  assert_eq(text_only.text, Some("hello"))
  assert_eq(text_only.mime_type, None)

  let mime_only = windows_clipboard_event_from_callback(
    1, 2, b"ignored", b"image/bmp",
  )
  assert_eq(mime_only.kind, Image)
  assert_eq(mime_only.text, None)
  assert_eq(mime_only.mime_type, Some("image/bmp"))

  let both = windows_clipboard_event_from_callback(0, 3, b"", b"text/plain")
  assert_eq(both.kind, Text)
  assert_eq(both.text, Some(""))
  assert_eq(both.mime_type, Some("text/plain"))
  assert_true(both.is_valid())

  let none = windows_clipboard_event_from_callback(2, 0, b"ignored", b"ignored")
  assert_eq(none.kind, Other)
  assert_eq(none.text, None)
  assert_eq(none.mime_type, None)

  let lossy = windows_clipboard_event_from_callback(0, 3, b"\xff", b"\xfe")
  assert_true(lossy.text.unwrap().contains("\u{FFFD}"))
  assert_true(lossy.mime_type.unwrap().contains("\u{FFFD}"))
}

///|
test "windows clipboard availability codes fail closed with explicit reasons" {
  assert_eq(windows_clipboard_change_availability(1), Available)
  match windows_clipboard_change_availability(0) {
    Unavailable(reason) =>
      inspect(reason, content="Win32 AddClipboardFormatListener failed")
    Available => fail("expected listener install failure to be unavailable")
  }
  match windows_clipboard_change_availability(-1) {
    Unavailable(reason) =>
      assert_true(reason.contains("Win32 clipboard change notifications"))
    Available => fail("expected host unavailable code to be unavailable")
  }
  match windows_clipboard_change_availability(99) {
    Unavailable(reason) => assert_true(reason.contains("unexpected code 99"))
    Available => fail("expected unexpected installer code to fail closed")
  }
}

///|
test "windows clipboard event routing preserves injected source" {
  let injected = @services.ClipboardChangeEventSource::available()
  let routed = windows_clipboard_change_event_source(Some(injected))
  assert_eq(routed.availability(), Available)
  let events : Array[@services.ClipboardChangeEvent] = []
  let subscription = routed.subscription(map=event => event)
  let cleanup = subscription.runtime_sources()[0].start(event => {
    events.push(event)
  })
  let event = @services.ClipboardChangeEvent::new(
    kind=Text,
    text=Some("copied"),
    mime_type=Some("text/plain"),
  )
  assert_eq(injected.publish(event), 1)
  assert_eq(events, [event])
  match cleanup {
    Some(cancel) => cancel()
    None => fail("available Windows clipboard source did not install cleanup")
  }
  assert_eq(injected.active_handler_count(), 0)

  let default_source = windows_clipboard_change_event_source(None)
  match default_source.availability() {
    Unavailable(reason) =>
      assert_true(reason.contains("unavailable on this host"))
    Available => fail("expected unwired Windows clipboard source unavailable")
  }
}
