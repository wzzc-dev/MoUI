///|
test "FakeAppServices records deterministic file clipboard and settings work" {
  let fake = @services.FakeAppServices::new()
  fake.set_text_file("/doc.md", "hello")
  let values : Array[String] = []
  let clipboard_succeeded = Ref(false)
  let settings_succeeded = Ref(false)
  ignore(
    fake
    .services()
    .files()
    .read_text("/doc.md")
    .start(result => {
      match result {
        Success(text) => values.push(text)
        _ => ()
      }
    }),
  )
  ignore(
    fake
    .services()
    .clipboard()
    .write_text("copied")
    .start(result => {
      match result {
        Success(_) => clipboard_succeeded.val = true
        _ => ()
      }
    }),
  )
  ignore(
    fake
    .services()
    .settings()
    .write("theme", "dark")
    .start(result => {
      match result {
        Success(_) => settings_succeeded.val = true
        _ => ()
      }
    }),
  )
  assert_eq(values, ["hello"])
  assert_true(clipboard_succeeded.val)
  assert_true(settings_succeeded.val)
  assert_eq(fake.clipboard_text(), "copied")
  assert_eq(fake.calls(), [
    "file:read-text:/doc.md", "clipboard:write-text", "settings:write:theme",
  ])
}

///|
test "FakeAppServices provides deterministic system appearance" {
  let fake = @services.FakeAppServices::new()
  fake.set_system_color_scheme(Dark)
  let result : Ref[@services.ServiceTaskResult[@core.ColorScheme]?] = Ref(None)
  ignore(
    fake
    .services()
    .appearance()
    .system_color_scheme()
    .start(value => result.val = Some(value)),
  )
  assert_eq(result.val, Some(Success(Dark)))
  assert_eq(fake.calls(), ["appearance:system-color-scheme"])
}

///|
test "FakeAppServices covers platform services and lifecycle" {
  let fake = @services.FakeAppServices::new()
  fake.set_permission_status(Notifications, Granted)
  let notification = @services.NotificationRequest::new(
    id="build-finished",
    title="Build",
    body="Complete",
  )
  let tray = @services.TrayItem::new(
    id="moui",
    label="MoUI",
    tooltip="MoUI status",
    actions=[@services.TrayAction::new(id="open", label="Open")],
    icon=Some("/tmp/moui.png"),
  )
  let permission : Ref[@services.ServiceTaskResult[@services.PermissionStatus]?] = Ref(
    None,
  )
  let lifecycle_events : Array[@services.AppLifecycleEvent] = []
  let tray_events : Array[@services.TrayEvent] = []
  match fake.services().platform().lifecycle() {
    Some(source) => {
      let subscription = source.subscription(map=event => event)
      ignore(
        subscription.runtime_sources()[0].start(event => {
          lifecycle_events.push(event)
        }),
      )
    }
    None => fail("expected fake lifecycle source")
  }
  match fake.services().platform().tray_events() {
    Some(source) => {
      let subscription = source.subscription(map=event => event)
      ignore(
        subscription.runtime_sources()[0].start(event => tray_events.push(event)),
      )
    }
    None => fail("expected fake tray event source")
  }
  ignore(
    fake
    .services()
    .platform()
    .notifications()
    .notify(notification)
    .start(_ => ()),
  )
  ignore(fake.services().platform().tray().set(tray).start(_ => ()))
  ignore(
    fake
    .services()
    .platform()
    .permissions()
    .request(Notifications)
    .start(result => permission.val = Some(result)),
  )
  ignore(
    fake
    .services()
    .platform()
    .window_state()
    .write("main", "{\"x\":10}")
    .start(_ => ()),
  )
  ignore(fake.publish_lifecycle(Background))
  let tray_event = @services.TrayEvent::new(
    id="moui",
    kind=Action,
    action_id=Some("open"),
  )
  ignore(fake.publish_tray_event(tray_event))
  assert_eq(permission.val, Some(Success(Granted)))
  assert_eq(lifecycle_events, [Background])
  assert_eq(tray_events, [tray_event])
  assert_true(fake.notification("build-finished") is Some(_))
  match fake.tray_item("moui") {
    Some(item) => {
      assert_eq(item.actions.length(), 1)
      assert_eq(item.actions[0].id, "open")
      assert_eq(item.icon, Some("/tmp/moui.png"))
    }
    None => fail("expected fake tray item")
  }
  assert_eq(fake.calls(), [
    "notification:send:build-finished", "tray:set:moui", "permission:request", "window-state:write:main",
    "lifecycle:publish", "tray-event:publish",
  ])
}

