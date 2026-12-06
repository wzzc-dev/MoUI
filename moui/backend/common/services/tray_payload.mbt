///|
fn tray_non_empty_string(
  fields : Map[String, @json.Json],
  field : String,
  missing : String,
) -> Result[String, String] {
  match fields.get(field) {
    Some(String(value)) if value.trim().to_owned() != "" => Ok(value)
    Some(String(_)) => Err(missing)
    None => Err(missing)
    Some(_) => Err("tray payload field " + field + " must be a string")
  }
}

///|
/// Decode and validate the `tray.set` platform-channel payload. Validation is
/// fail-closed so malformed JSON never reaches a native backend.
pub fn decode_tray_item_payload(
  payload : String,
) -> Result[@app_services.TrayItem, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("tray.set payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("tray.set payload must be an object")
  }
  let id = match
    tray_non_empty_string(fields, "id", "tray.set payload is missing id") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let label = match
    tray_non_empty_string(fields, "label", "tray.set payload is missing label") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let tooltip = match fields.get("tooltip") {
    Some(String(value)) => value
    None => ""
    Some(_) => return Err("tray.set tooltip must be a string")
  }
  let actions : Array[@app_services.TrayAction] = []
  let seen : Map[String, Unit] = Map([])
  match fields.get("actions") {
    Some(Array(values)) =>
      for value in values {
        let action_fields = match value {
          Object(fields) => fields
          _ => return Err("tray.set actions must contain objects")
        }
        let action_id = match
          tray_non_empty_string(
            action_fields, "id", "tray.set action is missing a non-empty id",
          ) {
          Ok(value) => value
          Err(message) => return Err(message)
        }
        let action_label = match
          tray_non_empty_string(
            action_fields, "label", "tray.set action is missing a non-empty label",
          ) {
          Ok(value) => value
          Err(message) => return Err(message)
        }
        if seen.contains(action_id) {
          return Err("tray.set actions contain a duplicate id: " + action_id)
        }
        seen[action_id] = ()
        actions.push(
          @app_services.TrayAction::new(id=action_id, label=action_label),
        )
      }
    Some(_) => return Err("tray.set actions must be an array")
    None => ()
  }
  let icon = match fields.get("icon") {
    Some(String(value)) if value.trim().to_owned() != "" => Some(value)
    Some(String(_)) =>
      return Err("tray.set icon must be non-empty when provided")
    Some(Null) => None
    None => None
    Some(_) => return Err("tray.set icon must be a string or null")
  }
  let item = @app_services.TrayItem::new(id~, label~, tooltip~, actions~, icon~)
  if !item.is_valid() {
    return Err("tray.set payload is invalid")
  }
  Ok(item)
}

///|
/// Decode the `tray.remove` payload: a single non-empty JSON string id.
pub fn decode_tray_remove_payload(payload : String) -> Result[String, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("tray.remove payload is not valid JSON")
  }
  match parsed {
    String(value) if value.trim().to_owned() != "" => Ok(value)
    String(_) => Err("tray.remove payload must be a non-empty string")
    _ => Err("tray.remove payload must be a non-empty string")
  }
}

///|
/// Encode tray actions into the native FFI blob used by every platform
/// backend: repeated little-endian int32 byte lengths followed by UTF-8 bytes.
/// The platform channel has already validated the action ids and labels.
pub fn encode_tray_actions_blob(
  actions : Array[@app_services.TrayAction],
) -> Bytes {
  let buffer = @buffer.Buffer()
  for action in actions {
    let id = @utf8.encode(action.id[:], bom=false)
    let label = @utf8.encode(action.label[:], bom=false)
    buffer.write_int_le(id.length())
    buffer.write_bytesview(id[:])
    buffer.write_int_le(label.length())
    buffer.write_bytesview(label[:])
  }
  buffer.to_bytes()
}
