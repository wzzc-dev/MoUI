///|
/// One refresh boundary; the display-link callback body, so the
/// one-tick-per-owed-frame contract is testable without a display link.
extern "C" fn macos_async_frame_tick_publish() -> Unit = "moui_macos_frame_tick_publish"

///|
/// Park the bridge's attached flag so a stray wake never reaches AppKit from
/// a test, and drop any wake an earlier test left pending.
fn macos_async_loop_test_reset() -> Unit {
  macos_async_loop_set_attached(0)
  ignore(macos_async_loop_wait(0))
  ignore(macos_async_frame_tick_take())
}

///|
test "async loop bridge keeps a wake that arrives before the wait" {
  macos_async_loop_test_reset()
  // Nothing pending: a zero wait must not block and reports a timeout.
  assert_eq(macos_async_loop_wait(0), 0)
  // A wake that lands while nothing is waiting must make the next wait
  // return at once; a bare signal would be lost here and deadlock the runtime.
  macos_async_wake_main_loop()
  assert_eq(macos_async_loop_wait(0), 1)
  // The pending wake is consumed exactly once.
  assert_eq(macos_async_loop_wait(0), 0)
}

///|
test "async loop bridge wait times out when no wake arrives" {
  macos_async_loop_test_reset()
  let started = macos_perf_now_ms()
  assert_eq(macos_async_loop_wait(40), 0)
  let elapsed = macos_perf_now_ms() - started
  assert_true(elapsed >= 35.0)
  assert_true(elapsed < 2_000.0)
}

///|
test "display tick wakes at most once per owed frame" {
  macos_async_loop_test_reset()
  // An idle window: a refresh with nothing owed publishes no tick.
  macos_async_frame_tick_publish()
  assert_eq(macos_async_frame_tick_take(), 0)
  // The runtime owes a frame: the next refresh publishes exactly one tick...
  macos_async_frame_owed_mark()
  macos_async_frame_tick_publish()
  assert_eq(macos_async_frame_tick_take(), 1)
  // ...and the tick is consumed, so later refreshes stay quiet.
  macos_async_frame_tick_publish()
  assert_eq(macos_async_frame_tick_take(), 0)
  assert_eq(macos_async_loop_wait(0), 1)
}

///|
test "poll skips the AppKit pump when the runtime has immediately ready work" {
  assert_false(macos_async_loop_should_pump(Some(0)))
  assert_true(macos_async_loop_should_pump(Some(1)))
  assert_true(macos_async_loop_should_pump(None))
}

///|
test "async loop bridge without an app falls back to its own wait" {
  macos_async_loop_test_reset()
  let bridge : MacosAsyncLoop = {
    attached: None,
    exited: @cond_var.Cond::Cond(),
    exit_observed: false,
  }
  // No AppKit handler: poll still honors the non-blocking timeout mode.
  @external_loop_integration.ExternalEventLoop::poll(bridge, timeout=0)
  assert_false(bridge.exit_observed)
}

///|
test "async loop bridge exit is observed once and releases AppKit wakes" {
  macos_async_loop_test_reset()
  let bridge : MacosAsyncLoop = {
    attached: None,
    exited: @cond_var.Cond::Cond(),
    exit_observed: false,
  }
  macos_async_loop_set_attached(1)
  bridge.observe_exit()
  assert_true(bridge.exit_observed)
  // After the exit the bridge owns wakes again, so the parked window task can
  // be woken without touching AppKit.
  macos_async_wake_main_loop()
  assert_eq(macos_async_loop_wait(0), 1)
  // A second observation is a no-op and must not publish another exit.
  bridge.observe_exit()
  assert_true(bridge.exit_observed)
  assert_eq(macos_async_loop_wait(0), 0)
}
