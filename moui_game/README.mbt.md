# MoonBit Game Kit

`wzzc-dev/moui_game` is a small, renderer-neutral 2D game kit for MoonBit. It
owns simulation and presentation inputs, not a platform host:

- fixed-step/delta game loop support;
- scene entities, transforms, AABB/circle collision, and a camera;
- seeded level generation and deterministic random numbers;
- portable pointer/keyboard input mapping;
- score, crystal combo, and a compact particle system;
- a `p5` sketch layer and a headless test renderer.

The kit intentionally does not include an ECS, editor, audio pipeline, asset
loader, backend, or renderer package. Hosts provide the surface, event loop, and
I/O.

## Packages

| Package | Role |
|---|---|
| `wzzc-dev/moui_game` | Simulation, math, collision, input mapping, level, score, particles, camera |
| `wzzc-dev/moui_game/sketch` | `Runner` clock/input helper and the Moon Runner p5 paint layer |

The root package imports only MoonBit core math. The sketch package imports
`wzzc-dev/moui_p5`; neither package imports a platform backend or a concrete
renderer.

## Quickstart

```moonbit nocheck
import {
  "wzzc-dev/moui_game" @game,
}

let config = @game.GameConfig::new(seed=0xB11B)
let game = @game.Game::new(config=config)
game.handle(@game.Press) // start from attract + jump

for _ in 0..<240 {
  game.update(1.0 / 60.0)
}

println(game.score().score())
println(game.phase())
```

Use a fixed-step accumulator when the host calls at an irregular frame rate:

```moonbit nocheck
let step = @game.FixedStep::new(
  steps_per_second=60.0,
  max_frame_ms=100.0,
  max_steps=4,
)
let steps = step.push(delta_ms)
for _ in 0..<steps {
  game.update(step.step_seconds())
}
```

`FixedStep::push` rejects negative/NaN deltas, clamps long host stalls, and
retains leftover time for the next frame.

## State and input

`GamePhase` is `Attract`, `Playing`, `Paused`, or `GameOver`. Attract mode uses
the same seeded world and a procedural autopilot, so it is useful for an
attract loop or recording. Pressing during attract starts the run immediately;
a press after game over restarts after the short input lockout.

`InputCode` is the host-neutral layer. `InputCode::action()` and
`code_for_key`/`code_for_pointer` map browser-style events:

| Event | Code | Action |
|---|---|---|
| pointer/touch down, `Space`, `ArrowUp`, `W` | `PrimaryDown` | `Press` |
| pointer/touch up | `PrimaryUp` | `Release` |
| `D`, `Shift`, `ArrowDown` | `DashDown` | `Dash` |
| `R` down | `RestartDown` | `Restart` |
| `P`/`Escape` down | `PauseDown` | `Pause` |

The first tap jumps. A second tap while airborne, or holding the primary input
for 0.16 s, starts a dash. Dash has a cooldown, grants collision immunity while
active, and increases run speed. There is one air dash per jump.

## Geometry and collision

```moonbit nocheck
let body = @game.Aabb::new(10.0, 20.0, 38.0, 58.0)
let rock = @game.Aabb::new(30.0, 40.0, 20.0, 20.0)
assert_true(body.overlaps(rock))

let pickup = @game.Circle::new(44.0, 48.0, 7.0)
assert_true(pickup.overlaps_aabb(rock))
```

`Aabb::overlaps` rejects touching edges. `Circle::overlaps_aabb` uses the
closest point on the rectangle, so corner hits are exact. The game uses the
logical playfield `960 x 540`, ground at `y = 432`, and a `214`-pixel player
anchor by default.

## Seeded level generation

```moonbit nocheck
///|
let level = @game.LevelGenerator::new(0xB11B, ground_y=432.0)

///|
let chunk = level.next_chunk()
```

`LevelGenerator` emits low rocks, spires, drones, crystal arcs, and optional
second beats. The same seed and chunk count produce identical obstacles and
crystals. Runs use seed `0xB11B` by default; pass `GameConfig::new(seed=...)`
for a different repeatable demo. `Rng` is a deterministic 32-bit LCG shared by
level and particle generation.

## Score, combo, particles, camera

`ScoreState::register_crystal(base_points)` awards points with a multiplier
that steps up every three crystals and caps at `5`. The combo expires after
`2.4 s`; `finish()` records the best score and breaks the combo.

`ParticleSystem::emit` supports `Dust`, `Spark`, `Crystal`, and `Debris` with
lifetime, size, gravity, and drag. `Camera::shake(strength, duration_s)` returns
a decaying `Vec2` from `Camera::offset()`. `parallax_offset` wraps scroll for
star/dust layers.

## Rendering with p5

`@game_sketch.paint(sketch, game)` paints the complete Moon Runner scene:
parallax space, moon ground, astronaut, obstacles, crystals, particles, HUD,
combos, score, and state overlays. A host supplies any `@p5.Surface`
implementation; the same paint call works with `@p5.Recorder` in tests.

For the Toy entrypoint:

```moonbit nocheck
let runner = @game_sketch.Runner::new(seed=0xB11B)
runner.advance(now_ms)
runner.handle(@game.PrimaryDown)
@game_sketch.paint(sketch, runner.game())
```

`Runner` owns the fixed-step accumulator and maps portable input to game
actions. It does not own a window, backend, or canvas; those stay in the
composition root.

## Moon Runner usage

`examples/moon_runner` is the playable product demo:

- `toy_wasm/` exports five wasm entrypoints and implements a minimal Canvas2D
  `ToyCanvasSurface`;
- `toy_source/` is the relative-path HTML/CSS/JS host;
- `package-toy.mjs` builds, stages, zips, and validates the Bilibili Toy.

The Toy imports `moui_game`, `moui_game/sketch`, and `moui_p5` only at that
composition root. It uses wasm-gc, Canvas2D, and no WebGPU, backend, network
API, UGC, chat, or LLM call.

## Tests

Focused headless tests cover:

- AABB/circle collision and touching-edge behavior;
- fixed-step clamping;
- seeded reproducibility and jumpable chunk spacing;
- keyboard/pointer input mapping;
- score/combo multiplication and decay;
- attract/play/pause/game-over/restart transitions;
- tap jump, air dash, and hold dash;
- a 600-frame headless game smoke run;
- a 240-frame p5 paint smoke and deterministic rerun.

```sh
moon check moui_game --target native
moon test moui_game --target native
moon test moui_game --target wasm-gc
moon check moui_game/sketch --target native
moon test moui_game/sketch --target native
moon check examples/moon_runner/toy_wasm --target wasm-gc
```

## Boundary

Game rules, progression, seeded chunks, and draw-friendly state belong here.
Hosts and concrete renderers belong outside the kit. The p5 paint layer is a
presentation adapter, not a second source of game rules. Keep new built-in MoUI
controls in `moui/views`, not in this addon.
