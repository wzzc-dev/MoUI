///|
#borrow(tray_id, label, tooltip, actions_blob, icon)
extern "C" fn macos_tray_set_bytes(
  tray_id : Bytes,
  label : Bytes,
  tooltip : Bytes,
  actions_blob : Bytes,
  icon : Bytes,
) -> Int32 = "moui_macos_tray_set"

///|
#borrow(tray_id)
extern "C" fn macos_tray_remove_bytes(tray_id : Bytes) -> Int32 = "moui_macos_tray_remove"

///|
#borrow(call_closure)
#owned(callback)
extern "C" fn macos_tray_events_install(
  call_closure : FuncRef[
    ((Bytes, Int32, Bytes) -> Unit, Bytes, Int32, Bytes) -> Unit,
  ],
  callback : (Bytes, Int32, Bytes) -> Unit,
) -> Int32 = "moui_macos_tray_events_install"

///|
fn macos_tray_event_kind(code : Int32) -> @services.TrayEventKind {
  match code {
    0 => Activated
    1 => SecondaryActivated
    2 => MenuOpened
    _ => Action
  }
}

///|
/// Install the AppKit status-item bridge once. Callbacks run on the main
/// thread; invalid or late callbacks become no-ops in `TrayEventSource`.
pub fn install_macos_tray_events(source : @services.TrayEventSource) -> Bool {
  macos_tray_events_install(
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
            kind=macos_tray_event_kind(kind),
            action_id=action,
          ),
        ),
      )
    },
  ) ==
  1
}
