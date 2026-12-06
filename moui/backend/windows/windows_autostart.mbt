///|
#borrow(value_name)
extern "C" fn windows_autostart_status_bytes(value_name : Bytes) -> Int32 = "moui_windows_autostart_status"

///|
#borrow(value_name)
extern "C" fn windows_autostart_set_bytes(
  value_name : Bytes,
  enabled : Int32,
) -> Int32 = "moui_windows_autostart_set"

///|
fn windows_autostart_response(
  code : Int32,
  operation : String,
) -> @host.PlatformChannelResponse {
  match code {
    1 => Ok("enabled")
    0 => Ok("disabled")
    2 => Ok("requires-approval")
    -1 =>
      Unavailable(
        "Windows login autostart could not access the current-user Run key",
      )
    -2 =>
      Error(
        "autostart request rejected: Windows current-user Run-key " +
        operation +
        " was rejected",
      )
    _ => Error("autostart " + operation + " failed")
  }
}

///|
fn windows_autostart_identity_message(operation : String) -> String {
  "Windows autostart " +
  operation +
  " requires AppIdentity.windows_aumid or a non-empty logical_id"
}
