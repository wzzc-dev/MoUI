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
#borrow(title, text, url)
extern "C" fn windows_share_open(
  title : Bytes,
  text : Bytes,
  url : Bytes,
) -> Int32 = "moui_windows_share_open"

///|
extern "C" fn windows_share_teardown(hwnd : UInt64) -> Unit = "moui_windows_share_teardown"

///|
#borrow(title, text)
extern "C" fn windows_print_text(title : Bytes, text : Bytes) -> Int32 = "moui_windows_print_text"

///|
extern "C" fn windows_system_info_read_bytes() -> Bytes = "moui_windows_system_info_read"

///|
extern "C" fn windows_system_volume_get_bytes() -> Bytes = "moui_windows_system_volume_get"

///|
extern "C" fn windows_system_volume_set_level_bytes(
  level_percent : Int32,
) -> Bytes = "moui_windows_system_volume_set_level"

///|
extern "C" fn windows_system_volume_set_muted_bytes(muted : Int32) -> Bytes = "moui_windows_system_volume_set_muted"

///|
extern "C" fn windows_display_info_read_bytes() -> Bytes = "moui_windows_display_info_read"

///|
extern "C" fn windows_power_status_read_bytes() -> Bytes = "moui_windows_power_status_read"

///|
extern "C" fn windows_power_set_sleep_inhibited_bytes(
  inhibited : Int32,
) -> Bytes = "moui_windows_power_set_sleep_inhibited"

///|
fn windows_native_response(
  bytes : Bytes,
  label : String,
) -> Result[String, String] {
  if bytes.length() == 0 {
    return Err(label + " native query returned no response")
  }
  let text = @utf8.decode(bytes[:], ignore_bom=false) catch {
    _ => return Err(label + " native response is not valid UTF-8")
  }
  Ok(text)
}

///|
fn windows_system_info_read() -> Result[String, String] {
  @window_services.decode_system_info_native_bytes(
    windows_system_info_read_bytes(),
  )
}

///|
fn windows_system_volume_get() -> Result[String, String] {
  windows_native_response(windows_system_volume_get_bytes(), "system-volume")
}

///|
fn windows_system_volume_set_level(
  level_percent : Int32,
) -> Result[String, String] {
  windows_native_response(
    windows_system_volume_set_level_bytes(level_percent),
    "system-volume",
  )
}

///|
fn windows_system_volume_set_muted(muted : Bool) -> Result[String, String] {
  windows_native_response(
    windows_system_volume_set_muted_bytes(if muted { 1 } else { 0 }),
    "system-volume",
  )
}

///|
fn windows_display_info_read() -> Result[String, String] {
  windows_native_response(windows_display_info_read_bytes(), "display-info")
}

///|
fn windows_power_status_read() -> Result[String, String] {
  windows_native_response(windows_power_status_read_bytes(), "power")
}

///|
fn windows_power_set_sleep_inhibited(
  inhibited : Bool,
) -> Result[String, String] {
  windows_native_response(
    windows_power_set_sleep_inhibited_bytes(if inhibited { 1 } else { 0 }),
    "power",
  )
}

