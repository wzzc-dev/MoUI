///|
/// Desktop service capabilities that are useful to a packaged application.
/// These are intentionally separate from the existing boolean
/// `HostCapabilitySummary` fields: a desktop service can be planned, degraded,
/// or unsupported without being silently flattened into "available = false".
#derive(Eq, Debug, ToJson)
pub(all) enum DesktopCapabilityKind {
  Tray
  Notifications
  GlobalShortcuts
  Autostart
  FileAssociations
  ProtocolHandler
  Share
  Print
  WindowState
  SystemInfo
  WindowManagement
  Clipboard
  FileDialog
  SystemMenu
  SystemVolume
  DisplayInfo
  PowerManagement
}

///|
pub extend DesktopCapabilityKind with Debug::{to_repr}

///|
pub extend DesktopCapabilityKind with Eq::{not_equal, equal}

///|
pub extend DesktopCapabilityKind with ToJson::{to_json}

///|
pub fn DesktopCapabilityKind::all() -> Array[DesktopCapabilityKind] {
  [
    Tray,
    Notifications,
    GlobalShortcuts,
    Autostart,
    FileAssociations,
    ProtocolHandler,
    Share,
    Print,
    WindowState,
    SystemInfo,
    WindowManagement,
    Clipboard,
    FileDialog,
    SystemMenu,
    SystemVolume,
    DisplayInfo,
    PowerManagement,
  ]
}

///|
pub fn DesktopCapabilityKind::key(self : DesktopCapabilityKind) -> String {
  match self {
    Tray => "tray"
    Notifications => "notifications"
    GlobalShortcuts => "global_shortcuts"
    Autostart => "autostart"
    FileAssociations => "file_associations"
    ProtocolHandler => "protocol_handler"
    Share => "share"
    Print => "print"
    WindowState => "window_state"
    SystemInfo => "system_info"
    WindowManagement => "window_management"
    Clipboard => "clipboard"
    FileDialog => "file_dialog"
    SystemMenu => "system_menu"
    SystemVolume => "system_volume"
    DisplayInfo => "display_info"
    PowerManagement => "power_management"
  }
}

///|
/// Explicit readiness state for one desktop service. `reason` is optional for
/// `Available` and is expected to be non-empty for every other state so apps
/// and diagnostics can explain why a service is absent.
#derive(Eq, Debug, ToJson)
pub(all) enum DesktopCapabilityStatus {
  Available
  Degraded
  Unsupported
  Planned
}

///|
pub extend DesktopCapabilityStatus with Debug::{to_repr}

///|
pub extend DesktopCapabilityStatus with Eq::{not_equal, equal}

///|
pub extend DesktopCapabilityStatus with ToJson::{to_json}

