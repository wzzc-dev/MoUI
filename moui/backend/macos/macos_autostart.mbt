///|
extern "C" fn macos_autostart_status_code() -> Int32 = "moui_macos_autostart_status"

///|
extern "C" fn macos_autostart_set_code(enabled : Int32) -> Int32 = "moui_macos_autostart_set"

///|
fn macos_autostart_response(
  code : Int32,
  operation : String,
) -> @host.PlatformChannelResponse {
  match code {
    1 => Ok("enabled")
    0 => Ok("disabled")
    2 => Ok("requires-approval")
    -1 =>
      Unavailable(
        "macOS login autostart requires a main-thread call from a macOS 13+ .app bundle",
      )
    -2 =>
      Error(
        "autostart request rejected: macOS login-item " +
        operation +
        " was rejected",
      )
    _ => Error("autostart " + operation + " failed")
  }
}
