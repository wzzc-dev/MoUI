///|
fn timeline_test_clip(duration_ms~ : Double) -> @core.Timeline {
  @core.Timeline::clip(duration_ms~, tracks=[
    @core.Track::scalar(
      track=@core.ScalarTrack::new(key="x", keyframes=[
        @core.Keyframe::new(offset=0.0, value=0.0),
        @core.Keyframe::new(offset=1.0, value=100.0),
      ]),
    ),
  ])
}

///|
fn timeline_test_driver(
  player : @core.TimelinePlayer,
) -> (@core.Frame) -> @runtime.TimelineTick {
  fn(frame) {
    if player.status() != @core.Playing {
      @runtime.TimelineTick::Idle
    } else {
      player.advance(frame~)
      if player.is_active() {
        @runtime.TimelineTick::Active
      } else {
        @runtime.TimelineTick::Completed
      }
    }
  }
}

///|
fn timeline_test_runtime(redraw_count : Array[Int32]) -> @runtime.AppRuntime {
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.empty() : @core.View[Unit]),
    size=@core.Size::new(width=120.0, height=80.0),
  )
  ignore(runtime.layout())
  runtime.dispatch_event(Redraw(Explicit))
  ignore(runtime.draw_frame())
  // Prime the frame clock: the first tick has no previous timestamp and
  // therefore a zero delta.
  runtime.advance_time(0.0)
  runtime.set_redraw_callback(() => redraw_count.push(1))
  runtime
}

///|
fn timeline_present(runtime : @runtime.AppRuntime) -> Unit {
  runtime.dispatch_event(Redraw(Explicit))
  ignore(runtime.draw_frame())
}

///|
test "idle timeline keeps the clock and frame budget still" {
  let redraw_count : Array[Int32] = []
  let runtime = timeline_test_runtime(redraw_count)
  let player = @core.TimelinePlayer::new(
    timeline=timeline_test_clip(duration_ms=100.0),
  )
  runtime.set_timeline_driver(timeline_test_driver(player))
  runtime.advance_time(16.0)
  assert_true(player.status() == @core.Idle)
  assert_true(player.elapsed_ms() == 0.0)
  assert_false(runtime.needs_redraw())
  assert_false(runtime.needs_presentation())
  assert_true(redraw_count.is_empty())
  timeline_present(runtime)
  assert_true(redraw_count.is_empty())
}

///|
test "pause freezes time and resume continues without idle frames" {
  let redraw_count : Array[Int32] = []
  let runtime = timeline_test_runtime(redraw_count)
  let player = @core.TimelinePlayer::new(
    timeline=timeline_test_clip(duration_ms=200.0),
  )
  runtime.set_timeline_driver(timeline_test_driver(player))

  player.play()
  runtime.advance_time(16.0)
  assert_true(player.status() == @core.Playing)
  assert_true(player.elapsed_ms() == 16.0)
  assert_true(runtime.needs_redraw())
  timeline_present(runtime)
  assert_true(redraw_count.length() == 1)
  // The paint that observed an active timeline keeps the host awake.
  assert_true(runtime.needs_redraw())

  player.pause()
  timeline_present(runtime)
  let paints_while_paused = redraw_count.length()
  runtime.advance_time(32.0)
  assert_true(player.status() == @core.Paused)
  assert_true(player.elapsed_ms() == 16.0)
  assert_false(runtime.needs_redraw())
  assert_false(runtime.needs_presentation())
  timeline_present(runtime)
  assert_true(redraw_count.length() == paints_while_paused)

  player.resume()
  runtime.advance_time(48.0)
  assert_true(player.status() == @core.Playing)
  assert_true(player.elapsed_ms() == 32.0)
  assert_true(runtime.needs_redraw())
  let paints_after_resume = redraw_count.length()
  timeline_present(runtime)
  assert_true(redraw_count.length() == paints_after_resume + 1)
}

///|
test "cancel freezes elapsed time and stops requesting frames" {
  let redraw_count : Array[Int32] = []
  let runtime = timeline_test_runtime(redraw_count)
  let player = @core.TimelinePlayer::new(
    timeline=timeline_test_clip(duration_ms=200.0),
  )
  runtime.set_timeline_driver(timeline_test_driver(player))

  player.play()
  runtime.advance_time(16.0)
  timeline_present(runtime)
  assert_true(runtime.needs_redraw())

  player.cancel()
  // Consume the frame that was already requested by the last active paint.
  let paints_after_cancel = redraw_count.length()
  timeline_present(runtime)
  assert_true(redraw_count.length() == paints_after_cancel)
  assert_false(runtime.needs_redraw())
  runtime.advance_time(32.0)
  assert_true(player.status() == @core.Cancelled)
  assert_true(player.elapsed_ms() == 16.0)
  assert_false(runtime.needs_redraw())
  timeline_present(runtime)
  assert_true(redraw_count.length() == paints_after_cancel)
  runtime.advance_time(64.0)
  assert_true(player.elapsed_ms() == 16.0)
  assert_false(runtime.needs_redraw())
  assert_false(runtime.needs_presentation())
}

///|
test "completion paints one terminal sample and releases the frame latch" {
  let redraw_count : Array[Int32] = []
  let runtime = timeline_test_runtime(redraw_count)
  let player = @core.TimelinePlayer::new(
    timeline=timeline_test_clip(duration_ms=30.0),
  )
  runtime.set_timeline_driver(timeline_test_driver(player))

  player.play()
  runtime.advance_time(16.0)
  assert_true(player.status() == @core.Playing)
  timeline_present(runtime)
  assert_true(runtime.needs_redraw())
  let paints_while_active = redraw_count.length()

  runtime.advance_time(32.0)
  assert_true(player.status() == @core.Completed)
  assert_true(player.progress() == 1.0)
  assert_true(runtime.needs_redraw())
  timeline_present(runtime)
  // The terminal sample was painted by this frame; no follow-up request was
  // issued because the timeline latch released before the paint.
  assert_true(redraw_count.length() == paints_while_active)
  assert_false(runtime.needs_redraw())
  assert_false(runtime.needs_presentation())

  runtime.advance_time(96.0)
  assert_true(player.elapsed_ms() == 30.0)
  assert_false(runtime.needs_redraw())
  assert_true(redraw_count.length() == paints_while_active)
}
