///|
using @moui_game {
  type Aabb,
  type Circle,
  type FixedStep,
  type Rng,
  type LevelGenerator,
  type ScoreState,
  type Game,
  code_for_key,
  code_for_pointer,
}

///|
test "aabb overlap rejects touching edges" {
  let left = Aabb::new(0.0, 0.0, 10.0, 10.0)
  let touching = Aabb::new(10.0, 0.0, 10.0, 10.0)
  let overlap = Aabb::new(9.5, 4.0, 2.0, 2.0)
  assert_false(left.overlaps(touching))
  assert_true(left.overlaps(overlap))
  assert_true(overlap.overlaps(left))
}

///|
test "circle collisions handle corners and distance" {
  let box = Aabb::new(10.0, 10.0, 20.0, 20.0)
  let corner = Circle::new(8.0, 8.0, 4.0)
  let far = Circle::new(0.0, 0.0, 2.0)
  assert_true(corner.overlaps_aabb(box))
  assert_false(far.overlaps_aabb(box))
  assert_true(Circle::new(0.0, 0.0, 5.0).overlaps(Circle::new(8.0, 0.0, 4.0)))
  assert_false(Circle::new(0.0, 0.0, 5.0).overlaps(Circle::new(10.0, 0.0, 4.0)))
}

///|
test "fixed step clamps host stalls" {
  let step = FixedStep::new(
    steps_per_second=50.0,
    max_frame_ms=100.0,
    max_steps=4,
  )
  assert_eq(step.push(60.0), 3)
  assert_true(step.accumulator_ms() < 20.0)
  assert_eq(step.push(1000.0), 4)
  assert_true(step.accumulator_ms() >= 0.0)
  assert_eq(step.push(-5.0), 1)
  assert_eq(step.push(-5.0), 0)
}

///|
test "rng is deterministic by seed" {
  let a = Rng::new(0xB11B)
  let b = Rng::new(0xB11B)
  let c = Rng::new(7)
  let mut same = true
  for _ in 0..<16 {
    let left = a.unit()
    let right = b.unit()
    if (left - right).abs() > 1.0e-12 {
      same = false
    }
  }
  assert_true(same)
  assert_true(a.unit() != c.unit())
}

///|
test "seeded chunks repeat and keep jumpable spacing" {
  let a = LevelGenerator::new(0xB11B, ground_y=432.0)
  let b = LevelGenerator::new(0xB11B, ground_y=432.0)
  let mut previous = 0.0
  for index in 0..<24 {
    let left = a.next_chunk()
    let right = b.next_chunk()
    assert_eq(left.start_x, right.start_x)
    assert_eq(left.obstacles.length(), right.obstacles.length())
    assert_eq(left.obstacles[0].kind, right.obstacles[0].kind)
    assert_eq(left.obstacles[0].height, right.obstacles[0].height)
    assert_eq(left.crystals.length(), right.crystals.length())
    if index > 0 {
      assert_true(left.start_x - previous >= 330.0)
    }
    previous = left.start_x
    assert_true(left.end_x > left.start_x)
  }
}

///|
test "different seeds produce different worlds" {
  let a = LevelGenerator::new(0xB11B, ground_y=432.0)
  let b = LevelGenerator::new(99, ground_y=432.0)
  let mut differs = false
  for _ in 0..<8 {
    let left = a.next_chunk()
    let right = b.next_chunk()
    if left.obstacles[0].kind != right.obstacles[0].kind ||
      (left.obstacles[0].height - right.obstacles[0].height).abs() > 0.01 {
      differs = true
    }
  }
  assert_true(differs)
}

///|
test "keyboard and pointer events map to portable input" {
  assert_eq(code_for_key("Space", true), Some(@moui_game.PrimaryDown))
  assert_eq(code_for_key("ArrowUp", false), Some(@moui_game.PrimaryUp))
  assert_eq(code_for_key("KeyD", true), Some(@moui_game.DashDown))
  assert_eq(code_for_key("KeyD", false), Some(@moui_game.DashUp))
  assert_eq(code_for_key("KeyR", true), Some(@moui_game.RestartDown))
  assert_eq(code_for_key("KeyP", true), Some(@moui_game.PauseDown))
  assert_eq(code_for_key("KeyQ", true), None)
  assert_eq(code_for_pointer(false), @moui_game.PrimaryUp)
  assert_eq(@moui_game.PrimaryDown.action(), Some(@moui_game.Press))
  assert_eq(@moui_game.DashUp.action(), None)
  assert_eq(@moui_game.RestartDown.action(), Some(@moui_game.Restart))
}

///|
test "score combo multiplies crystals and decays" {
  let score = ScoreState::new()
  assert_eq(score.register_crystal(100), 100)
  assert_eq(score.register_crystal(100), 100)
  assert_eq(score.register_crystal(100), 200)
  assert_eq(score.register_crystal(100), 200)
  assert_eq(score.score(), 600)
  assert_eq(score.combo(), 4)
  assert_eq(score.multiplier(), 2)
  score.update(2.5)
  assert_eq(score.combo(), 0)
  assert_eq(score.multiplier(), 1)
  score.finish()
  assert_eq(score.best(), 600)
}

///|
test "game moves through attract, playing, game over, restart" {
  let game = Game::new()
  assert_eq(game.phase(), @moui_game.Attract)
  game.handle(@moui_game.Press)
  assert_eq(game.phase(), @moui_game.Playing)
  game.handle(@moui_game.Press)
  assert_false(game.player().on_ground)
  let mut frames = 0
  while game.phase() != @moui_game.GameOver && frames < 600 {
    game.update(1.0 / 60.0)
    frames += 1
  }
  assert_eq(game.phase(), @moui_game.GameOver)
  let crashed_distance = game.distance_px()
  game.handle(@moui_game.Press)
  assert_eq(game.phase(), @moui_game.GameOver)
  game.update(0.7)
  game.handle(@moui_game.Press)
  assert_eq(game.phase(), @moui_game.Playing)
  assert_true(game.distance_px() < crashed_distance)
  assert_eq(game.player().y, game.config().ground_y)
}

///|
test "tap jump, second tap air dash, and hold dash" {
  let game = Game::new()
  game.handle(@moui_game.Press)
  game.handle(@moui_game.Press)
  assert_false(game.player().on_ground)
  game.handle(@moui_game.Release)
  game.update(0.08)
  game.handle(@moui_game.Press)
  assert_true(game.player().dash_time > 0.0)
  let game2 = Game::new()
  game2.handle(@moui_game.Press)
  game2.handle(@moui_game.Press)
  game2.update(0.20)
  assert_true(game2.player().dash_time > 0.0)
}

///|
test "pause freezes simulation" {
  let game = Game::new()
  game.handle(@moui_game.Press)
  for _ in 0..<30 {
    game.update(1.0 / 60.0)
  }
  game.handle(@moui_game.Pause)
  assert_eq(game.phase(), @moui_game.Paused)
  let distance = game.distance_px()
  game.update(2.0)
  assert_eq(game.distance_px(), distance)
  game.handle(@moui_game.Press)
  assert_eq(game.phase(), @moui_game.Playing)
}

///|
test "attract mode is a headless multi-frame smoke run" {
  let game = Game::new()
  let before = game.distance_px()
  for _ in 0..<600 {
    game.update(1.0 / 60.0)
  }
  assert_eq(game.phase(), @moui_game.Attract)
  assert_true(game.distance_px() > before + 1000.0)
  assert_true(game.obstacles().length() > 0)
  assert_true(game.crystals().length() > 0)
}
