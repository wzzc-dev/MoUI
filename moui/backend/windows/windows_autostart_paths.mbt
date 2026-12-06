///|
/// Resolve the current-user Run value name. The AUMID is preferred when the
/// composition root supplied one; otherwise the logical id is the stable
/// fallback. Blank identities are rejected instead of writing a generic value.
fn windows_autostart_value_name(identity : @services.AppIdentity?) -> String? {
  match identity {
    Some(value) =>
      match value.windows_aumid {
        Some(aumid) if aumid.trim().to_owned() != "" =>
          Some(aumid.trim().to_owned())
        _ =>
          if value.logical_id.trim().to_owned() != "" {
            Some(value.logical_id.trim().to_owned())
          } else {
            None
          }
      }
    None => None
  }
}

///|
fn windows_autostart_normalize_executable_path(path : String) -> String {
  if path.has_prefix("\\\\?\\UNC\\") {
    "\\\\" + path[8:].to_owned()
  } else if path.has_prefix("\\\\?\\") {
    path[4:].to_owned()
  } else {
    path
  }
}

///|
/// Quote an executable path for a Run value. Registry data is stored as
/// `"<exe>"`; an empty path or embedded quote cannot be represented safely.
fn windows_autostart_quote_executable_path(path : String) -> String? {
  let normalized = windows_autostart_normalize_executable_path(path)
  if normalized == "" || normalized.contains("\"") {
    None
  } else {
    Some("\"" + normalized + "\"")
  }
}
