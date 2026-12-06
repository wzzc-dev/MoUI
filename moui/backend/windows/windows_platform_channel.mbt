///|
#borrow(identifier, title, body, aumid)
extern "C" fn windows_notification_send(
  identifier : Bytes,
  title : Bytes,
  body : Bytes,
  aumid : Bytes,
) -> Int32 = "moui_windows_notification_send"

///|
#borrow(identifier, aumid)
extern "C" fn windows_notification_cancel(
  identifier : Bytes,
  aumid : Bytes,
) -> Int32 = "moui_windows_notification_cancel"

///|
fn windows_notification_aumid(identity : @services.AppIdentity?) -> String? {
  match identity {
    Some(value) =>
      match value.windows_aumid {
        Some(aumid) if aumid.trim().to_owned() != "" => Some(aumid)
        _ => None
      }
    None => None
  }
}

///|
fn windows_notification_actions_supported(
  fields : Map[String, @json.Json],
) -> Result[Bool, String] {
  match fields.get("actions") {
    Some(Array(values)) => {
      for value in values {
        let action_fields = match value {
          Object(fields) => fields
          _ => return Err("notification.send actions must contain objects")
        }
        match action_fields.get("id") {
          Some(String(value)) if value.trim().to_owned() != "" => ()
          _ => return Err("notification.send action is missing a non-empty id")
        }
        match action_fields.get("label") {
          Some(String(value)) if value.trim().to_owned() != "" => ()
          _ =>
            return Err("notification.send action is missing a non-empty label")
        }
      }
      Ok(values.length() > 0)
    }
    Some(_) => Err("notification.send actions must be an array")
    None => Ok(false)
  }
}

///|
pub fn dispatch_windows_platform_channel(
  request : @host.PlatformChannelRequest,
  identity~ : @services.AppIdentity? = None,
) -> @host.PlatformChannelResponse {
  if request.channel != "moui.platform" {
    return Unavailable("platform channel is unavailable: " + request.channel)
  }
  match request.operation {
    "notification.send" => {
      let parsed = @json.parse(request.payload) catch {
        _ => return Error("notification.send payload is not valid JSON")
      }
      let fields = match parsed {
        Object(fields) => fields
        _ => return Error("notification.send payload must be an object")
      }
      let id = match fields.get("id") {
        Some(String(value)) if value.trim().to_owned() != "" => value
        _ => return Error("notification.send payload is missing id")
      }
      let title = match fields.get("title") {
        Some(String(value)) if value.trim().to_owned() != "" => value
        _ => return Error("notification.send payload is missing title")
      }
      let body = match fields.get("body") {
        Some(String(value)) => value
        None => ""
        _ => return Error("notification.send body must be a string")
      }
      match windows_notification_actions_supported(fields) {
        Ok(true) =>
          return Unavailable(
            "Windows toast action buttons are not supported; send without actions",
          )
        Ok(false) => ()
        Err(message) => return Error(message)
      }
      let aumid = match windows_notification_aumid(identity) {
        Some(value) => value
        None =>
          return Unavailable(
            "Windows toast notifications require a registered AppUserModelID (AUMID); set AppIdentity.windows_aumid in the composition root",
          )
      }
      match
        windows_notification_send(
          @utf8.encode(id[:], bom=false),
          @utf8.encode(title[:], bom=false),
          @utf8.encode(body[:], bom=false),
          @utf8.encode(aumid[:], bom=false),
        ) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Windows toast notifications require WinRT initialization and a registered AppUserModelID (AUMID)",
          )
        -2 =>
          Unavailable(
            "Windows toast notifications are unavailable for the supplied AppUserModelID (AUMID); register the app identity before sending",
          )
        _ => Error("Windows notification delivery failed")
      }
    }
    "notification.cancel" => {
      let parsed = @json.parse(request.payload) catch {
        _ => return Error("notification.cancel payload is not valid JSON")
      }
      let id = match parsed {
        String(value) if value.trim().to_owned() != "" => value
        _ =>
          return Error("notification.cancel payload must be a non-empty string")
      }
      let aumid = match windows_notification_aumid(identity) {
        Some(value) => value
        None =>
          return Unavailable(
            "Windows toast cancellation requires a registered AppUserModelID (AUMID)",
          )
      }
      match
        windows_notification_cancel(
          @utf8.encode(id[:], bom=false),
          @utf8.encode(aumid[:], bom=false),
        ) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Windows toast cancellation requires WinRT initialization and a registered AppUserModelID (AUMID)",
          )
        _ => Error("Windows notification cancel failed")
      }
    }
    _ =>
      Unavailable(
        "Windows platform channel operation is not implemented: " +
        request.operation,
      )
  }
}
