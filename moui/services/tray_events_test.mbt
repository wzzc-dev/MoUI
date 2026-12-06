///|
test "tray DTOs reject empty ids labels icons and duplicate actions" {
  assert_true(@services.TrayAction::new(id="open", label="Open").is_valid())
  assert_false(@services.TrayAction::new(id=" ", label="Open").is_valid())
  assert_false(@services.TrayAction::new(id="open", label=" ").is_valid())

  let item = @services.TrayItem::new(
    id="tray",
    label="MoUI",
    tooltip="MoUI",
    actions=[
      @services.TrayAction::new(id="open", label="Open"),
      @services.TrayAction::new(id="quit", label="Quit"),
    ],
    icon=Some("/tmp/moui.png"),
  )
  assert_true(item.is_valid())
  assert_false(@services.TrayItem::new(id="", label="MoUI").is_valid())
  assert_false(@services.TrayItem::new(id="tray", label=" ").is_valid())
  assert_false(
    @services.TrayItem::new(id="tray", label="MoUI", icon=Some(" ")).is_valid(),
  )
  assert_false(
    @services.TrayItem::new(id="tray", label="MoUI", actions=[
      @services.TrayAction::new(id="open", label="Open"),
      @services.TrayAction::new(id="open", label="Open again"),
    ]).is_valid(),
  )
  assert_false(
    @services.TrayItem::new(id="tray", label="MoUI", actions=[
      @services.TrayAction::new(id=" ", label="Open"),
    ]).is_valid(),
  )
}

///|
test "tray event DTO requires an action id only for action events" {
  let activated = @services.TrayEvent::new(id="tray", kind=Activated)
  assert_true(activated.is_valid())
  assert_true(
    @services.TrayEvent::new(id="tray", kind=SecondaryActivated).is_valid(),
  )
  assert_true(@services.TrayEvent::new(id="tray", kind=MenuOpened).is_valid())
  assert_false(@services.TrayEvent::new(id="", kind=Activated).is_valid())
  assert_false(
    @services.TrayEvent::new(id="tray", kind=Activated, action_id=Some("open")).is_valid(),
  )
  assert_false(@services.TrayEvent::new(id="tray", kind=Action).is_valid())
  assert_false(
    @services.TrayEvent::new(id="tray", kind=Action, action_id=Some(" ")).is_valid(),
  )
  assert_true(
    @services.TrayEvent::new(id="tray", kind=Action, action_id=Some("open")).is_valid(),
  )
}

///|
test "tray event JSON round-trips the neutral event shape" {
  let event = @services.TrayEvent::new(
    id="tray",
    kind=Action,
    action_id=Some("open"),
  )
  let text = (event.to_json() : Json).stringify()
  assert_true(text.contains("\"tray\""))
  assert_true(text.contains("\"Action\""))
  assert_true(text.contains("\"open\""))
  let parsed = @json.parse(text) catch {
    _ => fail("tray event JSON did not parse")
  }
  match parsed {
    Object(fields) => {
      match fields.get("id") {
        Some(String(id)) => assert_eq(id, "tray")
        _ => fail("tray event JSON is missing id")
      }
      match fields.get("kind") {
        Some(String(kind)) => assert_eq(kind, "Action")
        _ => fail("tray event JSON is missing kind")
      }
      match fields.get("action_id") {
        Some(String(action_id)) => assert_eq(action_id, "open")
        _ => fail("tray event JSON is missing action_id")
      }
    }
    _ => fail("tray event JSON is not an object")
  }
}

///|
test "tray event source publishes only valid events and unsubscribes" {
  let source = @services.TrayEventSource::new()
  let events : Array[@services.TrayEvent] = []
  let subscription = source.subscription(map=event => event)
  assert_eq(subscription.descriptors().length(), 1)
  assert_eq(subscription.descriptors()[0].kind(), "tray-event")
  let cleanup = subscription.runtime_sources()[0].start(event => {
    events.push(event)
  })
  assert_eq(source.active_handler_count(), 1)
  let valid = @services.TrayEvent::new(id="tray", kind=Activated)
  assert_eq(source.publish(valid), 1)
  assert_eq(source.publish(@services.TrayEvent::new(id="", kind=Activated)), 0)
  assert_eq(source.publish(@services.TrayEvent::new(id="tray", kind=Action)), 0)
  assert_eq(events, [valid])
  match cleanup {
    Some(cancel) => cancel()
    None => fail("tray event subscription did not return cleanup")
  }
  assert_eq(source.active_handler_count(), 0)
}

///|
test "tray event source publishes without handlers" {
  let source = @services.TrayEventSource::new()
  assert_eq(
    source.publish(@services.TrayEvent::new(id="tray", kind=MenuOpened)),
    0,
  )
}
