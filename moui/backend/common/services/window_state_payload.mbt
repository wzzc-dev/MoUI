///|
/// Decode the `window-state.read` payload: one non-empty JSON string window id.
pub fn decode_window_state_read_payload(
  payload : String,
) -> Result[String, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("window-state.read payload is not valid JSON")
  }
  match parsed {
    String(value) if value.trim().to_owned() != "" => Ok(value)
    _ => Err("window-state.read payload must be a non-empty string")
  }
}

///|
/// Decode the `window-state.write` payload. The object must contain exactly
/// `windowId` and `snapshot`, both strings. `windowId` must contain at least
/// one non-whitespace character; `snapshot` may be empty but must be present.
pub fn decode_window_state_write_payload(
  payload : String,
) -> Result[(String, String), String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("window-state.write payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("window-state.write payload must be an object")
  }
  if fields.length() != 2 {
    return Err(
      "window-state.write payload must contain only windowId and snapshot",
    )
  }
  let window_id = match fields.get("windowId") {
    Some(String(value)) if value.trim().to_owned() != "" => value
    Some(String(_)) =>
      return Err("window-state.write windowId must be a non-empty string")
    Some(_) =>
      return Err("window-state.write windowId must be a non-empty string")
    None => return Err("window-state.write payload is missing windowId")
  }
  let snapshot = match fields.get("snapshot") {
    Some(String(value)) => value
    Some(_) => return Err("window-state.write snapshot must be a string")
    None => return Err("window-state.write payload is missing snapshot")
  }
  Ok((window_id, snapshot))
}

///|
/// Decode the `window-state.remove` payload: one non-empty JSON string window id.
pub fn decode_window_state_remove_payload(
  payload : String,
) -> Result[String, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("window-state.remove payload is not valid JSON")
  }
  match parsed {
    String(value) if value.trim().to_owned() != "" => Ok(value)
    _ => Err("window-state.remove payload must be a non-empty string")
  }
}

///|
fn window_state_hex_digit(value : Int32) -> Char {
  if value < 10 {
    (48 + value).unsafe_to_char()
  } else {
    (87 + value).unsafe_to_char()
  }
}

///|
fn window_state_hex_encode(value : String) -> String {
  let builder = StringBuilder()
  for byte in @utf8.encode(value[:], bom=false) {
    let digit = byte.to_int()
    builder.write_char(window_state_hex_digit(digit / 16))
    builder.write_char(window_state_hex_digit(digit % 16))
  }
  builder.to_string()
}

///|
/// Encode a collision-free, platform-safe storage key. Both identity parts are
/// hex encoded so dots, slashes, backslashes, and other storage-special
/// characters cannot merge or alter the namespace. The 120-byte ceiling keeps
/// Linux's doubled hex filename plus its `.tmp.<pid>` atomic-write suffix below
/// the common 255-byte filename limit; longer inputs fail closed instead of
/// being truncated.
pub fn window_state_storage_key(
  stable_id : String,
  window_id : String,
) -> Result[String, String] {
  if stable_id.trim().to_owned() == "" {
    return Err("window-state stable id must be non-empty")
  }
  if window_id.trim().to_owned() == "" {
    return Err("window-state window id must be non-empty")
  }
  let key = "moui.window-state.v1." +
    window_state_hex_encode(stable_id) +
    "." +
    window_state_hex_encode(window_id)
  if key.length() > 120 {
    return Err("window-state storage key exceeds 120 ASCII characters")
  }
  Ok(key)
}

///|
/// Resolve the app namespace for window-state keys. Packaged hosts use their
/// platform identity; identity-less hosts use the stable `moui` fallback.
pub fn window_state_identity_stable_id(
  identity : @app_services.AppIdentity?,
  platform : @app_services.DesktopHostPlatform,
) -> String {
  match identity {
    Some(value) => value.stable_id(platform)
    None => "moui"
  }
}

///|
/// Dispatch one window-state operation through an injected platform settings
/// store. Read returns `None` for a missing key and distinguishes an existing
/// empty snapshot. Responses use JSON values: `null` or a JSON string.
pub fn dispatch_window_state_operation(
  operation : String,
  payload : String,
  stable_id : String,
  read : (String) -> Result[String?, String],
  write : (String, String) -> Result[Unit, String],
  remove : (String) -> Result[Unit, String],
) -> @backend_host.PlatformChannelResponse {
  match operation {
    "window-state.read" => {
      let window_id = match decode_window_state_read_payload(payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      let key = match window_state_storage_key(stable_id, window_id) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      match read(key) {
        Ok(None) => Ok("null")
        Ok(Some(snapshot)) => Ok(@json.to_json(snapshot).stringify())
        Err(message) => Error(message)
      }
    }
    "window-state.write" => {
      let (window_id, snapshot) = match
        decode_window_state_write_payload(payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      let key = match window_state_storage_key(stable_id, window_id) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      match write(key, snapshot) {
        Ok(_) => Ok("")
        Err(message) => Error(message)
      }
    }
    "window-state.remove" => {
      let window_id = match decode_window_state_remove_payload(payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      let key = match window_state_storage_key(stable_id, window_id) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      match remove(key) {
        Ok(_) => Ok("")
        Err(message) => Error(message)
      }
    }
    _ => Unavailable("window-state operation is not implemented: " + operation)
  }
}
