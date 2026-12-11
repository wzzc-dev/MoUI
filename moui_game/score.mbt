///|
/// Run score plus the crystal combo meter.
pub struct ScoreState {
  priv mut score : Int32
  priv mut best : Int32
  priv mut crystals : Int32
  priv mut combo : Int32
  priv mut max_combo : Int32
  priv mut combo_timer : Double
  priv mut multiplier : Int32
}

///|
pub fn ScoreState::new() -> ScoreState {
  {
    score: 0,
    best: 0,
    crystals: 0,
    combo: 0,
    max_combo: 0,
    combo_timer: 0.0,
    multiplier: 1,
  }
}

///|
pub fn ScoreState::reset_run(self : ScoreState) -> Unit {
  self.score = 0
  self.crystals = 0
  self.combo = 0
  self.max_combo = 0
  self.combo_timer = 0.0
  self.multiplier = 1
}

///|
pub fn ScoreState::add_distance(self : ScoreState, points : Int32) -> Unit {
  self.score = self.score + points.max(0)
}

///|
/// Registers a crystal pickup and returns the awarded points.
pub fn ScoreState::register_crystal(
  self : ScoreState,
  base_points : Int32,
) -> Int32 {
  self.combo = self.combo + 1
  self.max_combo = self.max_combo.max(self.combo)
  self.combo_timer = 2.4
  self.multiplier = (1 + self.combo / 3).min(5)
  let points = base_points.max(0) * self.multiplier
  self.score = self.score + points
  self.crystals = self.crystals + 1
  points
}

///|
pub fn ScoreState::update(self : ScoreState, delta_s : Double) -> Unit {
  if self.combo_timer > 0.0 {
    self.combo_timer = self.combo_timer - delta_s
    if self.combo_timer <= 0.0 {
      self.combo_timer = 0.0
      self.combo = 0
      self.multiplier = 1
    }
  }
}

///|
pub fn ScoreState::break_combo(self : ScoreState) -> Unit {
  self.combo = 0
  self.combo_timer = 0.0
  self.multiplier = 1
}

///|
pub fn ScoreState::finish(self : ScoreState) -> Unit {
  self.best = self.best.max(self.score)
  self.break_combo()
}

///|
pub fn ScoreState::score(self : ScoreState) -> Int32 {
  self.score
}

///|
pub fn ScoreState::best(self : ScoreState) -> Int32 {
  self.best
}

///|
pub fn ScoreState::crystals(self : ScoreState) -> Int32 {
  self.crystals
}

///|
pub fn ScoreState::combo(self : ScoreState) -> Int32 {
  self.combo
}

///|
pub fn ScoreState::max_combo(self : ScoreState) -> Int32 {
  self.max_combo
}

///|
pub fn ScoreState::multiplier(self : ScoreState) -> Int32 {
  self.multiplier
}

///|
pub fn ScoreState::combo_timer(self : ScoreState) -> Double {
  self.combo_timer
}
