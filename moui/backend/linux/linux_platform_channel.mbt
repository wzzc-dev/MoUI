///|
#borrow(identifier, title, body, actions, app_name, desktop_id)
extern "C" fn linux_notification_send(
  identifier : Bytes,
  title : Bytes,
  body : Bytes,
  actions : Bytes,
  app_name : Bytes,
  desktop_id : Bytes,
) -> Int32 = "moui_linux_notification_send"

///|
#borrow(identifier)
extern "C" fn linux_notification_cancel(identifier : Bytes) -> Int32 = "moui_linux_notification_cancel"

///|
fn linux_notification_variant_quote(value : String) -> String {
  "'" + value.replace(old="\\", new="\\\\").replace(old="'", new="\\'") + "'"
}

///|
fn linux_notification_actions_variant(values : Array[@json.Json]) -> String? {
  let parts : Array[String] = []
  for value in values {
    let fields = match value {
      Object(fields) => fields
      _ => return None
    }
    let action_id = match fields.get("id") {
      Some(String(value)) if value.trim().to_owned() != "" => value
      _ => return None
    }
    let label = match fields.get("label") {
      Some(String(value)) if value.trim().to_owned() != "" => value
      _ => return None
    }
    parts.push(linux_notification_variant_quote(action_id))
    parts.push(linux_notification_variant_quote(label))
  }
  Some("[" + parts.join(", ") + "]")
}

///|
pub fn dispatch_linux_platform_channel(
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
      let actions = match fields.get("actions") {
        Some(Array(values)) =>
          match linux_notification_actions_variant(values) {
            Some(value) => value
            None =>
              return Error(
                "notification.send actions must contain non-empty id and label strings",
              )
          }
        Some(_) => return Error("notification.send actions must be an array")
        None => "[]"
      }
      let (app_name, desktop_id) = match identity {
        Some(value) =>
          (
            value.stable_id(@services.DesktopHostPlatform::Linux),
            value.linux_desktop_id.unwrap_or(""),
          )
        None => ("MoUI", "")
      }
      match
        linux_notification_send(
          @utf8.encode(id[:], bom=false),
          @utf8.encode(title[:], bom=false),
          @utf8.encode(body[:], bom=false),
          @utf8.encode(actions[:], bom=false),
          @utf8.encode(app_name[:], bom=false),
          @utf8.encode(desktop_id[:], bom=false),
        ) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Linux notifications require a session D-Bus connection and an org.freedesktop.Notifications service",
          )
        _ => Error("Linux notification delivery failed")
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
      match linux_notification_cancel(@utf8.encode(id[:], bom=false)) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Linux notifications require a session D-Bus connection and an org.freedesktop.Notifications service",
          )
        _ => Error("Linux notification cancel failed")
      }
    }
    _ =>
      Unavailable(
        "Linux platform channel operation is not implemented: " +
        request.operation,
      )
  }
}
