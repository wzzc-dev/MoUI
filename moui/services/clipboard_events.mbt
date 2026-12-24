///|
/// Neutral clipboard payload category. `Other` covers formats the host cannot
/// classify without inventing text or image metadata.
#derive(Eq, Debug, ToJson)
pub(all) enum ClipboardChangeKind {
  Text
  Image
  Other
}

///|
pub extend ClipboardChangeKind with Debug::{to_repr}

///|
pub extend ClipboardChangeKind with Eq::{not_equal, equal}

///|
pub extend ClipboardChangeKind with ToJson::{to_json}

///|
/// A clipboard-change notification. `text` and `mime_type` are optional
/// metadata because some hosts cannot expose the payload without a separate
/// read; apps must treat them as advisory snapshots from the event callback.
#derive(Eq, Debug, ToJson)
pub(all) struct ClipboardChangeEvent {
  kind : ClipboardChangeKind
  text : String?
  mime_type : String?
}

///|
pub extend ClipboardChangeEvent with Debug::{to_repr}

///|
pub extend ClipboardChangeEvent with Eq::{not_equal, equal}

///|
pub extend ClipboardChangeEvent with ToJson::{to_json}

///|
pub fn ClipboardChangeEvent::new(
  kind~ : ClipboardChangeKind,
  text~ : String? = None,
  mime_type~ : String? = None,
) -> ClipboardChangeEvent {
  { kind, text, mime_type, }
}

///|
/// Reject malformed optional metadata while allowing hosts to omit text or
/// format information. Empty text is valid because an empty text clipboard is
/// a real clipboard state.
pub fn ClipboardChangeEvent::is_valid(self : ClipboardChangeEvent) -> Bool {
  match self.mime_type {
    Some(value) => value.trim().to_owned() != ""
    None => true
  }
}

///|
/// Whether the host can actually observe clipboard changes. `Unavailable`
/// carries an explicit reason so app code can choose a documented polling
/// fallback without the event path silently polling for it.
#derive(Eq, Debug)
pub(all) enum ClipboardChangeAvailability {
  Available
  Unavailable(String)
}

///|
pub extend ClipboardChangeAvailability with Debug::{to_repr}

///|
pub extend ClipboardChangeAvailability with Eq::{not_equal, equal}

///|
priv struct ClipboardChangeEventHandler {
  token : Int32
  handle : (ClipboardChangeEvent) -> Unit
}

///|
/// Push source populated by a platform composition root that installed a real
/// native clipboard-change listener. Hosts without such a listener keep the
/// fail-closed default and report `Unavailable`.
pub struct ClipboardChangeEventSource {
  priv mut availability_value : ClipboardChangeAvailability
  priv mut next_token : Int32
  priv mut handlers : Array[ClipboardChangeEventHandler]
}

///|
fn clipboard_change_unavailable_reason(reason : String) -> String {
  if reason.trim().to_owned() == "" {
    "clipboard change notifications are unavailable on this host"
  } else {
    reason
  }
}

///|
/// Fail-closed default for hosts that did not wire clipboard notifications.
pub fn ClipboardChangeEventSource::new() -> ClipboardChangeEventSource {
  ClipboardChangeEventSource::unavailable()
}

///|
/// Observable source for a composition root that owns a native listener.
pub fn ClipboardChangeEventSource::available() -> ClipboardChangeEventSource {
  { availability_value: Available, next_token: 1, handlers: [], }
}

///|
/// Explicit unavailable status, normalized to a non-empty reason.
pub fn ClipboardChangeEventSource::unavailable(
  reason~ : String = "clipboard change notifications are unavailable on this host",
) -> ClipboardChangeEventSource {
  {
    availability_value: Unavailable(clipboard_change_unavailable_reason(reason)),
    next_token: 1,
    handlers: [],
  }
}

///|
pub fn ClipboardChangeEventSource::availability(
  self : ClipboardChangeEventSource,
) -> ClipboardChangeAvailability {
  self.availability_value
}

///|
/// Composition roots update availability after native listener installation.
/// Blank unavailable reasons normalize to the standard fail-closed message.
pub fn ClipboardChangeEventSource::set_availability(
  self : ClipboardChangeEventSource,
  availability : ClipboardChangeAvailability,
) -> Unit {
  self.availability_value = match availability {
    Available => Available
    Unavailable(reason) =>
      Unavailable(clipboard_change_unavailable_reason(reason))
  }
}

///|
/// Publish a valid event only when the host reported an observable listener.
/// This path never calls clipboard read tasks or schedules polling.
pub fn ClipboardChangeEventSource::publish(
  self : ClipboardChangeEventSource,
  event : ClipboardChangeEvent,
) -> Int32 {
  if !event.is_valid() || self.availability_value is Unavailable(_) {
    return 0
  }
  let handlers = self.handlers.copy()
  for handler in handlers {
    (handler.handle)(event)
  }
  handlers.length()
}

///|
pub fn ClipboardChangeEventSource::active_handler_count(
  self : ClipboardChangeEventSource,
) -> Int32 {
  self.handlers.length()
}

///|
/// Subscribe to host clipboard changes. Unavailable hosts install no handler
/// and return no cleanup, preserving the explicit availability query instead
/// of simulating events by polling `ClipboardServices.read_text`.
pub fn[Msg] ClipboardChangeEventSource::subscription(
  self : ClipboardChangeEventSource,
  map~ : (ClipboardChangeEvent) -> Msg,
  key~ : String = "app:clipboard-change-events",
  label~ : String = "Clipboard change events",
) -> @core.Subscription[Msg] {
  @core.Subscription::listen(key~, label~, kind="clipboard-change-event", start=dispatch => {
    match self.availability_value {
      Unavailable(_) => None
      Available => {
        let token = self.next_token
        self.next_token = self.next_token + 1
        self.handlers.push({ token, handle: event => dispatch(map(event)), })
        Some(() => {
          self.handlers = self.handlers.filter(handler => handler.token != token)
        })
      }
    }
  })
}
