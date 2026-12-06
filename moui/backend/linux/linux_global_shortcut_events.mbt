///|
#borrow(shortcut_id, trigger)
extern "C" fn linux_global_shortcut_register_bytes(
  shortcut_id : Bytes,
  trigger : Bytes,
) -> Int32 = "moui_linux_global_shortcut_register"

///|
#borrow(shortcut_id)
extern "C" fn linux_global_shortcut_unregister_bytes(
  shortcut_id : Bytes,
) -> Int32 = "moui_linux_global_shortcut_unregister"

///|
#borrow(call_closure)
#owned(callback)
extern "C" fn linux_global_shortcut_events_install(
  call_closure : FuncRef[((Bytes) -> Unit, Bytes) -> Unit],
  callback : (Bytes) -> Unit,
) -> Int32 = "moui_linux_global_shortcut_events_install"

///|
/// Install the portal `Activated` signal bridge. The C side queues callbacks
/// through `g_idle_add` so publication stays on the host main loop.
pub fn install_linux_global_shortcut_events(
  source : @services.GlobalShortcutEventSource,
) -> Bool {
  linux_global_shortcut_events_install(
    fn(callback, shortcut_id) { callback(shortcut_id) },
    shortcut_id => {
      let id = @utf8.decode_lossy(shortcut_id[:], ignore_bom=false)
      ignore(source.publish(@services.GlobalShortcutEvent::new(id~)))
    },
  ) ==
  1
}

///|
fn linux_global_shortcut_register(shortcut : @services.GlobalShortcut) -> Int32 {
  match linux_global_shortcut_trigger(shortcut) {
    Some(trigger) =>
      linux_global_shortcut_register_bytes(
        @utf8.encode(shortcut.id[:], bom=false),
        @utf8.encode(trigger[:], bom=false),
      )
    None => -2
  }
}

///|
fn linux_global_shortcut_unregister(id : String) -> Int32 {
  linux_global_shortcut_unregister_bytes(@utf8.encode(id[:], bom=false))
}
