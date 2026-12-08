///|
fn display_info_json_object(
  value : @json.Json,
) -> Result[Map[String, @json.Json], String] {
  match value {
    Object(fields) => Ok(fields)
    _ => Err("display info entry must be an object")
  }
}

///|
fn display_info_int(
  fields : Map[String, @json.Json],
  key : String,
  allow_negative~ : Bool = false,
) -> Result[Int32, String] {
  match fields.get(key) {
    Some(Number(value, repr=_)) => {
      let integer = value.to_int()
      if integer.to_double() != value {
        Err("display info " + key + " must be an integer")
      } else if !allow_negative && integer <= 0 {
        Err("display info " + key + " must be positive")
      } else {
        Ok(integer)
      }
    }
    Some(_) => Err("display info " + key + " must be an integer")
    None => Err("display info is missing " + key)
  }
}

///|
fn decode_display_rect(
  value : @json.Json,
) -> Result[@app_services.DisplayRect, String] {
  let fields = match display_info_json_object(value) {
    Ok(fields) => fields
    Err(message) => return Err(message)
  }
  if fields.length() != 4 {
    return Err("display work_area must contain exactly x, y, width, and height")
  }
  let x = match display_info_int(fields, "x", allow_negative=true) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let y = match display_info_int(fields, "y", allow_negative=true) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let width = match display_info_int(fields, "width") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let height = match display_info_int(fields, "height") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  Ok(@app_services.DisplayRect::new(x~, y~, width~, height~))
}

///|
fn display_info_required_string(
  fields : Map[String, @json.Json],
  key : String,
) -> Result[String, String] {
  match fields.get(key) {
    Some(String(value)) if value.trim().to_owned() != "" => Ok(value)
    Some(String(_)) => Err("display info " + key + " must be non-empty")
    Some(_) => Err("display info " + key + " must be a string")
    None => Err("display info is missing " + key)
  }
}

///|
fn decode_display_info(
  value : @json.Json,
) -> Result[@app_services.DisplayInfo, String] {
  let fields = match display_info_json_object(value) {
    Ok(fields) => fields
    Err(message) => return Err(message)
  }
  if fields.length() != 8 {
    return Err(
      "display info entry must contain exactly id, name, is_primary, width, height, scale_percent, refresh_millihz, and work_area",
    )
  }
  let id = match display_info_required_string(fields, "id") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let name = match fields.get("name") {
    Some(String(value)) => value
    Some(_) => return Err("display info name must be a string")
    None => return Err("display info is missing name")
  }
  let is_primary = match fields.get("is_primary") {
    Some(True) => true
    Some(False) => false
    Some(_) => return Err("display info is_primary must be a boolean")
    None => return Err("display info is missing is_primary")
  }
  let width = match display_info_int(fields, "width") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let height = match display_info_int(fields, "height") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let scale_percent = match display_info_int(fields, "scale_percent") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let refresh_millihz = match display_info_int(fields, "refresh_millihz") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let work_area = match fields.get("work_area") {
    Some(value) =>
      match decode_display_rect(value) {
        Ok(rect) => rect
        Err(message) => return Err(message)
      }
    None => return Err("display info is missing work_area")
  }
  let display = @app_services.DisplayInfo::new(
    id~,
    name~,
    is_primary~,
    width~,
    height~,
    scale_percent~,
    refresh_millihz~,
    work_area~,
  )
  if !display.is_valid() {
    return Err("display info entry is invalid")
  }
  Ok(display)
}

///|
pub fn decode_display_list_payload(payload : String) -> Result[Unit, String] {
  if payload.trim().to_owned() == "" {
    return Ok(())
  }
  let parsed = @json.parse(payload) catch {
    _ => return Err("display.list payload is not valid JSON")
  }
  match parsed {
    Object(fields) if fields.is_empty() => Ok(())
    Object(_) => Err("display.list payload must be an object with no fields")
    _ => Err("display.list payload must be empty or an empty object")
  }
}

///|
pub fn decode_display_list_response(
  response : String,
) -> Result[Array[@app_services.DisplayInfo], String] {
  let parsed = @json.parse(response) catch {
    _ => return Err("display.list native response is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("display.list native response must be an object")
  }
  if fields.length() != 1 {
    return Err("display.list native response must contain exactly displays")
  }
  let values = match fields.get("displays") {
    Some(Array(values)) => values
    Some(_) =>
      return Err("display.list native response displays must be an array")
    None => return Err("display.list native response is missing displays")
  }
  let displays : Array[@app_services.DisplayInfo] = []
  for value in values {
    match decode_display_info(value) {
      Ok(display) => displays.push(display)
      Err(message) => return Err(message)
    }
  }
  if !@app_services.DisplayInfo::list_is_valid(displays) {
    return Err(
      "display.list native response must be non-empty with unique non-empty ids",
    )
  }
  Ok(displays)
}

///|
pub fn dispatch_display_info_operation(
  operation : String,
  payload : String,
  list : () -> Result[String, String],
) -> @backend_host.PlatformChannelResponse {
  if operation != "display.list" {
    return Unavailable(
      "display information operation is not implemented: " + operation,
    )
  }
  match decode_display_list_payload(payload) {
    Ok(_) => ()
    Err(message) => return Error(message)
  }
  let response = match list() {
    Ok(value) => value
    Err(message) => return Unavailable(message)
  }
  match decode_display_list_response(response) {
    Ok(_) => Ok(response)
    Err(message) => Error(message)
  }
}
