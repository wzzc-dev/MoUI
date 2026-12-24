///|
/// Whether the app successfully queued a quit request for the host tick.
///
/// `Queued` means a host handler is installed and will observe the request on
/// the next drain. `Unavailable` carries an explicit reason and guarantees that
/// no host exit will be fabricated.
#derive(Eq, Debug)
pub(all) enum QuitIntentOutcome {
  Queued
  Unavailable(String)
}

///|
pub extend QuitIntentOutcome with Debug::{to_repr}

///|
pub extend QuitIntentOutcome with Eq::{not_equal, equal}

///|
/// App-facing quit intent owned jointly by the composition root and host.
///
/// The composition root constructs one hosted source and passes the same value
/// to `app_environment` and the desktop host options. The host installs the
/// lifecycle exit handler once; app code only records intent. Until that
/// handler exists, `request()` fails closed with `Unavailable` so early
/// requests cannot claim an exit the host will never perform.
pub struct QuitIntentSource {
  priv mut host_handler : (() -> Unit)?
  priv mut pending : Bool
  priv hosted : Bool
}

///|
/// A source the composition root hands to a desktop host. It stays fail-closed
/// until that host installs its lifecycle handler.
pub fn QuitIntentSource::new() -> QuitIntentSource {
  { host_handler: None, pending: false, hosted: true, }
}

///|
/// A permanently unhosted source. Hosts that cannot honor app quit requests
/// keep this default and cannot install a handler retroactively.
pub fn QuitIntentSource::unavailable() -> QuitIntentSource {
  { host_handler: None, pending: false, hosted: false, }
}

///|
/// Install the host-owned exit handler. Installation succeeds once for a
/// hosted source; a second handler is rejected so lifecycle ownership cannot
/// silently change underneath a pending request.
pub fn QuitIntentSource::install_host_handler(
  self : QuitIntentSource,
  run : () -> Unit,
) -> Bool {
  if !self.hosted || self.host_handler is Some(_) {
    return false
  }
  self.host_handler = Some(run)
  true
}

///|
/// Whether the host has installed the lifecycle exit handler. App chrome can
/// query this before offering a quit affordance.
pub fn QuitIntentSource::handler_installed(self : QuitIntentSource) -> Bool {
  self.host_handler is Some(_)
}

///|
/// Record a quit request for the host's next tick.
///
/// Repeated requests coalesce into one pending exit. No callback runs here;
/// only the host's `drain()` applies lifecycle state and stops the event loop.
pub fn QuitIntentSource::request(self : QuitIntentSource) -> QuitIntentOutcome {
  if self.host_handler is Some(_) {
    self.pending = true
    Queued
  } else if self.hosted {
    Unavailable("quit handler is not installed")
  } else {
    Unavailable("quit intent is unavailable on this host")
  }
}

///|
/// Drain one pending quit request on the host tick, invoking the installed
/// handler exactly once. Returns `false` when nothing ran, including unhosted
/// or handler-less sources.
pub fn QuitIntentSource::drain(self : QuitIntentSource) -> Bool {
  match self.host_handler {
    Some(run) =>
      if self.pending {
        self.pending = false
        run()
        true
      } else {
        false
      }
    None => false
  }
}
