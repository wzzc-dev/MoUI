///|
test "global shortcut validity requires id key and at least one modifier" {
  let valid = @services.GlobalShortcut::new(
    id="toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="space",
      modifiers=@core.KeyModifiers::new(shift=true, meta=true),
    ),
  )
  assert_true(valid.is_valid())
  assert_false(
    @services.GlobalShortcut::new(
      id="",
      shortcut=@core.KeyboardShortcut::new(
        key="space",
        modifiers=@core.KeyModifiers::new(shift=true),
      ),
    ).is_valid(),
  )
  assert_false(
    @services.GlobalShortcut::new(
      id="toggle",
      shortcut=@core.KeyboardShortcut::new(
        key=" ",
        modifiers=@core.KeyModifiers::new(shift=true),
      ),
    ).is_valid(),
  )
  assert_false(
    @services.GlobalShortcut::new(
      id="toggle",
      shortcut=@core.KeyboardShortcut::new(
        key="space",
        modifiers=@core.KeyModifiers::new(),
      ),
    ).is_valid(),
  )
}

///|
test "global shortcut event validity requires a non-empty id" {
  assert_true(@services.GlobalShortcutEvent::new(id="toggle").is_valid())
  assert_false(@services.GlobalShortcutEvent::new(id="").is_valid())
  assert_false(@services.GlobalShortcutEvent::new(id="   ").is_valid())
}

///|
test "global shortcut JSON round-trips id key and modifiers" {
  let shortcut = @services.GlobalShortcut::new(
    id="toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="space",
      modifiers=@core.KeyModifiers::new(
        shift=true,
        control=false,
        alt=true,
        meta=false,
      ),
    ),
  )
  let text = @json.to_json(shortcut).stringify()
  let parsed = @json.parse(text) catch {
    _ => fail("global shortcut JSON did not parse")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => fail("global shortcut JSON is not an object")
  }
  let id = match fields.get("id") {
    Some(String(id)) => id
    _ => fail("global shortcut JSON is missing id")
  }
  let shortcut_fields = match fields.get("shortcut") {
    Some(Object(fields)) => fields
    _ => fail("global shortcut JSON is missing shortcut")
  }
  let key = match shortcut_fields.get("key") {
    Some(String(key)) => key
    _ => fail("global shortcut JSON is missing key")
  }
  let modifier_fields = match shortcut_fields.get("modifiers") {
    Some(Object(fields)) => fields
    _ => fail("global shortcut JSON is missing modifiers")
  }
  let shift = match modifier_fields.get("shift") {
    Some(True) => true
    Some(False) => false
    _ => fail("global shortcut JSON modifier is missing: shift")
  }
  let control = match modifier_fields.get("control") {
    Some(True) => true
    Some(False) => false
    _ => fail("global shortcut JSON modifier is missing: control")
  }
  let alt = match modifier_fields.get("alt") {
    Some(True) => true
    Some(False) => false
    _ => fail("global shortcut JSON modifier is missing: alt")
  }
  let meta = match modifier_fields.get("meta") {
    Some(True) => true
    Some(False) => false
    _ => fail("global shortcut JSON modifier is missing: meta")
  }
  let restored = @services.GlobalShortcut::new(
    id~,
    shortcut=@core.KeyboardShortcut::new(
      key~,
      modifiers=@core.KeyModifiers::new(shift~, control~, alt~, meta~),
    ),
  )
  assert_eq(restored, shortcut)
}

///|
test "global shortcut event source publishes valid events and cleans up" {
  let source = @services.GlobalShortcutEventSource::new()
  let events : Array[@services.GlobalShortcutEvent] = []
  let subscription = source.subscription(map=event => event)
  assert_eq(subscription.descriptors().length(), 1)
  assert_eq(subscription.descriptors()[0].kind(), "global-shortcut-event")
  assert_eq(subscription.descriptors()[0].key(), "app:global-shortcut-events")
  let cleanup = subscription.runtime_sources()[0].start(event => {
    events.push(event)
  })
  assert_eq(source.active_handler_count(), 1)
  let valid = @services.GlobalShortcutEvent::new(id="toggle")
  assert_eq(source.publish(valid), 1)
  assert_eq(source.publish(@services.GlobalShortcutEvent::new(id="")), 0)
  assert_eq(events, [valid])
  match cleanup {
    Some(cancel) => cancel()
    None => fail("global shortcut event subscription did not return cleanup")
  }
  assert_eq(source.active_handler_count(), 0)
}

///|
test "global shortcut event source publishes without handlers" {
  let source = @services.GlobalShortcutEventSource::new()
  assert_eq(source.publish(@services.GlobalShortcutEvent::new(id="toggle")), 0)
}
