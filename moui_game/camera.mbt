///|
/// A tiny camera with a decaying directional shake. The game renders in
/// logical coordinates and applies `offset` once at the composition root.
pub struct Camera {
  priv mut time : Double
  priv mut shake_time : Double
  priv mut shake_duration : Double
  priv mut shake_strength : Double
  priv mut phase : Double
}

///|
pub fn Camera::new() -> Camera {
  {
    time: 0.0,
    shake_time: 0.0,
    shake_duration: 0.0,
    shake_strength: 0.0,
    phase: 0.0,
  }
}

///|
pub fn Camera::shake(
  self : Camera,
  strength : Double,
  duration_s : Double,
) -> Unit {
  self.shake_strength = strength.max(0.0)
  self.shake_duration = duration_s.max(0.0)
  self.shake_time = self.shake_duration
  self.phase = self.phase + 1.618
}

///|
pub fn Camera::update(self : Camera, delta_s : Double) -> Unit {
  self.time = self.time + delta_s
  self.shake_time = self.shake_time - delta_s
  if self.shake_time <= 0.0 {
    self.shake_time = 0.0
  }
}

///|
pub fn Camera::offset(self : Camera) -> Vec2 {
  if self.shake_time <= 0.0 || self.shake_duration <= 0.0 {
    return Vec2::zero()
  }
  let decay = self.shake_time / self.shake_duration
  let strength = self.shake_strength * decay * decay
  let x = @cmath.sin(self.time * 71.0 + self.phase) * strength
  let y = @cmath.cos(self.time * 93.0 + self.phase * 1.7) * strength * 0.7
  Vec2::new(x, y)
}

///|
pub fn Camera::time(self : Camera) -> Double {
  self.time
}

///|
pub fn parallax_offset(
  scroll : Double,
  factor : Double,
  layer_width : Double,
) -> Double {
  if layer_width <= 0.0 {
    return 0.0
  }
  let raw = scroll * factor % layer_width
  if raw < 0.0 {
    raw + layer_width
  } else {
    raw
  }
}
