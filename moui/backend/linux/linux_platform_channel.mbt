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
#borrow(title, text)
extern "C" fn linux_print_text(title : Bytes, text : Bytes) -> Int32 = "moui_linux_print_text"

///|
extern "C" fn linux_system_info_read_bytes() -> Bytes = "moui_linux_system_info_read"

///|
fn linux_system_info_read() -> Result[String, String] {
  @window_services.decode_system_info_native_bytes(
    linux_system_info_read_bytes(),
  )
}

///|
fn dispatch_linux_system_info_operation(
  request : @host.PlatformChannelRequest,
  read : () -> Result[String, String],
) -> @host.PlatformChannelResponse {
  if request.channel != "moui.platform" {
    return Unavailable("platform channel is unavailable: " + request.channel)
  }
  @window_services.dispatch_system_info_operation(
    request.operation,
    request.payload,
    read,
  )
}

///|
fn linux_window_state_read(key : String) -> Result[String?, String] {
  let key_bytes = @utf8.encode(key[:], bom=false)
  if linux_settings_has_value(key_bytes) == 0 {
    Ok(None)
  } else {
    Ok(
      Some(
        @utf8.decode_lossy(
          linux_settings_read_bytes(key_bytes)[:],
          ignore_bom=false,
        ),
      ),
    )
  }
}

///|
fn linux_window_state_write(
  key : String,
  value : String,
) -> Result[Unit, String] {
  if linux_settings_write_bytes(
      @utf8.encode(key[:], bom=false),
      @utf8.encode(value[:], bom=false),
    ) !=
    0 {
    Ok(())
  } else {
    Err(
      "window-state.write could not atomically persist the snapshot to XDG config",
    )
  }
}

