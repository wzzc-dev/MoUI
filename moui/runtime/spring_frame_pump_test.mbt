///|
/// End-to-end idle evidence for the slot-owned spring: while the spring is
/// moving the runtime keeps paint/redraw dirty and dispatches `FrameTick`;
/// once it settles the paint plan is static, the redraw latch clears, and
/// later clock advances consume no further frames.

///|
fn spring_frame_pump_program() -> @core.Program[Unit, Unit] {
  @core.Program::simple(init=(), update=(model, _message) => model, view=_model => {
    (@views.text("spring") : @core.View[Unit]).spring_offset(
      dx=100.0,
      dy=0.0,
      spec=@core.SpringSpec::snappy(),
      key="idle",
    )
  })
}

///|
test "a settled spring stops the runtime frame pump" {
  let runtime = @runtime.AppRuntime::new_program(
    program=spring_frame_pump_program(),
    size=@core.Size::new(width=200.0, height=100.0),
  )
  ignore(runtime.layout())
  ignore(runtime.draw_frame())
  assert_true(runtime.needs_redraw())
  let mut time_ms = 0.0
  let mut ticks = 0
  while runtime.needs_redraw() && ticks < 80 {
    runtime.dispatch_event(Redraw(Explicit))
    time_ms = time_ms + 16.0
    runtime.advance_time(time_ms)
    ignore(runtime.draw_frame())
    ticks = ticks + 1
  }
  // The motion actually ran for several frames and terminated on its own.
  assert_true(ticks > 5)
  assert_true(ticks < 80)
  assert_false(runtime.needs_redraw())
  for _ in 0..<6 {
    time_ms = time_ms + 100.0
    runtime.advance_time(time_ms)
    assert_false(runtime.needs_redraw())
    ignore(runtime.draw_frame())
    assert_false(runtime.needs_redraw())
  }
}
