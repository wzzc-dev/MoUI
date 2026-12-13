///|
#borrow(identifier, title, body, actions)
extern "C" fn macos_notification_send(
  identifier : Bytes,
  title : Bytes,
  body : Bytes,
  actions : Bytes,
) -> Int32 = "moui_macos_notification_send"

///|
#borrow(identifier)
extern "C" fn macos_notification_cancel(identifier : Bytes) -> Int32 = "moui_macos_notification_cancel"

///|
#borrow(kind)
extern "C" fn macos_permission_request(kind : Bytes) -> Int32 = "moui_macos_permission_request"

///|
#borrow(title, text, url)
extern "C" fn macos_share_open(
  title : Bytes,
  text : Bytes,
  url : Bytes,
) -> Int32 = "moui_macos_share_open"

///|
#borrow(title, text)
extern "C" fn macos_print_text(title : Bytes, text : Bytes) -> Int32 = "moui_macos_print_text"

///|
extern "C" fn macos_system_info_read_bytes() -> Bytes = "moui_macos_system_info_read"

///|
fn macos_system_info_read() -> Result[String, String] {
  @window_services.decode_system_info_native_bytes(
    macos_system_info_read_bytes(),
  )
}

///|
fn dispatch_macos_system_info_operation(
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
fn macos_window_state_read(key : String) -> Result[String?, String] {
  let key_bytes = @utf8.encode(key[:], bom=false)
  if macos_settings_has_value(key_bytes) == 0 {
    Ok(None)
  } else {
    Ok(
      Some(
        @utf8.decode_lossy(
          macos_settings_read_bytes(key_bytes)[:],
          ignore_bom=false,
        ),
      ),
    )
  }
}

///|
fn macos_window_state_write(
  key : String,
  value : String,
) -> Result[Unit, String] {
  if macos_settings_write_bytes(
      @utf8.encode(key[:], bom=false),
      @utf8.encode(value[:], bom=false),
    ) !=
    0 {
    Ok(())
  } else {
    Err("window-state.write could not persist the snapshot to NSUserDefaults")
  }
}

///|
fn macos_window_state_remove(key : String) -> Result[Unit, String] {
  if macos_settings_remove_bytes(@utf8.encode(key[:], bom=false)) != 0 {
    Ok(())
  } else {
    Err("window-state.remove could not remove the snapshot from NSUserDefaults")
  }
}

///|
/// macOS `PlatformChannel` dispatch for the platform services that have a
/// native implementation. Other operations stay explicitly unavailable.
pub fn dispatch_macos_platform_channel(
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
        Some(Array(values)) => {
          for value in values {
            let action_fields = match value {
              Object(fields) => fields
              _ =>
                return Error("notification.send actions must contain objects")
            }
            let action_id = match action_fields.get("id") {
              Some(String(value)) if value.trim().to_owned() != "" => value
              _ =>
                return Error(
                  "notification.send action is missing a non-empty id",
                )
            }
            let action_label = match action_fields.get("label") {
              Some(String(value)) if value.trim().to_owned() != "" => value
              _ =>
                return Error(
                  "notification.send action is missing a non-empty label",
                )
            }
            let _ = (action_id, action_label)
          }
          @json.Json::array(values).stringify()
        }
        Some(_) => return Error("notification.send actions must be an array")
        None => "[]"
      }
      match
        macos_notification_send(
          @utf8.encode(id[:], bom=false),
          @utf8.encode(title[:], bom=false),
          @utf8.encode(body[:], bom=false),
          @utf8.encode(actions[:], bom=false),
        ) {
        1 => Ok("")
        -2 => Error("macOS notification permission is not granted")
        2 =>
          Error(
            "macOS notification permission is pending; retry after responding",
          )
        -1 =>
          Unavailable(
            "macOS notifications require an app bundle; use `moui run macos` or `moui package macos`",
          )
        _ => Error("macOS notification delivery failed")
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
      match macos_notification_cancel(@utf8.encode(id[:], bom=false)) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "macOS notifications require an app bundle; use `moui run macos` or `moui package macos`",
          )
        _ => Error("macOS notification cancel failed")
      }
    }
    "permission.request" => {
      let parsed = @json.parse(request.payload) catch {
        _ => return Error("permission.request payload is not valid JSON")
      }
      let kind = match parsed {
        String(value) => value
        _ => return Error("permission.request payload must be a string")
      }
      match macos_permission_request(@utf8.encode(kind[:], bom=false)) {
        1 => Ok("granted")
        0 => Ok("denied")
        -1 =>
          Unavailable(
            "macOS permission requests require an app bundle; use `moui run macos` or `moui package macos`",
          )
        _ => Ok("restricted")
      }
    }
    "window-state.read" | "window-state.write" | "window-state.remove" => {
      let stable_id = @window_services.window_state_identity_stable_id(
        identity,
        @services.DesktopHostPlatform::Macos,
      )
      @window_services.dispatch_window_state_operation(
        request.operation,
        request.payload,
        stable_id,
        key => macos_window_state_read(key),
        (key, value) => macos_window_state_write(key, value),
        key => macos_window_state_remove(key),
      )
    }
    "system-info.read" =>
      dispatch_macos_system_info_operation(request, macos_system_info_read)
    "system-volume.get"
    | "system-volume.set-level"
    | "system-volume.set-muted" =>
      dispatch_macos_system_volume_operation(request.operation, request.payload)
    "display.list" => dispatch_macos_display_info_operation(request.payload)
    "power.status" | "power.set-sleep-inhibited" =>
      dispatch_macos_power_operation(request.operation, request.payload)
    "share.open" => {
      let request = match
        @window_services.decode_share_request_payload(request.payload) {
        Ok(request) => request
        Err(message) => return Error(message)
      }
      let url = match request.url {
        Some(value) => @utf8.encode(value[:], bom=false)
        None => @utf8.encode(""[:], bom=false)
      }
      match
        macos_share_open(
          @utf8.encode(request.title[:], bom=false),
          @utf8.encode(request.text[:], bom=false),
          url,
        ) {
        1 => Ok("")
        -3 =>
          Error("macOS share.open url must be an absolute URL with a scheme")
        -4 => Error("macOS share.open has no non-empty share item")
        -2 =>
          Unavailable(
            "macOS share UI requires a key or main window with a visible content view on the AppKit main thread",
          )
        _ => Error("macOS share UI could not be presented")
      }
    }
    "print.document" => {
      let request = match
        @window_services.decode_print_request_payload(request.payload) {
        Ok(request) => request
        Err(message) => return Error(message)
      }
      match
        macos_print_text(
          @utf8.encode(request.title[:], bom=false),
          @utf8.encode(request.text[:], bom=false),
        ) {
        1 => Ok("")
        -2 =>
          Unavailable(
            "macOS printing requires a visible key or main window on the AppKit main thread",
          )
        _ => Error("macOS print operation could not be presented")
      }
    }
    "tray.set" => {
      let item = match
        @window_services.decode_tray_item_payload(request.payload) {
        Ok(item) => item
        Err(message) => return Error(message)
      }
      let tooltip = @utf8.encode(item.tooltip[:], bom=false)
      let icon = match item.icon {
        Some(value) => @utf8.encode(value[:], bom=false)
        None => @utf8.encode(""[:], bom=false)
      }
      let actions = @window_services.encode_tray_actions_blob(item.actions)
      match
        macos_tray_set_bytes(
          @utf8.encode(item.id[:], bom=false),
          @utf8.encode(item.label[:], bom=false),
          tooltip,
          actions,
          icon,
        ) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "macOS tray items require a running NSApplication; use `moui run macos` or `moui package macos`",
          )
        -2 => Unavailable("macOS does not support this tray item request")
        _ => Error("macOS tray item could not be created")
      }
    }
    "tray.remove" => {
      let id = match
        @window_services.decode_tray_remove_payload(request.payload) {
        Ok(id) => id
        Err(message) => return Error(message)
      }
      match macos_tray_remove_bytes(@utf8.encode(id[:], bom=false)) {
        1 => Ok("")
        -1 =>
          Unavailable("macOS tray items are unavailable without NSApplication")
        _ => Error("macOS tray item could not be removed")
      }
    }
    "global-shortcut.register" => {
      let shortcut = match
        @window_services.decode_global_shortcut_payload(request.payload) {
        Ok(shortcut) => shortcut
        Err(message) => return Error(message)
      }
      match macos_global_shortcut_register(shortcut) {
        1 => Ok("registered")
        2 => Ok("conflict")
        -1 =>
          Unavailable(
            "macOS global shortcuts require a running NSApplication; use `moui run macos` or `moui package macos`",
          )
        -2 =>
          Error(
            "global shortcut registration rejected: macOS key or modifier is unsupported",
          )
        _ => Error("global shortcut registration failed")
      }
    }
    "global-shortcut.unregister" => {
      let id = match
        @window_services.decode_global_shortcut_unregister_payload(
          request.payload,
        ) {
        Ok(id) => id
        Err(message) => return Error(message)
      }
      match macos_global_shortcut_unregister(id) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "macOS global shortcuts require a running NSApplication; use `moui run macos` or `moui package macos`",
          )
        -2 => Error("global shortcut unregistration rejected")
        _ => Error("global shortcut unregistration failed")
      }
    }
    "autostart.status" =>
      macos_autostart_response(macos_autostart_status_code(), "status")
    "autostart.set" => {
      let enabled = match
        @window_services.decode_autostart_set_payload(request.payload) {
        Ok(enabled) => enabled
        Err(message) => return Error(message)
      }
      macos_autostart_response(
        macos_autostart_set_code(if enabled { 1 } else { 0 }),
        "set",
      )
    }
    "association.protocol.register"
    | "association.file.register"
    | "association.protocol.unregister"
    | "association.file.unregister" =>
      macos_association_platform_response(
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
        macos_association_platform_response(
          "association.file.unregister",
          @json.to_json(value[5:].to_owned()).stringify(),
          identity,
        )
      } else if value.has_prefix("scheme:") {
        macos_association_platform_response(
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
        "macOS platform channel operation is not implemented: " +
        request.operation,
      )
  }
}
