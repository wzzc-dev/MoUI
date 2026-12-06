///|
#borrow(shortcut_id)
extern "C" fn macos_global_shortcut_register_bytes(
  shortcut_id : Bytes,
  key_code : Int32,
  modifier_mask : Int32,
) -> Int32 = "moui_macos_global_shortcut_register"

///|
#borrow(shortcut_id)
extern "C" fn macos_global_shortcut_unregister_bytes(
  shortcut_id : Bytes,
) -> Int32 = "moui_macos_global_shortcut_unregister"

///|
#borrow(call_closure)
#owned(callback)
extern "C" fn macos_global_shortcut_events_install(
  call_closure : FuncRef[((Bytes) -> Unit, Bytes) -> Unit],
  callback : (Bytes) -> Unit,
) -> Int32 = "moui_macos_global_shortcut_events_install"

///|
/// Install the Carbon hot-key event bridge once. Carbon delivers
/// `kEventHotKeyPressed` on the main application event loop; invalid or late
/// callbacks become no-ops in `GlobalShortcutEventSource`.
pub fn install_macos_global_shortcut_events(
  source : @services.GlobalShortcutEventSource,
) -> Bool {
  macos_global_shortcut_events_install(
    fn(callback, shortcut_id) { callback(shortcut_id) },
    shortcut_id => {
      let id = @utf8.decode_lossy(shortcut_id[:], ignore_bom=false)
      ignore(source.publish(@services.GlobalShortcutEvent::new(id~)))
    },
  ) ==
  1
}

///|
fn macos_global_shortcut_register(shortcut : @services.GlobalShortcut) -> Int32 {
  match macos_global_shortcut_key_code(shortcut.shortcut.key) {
    Some(key_code) =>
      macos_global_shortcut_register_bytes(
        @utf8.encode(shortcut.id[:], bom=false),
        key_code,
        macos_global_shortcut_modifier_mask(shortcut.shortcut.modifiers),
      )
    None => -2
  }
}

///|
fn macos_global_shortcut_unregister(id : String) -> Int32 {
  macos_global_shortcut_unregister_bytes(@utf8.encode(id[:], bom=false))
}
