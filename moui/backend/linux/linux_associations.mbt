///|
#borrow(stable_id, extension, mime_type, display_name)
extern "C" fn linux_association_register_file(
  stable_id : Bytes,
  extension : Bytes,
  mime_type : Bytes,
  display_name : Bytes,
) -> Int32 = "moui_linux_association_register_file"

///|
#borrow(stable_id, scheme, display_name)
extern "C" fn linux_association_register_protocol(
  stable_id : Bytes,
  scheme : Bytes,
  display_name : Bytes,
) -> Int32 = "moui_linux_association_register_protocol"

///|
#borrow(stable_id, extension)
extern "C" fn linux_association_unregister_file(
  stable_id : Bytes,
  extension : Bytes,
) -> Int32 = "moui_linux_association_unregister_file"

///|
#borrow(stable_id, scheme)
extern "C" fn linux_association_unregister_protocol(
  stable_id : Bytes,
  scheme : Bytes,
) -> Int32 = "moui_linux_association_unregister_protocol"

///|
fn linux_association_identity_id(
  identity : @services.AppIdentity?,
) -> Result[String, @host.PlatformChannelResponse] {
  let stable_id = match identity {
    Some(value) =>
      if value.logical_id.trim().to_owned() != "" {
        Some(value.stable_id(@services.DesktopHostPlatform::Linux))
      } else {
        None
      }
    None => None
  }
  match stable_id {
    Some(value) =>
      if linux_association_valid_stable_id(value) {
        Ok(value)
      } else {
        Err(
          Error(
            "association request rejected: Linux stable id must match [A-Za-z0-9!._-]+ and must not contain '/', '..', or a leading '.'",
          ),
        )
      }
    None =>
      Err(Error("association request rejected: missing Linux AppIdentity"))
  }
}

///|
fn linux_association_display_name(identity : @services.AppIdentity?) -> String {
  match identity {
    Some(value) if value.logical_id.trim().to_owned() != "" => value.logical_id
    _ => ""
  }
}

///|
fn linux_association_response(
  code : Int32,
  operation : String,
) -> @host.PlatformChannelResponse {
  match code {
    1 => Ok("")
    -1 =>
      Unavailable(
        "Linux " +
        operation +
        " requires an XDG desktop session and a resolvable /proc/self/exe path",
      )
    -2 =>
      Error(
        "association request rejected: Linux " + operation + " was rejected",
      )
    _ => Error("association " + operation + " failed")
  }
}

///|
fn linux_association_platform_response(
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
          @services.DesktopHostPlatform::Linux,
          registration.handler,
        ) {
        return Error(
          "association request rejected: handler does not match the current AppIdentity",
        )
      }
      let stable_id = match linux_association_identity_id(identity) {
        Ok(value) => value
        Err(response) => return response
      }
      linux_association_response(
        linux_association_register_protocol(
          @utf8.encode(stable_id[:], bom=false),
          @utf8.encode(registration.scheme[:], bom=false),
          @utf8.encode(linux_association_display_name(identity)[:], bom=false),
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
          @services.DesktopHostPlatform::Linux,
          association.handler,
        ) {
        return Error(
          "association request rejected: handler does not match the current AppIdentity",
        )
      }
      let stable_id = match linux_association_identity_id(identity) {
        Ok(value) => value
        Err(response) => return response
      }
      linux_association_response(
        linux_association_register_file(
          @utf8.encode(stable_id[:], bom=false),
          @utf8.encode(association.extension[:], bom=false),
          @utf8.encode(association.mime_type[:], bom=false),
          @utf8.encode(linux_association_display_name(identity)[:], bom=false),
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
      let stable_id = match linux_association_identity_id(identity) {
        Ok(value) => value
        Err(response) => return response
      }
      linux_association_response(
        linux_association_unregister_protocol(
          @utf8.encode(stable_id[:], bom=false),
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
      let stable_id = match linux_association_identity_id(identity) {
        Ok(value) => value
        Err(response) => return response
      }
      linux_association_response(
        linux_association_unregister_file(
          @utf8.encode(stable_id[:], bom=false),
          @utf8.encode(extension[:], bom=false),
        ),
        "file association unregistration",
      )
    }
    _ =>
      Unavailable(
        "Linux platform channel operation is not implemented: " + operation,
      )
  }
}
