///|
#borrow(tray_id, label, tooltip, actions_blob, icon_name, app_id)
extern "C" fn linux_tray_set_bytes(
  tray_id : Bytes,
  label : Bytes,
  tooltip : Bytes,
  actions_blob : Bytes,
  icon_name : Bytes,
  app_id : Bytes,
) -> Int32 = "moui_linux_tray_set"

///|
#borrow(tray_id)
extern "C" fn linux_tray_remove_bytes(tray_id : Bytes) -> Int32 = "moui_linux_tray_remove"

///|
#borrow(call_closure)
#owned(callback)
extern "C" fn linux_tray_events_install(
  call_closure : FuncRef[
    ((Bytes, Int32, Bytes) -> Unit, Bytes, Int32, Bytes) -> Unit,
  ],
  callback : (Bytes, Int32, Bytes) -> Unit,
) -> Int32 = "moui_linux_tray_events_install"

///|
fn linux_tray_event_kind(code : Int32) -> @services.TrayEventKind {
  match code {
    0 => Activated
    1 => SecondaryActivated
    2 => MenuOpened
    _ => Action
  }
}

///|
/// Install the GDBus StatusNotifierItem event bridge. The C side marshals
/// method calls through `g_idle_add` before invoking this callback.
pub fn install_linux_tray_events(source : @services.TrayEventSource) -> Bool {
  linux_tray_events_install(
    fn(callback, tray_id, kind, action_id) {
      callback(tray_id, kind, action_id)
    },
    (tray_id, kind, action_id) => {
      let id = @utf8.decode_lossy(tray_id[:], ignore_bom=false)
      let action = if action_id.length() == 0 {
        None
      } else {
        Some(@utf8.decode_lossy(action_id[:], ignore_bom=false))
      }
      ignore(
        source.publish(
          @services.TrayEvent::new(
            id~,
            kind=linux_tray_event_kind(kind),
            action_id=action,
          ),
        ),
      )
    },
  ) ==
  1
}
