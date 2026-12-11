///|
/// p5 sketch layer for Moon Runner. The game kit itself owns no drawing code;
/// this package is the reference presentation for the example game.

///|
let star_far : Array[(Double, Double, Double)] = [
  (18.0, 34.0, 1.0),
  (64.0, 112.0, 1.4),
  (102.0, 58.0, 0.9),
  (151.0, 170.0, 1.2),
  (198.0, 76.0, 1.6),
  (241.0, 26.0, 0.8),
  (288.0, 146.0, 1.1),
  (332.0, 92.0, 1.5),
  (381.0, 196.0, 0.9),
  (428.0, 44.0, 1.2),
  (477.0, 132.0, 1.7),
  (523.0, 72.0, 0.8),
  (574.0, 188.0, 1.1),
  (622.0, 38.0, 1.4),
  (674.0, 154.0, 0.9),
  (721.0, 86.0, 1.3),
  (768.0, 204.0, 1.0),
  (812.0, 28.0, 1.5),
  (866.0, 122.0, 1.2),
  (918.0, 62.0, 0.9),
  (946.0, 174.0, 1.3),
]

///|
let star_near : Array[(Double, Double, Double, Double)] = [
  (42.0, 86.0, 1.8, 0.9),
  (118.0, 198.0, 1.3, 0.7),
  (176.0, 42.0, 2.0, 0.8),
  (254.0, 116.0, 1.5, 0.6),
  (309.0, 216.0, 1.9, 0.9),
  (392.0, 64.0, 1.2, 0.7),
  (451.0, 158.0, 2.1, 0.8),
  (539.0, 24.0, 1.4, 0.6),
  (611.0, 214.0, 1.8, 0.9),
  (688.0, 104.0, 1.3, 0.7),
  (744.0, 182.0, 2.0, 0.8),
  (829.0, 52.0, 1.5, 0.6),
  (902.0, 146.0, 1.7, 0.9),
  (953.0, 94.0, 1.2, 0.7),
]

///|
let crater_defs : Array[(Double, Double, Double, Double)] = [
  (70.0, 488.0, 54.0, 14.0),
  (218.0, 516.0, 30.0, 8.0),
  (358.0, 474.0, 66.0, 17.0),
  (522.0, 508.0, 38.0, 10.0),
  (674.0, 482.0, 78.0, 19.0),
  (846.0, 526.0, 44.0, 11.0),
  (930.0, 466.0, 42.0, 12.0),
]

///|
fn rgba(r : Double, g : Double, b : Double, a : Double) -> @p5.Color {
  @p5.Color::new(r / 255.0, g / 255.0, b / 255.0, a / 255.0)
}

///|
fn rgb(r : Double, g : Double, b : Double) -> @p5.Color {
  rgba(r, g, b, 255.0)
}

///|
fn wrap(value : Double, span : Double) -> Double {
  let raw = value % span
  if raw < 0.0 {
    raw + span
  } else {
    raw
  }
}

///|
fn pad(value : Int32, width : Int32) -> String {
  let text = value.max(0).to_string()
  if text.length() >= width {
    text
  } else {
    let zeros = StringBuilder()
    for _ in 0..<(width - text.length()) {
      ignore(zeros.write_char('0'))
    }
    zeros.to_string() + text
  }
}

///|
fn hex_seed(value : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
  ]
  let text = StringBuilder()
  for shift in [12, 8, 4, 0] {
    let digit = ((value >> shift) & 0xF).reinterpret_as_int()
    ignore(text.write_char(digits[digit]))
  }
  text.to_string()
}

///|
/// Draws one frame. The host owns the frame boundary; this function always
/// paints the whole 960x540 logical scene, including UI overlays.
pub fn paint(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  let config = game.config()
  let camera = game.camera().offset()
  draw_sky(sketch, game)
  sketch.push()
  sketch.translate(camera.x, camera.y)
  draw_moon_ground(sketch, game)
  draw_world(sketch, game, game.run_time())
  draw_player(sketch, game)
  draw_particles(sketch, game)
  sketch.pop()
  draw_hud(sketch, game)
  match game.phase() {
    @game.Attract => draw_attract_overlay(sketch, game)
    @game.Playing => draw_playing_hints(sketch, game)
    @game.Paused => draw_pause_overlay(sketch)
    @game.GameOver => draw_game_over_overlay(sketch, game)
  }
  // The flash is a composition-level vignette, not a world-space effect.
  if game.collision_flash() > 0.0 {
    sketch.no_stroke()
    sketch.fill(rgba(255.0, 92.0, 78.0, game.collision_flash() * 70.0))
    sketch.rect(0.0, 0.0, config.width, config.height)
  }
}

