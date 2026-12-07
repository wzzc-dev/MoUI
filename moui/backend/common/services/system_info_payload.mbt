///|
/// Decode the `system-info.read` request payload. It is a query with no
/// arguments: either an empty payload or an empty JSON object is accepted so
/// callers and native transports can use one stable shape.
pub fn decode_system_info_read_payload(
  payload : String,
) -> Result[Unit, String] {
  if payload.trim().to_owned() == "" {
    return Ok(())
  }
  let parsed = @json.parse(payload) catch {
    _ => return Err("system-info.read payload is not valid JSON")
  }
  match parsed {
    Object(fields) if fields.is_empty() => Ok(())
    Object(_) =>
      Err("system-info.read payload must be an object with no fields")
    _ => Err("system-info.read payload must be empty or an empty object")
  }
}

///|
fn system_info_required_string(
  fields : Map[String, @json.Json],
  key : String,
) -> Result[String, String] {
  match fields.get(key) {
    Some(String(value)) if value.trim().to_owned() != "" => Ok(value)
    Some(String(_)) =>
      Err("system-info native response " + key + " must be non-empty")
    Some(_) => Err("system-info native response " + key + " must be a string")
    None => Err("system-info native response is missing " + key)
  }
}

///|
/// Decode one native `system-info.read` response. The object must contain
/// exactly the five expected string fields; extra, missing, non-string, or
/// empty critical fields fail closed so the app never receives a partial DTO.
pub fn decode_system_info_response(
  response : String,
) -> Result[@app_services.SystemInfo, String] {
  let parsed = @json.parse(response) catch {
    _ => return Err("system-info native response is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("system-info native response must be an object")
  }
  if fields.length() != 5 {
    return Err(
      "system-info native response must contain exactly platform, os_name, os_version, architecture, and locale",
    )
  }
  let platform = match fields.get("platform") {
    Some(String("macos")) => @app_services.DesktopHostPlatform::Macos
    Some(String("windows")) => @app_services.DesktopHostPlatform::Windows
    Some(String("linux")) => @app_services.DesktopHostPlatform::Linux
    Some(String(_)) =>
      return Err("system-info native response platform is unknown")
    Some(_) =>
      return Err("system-info native response platform must be a string")
    None => return Err("system-info native response is missing platform")
  }
  let os_name = match system_info_required_string(fields, "os_name") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let os_version = match system_info_required_string(fields, "os_version") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let architecture = match system_info_required_string(fields, "architecture") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let locale = match system_info_required_string(fields, "locale") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let info = @app_services.SystemInfo::new(
    platform~,
    os_name~,
    os_version~,
    architecture~,
    locale~,
  )
  if !info.is_valid() {
    return Err(
      "system-info native response has an invalid platform/os_name pair",
    )
  }
  Ok(info)
}

///|
/// Convert native response bytes to text without lossy replacement. An empty
/// byte string means the native query failed.
pub fn decode_system_info_native_bytes(bytes : Bytes) -> Result[String, String] {
  if bytes.length() == 0 {
    return Err("system-info native query returned no response")
  }
  let text = @utf8.decode(bytes[:], ignore_bom=false) catch {
    _ => return Err("system-info native response is not valid UTF-8")
  }
  Ok(text)
}

///|
/// Dispatch the single stable system-info operation. Native readers are
/// injected so each platform channel and focused test share the same payload
/// and response validation.
pub fn dispatch_system_info_operation(
  operation : String,
  payload : String,
  read : () -> Result[String, String],
) -> @backend_host.PlatformChannelResponse {
  if operation != "system-info.read" {
    return Unavailable("system-info operation is not implemented: " + operation)
  }
  match decode_system_info_read_payload(payload) {
    Ok(_) => ()
    Err(message) => return Error(message)
  }
  let response = match read() {
    Ok(value) => value
    Err(message) => return Error(message)
  }
  match decode_system_info_response(response) {
    Ok(_) => Ok(response)
    Err(message) => Error(message)
  }
}
