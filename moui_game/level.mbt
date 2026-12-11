///|
#derive(Eq, Debug)
pub(all) enum ObstacleKind {
  LowRock
  Spire
  Drone
}

///|
/// World-space obstacle. `x` grows to the right and is compared against the
/// run distance when rendering.
pub(all) struct Obstacle {
  x : Double
  y : Double
  width : Double
  height : Double
  kind : ObstacleKind
}

///|
pub fn Obstacle::aabb(self : Obstacle) -> Aabb {
  Aabb::new(self.x, self.y, self.width, self.height)
}

///|
pub(all) struct Crystal {
  x : Double
  y : Double
  radius : Double
}

///|
pub(all) struct Chunk {
  start_x : Double
  end_x : Double
  obstacles : Array[Obstacle]
  crystals : Array[Crystal]
}

///|
/// Seeded level generator. Every call consumes one chunk from the same random
/// stream; two generators with the same seed produce identical worlds.
pub struct LevelGenerator {
  priv rng : Rng
  priv mut next_x : Double
  priv mut index : Int32
  priv ground_y : Double
}

///|
pub fn LevelGenerator::new(
  seed : UInt32,
  ground_y~ : Double = 432.0,
  first_x~ : Double = 760.0,
) -> LevelGenerator {
  { rng: Rng::new(seed), next_x: first_x, index: 0, ground_y, }
}

///|
pub fn LevelGenerator::next_chunk(self : LevelGenerator) -> Chunk {
  let index = self.index
  self.index = self.index + 1
  let difficulty = index.to_double().min(34.0)
  let gap = (500.0 - difficulty * 5.4).max(330.0) + self.rng.range(0.0, 120.0)
  let obstacle_x = self.next_x
  let obstacles : Array[Obstacle] = []
  let crystals : Array[Crystal] = []
  let roll = self.rng.int_range(0, 10)
  let kind = if roll <= 4 { LowRock } else if roll <= 7 { Spire } else { Drone }
  let obstacle : Obstacle = match kind {
    LowRock => {
      let width = self.rng.range(38.0, 58.0)
      let height = self.rng.range(42.0, 72.0)
      { x: obstacle_x, y: self.ground_y - height, width, height, kind, }
    }
    Spire => {
      let width = self.rng.range(34.0, 46.0)
      let height = self.rng.range(84.0, 124.0)
      { x: obstacle_x, y: self.ground_y - height, width, height, kind, }
    }
    Drone => {
      let width = self.rng.range(48.0, 64.0)
      let height = self.rng.range(42.0, 54.0)
      {
        x: obstacle_x,
        y: self.ground_y - self.rng.range(118.0, 144.0),
        width,
        height,
        kind,
      }
    }
  }
  obstacles.push(obstacle)
  // An optional second beat: a low rock after a short hop, only once the run
  // has warmed up. The chunk's main gap still leaves room to land.
  if index >= 5 && self.rng.chance(0.22) {
    let second_width = self.rng.range(30.0, 44.0)
    let second_height = self.rng.range(38.0, 58.0)
    obstacles.push({
      x: obstacle_x + self.rng.range(150.0, 190.0),
      y: self.ground_y - second_height,
      width: second_width,
      height: second_height,
      kind: LowRock,
    })
  }
  if kind == Drone {
    let trail = self.rng.int_range(3, 5)
    for i in 0..<trail {
      crystals.push({
        x: obstacle.x + obstacle.width + 54.0 + i.to_double() * 34.0,
        y: self.ground_y - 48.0 - (i % 2).to_double() * 18.0,
        radius: 11.0,
      })
    }
  } else {
    let count = self.rng.int_range(4, 6)
    for i in 0..<count {
      let t = i.to_double() / (count - 1).to_double()
      let centered = t * 2.0 - 1.0
      let arc = (1.0 - centered * centered) * 74.0
      crystals.push({
        x: obstacle_x - 76.0 + t * 208.0,
        y: self.ground_y - 54.0 - arc,
        radius: 11.0,
      })
    }
  }
  let last_x = obstacles[obstacles.length() - 1].x
  self.next_x = last_x + gap
  { start_x: obstacle_x, end_x: self.next_x, obstacles, crystals, }
}

///|
pub fn LevelGenerator::next_x(self : LevelGenerator) -> Double {
  self.next_x
}

///|
pub fn LevelGenerator::index(self : LevelGenerator) -> Int32 {
  self.index
}
