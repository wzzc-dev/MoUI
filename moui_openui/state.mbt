///|
/// The state store is flat, keyed by the source spelling (`$query`). Host
/// persisted values are marked as user-owned so defaults never overwrite
/// them. Reparsing never deletes keys.
pub(all) struct OpenUiStateStore {
  values : Map[String, OpenUiValue]
  defaults : Map[String, OpenUiValue]
  user_owned : Map[String, Bool]
}

///|
pub fn OpenUiStateStore::new(
  persisted~ : Map[String, OpenUiValue] = Map([]),
) -> OpenUiStateStore {
  let values : Map[String, OpenUiValue] = Map([])
  let user_owned : Map[String, Bool] = Map([])
  for key, value in persisted {
    values.set(key, value)
    user_owned.set(key, true)
  }
  { values, defaults: Map([]), user_owned, }
}

///|
pub fn OpenUiStateStore::get(
  self : OpenUiStateStore,
  name : String,
) -> OpenUiValue {
  match self.values.get(name) {
    Some(value) => value
    None => OpenUiValue::Null
  }
}

///|
pub fn OpenUiStateStore::get_optional(
  self : OpenUiStateStore,
  name : String,
) -> OpenUiValue? {
  self.values.get(name)
}

///|
pub fn OpenUiStateStore::set(
  self : OpenUiStateStore,
  name : String,
  value : OpenUiValue,
) -> Unit {
  self.values.set(name, value)
  self.user_owned.set(name, true)
}

///|
pub fn OpenUiStateStore::reset(self : OpenUiStateStore, name : String) -> Unit {
  let value = match self.defaults.get(name) {
    Some(default) => default
    None => OpenUiValue::Null
  }
  self.values.set(name, value)
  self.user_owned.set(name, true)
}

///|
pub fn OpenUiStateStore::ensure_default(
  self : OpenUiStateStore,
  name : String,
  value : OpenUiValue,
) -> Unit {
  self.defaults.set(name, value)
  if !self.user_owned.get(name).unwrap_or(false) {
    self.values.set(name, value)
  }
}

///|
pub fn OpenUiStateStore::default_for(
  self : OpenUiStateStore,
  name : String,
) -> OpenUiValue? {
  self.defaults.get(name)
}

///|
pub fn OpenUiStateStore::keys(self : OpenUiStateStore) -> Array[String] {
  let names : Array[String] = []
  for key, _ in self.values {
    names.push(key)
  }
  names
}

///|
pub fn OpenUiStateStore::is_user_owned(
  self : OpenUiStateStore,
  name : String,
) -> Bool {
  self.user_owned.get(name).unwrap_or(false)
}

///|
pub fn OpenUiStateStore::apply_action(
  self : OpenUiStateStore,
  action : OpenUiAction,
) -> Unit {
  match action {
    OpenUiAction::Set(name, value) => self.set(name, value)
    OpenUiAction::Reset(names) =>
      for name in names {
        self.reset(name)
      }
    _ => ()
  }
}

///|
pub fn OpenUiStateStore::copy(self : OpenUiStateStore) -> OpenUiStateStore {
  let values : Map[String, OpenUiValue] = Map([])
  for key, value in self.values {
    values.set(key, value)
  }
  let defaults : Map[String, OpenUiValue] = Map([])
  for key, value in self.defaults {
    defaults.set(key, value)
  }
  let user_owned : Map[String, Bool] = Map([])
  for key, value in self.user_owned {
    user_owned.set(key, value)
  }
  { values, defaults, user_owned, }
}
