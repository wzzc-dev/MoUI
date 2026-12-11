///|
/// Product-facing phase of a runner run.
#derive(Eq, Debug)
pub(all) enum GamePhase {
  Attract
  Playing
  Paused
  GameOver
}

///|
pub(all) struct GameConfig {
  seed : UInt32
  width : Double
  height : Double
  ground_y : Double
  player_x : Double
}

///|
pub fn GameConfig::new(
  seed~ : UInt32 = 0xB11B,
  width~ : Double = 960.0,
  height~ : Double = 540.0,
  ground_y~ : Double = 432.0,
  player_x~ : Double = 214.0,
) -> GameConfig {
  { seed, width, height, ground_y, player_x, }
}

///|
pub(all) struct Player {
  mut y : Double
  mut vy : Double
  mut on_ground : Bool
  mut dash_time : Double
  mut dash_cooldown : Double
  mut run_phase : Double
  mut lean : Double
  mut air_dash_used : Bool
}

///|
pub fn Player::new(feet_y : Double) -> Player {
  {
    y: feet_y,
    vy: 0.0,
    on_ground: true,
    dash_time: 0.0,
    dash_cooldown: 0.0,
    run_phase: 0.0,
    lean: 0.0,
    air_dash_used: false,
  }
}

///|
pub fn Player::is_dashing(self : Player) -> Bool {
  self.dash_time > 0.0
}

///|
const JUMP_VELOCITY : Double = -610.0

///|
const GRAVITY : Double = 1740.0

///|
const DASH_DURATION : Double = 0.32

///|
const DASH_COOLDOWN : Double = 1.12

///|
const PLAYER_HEIGHT : Double = 58.0

///|
/// The complete Moon Runner simulation. Rendering is intentionally absent.
pub struct Game {
  priv config : GameConfig
  priv mut phase : GamePhase
  priv mut player : Player
  priv score : ScoreState
  priv mut level : LevelGenerator
  priv particles : ParticleSystem
  priv camera : Camera
  priv mut obstacles : Array[Obstacle]
  priv mut crystals : Array[Crystal]
  priv mut distance_px : Double
  priv mut run_time : Double
  priv mut phase_time : Double
  priv mut holding : Bool
  priv mut hold_time : Double
  priv mut hold_dash_fired : Bool
  priv mut collision_flash : Double
  priv mut pickup_flash : Double
  priv mut last_pickup_points : Int32
  priv mut distance_awarded : Int32
}

///|
pub fn Game::new(config~ : GameConfig = GameConfig::new()) -> Game {
  let game : Game = {
    config,
    phase: Attract,
    player: Player::new(config.ground_y),
    score: ScoreState::new(),
    level: LevelGenerator::new(
      config.seed,
      ground_y=config.ground_y,
      first_x=740.0,
    ),
    particles: ParticleSystem::new(config.seed),
    camera: Camera::new(),
    obstacles: [],
    crystals: [],
    distance_px: 0.0,
    run_time: 0.0,
    phase_time: 0.0,
    holding: false,
    hold_time: 0.0,
    hold_dash_fired: false,
    collision_flash: 0.0,
    pickup_flash: 0.0,
    last_pickup_points: 0,
    distance_awarded: 0,
  }
  game.spawn_ahead()
  game
}

///|
pub fn Game::handle(self : Game, action : InputAction) -> Unit {
  match action {
    Press => self.press()
    Release => self.release()
    Dash => if self.phase == Playing { ignore(self.start_dash()) }
    Restart =>
      if self.phase == GameOver || self.phase == Attract {
        self.begin_run()
      }
    Pause =>
      match self.phase {
        Playing => {
          self.phase = Paused
          self.holding = false
        }
        Paused => self.phase = Playing
        _ => ()
      }
  }
}

///|
fn Game::press(self : Game) -> Unit {
  match self.phase {
    Attract => self.begin_run()
    Playing => {
      self.holding = true
      self.hold_time = 0.0
      self.hold_dash_fired = false
      if self.player.on_ground {
        self.jump()
      } else {
        ignore(self.start_dash())
      }
    }
    Paused => self.phase = Playing
    GameOver => if self.phase_time >= 0.65 { self.begin_run() }
  }
}

///|
fn Game::release(self : Game) -> Unit {
  self.holding = false
  self.hold_time = 0.0
  self.hold_dash_fired = false
}

///|
fn Game::jump(self : Game) -> Unit {
  if !self.player.on_ground {
    return
  }
  self.player.vy = JUMP_VELOCITY
  self.player.on_ground = false
  self.player.air_dash_used = false
  self.particles.emit(
    Dust,
    self.config.player_x,
    self.config.ground_y - 4.0,
    9,
    speed=90.0,
    size=4.0,
    life=0.42,
  )
}

