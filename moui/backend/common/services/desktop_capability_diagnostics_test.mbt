///|
test "desktop capability diagnostics append explicit statuses to host preflight" {
  let diagnostics = @services.DesktopCapabilityDiagnostics::from_host(
    host=@backend_host.HostCapabilitySummary::test_host(),
  )
  let preflight = diagnostics.preflight_fields()
  assert_true(preflight.contains("host=Test host"))
  assert_true(preflight.contains("desktop_capabilities="))
  assert_true(preflight.contains("tray:unsupported"))
  assert_true(preflight.contains("notifications:unsupported"))
  assert_true(preflight.contains("window_management:unsupported"))
  assert_true(preflight.contains("desktop_app_identity=unwired"))
  assert_true(diagnostics.desktop_capabilities().is_complete())
}

///|
test "app service adapter accepts injected identity and capability matrix" {
  let identity = @app_services.AppIdentity::new(
    logical_id="com.example.adapter",
    macos_bundle_id=Some("com.example.adapter.mac"),
  )
  let matrix = @app_services.DesktopCapabilityMatrix::unavailable(
    reason="Adapter test has no desktop backend.",
  )
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::unavailable(),
    desktop_capabilities=matrix,
    identity=Some(identity),
  )
  match services.platform().identity() {
    Some(value) => {
      assert_eq(value.logical_id, "com.example.adapter")
      assert_eq(
        value.stable_id(@app_services.DesktopHostPlatform::Macos),
        "com.example.adapter.mac",
      )
    }
    None => fail("expected adapter identity to reach PlatformServices")
  }
  assert_true(services.platform().desktop_capabilities().is_complete())
}