///|
fn dispatch_windows_system_info_operation(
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
fn windows_window_state_read(key : String) -> Result[String?, String] {
  let key_bytes = @utf8.encode(key[:], bom=false)
  if windows_settings_has_value(key_bytes) == 0 {
    Ok(None)
  } else {
    Ok(
      Some(
        @utf8.decode_lossy(
          windows_settings_read_bytes(key_bytes)[:],
          ignore_bom=false,
        ),
      ),
    )
  }
}

///|
fn windows_window_state_write(
  key : String,
  value : String,
) -> Result[Unit, String] {
  if windows_settings_write_bytes(
      @utf8.encode(key[:], bom=false),
      @utf8.encode(value[:], bom=false),
    ) !=
    0 {
    Ok(())
  } else {
    Err(
      "window-state.write could not persist the snapshot to HKCU software\\MoUI",
    )
  }
}

///|
fn windows_window_state_remove(key : String) -> Result[Unit, String] {
  if windows_settings_remove_bytes(@utf8.encode(key[:], bom=false)) != 0 {
    Ok(())
  } else {
    Err(
      "window-state.remove could not remove the snapshot from HKCU software\\MoUI",
    )
  }
}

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
    "window-state.read" | "window-state.write" | "window-state.remove" => {
      let stable_id = @window_services.window_state_identity_stable_id(
        identity,
        @services.DesktopHostPlatform::Windows,
      )
      @window_services.dispatch_window_state_operation(
        request.operation,
        request.payload,
        stable_id,
        key => windows_window_state_read(key),
        (key, value) => windows_window_state_write(key, value),
        key => windows_window_state_remove(key),
      )
    }
    "system-info.read" =>
      dispatch_windows_system_info_operation(request, windows_system_info_read)
    "system-volume.get"
    | "system-volume.set-level"
    | "system-volume.set-muted" =>
      @window_services.dispatch_system_volume_operation(
        request.operation,
        request.payload,
        windows_system_volume_get,
        level => windows_system_volume_set_level(level),
        muted => windows_system_volume_set_muted(muted),
      )
    "display.list" =>
      @window_services.dispatch_display_info_operation(
        request.operation,
        request.payload,
        windows_display_info_read,
      )
    "power.status" | "power.set-sleep-inhibited" =>
      @window_services.dispatch_power_operation(
        request.operation,
        request.payload,
        windows_power_status_read,
        inhibited => windows_power_set_sleep_inhibited(inhibited),
      )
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
        windows_share_open(
          @utf8.encode(request.title[:], bom=false),
          @utf8.encode(request.text[:], bom=false),
          url,
        ) {
        1 => Ok("")
        -2 =>
          Error(
            "Windows share.open url must be an absolute URI accepted by Windows.Foundation.Uri",
          )
        -3 =>
          Unavailable(
            "Windows DataTransferManager interop is unavailable on this host",
          )
        -4 => Error("Windows share UI could not be presented")
        -1 =>
          Unavailable(
            "Windows share UI requires a visible MoUI window on the host message-pump/UI thread with a WinRT apartment available",
          )
        _ => Error("Windows share UI could not be presented")
      }
    }
    "print.document" => {
      let request = match
        @window_services.decode_print_request_payload(request.payload) {
        Ok(request) => request
        Err(message) => return Error(message)
      }
      match
        windows_print_text(
          @utf8.encode(request.title[:], bom=false),
          @utf8.encode(request.text[:], bom=false),
        ) {
        1 => Ok("")
        -2 =>
          Error(
            "Windows print dialog was cancelled; no print job was submitted",
          )
        -3 => Error("Windows print text is not valid UTF-8")
        -1 =>
          Unavailable(
            "Windows printing requires a visible MoUI window on the host message-pump/UI thread and a printer device context",
          )
        _ => Error("Windows print job could not be submitted")
      }
    }
    "tray.set" => {
      let item = match
        @window_services.decode_tray_item_payload(request.payload) {
        Ok(item) => item
        Err(message) => return Error(message)
      }
      let icon = match item.icon {
        Some(value) => @utf8.encode(value[:], bom=false)
        None => @utf8.encode(""[:], bom=false)
      }
      match
        windows_tray_set_bytes(
          @utf8.encode(item.id[:], bom=false),
          @utf8.encode(item.label[:], bom=false),
          @utf8.encode(item.tooltip[:], bom=false),
          @window_services.encode_tray_actions_blob(item.actions),
          icon,
        ) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Windows tray items must be set from the host message-pump thread after the tray event bridge is installed",
          )
        -2 => Unavailable("Windows does not support this tray item request")
        _ => Error("Windows tray item could not be created")
      }
    }
    "tray.remove" => {
      let id = match
        @window_services.decode_tray_remove_payload(request.payload) {
        Ok(id) => id
        Err(message) => return Error(message)
      }
      match windows_tray_remove_bytes(@utf8.encode(id[:], bom=false)) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Windows tray items must be removed from the host message-pump thread",
          )
        _ => Error("Windows tray item could not be removed")
      }
    }
    "global-shortcut.register" => {
      let shortcut = match
        @window_services.decode_global_shortcut_payload(request.payload) {
        Ok(shortcut) => shortcut
        Err(message) => return Error(message)
      }
      match windows_global_shortcut_register(shortcut) {
        1 => Ok("registered")
        2 => Ok("conflict")
        -1 =>
          Unavailable(
            "Windows global shortcuts must be registered from the host message-pump thread after the shortcut event bridge is installed",
          )
        -2 =>
          Error(
            "global shortcut registration rejected: Windows key or modifier is unsupported",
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
      match windows_global_shortcut_unregister(id) {
        1 => Ok("")
        -1 =>
          Unavailable(
            "Windows global shortcuts must be unregistered from the host message-pump thread",
          )
        -2 => Error("global shortcut unregistration rejected")
        _ => Error("global shortcut unregistration failed")
      }
    }
    "autostart.status" => {
      let value_name = match windows_autostart_value_name(identity) {
        Some(value) => value
        None => return Unavailable(windows_autostart_identity_message("status"))
      }
      windows_autostart_response(
        windows_autostart_status_bytes(@utf8.encode(value_name[:], bom=false)),
        "status",
      )
    }
    "autostart.set" => {
      let enabled = match
        @window_services.decode_autostart_set_payload(request.payload) {
        Ok(enabled) => enabled
        Err(message) => return Error(message)
      }
      let value_name = match windows_autostart_value_name(identity) {
        Some(value) => value
        None => return Unavailable(windows_autostart_identity_message("set"))
      }
      windows_autostart_response(
        windows_autostart_set_bytes(
          @utf8.encode(value_name[:], bom=false),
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
      windows_association_platform_response(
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
        windows_association_platform_response(
          "association.file.unregister",
          @json.to_json(value[5:].to_owned()).stringify(),
          identity,
        )
      } else if value.has_prefix("scheme:") {
        windows_association_platform_response(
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
        "Windows platform channel operation is not implemented: " +
        request.operation,
      )
  }
}
