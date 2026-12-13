///|
extern "C" fn macos_system_volume_read_bytes() -> Bytes = "moui_macos_system_volume_read"

///|
extern "C" fn macos_system_volume_set_level_bytes(
  level_percent : Int32,
) -> Bytes = "moui_macos_system_volume_set_level"

///|
extern "C" fn macos_system_volume_set_muted_bytes(muted : Int32) -> Bytes = "moui_macos_system_volume_set_muted"

///|
extern "C" fn macos_display_info_read_bytes() -> Bytes = "moui_macos_display_list_read"

///|
extern "C" fn macos_power_status_read_bytes() -> Bytes = "moui_macos_power_status_read"

///|
extern "C" fn macos_power_set_sleep_inhibited_bytes(inhibited : Int32) -> Bytes = "moui_macos_power_set_sleep_inhibited"

///|
fn macos_desktop_native_text(
  bytes : Bytes,
  unavailable~ : String,
) -> Result[String, String] {
  if bytes.length() == 0 {
    return Err(unavailable)
  }
  let text = @utf8.decode(bytes[:], ignore_bom=false) catch {
    _ => return Err("macOS native desktop service response is not valid UTF-8")
  }
  Ok(text)
}

///|
fn macos_system_volume_native_text(bytes : Bytes) -> Result[String, String] {
  macos_desktop_native_text(
    bytes,
    unavailable="macOS system volume requires a default CoreAudio output device with readable volume and mute properties",
  )
}

///|
fn macos_display_info_native_text(bytes : Bytes) -> Result[String, String] {
  macos_desktop_native_text(
    bytes,
    unavailable="macOS display information requires an active Aqua display with readable CoreGraphics geometry",
  )
}

///|
fn macos_power_native_text(bytes : Bytes) -> Result[String, String] {
  macos_desktop_native_text(
    bytes,
    unavailable="macOS power management requires readable IOKit AC/battery state",
  )
}

///|
fn dispatch_macos_system_volume_operation(
  operation : String,
  payload : String,
) -> @host.PlatformChannelResponse {
  @window_services.dispatch_system_volume_operation(
    operation,
    payload,
    () => macos_system_volume_native_text(macos_system_volume_read_bytes()),
    level_percent => {
      macos_system_volume_native_text(
        macos_system_volume_set_level_bytes(level_percent),
      )
    },
    muted => {
      macos_system_volume_native_text(
        macos_system_volume_set_muted_bytes(if muted { 1 } else { 0 }),
      )
    },
  )
}

///|
fn dispatch_macos_display_info_operation(
  payload : String,
) -> @host.PlatformChannelResponse {
  @window_services.dispatch_display_info_operation("display.list", payload, () => {
    macos_display_info_native_text(macos_display_info_read_bytes())
  })
}

///|
fn dispatch_macos_power_operation(
  operation : String,
  payload : String,
) -> @host.PlatformChannelResponse {
  @window_services.dispatch_power_operation(
    operation,
    payload,
    () => macos_power_native_text(macos_power_status_read_bytes()),
    inhibited => {
      macos_power_native_text(
        macos_power_set_sleep_inhibited_bytes(if inhibited { 1 } else { 0 }),
      )
    },
  )
}
