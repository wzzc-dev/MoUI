///|
/// A two-dimensional vector used by game code and the example runner.
#derive(Eq)
pub(all) struct Vec2 {
  x : Double
  y : Double
}

///|
pub fn Vec2::new(x : Double, y : Double) -> Vec2 {
  { x, y, }
}

///|
pub fn Vec2::zero() -> Vec2 {
  { x: 0.0, y: 0.0, }
}

///|
pub fn Vec2::add(self : Vec2, other : Vec2) -> Vec2 {
  { x: self.x + other.x, y: self.y + other.y, }
}

///|
pub fn Vec2::scale(self : Vec2, factor : Double) -> Vec2 {
  { x: self.x * factor, y: self.y * factor, }
}

///|
pub fn Vec2::length(self : Vec2) -> Double {
  @cmath.hypot(self.x, self.y)
}

///|
pub fn Vec2::distance(self : Vec2, other : Vec2) -> Double {
  @cmath.hypot(other.x - self.x, other.y - self.y)
}
