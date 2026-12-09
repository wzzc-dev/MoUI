///|
fn system_volume_json_object(
  payload : String,
) -> Result[Map[String, @json.Json], String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("system volume payload is not valid JSON")
  }
  match parsed {
    Object(fields) => Ok(fields)
    _ => Err("system volume payload must be an object")
  }
}

///|
/// The get operation is a query with no arguments: an empty payload or an
/// empty JSON object is accepted.
pub fn decode_system_volume_get_payload(
  payload : String,
) -> Result[Unit, String] {
  if payload.trim().to_owned() == "" {
    return Ok(())
  }
  match system_volume_json_object(payload) {
    Ok(fields) if fields.is_empty() => Ok(())
    Ok(_) => Err("system-volume.get payload must be an object with no fields")
    Err(message) => Err(message)
  }
}

///|
fn system_volume_level(
  fields : Map[String, @json.Json],
) -> Result[Int32, String] {
  match fields.get("level_percent") {
    Some(Number(value, repr=_)) => {
      let level = value.to_int()
      if level.to_double() != value || level < 0 || level > 100 {
        Err("system-volume level_percent must be an integer from 0 to 100")
      } else {
        Ok(level)
      }
    }
    Some(_) =>
      Err("system-volume level_percent must be an integer from 0 to 100")
    None => Err("system-volume payload is missing level_percent")
  }
}

///|
pub fn decode_system_volume_set_level_payload(
  payload : String,
) -> Result[Int32, String] {
  let fields = match system_volume_json_object(payload) {
    Ok(fields) => fields
    Err(message) => return Err(message)
  }
  if fields.length() != 1 {
    return Err(
      "system-volume.set-level payload must contain exactly level_percent",
    )
  }
  system_volume_level(fields)
}

///|
pub fn decode_system_volume_set_muted_payload(
  payload : String,
) -> Result[Bool, String] {
  let fields = match system_volume_json_object(payload) {
    Ok(fields) => fields
    Err(message) => return Err(message)
  }
  if fields.length() != 1 {
    return Err("system-volume.set-muted payload must contain exactly muted")
  }
  match fields.get("muted") {
    Some(True) => Ok(true)
    Some(False) => Ok(false)
    Some(_) => Err("system-volume muted must be a boolean")
    None => Err("system-volume payload is missing muted")
  }
}

///|
/// Decode one native system-volume response. The object must contain exactly
/// `level_percent` and `muted`; extra, missing, or non-typed fields fail
/// closed so the app never receives a partial state.
pub fn decode_system_volume_response(
  response : String,
) -> Result[@app_services.SystemVolumeState, String] {
  let fields = match system_volume_json_object(response) {
    Ok(fields) => fields
    Err(message) => return Err(message)
  }
  if fields.length() != 2 {
    return Err(
      "system-volume native response must contain exactly level_percent and muted",
    )
  }
  let level_percent = match system_volume_level(fields) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let muted = match fields.get("muted") {
    Some(True) => true
    Some(False) => false
    Some(_) =>
      return Err("system-volume native response muted must be a boolean")
    None => return Err("system-volume native response is missing muted")
  }
  let state = @app_services.SystemVolumeState::new(level_percent~, muted~)
  if !state.is_valid() {
    return Err("system-volume native response has an invalid level_percent")
  }
  Ok(state)
}

///|
/// Dispatch the stable system-volume operations. Native readers are injected
/// so every platform channel and focused test shares payload validation.
pub fn dispatch_system_volume_operation(
  operation : String,
  payload : String,
  get : () -> Result[String, String],
  set_level : (Int32) -> Result[String, String],
  set_muted : (Bool) -> Result[String, String],
) -> @backend_host.PlatformChannelResponse {
  let response = match operation {
    "system-volume.get" =>
      match decode_system_volume_get_payload(payload) {
        Ok(_) => get()
        Err(message) => return Error(message)
      }
    "system-volume.set-level" =>
      match decode_system_volume_set_level_payload(payload) {
        Ok(level) => set_level(level)
        Err(message) => return Error(message)
      }
    "system-volume.set-muted" =>
      match decode_system_volume_set_muted_payload(payload) {
        Ok(muted) => set_muted(muted)
        Err(message) => return Error(message)
      }
    _ =>
      return Unavailable(
        "system-volume operation is not implemented: " + operation,
      )
  }
  let text = match response {
    Ok(value) => value
    Err(message) => return Unavailable(message)
  }
  match decode_system_volume_response(text) {
    Ok(_) => Ok(text)
    Err(message) => Error(message)
  }
}
