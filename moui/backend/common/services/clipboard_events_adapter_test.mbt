///|
test "clipboard event adapter exposes injected sources without host requests" {
  let request_count = Ref(0)
  let bridge = @backend_host.HostServiceBridge::new(
    capabilities=@backend_host.HostServiceCapabilities::none(),
    handle=request => {
      ignore(request)
      request_count.val = request_count.val + 1
      Unavailable("unexpected host request")
    },
  )
  let app_source = @app_services.ClipboardChangeEventSource::available()
  let services = @services.app_services(
    bridge~,
    clipboard_events=Some(app_source),
  )
  let app_events : Array[@app_services.ClipboardChangeEvent] = []
  let app_subscription = services
    .platform()
    .clipboard_events()
    .subscription(map=event => event)
  ignore(
    app_subscription.runtime_sources()[0].start(event => app_events.push(event)),
  )
  let app_event = @app_services.ClipboardChangeEvent::new(
    kind=Text,
    text=Some("app"),
    mime_type=Some("text/plain"),
  )
  assert_eq(app_source.publish(app_event), 1)
  assert_eq(app_events, [app_event])

  let env_source = @app_services.ClipboardChangeEventSource::available()
  let environment = @services.app_environment(
    bridge~,
    clipboard_events=Some(env_source),
  )
  let env_events : Array[@app_services.ClipboardChangeEvent] = []
  let env_subscription = environment
    .services()
    .platform()
    .clipboard_events()
    .subscription(map=event => event)
  ignore(
    env_subscription.runtime_sources()[0].start(event => env_events.push(event)),
  )
  let env_event = @app_services.ClipboardChangeEvent::new(
    kind=Image,
    mime_type=Some("image/bmp"),
  )
  assert_eq(env_source.publish(env_event), 1)
  assert_eq(env_events, [env_event])
  assert_eq(request_count.val, 0)
}

///|
test "clipboard event adapter keeps unwired platforms fail closed" {
  let request_count = Ref(0)
  let bridge = @backend_host.HostServiceBridge::new(
    capabilities=@backend_host.HostServiceCapabilities::none(),
    handle=request => {
      ignore(request)
      request_count.val = request_count.val + 1
      Unavailable("unexpected host request")
    },
  )
  let services = @services.app_services(bridge~)
  let source = services.platform().clipboard_events()
  match source.availability() {
    Unavailable(reason) => assert_true(reason.contains("unavailable"))
    Available =>
      fail("expected unwired clipboard event source to be unavailable")
  }
  let subscription = source.subscription(map=event => event)
  match subscription.runtime_sources()[0].start(event => ignore(event)) {
    None => ()
    Some(_) => fail("unwired clipboard source unexpectedly installed a handler")
  }
  assert_eq(source.active_handler_count(), 0)
  assert_eq(request_count.val, 0)

  let environment = @services.app_environment(bridge~)
  let env_source = environment.services().platform().clipboard_events()
  match env_source.availability() {
    Unavailable(reason) => assert_true(reason.contains("unavailable"))
    Available =>
      fail("expected unwired environment clipboard source unavailable")
  }
  assert_eq(request_count.val, 0)
}
