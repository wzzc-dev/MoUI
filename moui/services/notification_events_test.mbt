///|
test "notification event DTO rejects incomplete action events" {
  let opened = @services.NotificationEvent::new(
    id="build-finished",
    kind=Opened,
  )
  assert_true(opened.is_valid())
  assert_true(
    @services.NotificationEvent::new(id="build-finished", kind=Dismissed).is_valid(),
  )
  assert_false(
    @services.NotificationEvent::new(id="   ", kind=Opened).is_valid(),
  )
  assert_false(
    @services.NotificationEvent::new(id="build-finished", kind=Action).is_valid(),
  )
  assert_false(
    @services.NotificationEvent::new(
      id="build-finished",
      kind=Action,
      action_id=Some("  "),
    ).is_valid(),
  )
}

///|
test "notification event DTO serializes the neutral event shape" {
  let event = @services.NotificationEvent::new(
    id="build-finished",
    kind=Action,
    action_id=Some("open"),
  )
  let json = (event.to_json() : Json).stringify()
  assert_true(json.contains("\"build-finished\""))
  assert_true(json.contains("\"Action\""))
  assert_true(json.contains("\"open\""))
}

///|
test "notification event source publishes only valid events and unsubscribes" {
  let source = @services.NotificationEventSource::new()
  let events : Array[@services.NotificationEvent] = []
  let subscription = source.subscription(map=event => event)
  assert_eq(subscription.descriptors().length(), 1)
  let cleanup = subscription.runtime_sources()[0].start(event => {
    events.push(event)
  })
  assert_eq(source.active_handler_count(), 1)
  let valid = @services.NotificationEvent::new(id="build-finished", kind=Opened)
  assert_eq(source.publish(valid), 1)
  assert_eq(
    source.publish(@services.NotificationEvent::new(id="", kind=Opened)),
    0,
  )
  assert_eq(
    source.publish(
      @services.NotificationEvent::new(id="build-finished", kind=Action),
    ),
    0,
  )
  assert_eq(events, [valid])
  match cleanup {
    Some(cancel) => cancel()
    None => fail("notification event subscription did not return cleanup")
  }
  assert_eq(source.active_handler_count(), 0)
}

///|
test "fake services publish notification events through the same source" {
  let fake = @services.FakeAppServices::new()
  let events : Array[@services.NotificationEvent] = []
  match fake.services().platform().notification_events() {
    Some(source) => {
      let subscription = source.subscription(map=event => event)
      ignore(
        subscription.runtime_sources()[0].start(event => events.push(event)),
      )
    }
    None => fail("expected fake notification event source")
  }
  let event = @services.NotificationEvent::new(
    id="build-finished",
    kind=Action,
    action_id=Some("open"),
  )
  ignore(fake.publish_notification_event(event))
  assert_eq(events, [event])
  assert_true(fake.calls().contains("notification-event:publish"))
}
