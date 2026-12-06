///|
fn global_shortcut_non_empty_string(
  fields : Map[String, @json.Json],
  field : String,
  message : String,
) -> Result[String, String] {
  match fields.get(field) {
    Some(String(value)) if value.trim().to_owned() != "" => Ok(value)
    Some(String(_)) | None => Err(message)
    Some(_) =>
      Err("global shortcut payload field " + field + " must be a string")
  }
}

///|
fn global_shortcut_bool(
  fields : Map[String, @json.Json],
  field : String,
) -> Result[Bool, String] {
  match fields.get(field) {
    Some(True) => Ok(true)
    Some(False) => Ok(false)
    Some(_) | None =>
      Err("global shortcut modifiers field " + field + " must be a boolean")
  }
}

///|
/// Decode and validate the `global-shortcut.register` platform-channel
/// payload. Missing or mistyped fields fail closed before a native backend is
/// touched.
pub fn decode_global_shortcut_payload(
  payload : String,
) -> Result[@app_services.GlobalShortcut, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("global-shortcut.register payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("global-shortcut.register payload must be an object")
  }
  let id = match
    global_shortcut_non_empty_string(
      fields, "id", "global-shortcut.register payload is missing id",
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let shortcut_fields = match fields.get("shortcut") {
    Some(Object(value)) => value
    Some(_) | None =>
      return Err("global-shortcut.register payload is missing shortcut object")
  }
  let key = match
    global_shortcut_non_empty_string(
      shortcut_fields, "key", "global-shortcut.register payload is missing key",
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let modifier_fields = match shortcut_fields.get("modifiers") {
    Some(Object(value)) => value
    Some(_) | None =>
      return Err("global-shortcut.register payload is missing modifiers object")
  }
  let shift = match global_shortcut_bool(modifier_fields, "shift") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let control = match global_shortcut_bool(modifier_fields, "control") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let alt = match global_shortcut_bool(modifier_fields, "alt") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let meta = match global_shortcut_bool(modifier_fields, "meta") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let shortcut = @app_services.GlobalShortcut::new(
    id~,
    shortcut=@core.KeyboardShortcut::new(
      key~,
      modifiers=@core.KeyModifiers::new(shift~, control~, alt~, meta~),
    ),
  )
  if !shortcut.is_valid() {
    return Err(
      "global-shortcut.register payload requires a non-empty id, key, and at least one modifier",
    )
  }
  Ok(shortcut)
}

///|
/// Decode the `global-shortcut.unregister` payload: a single non-empty JSON
/// string id.
pub fn decode_global_shortcut_unregister_payload(
  payload : String,
) -> Result[String, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("global-shortcut.unregister payload is not valid JSON")
  }
  match parsed {
    String(value) if value.trim().to_owned() != "" => Ok(value)
    String(_) | _ =>
      Err("global-shortcut.unregister payload must be a non-empty string")
  }
}