///|
fn draw_sky(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  let scroll = game.distance_px()
  let config = game.config()
  sketch.no_stroke()
  for band in 0..<18 {
    let t = band.to_double() / 17.0
    let color = @p5.Color::lerp(rgb(3.0, 5.0, 18.0), rgb(20.0, 32.0, 66.0), t)
    sketch.fill(color)
    sketch.rect(
      0.0,
      t * config.height * 0.92,
      config.width,
      config.height * 0.08 + 1.0,
    )
  }
  // Nebula wash behind the title and moon horizon.
  sketch.fill(rgba(80.0, 64.0, 180.0, 20.0))
  sketch.circle(720.0, 246.0, 430.0)
  sketch.fill(rgba(30.0, 150.0, 190.0, 14.0))
  sketch.circle(300.0, 170.0, 280.0)
  for star in star_far {
    let (x, y, size) = star
    let px = wrap(x - scroll * 0.045, config.width)
    sketch.fill(rgba(190.0, 218.0, 255.0, 75.0))
    sketch.rect(px, y, size, size)
  }
  for star in star_near {
    let (x, y, size, alpha) = star
    let px = wrap(x - scroll * 0.12, config.width)
    sketch.fill(rgba(236.0, 246.0, 255.0, alpha * 180.0))
    sketch.rect(px, y, size, size)
    if size > 1.8 {
      sketch.fill(rgba(170.0, 220.0, 255.0, 24.0))
      sketch.circle(px, y, size * 7.0)
    }
  }
  draw_earth(sketch, 792.0, 92.0, 45.0)
}

///|
fn draw_earth(
  sketch : @p5.Sketch,
  x : Double,
  y : Double,
  radius : Double,
) -> Unit {
  sketch.no_stroke()
  sketch.fill(rgba(70.0, 160.0, 255.0, 14.0))
  sketch.circle(x, y, radius * 3.4)
  sketch.fill(rgba(66.0, 160.0, 255.0, 28.0))
  sketch.circle(x, y, radius * 2.3)
  sketch.fill(rgb(52.0, 116.0, 232.0))
  sketch.circle(x, y, radius * 2.0)
  sketch.fill(rgba(70.0, 196.0, 154.0, 210.0))
  sketch.circle(x - radius * 0.36, y - radius * 0.12, radius * 0.72)
  sketch.circle(x + radius * 0.44, y + radius * 0.34, radius * 0.42)
  sketch.fill(rgba(255.0, 255.0, 255.0, 44.0))
  sketch.circle(x - radius * 0.28, y - radius * 0.42, radius * 0.9)
  sketch.fill(rgba(4.0, 10.0, 30.0, 76.0))
  sketch.circle(x + radius * 0.52, y + radius * 0.40, radius * 1.32)
}

///|
fn draw_moon_ground(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  let config = game.config()
  let scroll = game.distance_px()
  sketch.no_stroke()
  sketch.fill(rgb(31.0, 37.0, 55.0))
  sketch.rect(
    0.0,
    config.ground_y,
    config.width,
    config.height - config.ground_y,
  )
  sketch.fill(rgb(54.0, 63.0, 86.0))
  sketch.rect(0.0, config.ground_y, config.width, 5.0)
  sketch.fill(rgba(112.0, 122.0, 152.0, 120.0))
  sketch.rect(0.0, config.ground_y, config.width, 2.0)
  for crater in crater_defs {
    let (x, y, w, h) = crater
    let px = wrap(x - scroll * 0.30, config.width + 180.0) - 90.0
    sketch.fill(rgba(18.0, 22.0, 36.0, 160.0))
    sketch.ellipse(px, y, w, height=w * 0.24)
    sketch.fill(rgba(76.0, 86.0, 112.0, 70.0))
    sketch.ellipse(px, y + h * 0.5, w * 0.82, height=w * 0.13)
  }
  // Motion dashes make speed legible even in a still frame.
  let dash_offset = wrap(scroll * 0.55, 180.0)
  for index in 0..<7 {
    let x = index.to_double() * 160.0 - dash_offset
    sketch.fill(rgba(132.0, 150.0, 190.0, 50.0))
    sketch.rect(x, config.ground_y + 26.0, 58.0, 2.0)
  }
}

