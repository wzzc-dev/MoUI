///|
fn association_payload_string(
  fields : Map[String, @json.Json],
  field : String,
  message : String,
) -> Result[String, String] {
  match fields.get(field) {
    Some(String(value)) => Ok(value)
    Some(_) => Err(message)
    None => Err(message)
  }
}

///|
/// Decode a `ProtocolRegistration` platform-channel payload. Unknown fields
/// are ignored; missing or mistyped fields fail closed.
pub fn decode_protocol_registration_payload(
  payload : String,
) -> Result[@app_services.ProtocolRegistration, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("association.protocol.register payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("association.protocol.register payload must be an object")
  }
  let scheme = match
    association_payload_string(
      fields, "scheme", "association.protocol.register payload is missing scheme",
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let handler = match
    association_payload_string(
      fields, "handler", "association.protocol.register payload is missing handler",
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let registration = @app_services.ProtocolRegistration::new(scheme~, handler~)
  if !registration.is_valid() {
    return Err(
      "association request rejected: invalid scheme or handler in protocol registration",
    )
  }
  Ok(registration)
}

///|
/// Decode a `FileAssociation` platform-channel payload. Unknown fields are
/// ignored; missing or mistyped fields fail closed.
pub fn decode_file_association_payload(
  payload : String,
) -> Result[@app_services.FileAssociation, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("association.file.register payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("association.file.register payload must be an object")
  }
  let extension = match
    association_payload_string(
      fields, "extension", "association.file.register payload is missing extension",
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let mime_type = match fields.get("mimeType") {
    Some(String(value)) => value
    Some(_) => return Err("association.file.register mimeType must be a string")
    None =>
      match fields.get("mime_type") {
        Some(String(value)) => value
        Some(_) =>
          return Err("association.file.register mime_type must be a string")
        None =>
          return Err("association.file.register payload is missing mimeType")
      }
  }
  let handler = match
    association_payload_string(
      fields, "handler", "association.file.register payload is missing handler",
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let association = @app_services.FileAssociation::new(
    extension~,
    mime_type~,
    handler~,
  )
  if !association.is_valid() {
    return Err(
      "association request rejected: invalid extension, MIME type, or handler in file association",
    )
  }
  Ok(association)
}

///|
/// Decode an explicit unregistration payload, which is a JSON string.
pub fn decode_association_unregister_payload(
  payload : String,
) -> Result[String, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("association unregister payload is not valid JSON")
  }
  match parsed {
    String(value) if value != "" => Ok(value)
    _ => Err("association unregister payload must be a non-empty string")
  }
}

///|
/// Check that a registration handler names the current application. The
/// platform-specific id is preferred; the logical id remains an accepted
/// stable fallback so diagnostic hosts and development bundles work.
pub fn association_handler_matches_identity(
  identity : @app_services.AppIdentity?,
  platform : @app_services.DesktopHostPlatform,
  handler : String,
) -> Bool {
  match identity {
    Some(value) => {
      let target = handler.trim().to_owned()
      if target == "" {
        return false
      }
      if target == value.logical_id.trim().to_owned() {
        return true
      }
      match value.platform_id(platform) {
        Some(platform_id) => target == platform_id.trim().to_owned()
        None => false
      }
    }
    None => false
  }
}
