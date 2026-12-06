///|
/// Decode the `autostart.set` platform-channel payload. The object must
/// contain exactly one `enabled` boolean; missing, mistyped, or extra fields
/// fail closed before the native backend is touched.
pub fn decode_autostart_set_payload(payload : String) -> Result[Bool, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("autostart.set payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("autostart.set payload must be an object")
  }
  if fields.length() != 1 {
    return Err("autostart.set payload must contain only enabled")
  }
  match fields.get("enabled") {
    Some(True) => Ok(true)
    Some(False) => Ok(false)
    Some(_) => Err("autostart.set payload enabled must be a boolean")
    None => Err("autostart.set payload is missing enabled")
  }
}