///|
fn draw_world(sketch : @p5.Sketch, game : @game.Game, time : Double) -> Unit {
  for obstacle in game.obstacles() {
    let x = game.screen_x(obstacle.x)
    if x > -120.0 && x < game.config().width + 160.0 {
      match obstacle.kind {
        @game.LowRock =>
          draw_low_rock(
            sketch,
            obstacle.x - game.distance_px(),
            obstacle.y,
            obstacle.width,
            obstacle.height,
          )
        @game.Spire =>
          draw_spire(
            sketch,
            obstacle.x - game.distance_px(),
            obstacle.y,
            obstacle.width,
            obstacle.height,
          )
        @game.Drone =>
          draw_drone(
            sketch,
            obstacle.x - game.distance_px(),
            obstacle.y,
            obstacle.width,
            obstacle.height,
            time,
          )
      }
    }
  }
  for crystal in game.crystals() {
    let x = game.screen_x(crystal.x)
    if x > -60.0 && x < game.config().width + 60.0 {
      draw_crystal(sketch, x, crystal.y, crystal.radius, game.distance_px())
    }
  }
}

///|
fn draw_low_rock(
  sketch : @p5.Sketch,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Unit {
  sketch.no_stroke()
  sketch.fill(rgba(255.0, 110.0, 80.0, 18.0))
  sketch.circle(x + width * 0.5, y + height * 0.65, width * 2.0)
  sketch.fill(rgba(15.0, 18.0, 28.0, 100.0))
  sketch.ellipse(
    x + width * 0.52,
    y + height + 6.0,
    width * 1.35,
    height=width * 0.18,
  )
  sketch.fill(rgb(92.0, 86.0, 100.0))
  sketch.begin_shape()
  sketch.vertex(x, y + height)
  sketch.vertex(x + width * 0.12, y + height * 0.52)
  sketch.vertex(x + width * 0.40, y + height * 0.76)
  sketch.vertex(x + width * 0.56, y + height * 0.18)
  sketch.vertex(x + width * 0.86, y + height * 0.45)
  sketch.vertex(x + width, y + height)
  sketch.end_shape(close=true)
  sketch.fill(rgba(255.0, 126.0, 86.0, 210.0))
  sketch.rect(x + width * 0.12, y + height * 0.54, width * 0.70, 3.0)
}

///|
fn draw_spire(
  sketch : @p5.Sketch,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Unit {
  sketch.no_stroke()
  sketch.fill(rgba(255.0, 90.0, 90.0, 22.0))
  sketch.circle(x + width * 0.5, y + height * 0.45, width * 2.6)
  sketch.fill(rgba(15.0, 18.0, 30.0, 110.0))
  sketch.ellipse(
    x + width * 0.5,
    y + height + 6.0,
    width * 1.4,
    height=width * 0.16,
  )
  sketch.fill(rgb(58.0, 52.0, 78.0))
  sketch.triangle(
    x,
    y + height,
    x + width * 0.22,
    y + height * 0.12,
    x + width * 0.48,
    y + height,
  )
  sketch.fill(rgb(104.0, 84.0, 132.0))
  sketch.triangle(
    x + width * 0.24,
    y + height,
    x + width * 0.58,
    y,
    x + width * 0.82,
    y + height,
  )
  sketch.fill(rgb(236.0, 128.0, 210.0))
  sketch.rect(x + width * 0.38, y + height * 0.18, 3.0, height * 0.66)
  sketch.fill(rgba(255.0, 196.0, 238.0, 180.0))
  sketch.circle(x + width * 0.58, y + height * 0.04, 5.0)
}

///|
fn draw_drone(
  sketch : @p5.Sketch,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
  time : Double,
) -> Unit {
  let bob = sketch.sin(time * 4.0 + x * 0.05) * 5.0
  sketch.no_stroke()
  sketch.fill(rgba(255.0, 92.0, 92.0, 22.0))
  sketch.circle(x + width * 0.5, y + height * 0.5 + bob, width * 1.8)
  sketch.fill(rgba(10.0, 14.0, 24.0, 100.0))
  sketch.ellipse(
    x + width * 0.48,
    y + height + 18.0,
    width * 0.9,
    height=width * 0.16,
  )
  sketch.fill(rgb(65.0, 74.0, 96.0))
  sketch.rect(
    x + width * 0.18,
    y + bob,
    width * 0.64,
    height * 0.72,
    tl=12.0,
    tr=12.0,
    br=18.0,
    bl=18.0,
  )
  sketch.fill(rgb(255.0, 86.0, 82.0))
  sketch.circle(x + width * 0.5, y + height * 0.26 + bob, 10.0)
  sketch.fill(rgba(255.0, 255.0, 255.0, 190.0))
  sketch.circle(x + width * 0.46, y + height * 0.22 + bob, 3.0)
  sketch.stroke(rgb(150.0, 168.0, 210.0))
  sketch.stroke_weight(3.0)
  sketch.line(x + width * 0.5, y + bob + 2.0, x + width * 0.5, y - 18.0 + bob)
  sketch.no_stroke()
  sketch.fill(rgba(130.0, 224.0, 255.0, 80.0))
  sketch.circle(x + width * 0.5, y - 20.0 + bob, 10.0)
}

///|
fn draw_crystal(
  sketch : @p5.Sketch,
  x : Double,
  y : Double,
  radius : Double,
  scroll : Double,
) -> Unit {
  let pulse = 1.0 + sketch.sin(scroll * 0.013 + x * 0.02) * 0.12
  let r = radius * pulse
  sketch.no_stroke()
  sketch.fill(rgba(80.0, 240.0, 255.0, 22.0))
  sketch.circle(x, y, r * 4.2)
  sketch.fill(rgba(120.0, 250.0, 255.0, 60.0))
  sketch.circle(x, y, r * 2.5)
  sketch.fill(rgb(78.0, 222.0, 255.0))
  sketch.quad(x, y - r * 1.7, x + r, y, x, y + r * 1.7, x - r, y)
  sketch.fill(rgba(216.0, 255.0, 255.0, 225.0))
  sketch.quad(
    x,
    y - r * 1.25,
    x + r * 0.42,
    y,
    x,
    y + r * 0.25,
    x - r * 0.42,
    y,
  )
  sketch.fill(rgb(255.0, 255.0, 255.0))
  sketch.rect(x - 1.0, y - r * 1.9, 2.0, 2.0)
}

///|
fn draw_player(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  let player = game.player()
  let config = game.config()
  let bob = if player.on_ground {
    sketch.sin(player.run_phase * 2.0) * 1.4
  } else {
    0.0
  }
  if player.dash_time > 0.0 {
    for trail in 0..<5 {
      let fade = (5 - trail).to_double() / 5.0
      sketch.no_stroke()
      sketch.fill(rgba(90.0, 220.0, 255.0, fade * 42.0))
      sketch.circle(
        config.player_x - trail.to_double() * 15.0,
        player.y - 28.0 + bob,
        50.0 - trail.to_double() * 5.0,
      )
    }
  }
  sketch.push()
  sketch.translate(config.player_x, player.y - 28.0 + bob)
  sketch.rotate(player.lean)
  // Jetpack and torso.
  sketch.no_stroke()
  sketch.fill(rgb(244.0, 138.0, 76.0))
  sketch.rect(-23.0, -8.0, 10.0, 24.0, tl=4.0, tr=4.0, br=3.0, bl=3.0)
  sketch.fill(rgb(236.0, 246.0, 255.0))
  sketch.rect(-15.0, -13.0, 31.0, 35.0, tl=11.0, tr=13.0, br=8.0, bl=8.0)
  sketch.fill(rgb(40.0, 70.0, 118.0))
  sketch.rect(-3.0, -8.0, 13.0, 17.0, tl=4.0, tr=4.0, br=3.0, bl=3.0)
  sketch.fill(rgba(88.0, 224.0, 255.0, 210.0))
  sketch.circle(5.0, 0.0, 5.0)
  // Helmet.
  sketch.fill(rgb(250.0, 253.0, 255.0))
  sketch.circle(3.0, -25.0, 32.0)
  sketch.fill(rgb(22.0, 52.0, 100.0))
  sketch.ellipse(9.0, -23.0, 22.0, height=16.0)
  sketch.fill(rgba(146.0, 236.0, 255.0, 190.0))
  sketch.ellipse(5.0, -25.0, 8.0, height=5.0)
  sketch.fill(rgba(255.0, 255.0, 255.0, 160.0))
  sketch.circle(-4.0, -34.0, 6.0)
  // Legs and arm animate with the run cycle.
  let swing = if player.on_ground {
    sketch.sin(player.run_phase * 2.0) * 7.0
  } else {
    -5.0
  }
  sketch.stroke(rgb(236.0, 246.0, 255.0))
  sketch.stroke_weight(8.0)
  sketch.stroke_cap(@p5.StrokeCap::Round)
  sketch.line(-6.0, 16.0, -6.0 + swing, 30.0)
  sketch.line(8.0, 16.0, 8.0 - swing, 30.0)
  sketch.stroke(rgb(160.0, 198.0, 236.0))
  sketch.line(12.0, -4.0, 19.0 - swing * 0.4, 14.0)
  sketch.no_stroke()
  // Boots.
  sketch.fill(rgb(240.0, 248.0, 255.0))
  sketch.ellipse(-6.0 + swing, 31.0, 13.0, height=7.0)
  sketch.ellipse(8.0 - swing, 31.0, 13.0, height=7.0)
  sketch.fill(rgba(255.0, 255.0, 255.0, 140.0))
  sketch.circle(-10.0, -31.0, 11.0)
  sketch.pop()
}

///|
fn draw_particles(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  sketch.no_stroke()
  for particle in game.particles().particles() {
    let alpha = @p5.constrain(
      particle.life / particle.max_life.max(0.001),
      0.0,
      1.0,
    )
    let color = match particle.kind {
      @game.Dust => rgba(180.0, 194.0, 220.0, alpha * 130.0)
      @game.Spark => rgba(255.0, 168.0, 92.0, alpha * 220.0)
      @game.Crystal => rgba(120.0, 250.0, 255.0, alpha * 220.0)
      @game.Debris => rgba(255.0, 112.0, 92.0, alpha * 210.0)
    }
    sketch.fill(color)
    sketch.circle(particle.x, particle.y, particle.size * (0.5 + alpha))
  }
}

///|
fn draw_hud(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  let config = game.config()
  let score = game.score()
  sketch.no_stroke()
  sketch.text_font("system-ui")
  sketch.text_align(@p5.HAlign::Left, vertical=@p5.VAlign::Top)
  sketch.fill(rgba(255.0, 255.0, 255.0, 180.0))
  sketch.text_size(11.0)
  sketch.text("SCORE", 36.0, 28.0)
  sketch.fill(rgb(255.0, 255.0, 255.0))
  sketch.text_size(48.0)
  sketch.text_style(@p5.TextStyle::Bold)
  sketch.text(pad(score.score(), 6), 33.0, 42.0)
  sketch.text_style(@p5.TextStyle::Normal)
  sketch.text_size(12.0)
  sketch.fill(rgba(154.0, 202.0, 255.0, 215.0))
  sketch.text(pad(game.distance_m().floor().to_int(), 5) + " M", 38.0, 96.0)
  sketch.fill(rgba(255.0, 255.0, 255.0, 100.0))
  sketch.text("SEED " + hex_seed(config.seed), 38.0, 118.0)
  // Speed bar.
  let speed_t = @p5.constrain((game.current_speed() - 300.0) / 480.0, 0.0, 1.0)
  sketch.fill(rgba(255.0, 255.0, 255.0, 32.0))
  sketch.rect(38.0, 139.0, 112.0, 3.0, tl=2.0, tr=2.0, br=2.0, bl=2.0)
  sketch.fill(rgba(112.0, 230.0, 255.0, 190.0))
  sketch.rect(38.0, 139.0, 112.0 * speed_t, 3.0, tl=2.0, tr=2.0, br=2.0, bl=2.0)
  // Combo block.
  if score.combo() > 1 {
    sketch.text_align(@p5.HAlign::Right, vertical=@p5.VAlign::Top)
    sketch.fill(rgba(255.0, 255.0, 255.0, 170.0))
    sketch.text_size(10.0)
    sketch.text("CHAIN", config.width - 38.0, 30.0)
    sketch.fill(rgb(255.0, 222.0, 90.0))
    sketch.text_size(36.0)
    sketch.text_style(@p5.TextStyle::Bold)
    sketch.text("x" + score.multiplier().to_string(), config.width - 38.0, 42.0)
    sketch.text_style(@p5.TextStyle::Normal)
    sketch.fill(rgb(128.0, 246.0, 255.0))
    sketch.text_size(14.0)
    sketch.text(
      score.combo().to_string() + " CRYSTALS",
      config.width - 38.0,
      84.0,
    )
    let combo_t = @p5.constrain(score.combo_timer() / 2.4, 0.0, 1.0)
    sketch.fill(rgba(255.0, 255.0, 255.0, 42.0))
    sketch.rect(
      config.width - 152.0,
      112.0,
      114.0,
      3.0,
      tl=2.0,
      tr=2.0,
      br=2.0,
      bl=2.0,
    )
    sketch.fill(rgba(255.0, 220.0, 96.0, 210.0))
    sketch.rect(
      config.width - 152.0,
      112.0,
      114.0 * combo_t,
      3.0,
      tl=2.0,
      tr=2.0,
      br=2.0,
      bl=2.0,
    )
  }
  if game.pickup_flash() > 0.0 {
    sketch.text_align(@p5.HAlign::HCenter, vertical=@p5.VAlign::Top)
    sketch.fill(rgba(255.0, 234.0, 120.0, game.pickup_flash() * 255.0))
    sketch.text_size(18.0)
    sketch.text_style(@p5.TextStyle::Bold)
    sketch.text(
      "+" + game.last_pickup_points().to_string(),
      config.player_x,
      game.player().y - 100.0,
    )
    sketch.text_style(@p5.TextStyle::Normal)
  }
  sketch.text_align(@p5.HAlign::Left, vertical=@p5.VAlign::Baseline)
}

///|
fn draw_attract_overlay(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  let config = game.config()
  sketch.no_stroke()
  sketch.fill(rgba(2.0, 5.0, 16.0, 104.0))
  sketch.rect(0.0, 0.0, config.width, config.height)
  sketch.text_align(@p5.HAlign::Left, vertical=@p5.VAlign::Top)
  sketch.fill(rgb(132.0, 240.0, 255.0))
  sketch.text_size(13.0)
  sketch.text("MOONBIT GAME KIT  /  WASM-GC TOY", 72.0, 150.0)
  sketch.fill(rgb(255.0, 255.0, 255.0))
  sketch.text_size(80.0)
  sketch.text_style(@p5.TextStyle::Bold)
  sketch.text("MOON", 66.0, 174.0)
  sketch.fill(rgb(120.0, 232.0, 255.0))
  sketch.text("RUNNER", 66.0, 242.0)
  sketch.text_style(@p5.TextStyle::Normal)
  sketch.fill(rgba(255.0, 255.0, 255.0, 185.0))
  sketch.text_size(19.0)
  sketch.text("月球跑酷 · 单指无尽跑酷", 72.0, 338.0)
  let blink = 0.55 + sketch.sin(game.phase_time() * 5.0) * 0.45
  sketch.fill(rgba(255.0, 226.0, 110.0, 220.0 * blink))
  sketch.text_size(24.0)
  sketch.text_style(@p5.TextStyle::Bold)
  sketch.text("TAP / SPACE TO RUN", 72.0, 382.0)
  sketch.text_style(@p5.TextStyle::Normal)
  sketch.fill(rgba(255.0, 255.0, 255.0, 135.0))
  sketch.text_size(13.0)
  sketch.text(
    "TAP = JUMP     HOLD / SECOND TAP = DASH     P = PAUSE", 72.0, 430.0,
  )
  sketch.text_align(@p5.HAlign::Right, vertical=@p5.VAlign::Top)
  sketch.fill(rgba(255.0, 255.0, 255.0, 95.0))
  sketch.text_size(11.0)
  sketch.text("BILIBILI AI 创造公开赛 S2", config.width - 42.0, 26.0)
  sketch.text(
    "DETERMINISTIC RUN · SEED " + hex_seed(config.seed),
    config.width - 42.0,
    46.0,
  )
  sketch.text_align(@p5.HAlign::Left, vertical=@p5.VAlign::Baseline)
}

///|
fn draw_playing_hints(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  if game.phase_time() > 6.0 {
    return
  }
  let fade = 1.0 - @p5.constrain((game.phase_time() - 3.5) / 2.5, 0.0, 1.0)
  sketch.no_stroke()
  sketch.text_align(@p5.HAlign::HCenter, vertical=@p5.VAlign::Top)
  sketch.fill(rgba(255.0, 255.0, 255.0, 150.0 * fade))
  sketch.text_size(14.0)
  sketch.text(
    "TAP TO JUMP  ·  HOLD OR TAP AGAIN TO DASH THROUGH",
    game.config().width / 2.0,
    game.config().height - 38.0,
  )
  sketch.text_align(@p5.HAlign::Left, vertical=@p5.VAlign::Baseline)
}

///|
fn draw_pause_overlay(sketch : @p5.Sketch) -> Unit {
  sketch.no_stroke()
  sketch.fill(rgba(2.0, 6.0, 18.0, 150.0))
  sketch.rect(0.0, 0.0, 960.0, 540.0)
  sketch.text_align(@p5.HAlign::HCenter, vertical=@p5.VAlign::VCenter)
  sketch.fill(rgb(255.0, 255.0, 255.0))
  sketch.text_size(44.0)
  sketch.text_style(@p5.TextStyle::Bold)
  sketch.text("PAUSED", 480.0, 250.0)
  sketch.text_style(@p5.TextStyle::Normal)
  sketch.fill(rgba(255.0, 255.0, 255.0, 150.0))
  sketch.text_size(15.0)
  sketch.text("TAP OR P TO RESUME", 480.0, 306.0)
  sketch.text_align(@p5.HAlign::Left, vertical=@p5.VAlign::Baseline)
}

///|
fn draw_game_over_overlay(sketch : @p5.Sketch, game : @game.Game) -> Unit {
  let config = game.config()
  let score = game.score()
  sketch.no_stroke()
  sketch.fill(rgba(3.0, 6.0, 18.0, 176.0))
  sketch.rect(0.0, 0.0, config.width, config.height)
  sketch.text_align(@p5.HAlign::HCenter, vertical=@p5.VAlign::Top)
  sketch.fill(rgb(255.0, 112.0, 94.0))
  sketch.text_size(14.0)
  sketch.text("RUN ENDED", config.width / 2.0, 136.0)
  sketch.fill(rgb(255.0, 255.0, 255.0))
  sketch.text_size(66.0)
  sketch.text_style(@p5.TextStyle::Bold)
  sketch.text(pad(score.score(), 6), config.width / 2.0, 160.0)
  sketch.text_style(@p5.TextStyle::Normal)
  sketch.fill(rgba(255.0, 255.0, 255.0, 155.0))
  sketch.text_size(13.0)
  sketch.text("SCORE", config.width / 2.0, 236.0)
  sketch.fill(rgb(126.0, 240.0, 255.0))
  sketch.text_size(18.0)
  sketch.text(
    pad(game.distance_m().floor().to_int(), 4) +
    " M     " +
    score.crystals().to_string() +
    " CRYSTALS     BEST " +
    pad(score.best(), 6),
    config.width / 2.0,
    272.0,
  )
  let blink = 0.55 + sketch.sin(game.phase_time() * 5.0) * 0.45
  sketch.fill(rgba(255.0, 226.0, 110.0, 230.0 * blink))
  sketch.text_size(22.0)
  sketch.text_style(@p5.TextStyle::Bold)
  sketch.text("TAP TO RETRY", config.width / 2.0, 350.0)
  sketch.text_style(@p5.TextStyle::Normal)
  sketch.fill(rgba(255.0, 255.0, 255.0, 110.0))
  sketch.text_size(12.0)
  sketch.text(
    "SAME SEED, SAME WORLD · SPACE / TAP · P TO PAUSE",
    config.width / 2.0,
    394.0,
  )
  sketch.fill(rgba(255.0, 255.0, 255.0, 90.0))
  sketch.text_size(10.0)
  sketch.text(
    "MOONBIT GAME KIT · BILIBILI AI 创造公开赛 S2",
    config.width / 2.0,
    466.0,
  )
  sketch.text_align(@p5.HAlign::Left, vertical=@p5.VAlign::Baseline)
}
