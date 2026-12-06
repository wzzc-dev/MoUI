///|
#borrow(stable_id, extension, mime_type)
extern "C" fn windows_association_register_file(
  stable_id : Bytes,
  extension : Bytes,
  mime_type : Bytes,
) -> Int32 = "moui_windows_association_register_file"

///|
#borrow(stable_id, scheme)
extern "C" fn windows_association_register_protocol(
  stable_id : Bytes,
  scheme : Bytes,
) -> Int32 = "moui_windows_association_register_protocol"

///|
#borrow(extension, stable_id)
extern "C" fn windows_association_unregister_file(
  extension : Bytes,
  stable_id : Bytes,
) -> Int32 = "moui_windows_association_unregister_file"

///|
#borrow(scheme)
extern "C" fn windows_association_unregister_protocol(scheme : Bytes) -> Int32 = "moui_windows_association_unregister_protocol"

///|
fn windows_association_identity_id(
  identity : @services.AppIdentity?,
) -> String? {
  match identity {
    Some(value) =>
      if value.logical_id.trim().to_owned() != "" {
        Some(value.stable_id(@services.DesktopHostPlatform::Windows))
      } else {
        None
      }
    None => None
  }
}

///|
fn windows_association_response(
  code : Int32,
  operation : String,
) -> @host.PlatformChannelResponse {
  match code {
    1 => Ok("")
    -1 =>
      Unavailable(
        "Windows " +
        operation +
        " could not access HKCU\\Software\\Classes or resolve the current executable path",
      )
    -2 =>
      Error(
        "association request rejected: Windows " + operation + " was rejected",
      )
    _ => Error("association " + operation + " failed")
  }
}

///|
fn windows_association_platform_response(
  operation : String,
  payload : String,
  identity : @services.AppIdentity?,
) -> @host.PlatformChannelResponse {
  match operation {
    "association.protocol.register" => {
      let registration = match
        @window_services.decode_protocol_registration_payload(payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      if !@window_services.association_handler_matches_identity(
          identity,
          @services.DesktopHostPlatform::Windows,
          registration.handler,
        ) {
        return Error(
          "association request rejected: handler does not match the current AppIdentity",
        )
      }
      let stable_id = match windows_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing Windows AppIdentity",
          )
      }
      windows_association_response(
        windows_association_register_protocol(
          @utf8.encode(stable_id[:], bom=false),
          @utf8.encode(registration.scheme[:], bom=false),
        ),
        "protocol registration",
      )
    }
    "association.file.register" => {
      let association = match
        @window_services.decode_file_association_payload(payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      if !@window_services.association_handler_matches_identity(
          identity,
          @services.DesktopHostPlatform::Windows,
          association.handler,
        ) {
        return Error(
          "association request rejected: handler does not match the current AppIdentity",
        )
      }
      let stable_id = match windows_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing Windows AppIdentity",
          )
      }
      windows_association_response(
        windows_association_register_file(
          @utf8.encode(stable_id[:], bom=false),
          @utf8.encode(association.extension[:], bom=false),
          @utf8.encode(association.mime_type[:], bom=false),
        ),
        "file association registration",
      )
    }
    "association.protocol.unregister" => {
      let scheme = match
        @window_services.decode_association_unregister_payload(payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      if !@services.ProtocolRegistration::new(scheme~, handler="x").is_valid() {
        return Error("association request rejected: invalid scheme")
      }
      let _ = match windows_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing Windows AppIdentity",
          )
      }
      windows_association_response(
        windows_association_unregister_protocol(
          @utf8.encode(scheme[:], bom=false),
        ),
        "protocol unregistration",
      )
    }
    "association.file.unregister" => {
      let extension = match
        @window_services.decode_association_unregister_payload(payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      if !@services.FileAssociation::new(
          extension~,
          mime_type="x/x",
          handler="x",
        ).is_valid() {
        return Error("association request rejected: invalid extension")
      }
      let stable_id = match windows_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing Windows AppIdentity",
          )
      }
      windows_association_response(
        windows_association_unregister_file(
          @utf8.encode(extension[:], bom=false),
          @utf8.encode(stable_id[:], bom=false),
        ),
        "file association unregistration",
      )
    }
    _ =>
      Unavailable(
        "Windows platform channel operation is not implemented: " + operation,
      )
  }
}