///|
fn linux_window_state_remove(key : String) -> Result[Unit, String] {
  if linux_settings_remove_bytes(@utf8.encode(key[:], bom=false)) != 0 {
    Ok(())
  } else {
    Err("window-state.remove could not remove the snapshot from XDG config")
  }
}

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
fn linux_global_shortcut_registration_response(
  status : Int32,
) -> @host.PlatformChannelResponse {
  match status {
    1 => Ok("registered")
    2 => Ok("conflict")
    -1 =>
      Unavailable(
        "Linux global shortcuts require a session D-Bus connection and the org.freedesktop.portal.GlobalShortcuts portal",
      )
    -3 =>
      Unavailable(
        "Linux GlobalShortcuts portal activation timeout: org.freedesktop.portal.Desktop did not activate within the bounded D-Bus call timeout; start xdg-desktop-portal and retry",
      )
    -4 =>
      Unavailable(
        "Linux GlobalShortcuts portal org.freedesktop.portal.Desktop name has no owner; ensure xdg-desktop-portal is installed and running or activatable, then retry",
      )
    -5 =>
      Unavailable(
        "Linux GlobalShortcuts portal activation failed: org.freedesktop.portal.Desktop could not start; check the xdg-desktop-portal service and retry",
      )
    -6 =>
      Unavailable(
        "Linux GlobalShortcuts portal request response timeout: org.freedesktop.portal.Desktop did not answer within the bounded wait; retry registration",
      )
    -2 =>
      Error(
        "global shortcut registration rejected: Linux key is unsupported, or the portal rejected or cancelled the binding",
      )
    _ => Error("global shortcut registration failed")
  }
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
    "window-state.read" | "window-state.write" | "window-state.remove" => {
      let stable_id = @window_services.window_state_identity_stable_id(
        identity,
        @services.DesktopHostPlatform::Linux,
      )
      @window_services.dispatch_window_state_operation(
        request.operation,
        request.payload,
        stable_id,
        key => linux_window_state_read(key),
        (key, value) => linux_window_state_write(key, value),
        key => linux_window_state_remove(key),
      )
    }
    "system-info.read" =>
      dispatch_linux_system_info_operation(request, linux_system_info_read)
    "system-volume.get"
    | "system-volume.set-level"
    | "system-volume.set-muted" =>
      dispatch_linux_system_volume_operation(request.operation, request.payload)
    "display.list" => dispatch_linux_display_info_operation(request.payload)
    "power.status" | "power.set-sleep-inhibited" =>
      dispatch_linux_power_operation(request.operation, request.payload)
    "share.open" => {
      match @window_services.decode_share_request_payload(request.payload) {
        Ok(_) => ()
        Err(message) => return Error(message)
      }
      Unavailable(
        "Linux xdg-desktop-portal has no standard org.freedesktop.portal.Share interface, so no native share sheet can be presented; OpenURI, Email, mailto:, and clipboard are not substitutes",
      )
    }
    "print.document" => {
      let request = match
        @window_services.decode_print_request_payload(request.payload) {
        Ok(request) => request
        Err(message) => return Error(message)
      }
      match
        linux_print_text(
          @utf8.encode(request.title[:], bom=false),
          @utf8.encode(request.text[:], bom=false),
        ) {
        1 => Ok("")
        -2 =>
          Unavailable(
            "Linux print PDF generation only supports WinAnsi text (ASCII, Latin-1, and common typographic punctuation); the document contains unrenderable Unicode",
          )
        -1 =>
          Unavailable(
            "Linux printing requires a session D-Bus connection, the org.freedesktop.portal.Print portal, and a printable document",
          )
        _ => Error("Linux print portal request failed")
      }
    }
    "tray.set" => {
      let item = match
        @window_services.decode_tray_item_payload(request.payload) {
        Ok(item) => item
        Err(message) => return Error(message)
      }
      let icon_name = match item.icon {
        Some(value) =>
          if value.has_prefix("/") {
            return Unavailable(
              "Linux tray icons must be a freedesktop IconName; absolute icon paths are not loaded by this backend",
            )
          } else {
            value
          }
        None => ""
      }
      let app_id = match identity {
        Some(value) => value.stable_id(@services.DesktopHostPlatform::Linux)
        None => ""
      }
      match
        linux_tray_set_bytes(
          @utf8.encode(item.id[:], bom=false),
          @utf8.encode(item.label[:], bom=false),
          @utf8.encode(item.tooltip[:], bom=false),
          @window_services.encode_tray_actions_blob(item.actions),
          @utf8.encode(icon_name[:], bom=false),
          @utf8.encode(app_id[:], bom=false),
        ) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Linux tray items require a session D-Bus connection and an org.kde.StatusNotifierWatcher service",
          )
        -2 =>
          Unavailable(
            "Linux StatusNotifierItem does not support the requested tray capability",
          )
        _ => Error("Linux tray item could not be created")
      }
    }
    "tray.remove" => {
      let id = match
        @window_services.decode_tray_remove_payload(request.payload) {
        Ok(id) => id
        Err(message) => return Error(message)
      }
      match linux_tray_remove_bytes(@utf8.encode(id[:], bom=false)) {
        1 => Ok("")
        -1 => Unavailable("Linux tray items require a session D-Bus connection")
        _ => Error("Linux tray item could not be removed")
      }
    }
    "global-shortcut.register" => {
      let shortcut = match
        @window_services.decode_global_shortcut_payload(request.payload) {
        Ok(shortcut) => shortcut
        Err(message) => return Error(message)
      }
      linux_global_shortcut_registration_response(
        linux_global_shortcut_register(shortcut),
      )
    }
    "global-shortcut.unregister" => {
      let id = match
        @window_services.decode_global_shortcut_unregister_payload(
          request.payload,
        ) {
        Ok(id) => id
        Err(message) => return Error(message)
      }
      match linux_global_shortcut_unregister(id) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Linux global shortcuts require a session D-Bus connection",
          )
        -2 => Error("global shortcut unregistration rejected")
        _ => Error("global shortcut unregistration failed")
      }
    }
    "autostart.status" => {
      let stable_id = match linux_autostart_channel_stable_id(identity) {
        Ok(value) => value
        Err(response) => return response
      }
      linux_autostart_response(
        linux_autostart_status_bytes(@utf8.encode(stable_id[:], bom=false)),
        "status",
      )
    }
    "autostart.set" => {
      let enabled = match
        @window_services.decode_autostart_set_payload(request.payload) {
        Ok(enabled) => enabled
        Err(message) => return Error(message)
      }
      let stable_id = match linux_autostart_channel_stable_id(identity) {
        Ok(value) => value
        Err(response) => return response
      }
      let display_name = linux_autostart_display_name(identity, stable_id)
      linux_autostart_response(
        linux_autostart_set_bytes(
          @utf8.encode(stable_id[:], bom=false),
          @utf8.encode(display_name[:], bom=false),
          if enabled {
            1
          } else {
            0
          },
        ),
        "set",
      )
    }
    "association.protocol.register"
    | "association.file.register"
    | "association.protocol.unregister"
    | "association.file.unregister" =>
      linux_association_platform_response(
        request.operation,
        request.payload,
        identity,
      )
    "association.remove" => {
      let value = match
        @window_services.decode_association_unregister_payload(request.payload) {
        Ok(value) => value
        Err(message) => return Error(message)
      }
      if value.has_prefix("file:") {
        linux_association_platform_response(
          "association.file.unregister",
          @json.to_json(value[5:].to_owned()).stringify(),
          identity,
        )
      } else if value.has_prefix("scheme:") {
        linux_association_platform_response(
          "association.protocol.unregister",
          @json.to_json(value[7:].to_owned()).stringify(),
          identity,
        )
      } else {
        Error(
          "association request rejected: remove requires file: or scheme: prefix",
        )
      }
    }
    _ =>
      Unavailable(
        "Linux platform channel operation is not implemented: " +
        request.operation,
      )
  }
}