///|
pub fn DesktopCapabilityStatus::key(self : DesktopCapabilityStatus) -> String {
  match self {
    Available => "available"
    Degraded => "degraded"
    Unsupported => "unsupported"
    Planned => "planned"
  }
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct DesktopCapability {
  kind : DesktopCapabilityKind
  status : DesktopCapabilityStatus
  reason : String?
}

///|
pub extend DesktopCapability with Debug::{to_repr}

///|
pub extend DesktopCapability with Eq::{not_equal, equal}

///|
pub extend DesktopCapability with ToJson::{to_json}

///|
pub fn DesktopCapability::available(
  kind : DesktopCapabilityKind,
  reason~ : String? = None,
) -> DesktopCapability {
  { kind, status: Available, reason, }
}

///|
pub fn DesktopCapability::degraded(
  kind : DesktopCapabilityKind,
  reason~ : String,
) -> DesktopCapability {
  { kind, status: Degraded, reason: Some(reason), }
}

///|
pub fn DesktopCapability::unsupported(
  kind : DesktopCapabilityKind,
  reason~ : String,
) -> DesktopCapability {
  { kind, status: Unsupported, reason: Some(reason), }
}

///|
pub fn DesktopCapability::planned(
  kind : DesktopCapabilityKind,
  reason~ : String,
) -> DesktopCapability {
  { kind, status: Planned, reason: Some(reason), }
}

///|
pub fn DesktopCapability::is_explicit(self : DesktopCapability) -> Bool {
  match self.status {
    Available => true
    Degraded | Unsupported | Planned =>
      match self.reason {
        Some(value) => value.trim().to_owned() != ""
        None => false
      }
  }
}

///|
/// Ordered capability snapshot. The matrix is deliberately a value with
/// explicit statuses rather than a boolean bag so unsupported desktop services
/// remain distinguishable from planned or degraded ones.
#derive(Eq, Debug, ToJson)
pub struct DesktopCapabilityMatrix {
  priv entries : Array[DesktopCapability]
}

///|
pub extend DesktopCapabilityMatrix with Debug::{to_repr}

///|
pub extend DesktopCapabilityMatrix with Eq::{not_equal, equal}

///|
pub extend DesktopCapabilityMatrix with ToJson::{to_json}

///|
pub fn DesktopCapabilityMatrix::new(
  entries~ : Array[DesktopCapability],
) -> DesktopCapabilityMatrix {
  { entries, }
}

///|
/// The honest default when no desktop service backend is wired. Every
/// capability gets an explicit unsupported result and a reason instead of a
/// generic `false`.
pub fn DesktopCapabilityMatrix::unavailable(
  reason~ : String = "No desktop service backend is wired.",
) -> DesktopCapabilityMatrix {
  let entries : Array[DesktopCapability] = []
  for kind in DesktopCapabilityKind::all() {
    entries.push(DesktopCapability::unsupported(kind, reason~))
  }
  { entries, }
}

///|
pub fn DesktopCapabilityMatrix::entries(
  self : DesktopCapabilityMatrix,
) -> Array[DesktopCapability] {
  self.entries.copy()
}

///|
pub fn DesktopCapabilityMatrix::get(
  self : DesktopCapabilityMatrix,
  kind : DesktopCapabilityKind,
) -> DesktopCapability? {
  for entry in self.entries {
    if entry.kind == kind {
      return Some(entry)
    }
  }
  None
}

///|
pub fn DesktopCapabilityMatrix::missing_kinds(
  self : DesktopCapabilityMatrix,
) -> Array[DesktopCapabilityKind] {
  let missing : Array[DesktopCapabilityKind] = []
  for kind in DesktopCapabilityKind::all() {
    let mut found = false
    for entry in self.entries {
      if entry.kind == kind {
        found = true
      }
    }
    if !found {
      missing.push(kind)
    }
  }
  missing
}

///|
pub fn DesktopCapabilityMatrix::is_complete(
  self : DesktopCapabilityMatrix,
) -> Bool {
  self.entries.length() == DesktopCapabilityKind::all().length() &&
  self.missing_kinds().is_empty()
}

///|
pub fn DesktopCapabilityMatrix::preflight_fields(
  self : DesktopCapabilityMatrix,
) -> String {
  let fields : Array[String] = []
  for entry in self.entries {
    let reason = match entry.reason {
      Some(value) if value.trim().to_owned() != "" => "(" + value + ")"
      _ => ""
    }
    fields.push(entry.kind.key() + ":" + entry.status.key() + reason)
  }
  "desktop_capabilities=" + fields.join(",")
}

///|
/// Platform-neutral stable application identity. The logical id is always
/// present; each host-specific identifier is carried only when the packaging
/// layer can provide it.
#derive(Eq, Debug, ToJson)
pub(all) struct AppIdentity {
  logical_id : String
  macos_bundle_id : String?
  windows_aumid : String?
  linux_desktop_id : String?
}

///|
pub extend AppIdentity with Debug::{to_repr}

///|
pub extend AppIdentity with Eq::{not_equal, equal}

///|
pub extend AppIdentity with ToJson::{to_json}

///|
pub fn AppIdentity::new(
  logical_id~ : String,
  macos_bundle_id~ : String? = None,
  windows_aumid~ : String? = None,
  linux_desktop_id~ : String? = None,
) -> AppIdentity {
  { logical_id, macos_bundle_id, windows_aumid, linux_desktop_id, }
}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum DesktopHostPlatform {
  Macos
  Windows
  Linux
}

///|
pub extend DesktopHostPlatform with Debug::{to_repr}

///|
pub extend DesktopHostPlatform with Eq::{not_equal, equal}

///|
pub extend DesktopHostPlatform with ToJson::{to_json}

///|
pub fn DesktopHostPlatform::key(self : DesktopHostPlatform) -> String {
  match self {
    Macos => "macos"
    Windows => "windows"
    Linux => "linux"
  }
}

///|
pub fn AppIdentity::platform_id(
  self : AppIdentity,
  platform : DesktopHostPlatform,
) -> String? {
  match platform {
    Macos => self.macos_bundle_id
    Windows => self.windows_aumid
    Linux => self.linux_desktop_id
  }
}

///|
pub fn AppIdentity::has_platform_id(
  self : AppIdentity,
  platform : DesktopHostPlatform,
) -> Bool {
  match self.platform_id(platform) {
    Some(value) => value.trim().to_owned() != ""
    None => false
  }
}

///|
/// Stable id to use for platform services. A packaged host should supply its
/// bundle/AUMID/desktop-file id; otherwise the logical app id is a valid
/// fallback for diagnostics and best-effort services.
pub fn AppIdentity::stable_id(
  self : AppIdentity,
  platform : DesktopHostPlatform,
) -> String {
  match self.platform_id(platform) {
    Some(value) if value.trim().to_owned() != "" => value
    _ => self.logical_id
  }
}
