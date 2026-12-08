///|
/// Bounded power state. `battery_percent` is null only when the host has no
/// battery; a present battery without a readable 0..100 capacity fails the
/// query. `sleep_inhibited` reports only the inhibition held by this app, never
/// a system-global inhibitor.
#derive(Eq, Debug, ToJson)
pub(all) struct PowerStatus {
  on_ac : Bool
  battery_percent : Int32?
  sleep_inhibited : Bool
}

///|
pub extend PowerStatus with Debug::{to_repr}

///|
pub extend PowerStatus with Eq::{not_equal, equal}

///|
pub extend PowerStatus with ToJson::{to_json}

///|
pub fn PowerStatus::new(
  on_ac~ : Bool,
  battery_percent~ : Int32? = None,
  sleep_inhibited~ : Bool = false,
) -> PowerStatus {
  { on_ac, battery_percent, sleep_inhibited, }
}

///|
pub fn PowerStatus::is_valid(self : PowerStatus) -> Bool {
  match self.battery_percent {
    Some(value) => value >= 0 && value <= 100
    None => true
  }
}

///|
pub struct PowerServices {
  status_fn : () -> ServiceTask[PowerStatus]
  set_sleep_inhibited_fn : (Bool) -> ServiceTask[PowerStatus]
}

///|
pub fn PowerServices::new(
  status~ : () -> ServiceTask[PowerStatus] = () => {
    unavailable_task("power:status", "power management")
  },
  set_sleep_inhibited~ : (Bool) -> ServiceTask[PowerStatus] = _inhibited => {
    unavailable_task("power:set-sleep-inhibited", "power management")
  },
) -> PowerServices {
  { status_fn: status, set_sleep_inhibited_fn: set_sleep_inhibited, }
}

///|
pub fn PowerServices::status(self : PowerServices) -> ServiceTask[PowerStatus] {
  (self.status_fn)()
}

///|
pub fn PowerServices::set_sleep_inhibited(
  self : PowerServices,
  inhibited : Bool,
) -> ServiceTask[PowerStatus] {
  (self.set_sleep_inhibited_fn)(inhibited)
}
