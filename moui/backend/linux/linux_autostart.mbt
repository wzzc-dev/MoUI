///|
#borrow(stable_id)
extern "C" fn linux_autostart_status_bytes(stable_id : Bytes) -> Int32 = "moui_linux_autostart_status"

///|
#borrow(stable_id, display_name)
extern "C" fn linux_autostart_set_bytes(
  stable_id : Bytes,
  display_name : Bytes,
  enabled : Int32,
) -> Int32 = "moui_linux_autostart_set"

///|
fn linux_autostart_response(
  code : Int32,
  operation : String,
) -> @host.PlatformChannelResponse {
  match code {
    1 => Ok("enabled")
    0 => Ok("disabled")
    2 => Ok("requires-approval")
    -1 => Unavailable("Linux login autostart could not resolve /proc/self/exe")
    -2 =>
      Error(
        "autostart request rejected: Linux XDG desktop-entry " +
        operation +
        " was rejected",
      )
    _ => Error("autostart " + operation + " failed")
  }
}

///|
fn linux_autostart_channel_stable_id(
  identity : @services.AppIdentity?,
) -> Result[String, @host.PlatformChannelResponse] {
  let stable_id = match linux_autostart_identity_stable_id(identity) {
    Some(value) => value
    None =>
      return Err(
        Unavailable(
          "Linux autostart requires AppIdentity.linux_desktop_id or a non-empty logical_id",
        ),
      )
  }
  if !linux_autostart_valid_stable_id(stable_id) {
    return Err(
      Error(
        "autostart request rejected: Linux stable id must match [A-Za-z0-9._-]+ and must not contain '/', '..', or a leading '.'",
      ),
    )
  }
  Ok(stable_id)
}

///|
fn linux_autostart_display_name(
  identity : @services.AppIdentity?,
  stable_id : String,
) -> String {
  match identity {
    Some(value) if value.logical_id.trim().to_owned() != "" =>
      linux_autostart_clean_name(value.logical_id)
    _ => stable_id
  }
}
