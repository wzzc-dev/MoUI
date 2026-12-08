///|
extern "C" fn linux_system_volume_read_native() -> Bytes = "moui_linux_system_volume_read"

///|
extern "C" fn linux_system_volume_set_level_native(
  level_percent : Int32,
) -> Int32 = "moui_linux_system_volume_set_level"

///|
extern "C" fn linux_system_volume_set_muted_native(muted : Int32) -> Int32 = "moui_linux_system_volume_set_muted"

///|
extern "C" fn linux_display_list_read_native() -> Bytes = "moui_linux_display_list_read"

///|
extern "C" fn linux_power_status_read_native() -> Bytes = "moui_linux_power_status_read"

///|
extern "C" fn linux_power_set_sleep_inhibited_native(
  inhibited : Int32,
) -> Int32 = "moui_linux_power_set_sleep_inhibited"

///|
fn linux_system_extras_native_text(
  bytes : Bytes,
  unavailable~ : String,
) -> Result[String, String] {
  if bytes.length() == 0 {
    return Err(unavailable)
  }
  let text = @utf8.decode(bytes[:], ignore_bom=false) catch {
    _ => return Err("Linux native desktop service response is not valid UTF-8")
  }
  Ok(text)
}

///|
fn linux_system_volume_native_text(bytes : Bytes) -> Result[String, String] {
  linux_system_extras_native_text(
    bytes,
    unavailable="Linux system volume requires a reachable PulseAudio-compatible server; no native response was returned",
  )
}

///|
fn linux_display_native_text(bytes : Bytes) -> Result[String, String] {
  linux_system_extras_native_text(
    bytes,
    unavailable="Linux display information requires a live Wayland or X11 display server; no native response was returned",
  )
}

///|
fn linux_power_native_text(bytes : Bytes) -> Result[String, String] {
  linux_system_extras_native_text(
    bytes,
    unavailable="Linux power management requires readable /sys/class/power_supply entries; no native response was returned",
  )
}

///|
fn linux_system_volume_native_set_error(code : Int32) -> String {
  if code == -1 {
    "Linux system volume requires a reachable PulseAudio-compatible server"
  } else {
    "Linux system volume backend rejected the requested change"
  }
}

///|
fn dispatch_linux_system_volume_operation_with(
  operation : String,
  payload : String,
  read~ : () -> Bytes,
  set_level~ : (Int32) -> Int32,
  set_muted~ : (Bool) -> Int32,
) -> @host.PlatformChannelResponse {
  @window_services.dispatch_system_volume_operation(
    operation,
    payload,
    () => linux_system_volume_native_text(read()),
    level_percent => {
      let code = set_level(level_percent)
      if code != 1 {
        return Err(linux_system_volume_native_set_error(code))
      }
      linux_system_volume_native_text(read())
    },
    muted => {
      let code = set_muted(muted)
      if code != 1 {
        return Err(linux_system_volume_native_set_error(code))
      }
      linux_system_volume_native_text(read())
    },
  )
}

///|
fn dispatch_linux_system_volume_operation(
  operation : String,
  payload : String,
) -> @host.PlatformChannelResponse {
  dispatch_linux_system_volume_operation_with(
    operation,
    payload,
    read=() => linux_system_volume_read_native(),
    set_level=level_percent => {
      linux_system_volume_set_level_native(level_percent)
    },
    set_muted=muted => {
      linux_system_volume_set_muted_native(if muted { 1 } else { 0 })
    },
  )
}

///|
fn dispatch_linux_display_info_operation_with(
  payload : String,
  read~ : () -> Bytes,
) -> @host.PlatformChannelResponse {
  @window_services.dispatch_display_info_operation("display.list", payload, () => {
    linux_display_native_text(read())
  })
}

///|
fn dispatch_linux_display_info_operation(
  payload : String,
) -> @host.PlatformChannelResponse {
  dispatch_linux_display_info_operation_with(payload, read=() => {
    linux_display_list_read_native()
  })
}

///|
fn dispatch_linux_power_operation_with(
  operation : String,
  payload : String,
  read~ : () -> Bytes,
  set_sleep_inhibited~ : (Bool) -> Int32,
) -> @host.PlatformChannelResponse {
  @window_services.dispatch_power_operation(
    operation,
    payload,
    () => linux_power_native_text(read()),
    inhibited => {
      let code = set_sleep_inhibited(inhibited)
      if code != 1 {
        return Err(
          if code == -1 {
            "Linux sleep inhibition requires a D-Bus system-bus login1 Inhibit call and permission to hold its file descriptor"
          } else {
            "Linux sleep inhibition backend rejected the requested change"
          },
        )
      }
      let text = match linux_power_native_text(read()) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      match @window_services.decode_power_status_response(text) {
        Ok(status) =>
          if status.sleep_inhibited != inhibited {
            Err(
              "Linux sleep inhibition read-back does not match the requested local inhibition state",
            )
          } else {
            Ok(text)
          }
        Err(message) => Err(message)
      }
    },
  )
}

///|
fn dispatch_linux_power_operation(
  operation : String,
  payload : String,
) -> @host.PlatformChannelResponse {
  dispatch_linux_power_operation_with(
    operation,
    payload,
    read=() => linux_power_status_read_native(),
    set_sleep_inhibited=inhibited => {
      linux_power_set_sleep_inhibited_native(if inhibited { 1 } else { 0 })
    },
  )
}
