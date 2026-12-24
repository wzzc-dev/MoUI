///|
test "global shortcut adapter sends register payload and maps registered" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) => {
            requests.push(value)
            PlatformChannel(Ok("registered"))
          }
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let shortcut = @app_services.GlobalShortcut::new(
    id="toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="space",
      modifiers=@core.KeyModifiers::new(shift=true, alt=true),
    ),
  )
  let results : Array[
    @app_services.ServiceTaskResult[
      @app_services.GlobalShortcutRegistrationOutcome,
    ],
  ] = []
  ignore(
    services
    .platform()
    .global_shortcuts()
    .register(shortcut)
    .start(result => results.push(result)),
  )
  assert_eq(requests.length(), 1)
  assert_eq(requests[0].operation, "global-shortcut.register")
  assert_true(requests[0].payload.contains("\"toggle\""))
  assert_true(requests[0].payload.contains("\"space\""))
  assert_true(requests[0].payload.contains("\"shift\":true"))
  assert_eq(results, [Success(Registered)])
}

///|
test "global shortcut adapter maps conflict rejected and unavailable results" {
  let response : Ref[@backend_host.PlatformChannelResponse] = Ref(
    Ok("conflict"),
  )
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(_) => PlatformChannel(response.val)
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let shortcut = @app_services.GlobalShortcut::new(
    id="toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="9",
      modifiers=@core.KeyModifiers::new(meta=true),
    ),
  )
  let outcomes : Array[
    @app_services.ServiceTaskResult[
      @app_services.GlobalShortcutRegistrationOutcome,
    ],
  ] = []
  ignore(
    services
    .platform()
    .global_shortcuts()
    .register(shortcut)
    .start(result => outcomes.push(result)),
  )
  assert_eq(outcomes, [Success(Conflict)])
  response.val = Error("global shortcut registration rejected: invalid key")
  ignore(
    services
    .platform()
    .global_shortcuts()
    .register(shortcut)
    .start(result => outcomes.push(result)),
  )
  assert_eq(
    outcomes[1],
    Success(Rejected("global shortcut registration rejected: invalid key")),
  )
  response.val = Unavailable("portal is unavailable")
  ignore(
    services
    .platform()
    .global_shortcuts()
    .register(shortcut)
    .start(result => outcomes.push(result)),
  )
  match outcomes[2] {
    Failure(error) => {
      assert_eq(error.code, "unavailable")
      assert_true(error.message.contains("portal"))
    }
    _ => fail("expected unavailable registration failure")
  }
  response.val = Unavailable(
    "Linux GlobalShortcuts portal activation timeout: org.freedesktop.portal.Desktop did not activate within the bounded D-Bus call timeout",
  )
  ignore(
    services
    .platform()
    .global_shortcuts()
    .register(shortcut)
    .start(result => outcomes.push(result)),
  )
  match outcomes[3] {
    Failure(error) => {
      assert_eq(error.code, "unavailable")
      assert_true(error.message.contains("portal activation timeout"))
    }
    _ => fail("expected activation timeout to remain unavailable")
  }
  response.val = Unavailable(
    "Linux GlobalShortcuts portal org.freedesktop.portal.Desktop name has no owner",
  )
  ignore(
    services
    .platform()
    .global_shortcuts()
    .register(shortcut)
    .start(result => outcomes.push(result)),
  )
  match outcomes[4] {
    Failure(error) => {
      assert_eq(error.code, "unavailable")
      assert_true(error.message.contains("name has no owner"))
    }
    _ => fail("expected no-owner reason to remain unavailable")
  }
}

///|
test "global shortcut adapter serializes unregister as a JSON string id" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) => {
            requests.push(value)
            PlatformChannel(Ok(""))
          }
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let results : Array[@app_services.ServiceTaskResult[Unit]] = []
  ignore(
    services
    .platform()
    .global_shortcuts()
    .unregister("toggle")
    .start(result => results.push(result)),
  )
  assert_eq(requests.length(), 1)
  assert_eq(requests[0].operation, "global-shortcut.unregister")
  assert_eq(requests[0].payload, "\"toggle\"")
  assert_eq(results, [Success(())])
}

///|
test "PlatformServices exposes the injected global shortcut event source" {
  let source = @app_services.GlobalShortcutEventSource::new()
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::unavailable(),
    global_shortcut_events=Some(source),
  )
  let events : Array[@app_services.GlobalShortcutEvent] = []
  match services.platform().global_shortcut_events() {
    Some(active) => {
      let subscription = active.subscription(map=event => event)
      ignore(
        subscription.runtime_sources()[0].start(event => events.push(event)),
      )
    }
    None => fail("expected injected global shortcut event source")
  }
  let event = @app_services.GlobalShortcutEvent::new(id="toggle")
  assert_eq(source.publish(event), 1)
  assert_eq(events, [event])
}
