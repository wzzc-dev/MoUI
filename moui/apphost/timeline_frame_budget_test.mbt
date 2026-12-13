///|
fn host_timeline_clip(duration_ms~ : Double) -> @core.Timeline {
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
fn host_timeline_driver(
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
fn retire_host_presentation(driver : @apphost.HostRuntimeDriver) -> Unit {
  driver.mark_presentation_submitted()
  driver.presentation_done()
}

///|
test "redraw scheduler coalesces requests and settles to idle" {
  let scheduled : Array[Int32] = []
  let scheduler = @apphost.RedrawScheduler::new(schedule=() => scheduled.push(1))
  assert_true(scheduler.state() == @apphost.RedrawIdle)
  scheduler.request()
  assert_true(scheduler.state() == @apphost.RedrawScheduled)
  assert_true(scheduled.length() == 1)
  scheduler.request()
  assert_true(scheduled.length() == 1)
  scheduler.begin_redraw()
  assert_true(scheduler.state() == @apphost.RedrawInFrame)
  scheduler.request()
  assert_true(scheduler.state() == @apphost.RedrawFollowUpScheduled)
  assert_true(scheduled.length() == 1)
  scheduler.finish_redraw()
  assert_true(scheduler.state() == @apphost.RedrawScheduled)
  assert_true(scheduled.length() == 2)
  scheduler.begin_redraw()
  scheduler.finish_redraw()
  assert_true(scheduler.state() == @apphost.RedrawIdle)
  assert_false(scheduler.is_redraw_requested())
}

///|
test "host frame loop goes idle after the timeline completes" {
  let scheduled : Array[Int32] = []
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.empty() : @core.View[Unit]),
    size=@core.Size::new(width=120.0, height=80.0),
  )
  ignore(runtime.layout())
  let driver = @apphost.HostRuntimeDriver::new(runtime~, schedule_redraw=() => {
    scheduled.push(1)
  })
  let player = @core.TimelinePlayer::new(
    timeline=host_timeline_clip(duration_ms=24.0),
  )
  // Prime the synthetic frame clock: its first tick has a zero delta.
  runtime.advance_time(0.0)
  runtime.set_timeline_driver(host_timeline_driver(player))
  player.play()

  // The active timeline holds the redraw latch across host frames.
  driver.begin_redraw()
  assert_true(player.elapsed_ms() == 16.0)
  assert_true(driver.needs_presentation())
  ignore(driver.draw_frame())
  driver.finish_redraw()
  retire_host_presentation(driver)
  assert_true(driver.scheduler.state() == @apphost.RedrawScheduled)
  assert_true(scheduled.length() == 1)

  // This frame crosses the duration. It paints the terminal sample and then
  // releases both the runtime latch and the scheduler.
  driver.begin_redraw()
  assert_true(player.status() == @core.Completed)
  ignore(driver.draw_frame())
  driver.finish_redraw()
  retire_host_presentation(driver)
  assert_true(player.elapsed_ms() == 24.0)
  assert_true(driver.scheduler.state() == @apphost.RedrawIdle)
  assert_false(driver.needs_presentation())
  assert_true(scheduled.length() == 1)

  // Further host frames only advance the passive clock; they neither paint the
  // completed timeline nor schedule another redraw.
  ignore(driver.dispatch(@backend_host.Event::RedrawRequested))
  retire_host_presentation(driver)
  assert_true(driver.scheduler.state() == @apphost.RedrawIdle)
  assert_false(driver.needs_presentation())
  assert_true(scheduled.length() == 1)
  assert_true(player.elapsed_ms() == 24.0)
}
