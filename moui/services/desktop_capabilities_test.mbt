///|
fn[T] assert_unavailable_task(
  task : @services.ServiceTask[T],
  capability : String,
) -> Unit raise {
  let result : Ref[@services.ServiceTaskResult[T]?] = Ref(None)
  ignore(task.start(value => result.val = Some(value)))
  match result.val {
    Some(Failure(error)) => {
      assert_eq(error.code, "unavailable")
      assert_eq(error.message, capability + " is unavailable")
    }
    _ => fail("expected unavailable task for " + capability)
  }
}

///|
test "unavailable platform services expose explicit desktop statuses" {
  let services = @services.PlatformServices::unavailable()
  let matrix = services.desktop_capabilities()
  assert_true(matrix.is_complete())
  assert_true(matrix.missing_kinds().is_empty())
  assert_eq(matrix.entries().length(), 17)
  for entry in matrix.entries() {
    assert_true(entry.is_explicit())
    match entry.status {
      Unsupported | Degraded =>
        match entry.reason {
          Some(reason) => assert_true(reason.trim().to_owned() != "")
          None =>
            fail(
              "expected a reason for " + entry.kind.key() + " without a backend",
            )
        }
      _ =>
        fail(
          "expected unsupported/degraded for " +
          entry.kind.key() +
          " without a backend",
        )
    }
  }
  assert_true(matrix.get(WindowManagement) is Some(_))
  assert_true(matrix.get(Clipboard) is Some(_))
  assert_true(matrix.get(FileDialog) is Some(_))
  assert_true(matrix.get(SystemMenu) is Some(_))
  assert_true(matrix.get(SystemVolume) is Some(_))
  assert_true(matrix.get(DisplayInfo) is Some(_))
  assert_true(matrix.get(PowerManagement) is Some(_))
  assert_true(
    services.window_controls().capabilities() ==
    @services.WindowControlCapabilities::none(),
  )
  assert_true(services.identity() is None)
}

///|
test "unavailable desktop service wrappers fail with typed errors" {
  let services = @services.PlatformServices::unavailable()
  assert_unavailable_task(
    services
    .notifications()
    .notify(
      @services.NotificationRequest::new(id="n1", title="Build", body="Done"),
    ),
    "notifications",
  )
  assert_unavailable_task(
    services.notifications().cancel("n1"),
    "notifications",
  )
  assert_unavailable_task(
    services.tray().set(@services.TrayItem::new(id="tray", label="MoUI")),
    "system tray",
  )
  assert_unavailable_task(services.tray().remove("tray"), "system tray")
  assert_unavailable_task(
    services.permissions().request(Notifications),
    "permission prompts",
  )
  assert_unavailable_task(
    services
    .sharing()
    .share(@services.ShareRequest::new(title="MoUI", text="Hello")),
    "share sheet",
  )
  assert_unavailable_task(
    services
    .printing()
    .print(@services.PrintRequest::new(title="MoUI", text="Hello")),
    "printing",
  )
  assert_unavailable_task(
    services
    .associations()
    .register_protocol(
      @services.ProtocolRegistration::new(scheme="moui", handler="MoUI"),
    ),
    "protocol associations",
  )
  assert_unavailable_task(
    services
    .associations()
    .register_file(
      @services.FileAssociation::new(
        extension="moui",
        mime_type="application/x-moui",
        handler="MoUI",
      ),
    ),
    "file associations",
  )
  assert_unavailable_task(
    services.associations().unregister_file("moui"),
    "file associations",
  )
  assert_unavailable_task(
    services.associations().unregister_protocol("moui"),
    "protocol associations",
  )
  assert_unavailable_task(
    services.window_state().read("main"),
    "window state persistence",
  )
  assert_unavailable_task(
    services.window_state().write("main", "{}"),
    "window state persistence",
  )
  assert_unavailable_task(
    services.window_state().remove("main"),
    "window state persistence",
  )
  assert_unavailable_task(services.system_info().read(), "system information")
  assert_unavailable_task(services.system_volume().get(), "system volume")
  assert_unavailable_task(
    services.system_volume().set_level(50),
    "system volume",
  )
  assert_unavailable_task(
    services.system_volume().set_muted(true),
    "system volume",
  )
  assert_unavailable_task(services.display_info().list(), "display information")
  assert_unavailable_task(services.power().status(), "power management")
  assert_unavailable_task(
    services.power().set_sleep_inhibited(true),
    "power management",
  )
}

///|
test "AppIdentity uses platform ids and falls back to the logical id" {
  let identity = @services.AppIdentity::new(
    logical_id="com.example.app",
    macos_bundle_id=Some("com.example.app.mac"),
    windows_aumid=Some("Example.App_123"),
  )
  assert_eq(
    identity.stable_id(@services.DesktopHostPlatform::Macos),
    "com.example.app.mac",
  )
  assert_eq(
    identity.stable_id(@services.DesktopHostPlatform::Windows),
    "Example.App_123",
  )
  assert_eq(
    identity.stable_id(@services.DesktopHostPlatform::Linux),
    "com.example.app",
  )
  assert_true(identity.has_platform_id(@services.DesktopHostPlatform::Macos))
  assert_false(identity.has_platform_id(@services.DesktopHostPlatform::Linux))
  assert_true(
    identity.platform_id(@services.DesktopHostPlatform::Linux) is None,
  )
  let empty_windows = @services.AppIdentity::new(
    logical_id="com.example.app",
    windows_aumid=Some(""),
  )
  assert_eq(
    empty_windows.stable_id(@services.DesktopHostPlatform::Windows),
    "com.example.app",
  )
}

///|
test "desktop capabilities can be injected without changing the default" {
  let matrix = @services.DesktopCapabilityMatrix::new(entries=[
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Tray,
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Notifications,
      reason="Permission prompt is asynchronous.",
    ),
  ])
  let identity = @services.AppIdentity::new(logical_id="com.example.app")
  let services = @services.PlatformServices::new(
    desktop_capabilities=matrix,
    identity=Some(identity),
  )
  assert_true(services.identity() is Some(_))
  match services.identity() {
    Some(value) => assert_eq(value.logical_id, "com.example.app")
    None => fail("expected injected identity")
  }
  assert_true(services.desktop_capabilities().get(Tray) is Some(_))
  assert_false(services.desktop_capabilities().is_complete())
}