///|
fn Game::start_dash(self : Game) -> Bool {
  if self.player.dash_time > 0.0 || self.player.dash_cooldown > 0.0 {
    return false
  }
  if !self.player.on_ground && self.player.air_dash_used {
    return false
  }
  if !self.player.on_ground {
    self.player.air_dash_used = true
  }
  self.player.dash_time = DASH_DURATION
  self.player.dash_cooldown = DASH_COOLDOWN
  self.camera.shake(4.0, 0.20)
  self.particles.emit(
    Spark,
    self.config.player_x - 20.0,
    self.player.y - 28.0,
    14,
    speed=210.0,
    size=3.5,
    life=0.34,
  )
  true
}

///|
fn Game::begin_run(self : Game) -> Unit {
  self.phase = Playing
  self.player = Player::new(self.config.ground_y)
  self.score.reset_run()
  self.level = LevelGenerator::new(
    self.config.seed,
    ground_y=self.config.ground_y,
    first_x=740.0,
  )
  self.obstacles.clear()
  self.crystals.clear()
  self.particles.clear()
  self.distance_px = 0.0
  self.run_time = 0.0
  self.phase_time = 0.0
  self.holding = false
  self.hold_time = 0.0
  self.hold_dash_fired = false
  self.collision_flash = 0.0
  self.pickup_flash = 0.0
  self.distance_awarded = 0
  self.spawn_ahead()
}

///|
pub fn Game::update(self : Game, delta_s : Double) -> Unit {
  if delta_s <= 0.0 || self.phase == Paused {
    return
  }
  self.phase_time = self.phase_time + delta_s
  self.camera.update(delta_s)
  self.particles.update(delta_s)
  self.collision_flash = (self.collision_flash - delta_s * 2.6).max(0.0)
  self.pickup_flash = (self.pickup_flash - delta_s * 5.0).max(0.0)
  if self.phase == GameOver {
    self.score.update(delta_s)
    return
  }
  if self.phase == Attract && self.phase_time > 14.0 {
    self.begin_attract_cycle()
    return
  }
  self.run_time = self.run_time + delta_s
  self.score.update(delta_s)
  if self.phase == Playing {
    self.update_hold(delta_s)
  }
  self.update_player(delta_s)
  let speed = self.current_speed()
  self.distance_px = self.distance_px + speed * delta_s
  self.award_distance()
  self.spawn_ahead()
  self.prune_world()
  if self.phase == Attract {
    self.update_attract_autopilot()
  } else {
    self.resolve_collisions()
    self.resolve_pickups()
  }
}

///|
fn Game::update_hold(self : Game, delta_s : Double) -> Unit {
  if !self.holding {
    return
  }
  self.hold_time = self.hold_time + delta_s
  if self.hold_time >= 0.16 && !self.hold_dash_fired {
    if self.start_dash() {
      self.hold_dash_fired = true
    }
  }
}

///|
fn Game::update_player(self : Game, delta_s : Double) -> Unit {
  self.player.dash_time = (self.player.dash_time - delta_s).max(0.0)
  self.player.dash_cooldown = (self.player.dash_cooldown - delta_s).max(0.0)
  if !self.player.on_ground {
    self.player.vy = self.player.vy + GRAVITY * delta_s
    self.player.y = self.player.y + self.player.vy * delta_s
    if self.player.y >= self.config.ground_y {
      self.player.y = self.config.ground_y
      self.player.vy = 0.0
      self.player.on_ground = true
      self.player.air_dash_used = false
      self.particles.emit(
        Dust,
        self.config.player_x,
        self.config.ground_y - 6.0,
        7,
        speed=70.0,
        size=3.5,
        life=0.32,
      )
    }
  } else {
    self.player.run_phase = self.player.run_phase +
      delta_s * self.current_speed() / 58.0
  }
  let target_lean = if self.player.dash_time > 0.0 {
    0.24
  } else if !self.player.on_ground {
    self.player.vy * 0.00022
  } else {
    0.04
  }
  self.player.lean = lerp(self.player.lean, target_lean, delta_s * 10.0)
  if self.player.dash_time > 0.0 && self.phase == Playing {
    self.particles.emit(
      Spark,
      self.config.player_x - 18.0,
      self.player.y - 26.0,
      1,
      speed=55.0,
      size=3.0,
      life=0.22,
    )
  }
}

///|
fn Game::award_distance(self : Game) -> Unit {
  let earned = (self.distance_px / 10.0).floor().to_int()
  let delta = earned - self.distance_awarded
  if delta > 0 {
    self.score.add_distance(delta)
    self.distance_awarded = earned
  }
}

///|
fn Game::spawn_ahead(self : Game) -> Unit {
  while self.level.next_x() < self.distance_px + 1500.0 {
    let chunk = self.level.next_chunk()
    self.obstacles.append(chunk.obstacles)
    self.crystals.append(chunk.crystals)
  }
}

///|
fn Game::prune_world(self : Game) -> Unit {
  let keep_obstacles : Array[Obstacle] = []
  for obstacle in self.obstacles {
    if obstacle.x - self.distance_px > -140.0 {
      keep_obstacles.push(obstacle)
    }
  }
  self.obstacles = keep_obstacles
  let keep_crystals : Array[Crystal] = []
  for crystal in self.crystals {
    if crystal.x - self.distance_px > -80.0 {
      keep_crystals.push(crystal)
    }
  }
  self.crystals = keep_crystals
}

