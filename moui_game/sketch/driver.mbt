///|
/// Host-side game driver shared by the native examples and the Toy Web host.
///
/// `Runner` owns the simulation clock and fixed-step accumulator. Presentation
/// remains a pure `paint` call, so a host can paint the same game state through
/// p5, a recorder, or a custom Canvas2D surface.
pub struct Runner {
  priv game : @game.Game
  priv step : @game.FixedStep
  priv mut started : Bool
  priv mut last_ms : Double
  priv mut frames : Int32
}

///|
pub fn Runner::new(seed~ : UInt32 = 0xB11B) -> Runner {
  {
    game: @game.Game::new(config=@game.GameConfig::new(seed~)),
    step: @game.FixedStep::new(),
    started: false,
    last_ms: 0.0,
    frames: 0,
  }
}

///|
/// Advances the simulation to `now_ms`. The first call establishes the clock
/// origin; later calls consume at most four fixed steps per paint frame.
pub fn Runner::advance(self : Runner, now_ms : Double) -> Unit {
  let delta = if self.started {
    now_ms - self.last_ms
  } else {
    0.0
  }
  self.started = true
  self.last_ms = now_ms
  let steps = self.step.push(delta)
  for _ in 0..<steps {
    self.game.update(self.step.step_seconds())
  }
  self.frames = self.frames + 1
}

///|
/// Maps a portable host code to a semantic action. The first interaction in
/// attract mode starts the run and immediately jumps, so a single thumb tap
/// feels responsive.
pub fn Runner::handle(self : Runner, code : @game.InputCode) -> Unit {
  match code.action() {
    Some(action) => self.handle_action(action)
    None => ()
  }
}

///|
pub fn Runner::handle_action(self : Runner, action : @game.InputAction) -> Unit {
  if action == @game.Press && self.game.phase() == @game.Attract {
    self.game.start_playing()
  }
  self.game.handle(action)
}

///|
pub fn Runner::handle_key(self : Runner, key : String, down : Bool) -> Unit {
  match @game.code_for_key(key, down) {
    Some(code) => self.handle(code)
    None => ()
  }
}

///|
pub fn Runner::game(self : Runner) -> @game.Game {
  self.game
}

///|
pub fn Runner::frames(self : Runner) -> Int32 {
  self.frames
}