///|
test "FakeAppServices dispatches quit intent through host drain" {
  let fake = @services.FakeAppServices::new()
  let quit = fake.services().platform().quit_intent()
  assert_true(quit.handler_installed())
  match quit.request() {
    Queued => ()
    Unavailable(_) => fail("fake quit intent must queue")
  }
  assert_eq(fake.calls(), [])
  assert_true(quit.drain())
  assert_false(quit.drain())
  assert_eq(fake.calls(), ["quit:drain"])
}

///|
test "FakeAppServices autostart toggles idempotently and records calls" {
  let fake = @services.FakeAppServices::new()
  let autostart = fake.services().platform().autostart()
  let results : Array[@services.ServiceTaskResult[@services.AutostartStatus]] = []
  ignore(autostart.set(true).start(result => results.push(result)))
  ignore(autostart.set(true).start(result => results.push(result)))
  ignore(autostart.status().start(result => results.push(result)))
  ignore(autostart.set(false).start(result => results.push(result)))
  ignore(autostart.set(false).start(result => results.push(result)))
  ignore(autostart.status().start(result => results.push(result)))
  assert_eq(results, [
    Success(Enabled),
    Success(Enabled),
    Success(Enabled),
    Success(Disabled),
    Success(Disabled),
    Success(Disabled),
  ])
  assert_false(fake.autostart_enabled())
  assert_eq(fake.calls(), [
    "autostart:set:true", "autostart:set:true", "autostart:status", "autostart:set:false",
    "autostart:set:false", "autostart:status",
  ])
}

///|
test "FakeAppServices registers replaces conflicts and unregisters global shortcuts" {
  let fake = @services.FakeAppServices::new()
  let outcomes : Array[@services.GlobalShortcutRegistrationOutcome] = []
  let shortcuts = fake.services().platform().global_shortcuts()
  let toggle = @services.GlobalShortcut::new(
    id="toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="9",
      modifiers=@core.KeyModifiers::new(shift=true, meta=true),
    ),
  )
  ignore(
    shortcuts
    .register(toggle)
    .start(result => {
      match result {
        Success(outcome) => outcomes.push(outcome)
        Failure(_) | Cancelled => ()
      }
    }),
  )
  assert_eq(outcomes, [Registered])
  assert_eq(fake.global_shortcut("toggle"), Some(toggle))

  let updated = @services.GlobalShortcut::new(
    id="toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="8",
      modifiers=@core.KeyModifiers::new(shift=true, meta=true),
    ),
  )
  ignore(
    shortcuts
    .register(updated)
    .start(result => {
      match result {
        Success(outcome) => outcomes.push(outcome)
        Failure(_) | Cancelled => ()
      }
    }),
  )
  assert_eq(outcomes, [Registered, Registered])
  assert_eq(fake.global_shortcut("toggle"), Some(updated))

  let other = @services.GlobalShortcut::new(
    id="other",
    shortcut=@core.KeyboardShortcut::new(
      key="8",
      modifiers=@core.KeyModifiers::new(shift=true, meta=true),
    ),
  )
  ignore(
    shortcuts
    .register(other)
    .start(result => {
      match result {
        Success(outcome) => outcomes.push(outcome)
        Failure(_) | Cancelled => ()
      }
    }),
  )
  assert_eq(outcomes, [Registered, Registered, Conflict])
  assert_eq(fake.global_shortcut("other"), None)
  assert_eq(fake.global_shortcut("toggle"), Some(updated))

  let replacement = @services.GlobalShortcut::new(
    id="other",
    shortcut=@core.KeyboardShortcut::new(
      key="7",
      modifiers=@core.KeyModifiers::new(shift=true, meta=true),
    ),
  )
  ignore(
    shortcuts
    .register(replacement)
    .start(result => {
      match result {
        Success(outcome) => outcomes.push(outcome)
        Failure(_) | Cancelled => ()
      }
    }),
  )
  let conflicting_update = @services.GlobalShortcut::new(
    id="toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="7",
      modifiers=@core.KeyModifiers::new(shift=true, meta=true),
    ),
  )
  ignore(
    shortcuts
    .register(conflicting_update)
    .start(result => {
      match result {
        Success(outcome) => outcomes.push(outcome)
        Failure(_) | Cancelled => ()
      }
    }),
  )
  assert_eq(outcomes[4], Conflict)
  assert_eq(fake.global_shortcut("toggle"), None)
  assert_eq(fake.global_shortcut("other"), Some(replacement))

  let unregistered = Ref(false)
  ignore(
    shortcuts
    .unregister("missing")
    .start(result => {
      match result {
        Success(_) => unregistered.val = true
        Failure(_) | Cancelled => ()
      }
    }),
  )
  assert_true(unregistered.val)
  ignore(shortcuts.unregister("other").start(_ => ()))
  assert_eq(fake.global_shortcut("other"), None)
}

