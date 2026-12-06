///|
#borrow(call_closure)
#owned(callback)
extern "C" fn linux_notification_events_install(
  call_closure : FuncRef[
    ((Bytes, Int32, Bytes) -> Unit, Bytes, Int32, Bytes) -> Unit,
  ],
  callback : (Bytes, Int32, Bytes) -> Unit,
) -> Int32 = "moui_linux_notification_events_install"

///|
fn linux_notification_event_kind(
  code : Int32,
) -> @services.NotificationEventKind {
  match code {
    0 => Opened
    2 => Dismissed
    _ => Action
  }
}

///|
pub fn install_linux_notification_events(
  source : @services.NotificationEventSource,
) -> Bool {
  linux_notification_events_install(
    fn(callback, notification_id, kind, action_id) {
      callback(notification_id, kind, action_id)
    },
    (notification_id, kind, action_id) => {
      let id = @utf8.decode_lossy(notification_id[:], ignore_bom=false)
      let action = if action_id.length() == 0 {
        None
      } else {
        Some(@utf8.decode_lossy(action_id[:], ignore_bom=false))
      }
      ignore(
        source.publish(
          @services.NotificationEvent::new(
            id~,
            kind=linux_notification_event_kind(kind),
            action_id=action,
          ),
        ),
      )
    },
  ) ==
  1
}
