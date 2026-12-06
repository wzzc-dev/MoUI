///|
/// Adjacent diagnostics for the frozen host capability summary. The host DTO
/// stays source-compatible; desktop services add explicit statuses and a
/// stable identity without turning unsupported capabilities into a boolean.
pub struct DesktopCapabilityDiagnostics {
  priv host_value : @backend_host.HostCapabilitySummary
  priv desktop_value : @app_services.DesktopCapabilityMatrix
  priv identity_value : @app_services.AppIdentity?
}

///|
pub fn DesktopCapabilityDiagnostics::new(
  host~ : @backend_host.HostCapabilitySummary,
  desktop~ : @app_services.DesktopCapabilityMatrix,
  identity~ : @app_services.AppIdentity? = None,
) -> DesktopCapabilityDiagnostics {
  { host_value: host, desktop_value: desktop, identity_value: identity, }
}

///|
/// Default composition for a host that has not wired desktop services yet.
pub fn DesktopCapabilityDiagnostics::from_host(
  host~ : @backend_host.HostCapabilitySummary,
  reason~ : String = "No desktop service backend is wired.",
  identity~ : @app_services.AppIdentity? = None,
) -> DesktopCapabilityDiagnostics {
  DesktopCapabilityDiagnostics::new(
    host~,
    desktop=@app_services.DesktopCapabilityMatrix::unavailable(reason~),
    identity~,
  )
}

///|
pub fn DesktopCapabilityDiagnostics::host_summary(
  self : DesktopCapabilityDiagnostics,
) -> @backend_host.HostCapabilitySummary {
  self.host_value
}

///|
pub fn DesktopCapabilityDiagnostics::desktop_capabilities(
  self : DesktopCapabilityDiagnostics,
) -> @app_services.DesktopCapabilityMatrix {
  self.desktop_value
}

///|
pub fn DesktopCapabilityDiagnostics::identity(
  self : DesktopCapabilityDiagnostics,
) -> @app_services.AppIdentity? {
  self.identity_value
}

///|
/// Keep the existing host preflight fields and append the typed desktop
/// matrix. Missing or malformed desktop manifests are rejected by
/// `scripts/desktop-capabilities-check.mjs`, not silently treated as ready.
pub fn DesktopCapabilityDiagnostics::preflight_fields(
  self : DesktopCapabilityDiagnostics,
) -> String {
  let identity = match self.identity_value {
    Some(value) => value.logical_id
    None => "unwired"
  }
  self.host_value.preflight_fields() +
  "; " +
  self.desktop_value.preflight_fields() +
  "; desktop_app_identity=" +
  identity
}
