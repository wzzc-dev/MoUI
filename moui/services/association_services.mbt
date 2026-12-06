///|
#derive(Eq, Debug, ToJson)
pub(all) struct ProtocolRegistration {
  scheme : String
  handler : String
}

///|
pub extend ProtocolRegistration with Debug::{to_repr}

///|
pub extend ProtocolRegistration with Eq::{not_equal, equal}

///|
pub extend ProtocolRegistration with ToJson::{to_json}

///|
fn association_ascii_lower(value : Char) -> Bool {
  let code = value.to_int()
  code >= 97 && code <= 122
}

///|
fn association_scheme_valid(scheme : String) -> Bool {
  if scheme.length() == 0 || scheme.length() > 64 {
    return false
  }
  let chars = scheme.to_array()
  if !association_ascii_lower(chars[0]) {
    return false
  }
  for index in 1..<chars.length() {
    let code = chars[index].to_int()
    let valid = (code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) ||
      code == 43 ||
      code == 45 ||
      code == 46
    if !valid {
      return false
    }
  }
  true
}

///|
fn association_extension_valid(extension : String) -> Bool {
  if extension.length() == 0 || extension.length() > 32 {
    return false
  }
  if extension.has_prefix(".") {
    return false
  }
  for ch in extension.to_array() {
    let code = ch.to_int()
    let valid = (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) ||
      code == 95 ||
      code == 43 ||
      code == 45
    if !valid {
      return false
    }
  }
  true
}

///|
fn association_mime_type_valid(mime_type : String) -> Bool {
  if mime_type == "" || mime_type.trim().to_owned() != mime_type {
    return false
  }
  let chars = mime_type.to_array()
  let mut slash_count = 0
  for index in 0..<chars.length() {
    let ch = chars[index]
    let code = ch.to_int()
    if code < 33 || code > 126 {
      return false
    }
    if ch == '/' {
      slash_count = slash_count + 1
      if index == 0 || index == chars.length() - 1 {
        return false
      }
    }
  }
  slash_count == 1
}

///|
/// Validate a URL-scheme registration before it reaches a host backend.
/// Scheme names are limited to the RFC 3986 opaque-scheme shape used by the
/// platform channels; handlers are stable application ids and must be present.
pub fn ProtocolRegistration::is_valid(self : ProtocolRegistration) -> Bool {
  association_scheme_valid(self.scheme) && self.handler.trim().to_owned() != ""
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct FileAssociation {
  extension : String
  mime_type : String
  handler : String
}

///|
pub extend FileAssociation with Debug::{to_repr}

///|
pub extend FileAssociation with Eq::{not_equal, equal}

///|
pub extend FileAssociation with ToJson::{to_json}

///|
/// Validate a document-type registration before it reaches a host backend.
/// Extensions are stored without a leading dot; MIME types use the
/// `type/subtype` form; handlers are stable application ids.
pub fn FileAssociation::is_valid(self : FileAssociation) -> Bool {
  association_extension_valid(self.extension) &&
  association_mime_type_valid(self.mime_type) &&
  self.handler.trim().to_owned() != ""
}

///|
pub struct AssociationServices {
  register_protocol_fn : (ProtocolRegistration) -> ServiceTask[Unit]
  register_file_fn : (FileAssociation) -> ServiceTask[Unit]
  unregister_fn : (String) -> ServiceTask[Unit]
  unregister_protocol_fn : (String) -> ServiceTask[Unit]
  unregister_file_fn : (String) -> ServiceTask[Unit]
}

///|
pub fn AssociationServices::new(
  register_protocol~ : (ProtocolRegistration) -> ServiceTask[Unit] = _registration => {
    unavailable_task("association:protocol", "protocol associations")
  },
  register_file~ : (FileAssociation) -> ServiceTask[Unit] = _association => {
    unavailable_task("association:file", "file associations")
  },
  unregister~ : (String) -> ServiceTask[Unit] = _value => {
    unavailable_task("association:remove", "file/protocol associations")
  },
  unregister_protocol~ : (String) -> ServiceTask[Unit] = _scheme => {
    unavailable_task("association:protocol:unregister", "protocol associations")
  },
  unregister_file~ : (String) -> ServiceTask[Unit] = _extension => {
    unavailable_task("association:file:unregister", "file associations")
  },
) -> AssociationServices {
  {
    register_protocol_fn: register_protocol,
    register_file_fn: register_file,
    unregister_fn: unregister,
    unregister_protocol_fn: unregister_protocol,
    unregister_file_fn: unregister_file,
  }
}

///|
pub fn AssociationServices::register_protocol(
  self : AssociationServices,
  registration : ProtocolRegistration,
) -> ServiceTask[Unit] {
  if !registration.is_valid() {
    return ServiceTask::fail(
      key="association:protocol",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid protocol registration",
      ),
      label="protocol associations",
    )
  }
  (self.register_protocol_fn)(registration)
}

///|
pub fn AssociationServices::register_file(
  self : AssociationServices,
  association : FileAssociation,
) -> ServiceTask[Unit] {
  if !association.is_valid() {
    return ServiceTask::fail(
      key="association:file",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid file association",
      ),
      label="file associations",
    )
  }
  (self.register_file_fn)(association)
}

///|
pub fn AssociationServices::unregister(
  self : AssociationServices,
  value : String,
) -> ServiceTask[Unit] {
  if !value.has_prefix("file:") && !value.has_prefix("scheme:") {
    return ServiceTask::fail(
      key="association:remove",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: remove requires file: or scheme: prefix",
      ),
      label="file/protocol associations",
    )
  }
  (self.unregister_fn)(value)
}

///|
/// Explicitly remove the default protocol handler for `scheme`. Backends
/// treat an absent binding as success.
pub fn AssociationServices::unregister_protocol(
  self : AssociationServices,
  scheme : String,
) -> ServiceTask[Unit] {
  if !association_scheme_valid(scheme) {
    return ServiceTask::fail(
      key="association:protocol:unregister",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid scheme",
      ),
      label="protocol associations",
    )
  }
  (self.unregister_protocol_fn)(scheme)
}

///|
/// Explicitly remove the default file handler for `extension`. Backends treat
/// an absent binding as success.
pub fn AssociationServices::unregister_file(
  self : AssociationServices,
  extension : String,
) -> ServiceTask[Unit] {
  if !association_extension_valid(extension) {
    return ServiceTask::fail(
      key="association:file:unregister",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid extension",
      ),
      label="file associations",
    )
  }
  (self.unregister_file_fn)(extension)
}
