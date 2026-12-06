///|
/// Registry-safe stable ids. Windows application ids commonly use the
/// `Company.Product_App!Id` AUMID shape, so `!` remains accepted.
fn windows_association_valid_stable_id(stable_id : String) -> Bool {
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
/// Build the per-extension ProgID used under `HKCU\Software\Classes`.
fn windows_association_prog_id(
  stable_id : String,
  extension : String,
) -> String? {
  if !windows_association_valid_stable_id(stable_id) ||
    extension == "" ||
    extension.length() > 32 ||
    extension.has_prefix(".") {
    return None
  }
  for ch in extension.to_array() {
    if !(ch.is_ascii_alphabetic() ||
      ch.is_ascii_digit() ||
      ch == '_' ||
      ch == '+' ||
      ch == '-') {
      return None
    }
  }
  Some(stable_id + "." + extension)
}

///|
/// Quote the executable and `%1` placeholder for a `shell\open\command`
/// default value. An empty path or embedded quote cannot be represented.
fn windows_association_command(exe_path : String) -> String? {
  if exe_path == "" || exe_path.contains("\"") {
    None
  } else {
    Some("\"" + exe_path + "\" \"%1\"")
  }
}
