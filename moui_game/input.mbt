///|
/// Host-neutral input codes. A keyboard/pointer adapter maps native events to
/// these codes; the game maps codes to semantic actions.
#derive(Eq, Debug)
pub(all) enum InputCode {
  PrimaryDown
  PrimaryUp
  DashDown
  DashUp
  RestartDown
  PauseDown
}

///|
#derive(Eq, Debug)
pub(all) enum InputAction {
  Press
  Release
  Dash
  Restart
  Pause
}

///|
pub fn InputCode::action(self : InputCode) -> InputAction? {
  match self {
    PrimaryDown => Some(Press)
    PrimaryUp => Some(Release)
    DashDown => Some(Dash)
    DashUp => None
    RestartDown => Some(Restart)
    PauseDown => Some(Pause)
  }
}

///|
/// Maps a browser/OS key name (DOM `KeyboardEvent.code` values are ideal) to
/// the portable input code. Unknown keys are ignored.
pub fn code_for_key(key : String, down : Bool) -> InputCode? {
  match key {
    "Space" | " " | "ArrowUp" | "KeyW" | "Touch" =>
      if down {
        Some(PrimaryDown)
      } else {
        Some(PrimaryUp)
      }
    "KeyD" | "ShiftLeft" | "ShiftRight" | "ArrowDown" =>
      if down {
        Some(DashDown)
      } else {
        Some(DashUp)
      }
    "KeyR" => if down { Some(RestartDown) } else { None }
    "KeyP" | "Escape" => if down { Some(PauseDown) } else { None }
    _ => None
  }
}

///|
pub fn code_for_pointer(down : Bool) -> InputCode {
  if down {
    PrimaryDown
  } else {
    PrimaryUp
  }
}
