///|
/// Small deterministic particle layer. It deliberately covers only pooled
/// point particles with velocity, gravity, drag, and a finite lifetime.
#derive(Eq)
pub(all) enum ParticleKind {
  Dust
  Spark
  Crystal
  Debris
}

///|
pub(all) struct Particle {
  mut x : Double
  mut y : Double
  mut vx : Double
  mut vy : Double
  mut life : Double
  max_life : Double
  size : Double
  kind : ParticleKind
}

///|
pub struct ParticleSystem {
  priv mut particles : Array[Particle]
  priv rng : Rng
}

///|
pub fn ParticleSystem::new(seed : UInt32) -> ParticleSystem {
  { particles: [], rng: Rng::new(seed), }
}

///|
pub fn ParticleSystem::particles(self : ParticleSystem) -> Array[Particle] {
  self.particles
}

///|
pub fn ParticleSystem::live_count(self : ParticleSystem) -> Int32 {
  self.particles.length()
}

///|
pub fn ParticleSystem::clear(self : ParticleSystem) -> Unit {
  self.particles.clear()
}

///|
pub fn ParticleSystem::emit(
  self : ParticleSystem,
  kind : ParticleKind,
  x : Double,
  y : Double,
  count : Int32,
  speed~ : Double = 80.0,
  size~ : Double = 3.0,
  life~ : Double = 0.6,
) -> Unit {
  for _ in 0..<count.max(0) {
    let angle = self.rng.range(0.0, particle_tau())
    let magnitude = self.rng.range(speed * 0.35, speed)
    let lifetime = self.rng.range(life * 0.55, life)
    self.particles.push({
      x,
      y,
      vx: @cmath.cos(angle) * magnitude,
      vy: @cmath.sin(angle) * magnitude,
      life: lifetime,
      max_life: lifetime,
      size: self.rng.range(size * 0.55, size),
      kind,
    })
  }
}

///|
pub fn ParticleSystem::update(self : ParticleSystem, delta_s : Double) -> Unit {
  if delta_s <= 0.0 {
    return
  }
  let alive : Array[Particle] = []
  for particle in self.particles {
    particle.life = particle.life - delta_s
    if particle.life <= 0.0 {
      continue
    }
    let gravity = match particle.kind {
      Dust => 90.0
      Spark => 520.0
      Crystal => 160.0
      Debris => 900.0
    }
    particle.vy = particle.vy + gravity * delta_s
    let drag = match particle.kind {
      Dust => 0.92
      Spark => 0.80
      Crystal => 0.88
      Debris => 0.94
    }
    particle.vx = particle.vx * drag
    particle.x = particle.x + particle.vx * delta_s
    particle.y = particle.y + particle.vy * delta_s
    alive.push(particle)
  }
  self.particles = alive
}

///|
fn particle_tau() -> Double {
  6.283185307179586
}
