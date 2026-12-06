///|
#borrow(extension, mime_type, bundle_id)
extern "C" fn macos_association_register_file(
  extension : Bytes,
  mime_type : Bytes,
  bundle_id : Bytes,
) -> Int32 = "moui_macos_association_register_file"

///|
#borrow(scheme, bundle_id)
extern "C" fn macos_association_register_protocol(
  scheme : Bytes,
  bundle_id : Bytes,
) -> Int32 = "moui_macos_association_register_protocol"

///|
#borrow(extension, mime_type, bundle_id)
extern "C" fn macos_association_unregister_file(
  extension : Bytes,
  mime_type : Bytes,
  bundle_id : Bytes,
) -> Int32 = "moui_macos_association_unregister_file"

///|
#borrow(scheme, bundle_id)
extern "C" fn macos_association_unregister_protocol(
  scheme : Bytes,
  bundle_id : Bytes,
) -> Int32 = "moui_macos_association_unregister_protocol"

///|
fn macos_association_identity_id(identity : @services.AppIdentity?) -> String? {
  match identity {
    Some(value) =>
      if value.logical_id.trim().to_owned() != "" {
        Some(value.stable_id(@services.DesktopHostPlatform::Macos))
      } else {
        None
      }
    None => None
  }
}

///|
fn macos_association_response(
  code : Int32,
  operation : String,
) -> @host.PlatformChannelResponse {
  match code {
    1 => Ok("")
    -1 =>
      Unavailable(
        "macOS " +
        operation +
        " requires a main-thread call from a bundled .app whose Info.plist declares the requested association; add the declaration to moui.project.json and rebuild/rerun",
      )
    -2 =>
      Error(
        "association request rejected: macOS " + operation + " was rejected",
      )
    _ => Error("association " + operation + " failed")
  }
}

///|
fn macos_association_platform_response(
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
          @services.DesktopHostPlatform::Macos,
          registration.handler,
        ) {
        return Error(
          "association request rejected: handler does not match the current AppIdentity",
        )
      }
      let bundle_id = match macos_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing macOS AppIdentity",
          )
      }
      macos_association_response(
        macos_association_register_protocol(
          @utf8.encode(registration.scheme[:], bom=false),
          @utf8.encode(bundle_id[:], bom=false),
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
          @services.DesktopHostPlatform::Macos,
          association.handler,
        ) {
        return Error(
          "association request rejected: handler does not match the current AppIdentity",
        )
      }
      let bundle_id = match macos_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing macOS AppIdentity",
          )
      }
      macos_association_response(
        macos_association_register_file(
          @utf8.encode(association.extension[:], bom=false),
          @utf8.encode(association.mime_type[:], bom=false),
          @utf8.encode(bundle_id[:], bom=false),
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
      let bundle_id = match macos_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing macOS AppIdentity",
          )
      }
      macos_association_response(
        macos_association_unregister_protocol(
          @utf8.encode(scheme[:], bom=false),
          @utf8.encode(bundle_id[:], bom=false),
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
      let bundle_id = match macos_association_identity_id(identity) {
        Some(value) => value
        None =>
          return Error(
            "association request rejected: missing macOS AppIdentity",
          )
      }
      macos_association_response(
        macos_association_unregister_file(
          @utf8.encode(extension[:], bom=false),
          @utf8.encode(""[:], bom=false),
          @utf8.encode(bundle_id[:], bom=false),
        ),
        "file association unregistration",
      )
    }
    _ =>
      Unavailable(
        "macOS platform channel operation is not implemented: " + operation,
      )
  }
}
