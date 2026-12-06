///|
fn linux_association_valid_stable_id(stable_id : String) -> Bool {
  if stable_id == "" ||
    stable_id.has_prefix(".") ||
    stable_id.contains("..") ||
    stable_id.contains("/") ||
    stable_id.contains("\\") {
    return false
  }
  for ch in stable_id.to_array() {
    if !(ch.is_ascii_alphabetic() ||
      ch.is_ascii_digit() ||
      ch == '.' ||
      ch == '_' ||
      ch == '-' ||
      ch == '!') {
      return false
    }
  }
  true
}

///|
fn linux_association_desktop_id(stable_id : String) -> String? {
  if !linux_association_valid_stable_id(stable_id) {
    None
  } else if stable_id.has_suffix(".desktop") {
    Some(stable_id)
  } else {
    Some(stable_id + ".desktop")
  }
}

///|
fn linux_association_quote_exec(path : String) -> String {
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
fn linux_association_mime_add(
  values : Array[String],
  mime_type : String,
) -> Array[String] {
  if values.contains(mime_type) {
    values.copy()
  } else {
    let updated = values.copy()
    updated.push(mime_type)
    updated
  }
}

///|
fn linux_association_mime_remove(
  values : Array[String],
  mime_type : String,
) -> Array[String] {
  values.filter(value => value != mime_type)
}

///|
fn linux_association_desktop_entry_text(
  display_name : String,
  executable_path : String,
  mime_types : Array[String],
) -> String {
  let clean_name = display_name
    .replace(old="\r", new=" ")
    .replace(old="\n", new=" ")
  let mime_line = if mime_types.is_empty() {
    ""
  } else {
    "MimeType=" + mime_types.join(";") + ";\n"
  }
  "[Desktop Entry]\n" +
  "Type=Application\n" +
  "Name=" +
  clean_name +
  "\n" +
  "Exec=" +
  linux_association_quote_exec(executable_path) +
  " %U\n" +
  "Terminal=false\n" +
  mime_line
}
