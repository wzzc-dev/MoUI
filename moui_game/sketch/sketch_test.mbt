///|
test "headless paint smoke advances the runner and emits UI" {
  let recorder = @p5.Recorder::new()
  let sketch = @p5.Sketch::new(recorder as &@p5.Surface, 960.0, 540.0)
  let runner = @sketch.Runner::new(seed=0xB11B)
  runner.handle(@game.PrimaryDown)
  runner.handle(@game.PrimaryUp)
  for frame in 0..<240 {
    runner.advance(frame.to_double() * 16.6667)
    @sketch.paint(sketch, runner.game())
  }
  let events = recorder.snapshot()
  assert_true(events.length() > 1000)
  let mut texts = 0
  let mut fills = 0
  for event in events {
    if event.has_prefix("text ") {
      texts = texts + 1
    }
    if event.has_prefix("fill ") || event.has_prefix("fill_rect ") {
      fills = fills + 1
    }
  }
  assert_true(texts > 0)
  assert_true(fills > 0)
  assert_true(runner.game().distance_px() > 100.0)
  assert_eq(runner.frames(), 240)
}

///|
test "same seed and input timeline is repeatable" {
  let left = @sketch.Runner::new(seed=0xB11B)
  let right = @sketch.Runner::new(seed=0xB11B)
  for frame in 0..<180 {
    let now = frame.to_double() * 16.6667
    left.advance(now)
    right.advance(now)
  }
  assert_eq(left.game().distance_px(), right.game().distance_px())
  assert_eq(left.game().score().score(), right.game().score().score())
  assert_eq(left.game().obstacles().length(), right.game().obstacles().length())
  assert_eq(left.game().crystals().length(), right.game().crystals().length())
}