///|
test "FakeAppServices publishes global shortcut events through the platform source" {
  let fake = @services.FakeAppServices::new()
  let events : Array[@services.GlobalShortcutEvent] = []
  match fake.services().platform().global_shortcut_events() {
    Some(source) => {
      let subscription = source.subscription(map=event => event)
      ignore(
        subscription.runtime_sources()[0].start(event => events.push(event)),
      )
    }
    None => fail("expected fake global shortcut event source")
  }
  let event = @services.GlobalShortcutEvent::new(id="toggle")
  assert_eq(fake.publish_global_shortcut_event(event), 1)
  assert_eq(events, [event])
  assert_true(fake.calls().contains("global-shortcut-event:publish"))
}

///|
test "FakeAppServices records file and protocol associations" {
  let fake = @services.FakeAppServices::new()
  let protocol = @services.ProtocolRegistration::new(
    scheme="moui-p2a",
    handler="dev.example.demo",
  )
  let file = @services.FileAssociation::new(
    extension="md",
    mime_type="text/markdown",
    handler="dev.example.demo",
  )
  let results : Array[@services.ServiceTaskResult[Unit]] = []
  ignore(
    fake
    .services()
    .platform()
    .associations()
    .register_protocol(protocol)
    .start(result => results.push(result)),
  )
  ignore(
    fake
    .services()
    .platform()
    .associations()
    .register_file(file)
    .start(result => results.push(result)),
  )
  assert_eq(results, [Success(()), Success(())])
  assert_eq(fake.protocol_association("moui-p2a"), Some(protocol))
  assert_eq(fake.file_association("md"), Some(file))
  assert_eq(fake.calls(), [
    "association:protocol:moui-p2a", "association:file:md",
  ])
}

///|
test "FakeAppServices supports explicit and compatibility unregistration" {
  let fake = @services.FakeAppServices::new()
  let associations = fake.services().platform().associations()
  let protocol = @services.ProtocolRegistration::new(
    scheme="moui-p2a",
    handler="dev.example.demo",
  )
  let file = @services.FileAssociation::new(
    extension="md",
    mime_type="text/markdown",
    handler="dev.example.demo",
  )
  ignore(associations.register_protocol(protocol).start(_ => ()))
  ignore(associations.register_file(file).start(_ => ()))
  let explicit : Array[@services.ServiceTaskResult[Unit]] = []
  ignore(
    associations
    .unregister_protocol("moui-p2a")
    .start(result => explicit.push(result)),
  )
  ignore(
    associations.unregister_file("md").start(result => explicit.push(result)),
  )
  assert_eq(explicit, [Success(()), Success(())])
  assert_true(fake.protocol_association("moui-p2a") is None)
  assert_true(fake.file_association("md") is None)
  ignore(associations.register_protocol(protocol).start(_ => ()))
  ignore(associations.register_file(file).start(_ => ()))
  let compatible : Array[@services.ServiceTaskResult[Unit]] = []
  ignore(
    associations
    .unregister("scheme:moui-p2a")
    .start(result => compatible.push(result)),
  )
  ignore(
    associations.unregister("file:md").start(result => compatible.push(result)),
  )
  assert_eq(compatible, [Success(()), Success(())])
  assert_true(fake.protocol_association("moui-p2a") is None)
  assert_true(fake.file_association("md") is None)
  let no_prefix : Array[@services.ServiceTaskResult[Unit]] = []
  ignore(associations.unregister("md").start(result => no_prefix.push(result)))
  match no_prefix {
    [Failure(error)] => {
      assert_eq(error.code, "association-request-rejected")
      assert_true(error.message.contains("prefix"))
    }
    _ => fail("expected unprefixed fake unregister to fail")
  }
  let idempotent : Array[@services.ServiceTaskResult[Unit]] = []
  ignore(
    associations
    .unregister_protocol("moui-p2a")
    .start(result => idempotent.push(result)),
  )
  ignore(
    associations.unregister_file("md").start(result => idempotent.push(result)),
  )
  assert_eq(idempotent, [Success(()), Success(())])
  assert_eq(fake.calls(), [
    "association:protocol:moui-p2a", "association:file:md", "association:protocol:unregister:moui-p2a",
    "association:file:unregister:md", "association:protocol:moui-p2a", "association:file:md",
    "association:remove:scheme:moui-p2a", "association:remove:file:md", "association:protocol:unregister:moui-p2a",
    "association:file:unregister:md",
  ])
}
