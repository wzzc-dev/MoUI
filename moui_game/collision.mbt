///|
/// Axis-aligned rectangle with a top-left origin.
#derive(Eq)
pub(all) struct Aabb {
  x : Double
  y : Double
  width : Double
  height : Double
}

///|
pub fn Aabb::new(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Aabb {
  { x, y, width, height, }
}

///|
pub fn Aabb::right(self : Aabb) -> Double {
  self.x + self.width
}

///|
pub fn Aabb::bottom(self : Aabb) -> Double {
  self.y + self.height
}

///|
pub fn Aabb::center_x(self : Aabb) -> Double {
  self.x + self.width / 2.0
}

///|
pub fn Aabb::center_y(self : Aabb) -> Double {
  self.y + self.height / 2.0
}

///|
/// Touching edges do not count as an overlap, so a player standing exactly on
/// the ground can never collide with a ground obstacle through rounding.
pub fn Aabb::overlaps(self : Aabb, other : Aabb) -> Bool {
  self.x < other.right() &&
  self.right() > other.x &&
  self.y < other.bottom() &&
  self.bottom() > other.y
}

///|
#derive(Eq)
pub(all) struct Circle {
  x : Double
  y : Double
  radius : Double
}

///|
pub fn Circle::new(x : Double, y : Double, radius : Double) -> Circle {
  { x, y, radius: radius.max(0.0), }
}

///|
pub fn Circle::overlaps(self : Circle, other : Circle) -> Bool {
  let dx = self.x - other.x
  let dy = self.y - other.y
  let radius = self.radius + other.radius
  dx * dx + dy * dy < radius * radius
}

///|
/// Circle/AABB exact overlap. The closest point on the rectangle to the circle
/// center is used, so corner hits are not falsely accepted.
pub fn Circle::overlaps_aabb(self : Circle, box : Aabb) -> Bool {
  let closest_x = self.x.max(box.x).min(box.right())
  let closest_y = self.y.max(box.y).min(box.bottom())
  let dx = self.x - closest_x
  let dy = self.y - closest_y
  dx * dx + dy * dy < self.radius * self.radius
}

///|
pub fn clamp(value : Double, low : Double, high : Double) -> Double {
  if high <= low {
    low
  } else {
    value.max(low).min(high)
  }
}

///|
pub fn lerp(start : Double, stop : Double, amount : Double) -> Double {
  start + (stop - start) * clamp(amount, 0.0, 1.0)
}

///|
pub fn ease_out_cubic(value : Double) -> Double {
  let t = clamp(value, 0.0, 1.0) - 1.0
  1.0 + t * t * t
}

///|
pub fn smoothstep(edge0 : Double, edge1 : Double, value : Double) -> Double {
  if edge1 <= edge0 {
    return 0.0
  }
  let t = clamp((value - edge0) / (edge1 - edge0), 0.0, 1.0)
  t * t * (3.0 - 2.0 * t)
}
