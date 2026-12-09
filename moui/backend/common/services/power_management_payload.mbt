///|
fn power_json_object(
  payload : String,
) -> Result[Map[String, @json.Json], String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("power payload is not valid JSON")
  }
  match parsed {
    Object(fields) => Ok(fields)
    _ => Err("power payload must be an object")
  }
}

///|
pub fn decode_power_status_payload(payload : String) -> Result[Unit, String] {
  if payload.trim().to_owned() == "" {
    return Ok(())
  }
  match power_json_object(payload) {
    Ok(fields) if fields.is_empty() => Ok(())
    Ok(_) => Err("power.status payload must be an object with no fields")
    Err(message) => Err(message)
  }
}

///|
pub fn decode_power_set_sleep_inhibited_payload(
  payload : String,
) -> Result[Bool, String] {
  let fields = match power_json_object(payload) {
    Ok(fields) => fields
    Err(message) => return Err(message)
  }
  if fields.length() != 1 {
    return Err(
      "power.set-sleep-inhibited payload must contain exactly inhibited",
    )
  }
  match fields.get("inhibited") {
    Some(True) => Ok(true)
    Some(False) => Ok(false)
    Some(_) => Err("power.set-sleep-inhibited inhibited must be a boolean")
    None => Err("power.set-sleep-inhibited payload is missing inhibited")
  }
}

///|
/// Decode one native power response. The object must contain exactly
/// `on_ac`, `battery_percent`, and `sleep_inhibited`; a present battery value
/// must be an integer 0..100, while null means the host has no battery.
pub fn decode_power_status_response(
  response : String,
) -> Result[@app_services.PowerStatus, String] {
  let fields = match power_json_object(response) {
    Ok(fields) => fields
    Err(message) => return Err(message)
  }
  if fields.length() != 3 {
    return Err(
      "power native response must contain exactly on_ac, battery_percent, and sleep_inhibited",
    )
  }
  let on_ac = match fields.get("on_ac") {
    Some(True) => true
    Some(False) => false
    Some(_) => return Err("power native response on_ac must be a boolean")
    None => return Err("power native response is missing on_ac")
  }
  let battery_percent = match fields.get("battery_percent") {
    Some(Null) => None
    Some(Number(value, repr=_)) => {
      let percent = value.to_int()
      if percent.to_double() != value || percent < 0 || percent > 100 {
        return Err(
          "power native response battery_percent must be an integer from 0 to 100 or null",
        )
      }
      Some(percent)
    }
    Some(_) =>
      return Err(
        "power native response battery_percent must be an integer from 0 to 100 or null",
      )
    None => return Err("power native response is missing battery_percent")
  }
  let sleep_inhibited = match fields.get("sleep_inhibited") {
    Some(True) => true
    Some(False) => false
    Some(_) =>
      return Err("power native response sleep_inhibited must be a boolean")
    None => return Err("power native response is missing sleep_inhibited")
  }
  let status = @app_services.PowerStatus::new(
    on_ac~,
    battery_percent~,
    sleep_inhibited~,
  )
  if !status.is_valid() {
    return Err("power native response is invalid")
  }
  Ok(status)
}

///|
pub fn dispatch_power_operation(
  operation : String,
  payload : String,
  status : () -> Result[String, String],
  set_sleep_inhibited : (Bool) -> Result[String, String],
) -> @backend_host.PlatformChannelResponse {
  let response = match operation {
    "power.status" =>
      match decode_power_status_payload(payload) {
        Ok(_) => status()
        Err(message) => return Error(message)
      }
    "power.set-sleep-inhibited" =>
      match decode_power_set_sleep_inhibited_payload(payload) {
        Ok(inhibited) => set_sleep_inhibited(inhibited)
        Err(message) => return Error(message)
      }
    _ =>
      return Unavailable(
        "power management operation is not implemented: " + operation,
      )
  }
  let text = match response {
    Ok(value) => value
    Err(message) => return Unavailable(message)
  }
  match decode_power_status_response(text) {
    Ok(_) => Ok(text)
    Err(message) => Error(message)
  }
}
