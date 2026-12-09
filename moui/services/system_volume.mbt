///|
/// Bounded system output-volume snapshot. `level_percent` is always 0..100;
/// `muted` is the sink mute state. Hosts that cannot report both fields must
/// fail the whole query instead of returning a guessed or partial state.
#derive(Eq, Debug, ToJson)
pub(all) struct SystemVolumeState {
  level_percent : Int32
  muted : Bool
}

///|
pub extend SystemVolumeState with Debug::{to_repr}

///|
pub extend SystemVolumeState with Eq::{not_equal, equal}

///|
pub extend SystemVolumeState with ToJson::{to_json}

///|
pub fn SystemVolumeState::new(
  level_percent~ : Int32,
  muted~ : Bool,
) -> SystemVolumeState {
  { level_percent, muted, }
}

///|
pub fn SystemVolumeState::is_valid(self : SystemVolumeState) -> Bool {
  self.level_percent >= 0 && self.level_percent <= 100
}

///|
pub struct SystemVolumeServices {
  get_fn : () -> ServiceTask[SystemVolumeState]
  set_level_fn : (Int32) -> ServiceTask[SystemVolumeState]
  set_muted_fn : (Bool) -> ServiceTask[SystemVolumeState]
}

///|
pub fn SystemVolumeServices::new(
  get~ : () -> ServiceTask[SystemVolumeState] = () => {
    unavailable_task("system-volume:get", "system volume")
  },
  set_level~ : (Int32) -> ServiceTask[SystemVolumeState] = _level => {
    unavailable_task("system-volume:set-level", "system volume")
  },
  set_muted~ : (Bool) -> ServiceTask[SystemVolumeState] = _muted => {
    unavailable_task("system-volume:set-muted", "system volume")
  },
) -> SystemVolumeServices {
  { get_fn: get, set_level_fn: set_level, set_muted_fn: set_muted, }
}

///|
pub fn SystemVolumeServices::get(
  self : SystemVolumeServices,
) -> ServiceTask[SystemVolumeState] {
  (self.get_fn)()
}

///|
pub fn SystemVolumeServices::set_level(
  self : SystemVolumeServices,
  level_percent : Int32,
) -> ServiceTask[SystemVolumeState] {
  (self.set_level_fn)(level_percent)
}

///|
pub fn SystemVolumeServices::set_muted(
  self : SystemVolumeServices,
  muted : Bool,
) -> ServiceTask[SystemVolumeState] {
  (self.set_muted_fn)(muted)
}
