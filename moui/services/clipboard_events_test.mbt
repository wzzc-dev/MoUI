///|
test "clipboard change event validates optional metadata and serializes" {
  let text = @services.ClipboardChangeEvent::new(
    kind=Text,
    text=Some("hello"),
    mime_type=Some("text/plain"),
  )
  assert_true(text.is_valid())
  assert_true(
    @services.ClipboardChangeEvent::new(kind=Text, text=Some("")).is_valid(),
  )
  assert_true(@services.ClipboardChangeEvent::new(kind=Other).is_valid())
  assert_false(
    @services.ClipboardChangeEvent::new(kind=Image, mime_type=Some("   ")).is_valid(),
  )
  let json = (text.to_json() : Json).stringify()
  assert_true(json.contains("\"Text\""))
  assert_true(json.contains("\"hello\""))
  assert_true(json.contains("\"text/plain\""))
}

///|
test "clipboard event source defaults fail closed and normalizes reasons" {
  let source = @services.ClipboardChangeEventSource::new()
  match source.availability() {
    Unavailable(reason) =>
      inspect(
        reason,
        content="clipboard change notifications are unavailable on this host",
      )
    Available =>
      fail("expected default clipboard availability to be unavailable")
  }
  let blank = @services.ClipboardChangeEventSource::unavailable(reason="  ")
  match blank.availability() {
    Unavailable(reason) =>
      inspect(
        reason,
        content="clipboard change notifications are unavailable on this host",
      )
    Available => fail("expected blank reason to normalize to unavailable")
  }
  assert_eq(
    @services.ClipboardChangeEventSource::available().availability(),
    Available,
  )
  source.set_availability(Unavailable(""))
  match source.availability() {
    Unavailable(reason) =>
      inspect(
        reason,
        content="clipboard change notifications are unavailable on this host",
      )
    Available => fail("expected set_availability blank reason to normalize")
  }
}

///|
test "clipboard event source publishes valid events and unsubscribes" {
  let source = @services.ClipboardChangeEventSource::available()
  let events : Array[@services.ClipboardChangeEvent] = []
  let subscription = source.subscription(map=event => event)
  assert_eq(subscription.descriptors().length(), 1)
  assert_eq(subscription.descriptors()[0].kind(), "clipboard-change-event")
  assert_eq(subscription.descriptors()[0].key(), "app:clipboard-change-events")
  let cleanup = subscription.runtime_sources()[0].start(event => {
    events.push(event)
  })
  assert_eq(source.active_handler_count(), 1)
  let valid = @services.ClipboardChangeEvent::new(
    kind=Text,
    text=Some("copied"),
    mime_type=Some("text/plain"),
  )
  assert_eq(source.publish(valid), 1)
  assert_eq(
    source.publish(
      @services.ClipboardChangeEvent::new(kind=Text, mime_type=Some(" ")),
    ),
    0,
  )
  assert_eq(events, [valid])
  match cleanup {
    Some(cancel) => cancel()
    None => fail("clipboard event subscription did not return cleanup")
  }
  assert_eq(source.active_handler_count(), 0)
}

///|
test "unavailable clipboard source installs no handler or cleanup" {
  let source = @services.ClipboardChangeEventSource::new()
  let subscription = source.subscription(map=event => event)
  assert_eq(subscription.descriptors().length(), 1)
  assert_eq(subscription.runtime_sources().length(), 1)
  match subscription.runtime_sources()[0].start(event => ignore(event)) {
    None => ()
    Some(_) =>
      fail("unavailable clipboard source unexpectedly installed a handler")
  }
  assert_eq(source.active_handler_count(), 0)
  assert_eq(source.publish(@services.ClipboardChangeEvent::new(kind=Text)), 0)
}

///|
test "fake services publish clipboard changes without reading clipboard" {
  let fake = @services.FakeAppServices::new()
  let events : Array[@services.ClipboardChangeEvent] = []
  let source = fake.services().platform().clipboard_events()
  assert_eq(source.availability(), Available)
  let subscription = source.subscription(map=event => event)
  ignore(subscription.runtime_sources()[0].start(event => events.push(event)))
  let event = @services.ClipboardChangeEvent::new(
    kind=Text,
    text=Some("history-entry"),
    mime_type=Some("text/plain"),
  )
  ignore(fake.publish_clipboard_change_event(event))
  assert_eq(events, [event])
  assert_eq(fake.calls(), ["clipboard-change-event:publish"])
  assert_false(fake.calls().contains("clipboard:read-text"))
}

///|
test "PlatformServices exposes fail-closed and injected clipboard sources" {
  let default_source = @services.PlatformServices::unavailable().clipboard_events()
  match default_source.availability() {
    Unavailable(reason) =>
      inspect(
        reason,
        content="clipboard change notifications are unavailable on this host",
      )
    Available => fail("expected PlatformServices default to be unavailable")
  }
  let injected = @services.ClipboardChangeEventSource::available()
  let platform = @services.PlatformServices::new(clipboard_events=injected)
  let delivered : Array[@services.ClipboardChangeEvent] = []
  let source = platform.clipboard_events()
  let subscription = source.subscription(map=event => event)
  ignore(
    subscription.runtime_sources()[0].start(event => delivered.push(event)),
  )
  let event = @services.ClipboardChangeEvent::new(
    kind=Image,
    mime_type=Some("image/bmp"),
  )
  assert_eq(injected.publish(event), 1)
  assert_eq(delivered, [event])
}