///|
fn Game::resolve_pickups(self : Game) -> Unit {
  let body = self.player_aabb()
  let remaining : Array[Crystal] = []
  for crystal in self.crystals {
    let screen_x = crystal.x - self.distance_px
    let shape = Circle::new(screen_x, crystal.y, crystal.radius + 7.0)
    if shape.overlaps_aabb(body) {
      let points = self.score.register_crystal(100)
      self.last_pickup_points = points
      self.pickup_flash = 0.28
      self.particles.emit(
        Crystal,
        screen_x,
        crystal.y,
        12,
        speed=150.0,
        size=3.5,
        life=0.45,
      )
      self.camera.shake(1.6, 0.10)
    } else {
      remaining.push(crystal)
    }
  }
  self.crystals = remaining
}

///|
fn Game::resolve_collisions(self : Game) -> Unit {
  if self.player.dash_time > 0.0 {
    return
  }
  let body = self.player_aabb()
  for obstacle in self.obstacles {
    let box = Aabb::new(
      obstacle.x - self.distance_px,
      obstacle.y,
      obstacle.width,
      obstacle.height,
    )
    if body.overlaps(box) {
      self.end_run()
      return
    }
  }
}

///|
fn Game::end_run(self : Game) -> Unit {
  self.phase = GameOver
  self.phase_time = 0.0
  self.holding = false
  self.score.finish()
  self.collision_flash = 1.0
  self.camera.shake(18.0, 0.55)
  self.particles.emit(
    Debris,
    self.config.player_x,
    self.player.y - 28.0,
    26,
    speed=280.0,
    size=5.0,
    life=0.9,
  )
}

///|
fn Game::begin_attract_cycle(self : Game) -> Unit {
  self.phase = Attract
  self.player = Player::new(self.config.ground_y)
  self.level = LevelGenerator::new(
    self.config.seed,
    ground_y=self.config.ground_y,
    first_x=740.0,
  )
  self.obstacles.clear()
  self.crystals.clear()
  self.distance_px = 0.0
  self.phase_time = 0.0
  self.distance_awarded = 0
  self.score.reset_run()
  self.spawn_ahead()
}

///|
fn Game::update_attract_autopilot(self : Game) -> Unit {
  if !self.player.on_ground {
    return
  }
  let body_left = self.config.player_x - 20.0
  for obstacle in self.obstacles {
    let screen_x = obstacle.x - self.distance_px
    let gap = screen_x - body_left
    if gap > 0.0 && gap < 152.0 {
      self.jump()
      break
    }
  }
}

///|
fn Game::player_aabb(self : Game) -> Aabb {
  Aabb::new(
    self.config.player_x - 19.0,
    self.player.y - PLAYER_HEIGHT,
    38.0,
    PLAYER_HEIGHT,
  )
}

///|
pub fn Game::current_speed(self : Game) -> Double {
  let base = 300.0 + (self.distance_px / 1000.0).min(5.0) * 36.0
  if self.player.dash_time > 0.0 {
    base * 2.05
  } else {
    base
  }
}

///|
pub fn Game::base_speed(self : Game) -> Double {
  300.0 + (self.distance_px / 1000.0).min(5.0) * 36.0
}

///|
pub fn Game::phase(self : Game) -> GamePhase {
  self.phase
}

///|
pub fn Game::player(self : Game) -> Player {
  self.player
}

///|
pub fn Game::score(self : Game) -> ScoreState {
  self.score
}

///|
pub fn Game::camera(self : Game) -> Camera {
  self.camera
}

///|
pub fn Game::obstacles(self : Game) -> Array[Obstacle] {
  self.obstacles
}

///|
pub fn Game::crystals(self : Game) -> Array[Crystal] {
  self.crystals
}

///|
pub fn Game::particles(self : Game) -> ParticleSystem {
  self.particles
}

///|
pub fn Game::config(self : Game) -> GameConfig {
  self.config
}

///|
pub fn Game::distance_px(self : Game) -> Double {
  self.distance_px
}

///|
pub fn Game::distance_m(self : Game) -> Double {
  self.distance_px / 10.0
}

///|
pub fn Game::run_time(self : Game) -> Double {
  self.run_time
}

///|
pub fn Game::phase_time(self : Game) -> Double {
  self.phase_time
}

///|
pub fn Game::collision_flash(self : Game) -> Double {
  self.collision_flash
}

///|
pub fn Game::pickup_flash(self : Game) -> Double {
  self.pickup_flash
}

///|
pub fn Game::last_pickup_points(self : Game) -> Int32 {
  self.last_pickup_points
}

///|
pub fn Game::screen_x(self : Game, world_x : Double) -> Double {
  world_x - self.distance_px
}

///|
pub fn Game::start_playing(self : Game) -> Unit {
  if self.phase == Attract || self.phase == GameOver {
    self.begin_run()
  }
}
