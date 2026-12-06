///|
fn linux_autostart_valid_stable_id(stable_id : String) -> Bool {
  if stable_id == "" ||
    stable_id.has_prefix(".") ||
    stable_id.contains("/") ||
    stable_id.contains("..") {
    return false
  }
  for ch in stable_id.to_array() {
    if !(ch.is_ascii_alphabetic() ||
      ch.is_ascii_digit() ||
      ch == '.' ||
      ch == '_' ||
      ch == '-') {
      return false
    }
  }
  true
}

///|
fn linux_autostart_file_name(stable_id : String) -> String? {
  if !linux_autostart_valid_stable_id(stable_id) {
    return None
  }
  if stable_id.has_suffix(".desktop") {
    Some(stable_id)
  } else {
    Some(stable_id + ".desktop")
  }
}

///|
fn linux_autostart_clean_name(name : String) -> String {
  name.replace(old="\r", new=" ").replace(old="\n", new=" ")
}

///|
/// Escape and quote one `Exec` path per the desktop-entry specification.
/// Quoted arguments escape backslash, double quote, backtick, and dollar;
/// percent signs are literal in desktop files and must be doubled.
fn linux_autostart_quote_exec(path : String) -> String {
  let mut quoted = "\""
  for ch in path.to_array() {
    if ch == '\\' || ch == '"' || ch == '`' || ch == '$' {
      quoted = quoted + "\\" + ch.to_string()
    } else if ch == '%' {
      quoted = quoted + "%%"
    } else {
      quoted = quoted + ch.to_string()
    }
  }
  quoted + "\""
}

///|
fn linux_autostart_entry_text(
  display_name : String,
  executable_path : String,
) -> String {
  "[Desktop Entry]\n" +
  "Type=Application\n" +
  "Name=" +
  linux_autostart_clean_name(display_name) +
  "\n" +
  "Exec=" +
  linux_autostart_quote_exec(executable_path) +
  "\n" +
  "Terminal=false\n" +
  "X-GNOME-Autostart-enabled=true\n"
}

///|
fn linux_autostart_status_from_entry(text : String) -> Result[Int32, String] {
  let mut desktop_entry = false
  let mut hidden = false
  let mut gnome_enabled = true
  for line in text.split("\n") {
    let trimmed = line.trim().to_owned()
    if trimmed == "[Desktop Entry]" {
      desktop_entry = true
    } else if trimmed.has_prefix("Hidden=") {
      let value = trimmed[7:].to_owned().trim().to_owned().to_lower()
      if value == "true" {
        hidden = true
      } else if value != "false" {
        return Err("invalid Hidden boolean")
      }
    } else if trimmed.has_prefix("X-GNOME-Autostart-enabled=") {
      let value = trimmed[26:].to_owned().trim().to_owned().to_lower()
      if value == "false" {
        gnome_enabled = false
      } else if value != "true" {
        return Err("invalid X-GNOME-Autostart-enabled boolean")
      }
    }
  }
  if !desktop_entry {
    return Err("desktop entry is missing [Desktop Entry]")
  }
  if hidden || !gnome_enabled {
    Ok(0)
  } else {
    Ok(1)
  }
}

///|
fn linux_autostart_identity_stable_id(
  identity : @services.AppIdentity?,
) -> String? {
  match identity {
    Some(value) =>
      match value.linux_desktop_id {
        Some(desktop_id) if desktop_id.trim().to_owned() != "" =>
          Some(desktop_id.trim().to_owned())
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
