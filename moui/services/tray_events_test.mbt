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

///|
test "tray quit selector preserves raw action ids for other actions" {
  let quit = @services.TrayEvent::new(
    id="tray",
    kind=Action,
    action_id=Some("quit"),
  )
  assert_true(quit.is_quit_action())
  assert_eq(quit.action_id, Some("quit"))
  assert_false(
    @services.TrayEvent::new(id="tray", kind=Action, action_id=Some("open")).is_quit_action(),
  )
  assert_false(
    @services.TrayEvent::new(id="tray", kind=Action, action_id=Some("Quit")).is_quit_action(),
  )
  assert_false(
    @services.TrayEvent::new(id="tray", kind=Activated).is_quit_action(),
  )
  assert_false(
    @services.TrayEvent::new(id="tray", kind=SecondaryActivated).is_quit_action(),
  )
  assert_false(
    @services.TrayEvent::new(id="tray", kind=MenuOpened).is_quit_action(),
  )
  assert_false(
    @services.TrayEvent::new(id="tray", kind=Action, action_id=Some(" ")).is_quit_action(),
  )
}

///|
test "tray quit action queues quit intent only through app request and drain" {
  let tray_events = @services.TrayEventSource::new()
  let quit_intent = @services.QuitIntentSource::new()
  let exits = Ref(0)
  assert_true(quit_intent.install_host_handler(() => exits.val = exits.val + 1))
  let services = @services.PlatformServices::new(
    tray_events=Some(tray_events),
    quit_intent~,
  )
  let outcomes : Array[@services.QuitIntentOutcome] = []
  let subscription : @core.Subscription[@services.TrayEvent] = match
    services.tray_events() {
    Some(source) => source.subscription(map=event => event)
    None => fail("expected tray event source")
  }
  ignore(
    subscription.runtime_sources()[0].start(event => {
      if event.is_quit_action() {
        outcomes.push(services.quit_intent().request())
      }
    }),
  )
  assert_eq(
    tray_events.publish(
      @services.TrayEvent::new(id="tray", kind=Action, action_id=Some("open")),
    ),
    1,
  )
  assert_true(outcomes.is_empty())
  assert_eq(
    tray_events.publish(
      @services.TrayEvent::new(id="tray", kind=Action, action_id=Some("quit")),
    ),
    1,
  )
  assert_eq(outcomes.length(), 1)
  match outcomes[0] {
    Queued => ()
    Unavailable(_) => fail("tray quit must queue with an installed handler")
  }
  assert_eq(exits.val, 0)
  assert_true(services.quit_intent().drain())
  assert_eq(exits.val, 1)
  assert_false(services.quit_intent().drain())
}

///|
test "tray quit action fails closed without a handler" {
  let tray_events = @services.TrayEventSource::new()
  let quit_intent = @services.QuitIntentSource::new()
  let services = @services.PlatformServices::new(
    tray_events=Some(tray_events),
    quit_intent~,
  )
  let outcome : Ref[@services.QuitIntentOutcome?] = Ref(None)
  let subscription : @core.Subscription[@services.TrayEvent] = match
    services.tray_events() {
    Some(source) => source.subscription(map=event => event)
    None => fail("expected tray event source")
  }
  ignore(
    subscription.runtime_sources()[0].start(event => {
      if event.is_quit_action() {
        outcome.val = Some(services.quit_intent().request())
      }
    }),
  )
  assert_eq(
    tray_events.publish(
      @services.TrayEvent::new(id="tray", kind=Action, action_id=Some("quit")),
    ),
    1,
  )
  match outcome.val {
    Some(Queued) => fail("tray quit must not queue before handler installation")
    Some(Unavailable(reason)) =>
      assert_eq(reason, "quit handler is not installed")
    None => fail("expected a quit intent outcome")
  }
  assert_false(services.quit_intent().drain())
}

///|
test "tray quit action distinguishes an unhosted quit intent" {
  let tray_events = @services.TrayEventSource::new()
  let quit_intent = @services.QuitIntentSource::unavailable()
  let services = @services.PlatformServices::new(
    tray_events=Some(tray_events),
    quit_intent~,
  )
  let outcome : Ref[@services.QuitIntentOutcome?] = Ref(None)
  let subscription : @core.Subscription[@services.TrayEvent] = match
    services.tray_events() {
    Some(source) => source.subscription(map=event => event)
    None => fail("expected tray event source")
  }
  ignore(
    subscription.runtime_sources()[0].start(event => {
      if event.is_quit_action() {
        outcome.val = Some(services.quit_intent().request())
      }
    }),
  )
  assert_eq(
    tray_events.publish(
      @services.TrayEvent::new(id="tray", kind=Action, action_id=Some("quit")),
    ),
    1,
  )
  match outcome.val {
    Some(Queued) => fail("unhosted tray quit must not queue")
    Some(Unavailable(reason)) =>
      assert_eq(reason, "quit intent is unavailable on this host")
    None => fail("expected a quit intent outcome")
  }
  assert_false(services.quit_intent().drain())
}
