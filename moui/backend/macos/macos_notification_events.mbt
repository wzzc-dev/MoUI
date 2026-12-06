///|
#borrow(call_closure)
#owned(callback)
extern "C" fn macos_notification_events_install(
  call_closure : FuncRef[
    ((Bytes, Int32, Bytes) -> Unit, Bytes, Int32, Bytes) -> Unit,
  ],
  callback : (Bytes, Int32, Bytes) -> Unit,
) -> Int32 = "moui_macos_notification_events_install"

///|
fn macos_notification_event_kind(
  code : Int32,
) -> @services.NotificationEventKind {
  match code {
    0 => Opened
    2 => Dismissed
    _ => Action
  }
}

///|
/// Install the Objective-C delegate response bridge once. Events are handed to
/// the app-facing source on the main queue; invalid or late callbacks become
/// no-ops in `NotificationEventSource::publish`.
pub fn install_macos_notification_events(
  source : @services.NotificationEventSource,
) -> Bool {
  macos_notification_events_install(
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
            kind=macos_notification_event_kind(kind),
            action_id=action,
          ),
        ),
      )
    },
  ) ==
  1
}
