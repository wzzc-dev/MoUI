///|
/// The AppKit event loop as the MoonBit async runtime's external loop.
///
/// `@async.set_external_event_loop` hands the runtime's idle wait to
/// `MacosAsyncLoop::poll`, which runs AppKit for the runtime's timeout. Input,
/// main-queue timers, display ticks and async I/O completions all end that
/// wait, so no source waits for a polling quantum: an idle window sleeps
/// inside AppKit until something happens.
///
/// The runtime's redraw scheduler does not request AppKit frames directly in
/// this mode. It marks a frame owed; the display link turns that mark into one
/// wake per refresh, and the next `poll` requests the redraw. That keeps
/// continuous animation at one frame per refresh without a busy render loop.
priv struct MacosAsyncLoop {
  mut attached : (@window_macos.EventLoop, MacosNativeHostBackend)?
  exited : @cond_var.Cond
  mut exit_observed : Bool
}

///|
let macos_async_loop : Ref[MacosAsyncLoop?] = Ref(None)

///|
extern "C" fn macos_async_wake_main_loop() -> Unit = "moui_macos_wake_main_loop"

///|
extern "C" fn macos_async_loop_set_attached(attached : Int32) -> Unit = "moui_macos_loop_set_attached"

///|
extern "C" fn macos_async_loop_wait(timeout_ms : Int32) -> Int32 = "moui_macos_loop_wait"

///|
extern "C" fn macos_async_frame_owed_mark() -> Unit = "moui_macos_frame_owed_mark"

///|
extern "C" fn macos_async_frame_tick_take() -> Int32 = "moui_macos_frame_tick_take"

///|
extern "C" fn macos_async_frame_clock_start_extern(ns_view : UInt64) -> Int32 = "moui_macos_frame_clock_start"

///|
extern "C" fn macos_async_frame_clock_stop() -> Unit = "moui_macos_frame_clock_stop"

///|
extern "C" fn macos_async_frame_clock_display_id() -> UInt32 = "moui_macos_frame_clock_display_id"

///|
extern "C" fn macos_async_frame_clock_refresh_millihz() -> Int32 = "moui_macos_frame_clock_refresh_millihz"

///|
/// Install the AppKit loop as the async runtime's external loop. Call once,
/// before the runtime starts: at the top of `async fn main`, ahead of the
/// first await. Returns whether an external loop is in place; a second call
/// keeps the first installation.
fn macos_install_external_event_loop() -> Bool {
  if macos_async_loop.val is Some(_) {
    return true
  }
  let bridge : MacosAsyncLoop = {
    attached: None,
    exited: @cond_var.Cond::Cond(),
    exit_observed: false,
  }
  macos_async_loop.val = Some(bridge)
  @async.set_external_event_loop(bridge)
  true
}

///|
/// Whether `macos_install_external_event_loop` ran for this process.
fn macos_external_event_loop_installed() -> Bool {
  macos_async_loop.val is Some(_)
}

///|
/// Hand the created app to the bridge. From here on AppKit owns the wait.
/// Attach and `poll` both run on the main thread between task turns, so the
/// hand-off never races a poll.
fn macos_async_loop_attach(
  event_loop : @window_macos.EventLoop,
  app : MacosNativeHostBackend,
) -> Unit {
  macos_async_loop_set_attached(1)
  let bridge = macos_async_loop.val.unwrap()
  bridge.attached = Some((event_loop, app))
}

///|
/// Park the window task until the bridge observes the AppKit exit. The task
/// returning is what tells the app its window loop is over.
async fn macos_async_loop_wait_for_exit() -> Unit {
  let bridge = macos_async_loop.val.unwrap()
  if !bridge.exit_observed {
    bridge.exited.wait()
  }
}

///|
/// Whether `poll` should run the AppKit pump for this timeout. `Some(0)` means
/// the runtime has immediately-ready work and the trait forbids entering a
/// wait; AppKit's run-loop iteration only returns on the next display tick, so
/// the pump is skipped and the runtime runs its tasks now. AppKit input and
/// redraw dispatch resume on the next timed or indefinite poll.
fn macos_async_loop_should_pump(timeout : Int32?) -> Bool {
  match timeout {
    Some(0) => false
    _ => true
  }
}

///|
/// Runs when the window task ends. A normal exit was already observed by
/// `poll`; if the task ends some other way (cancellation), shut AppKit down
/// and stop the clock so no display link outlives the task.
fn macos_async_loop_release(event_loop : @window_macos.EventLoop) -> Unit {
  let bridge = macos_async_loop.val.unwrap()
  if bridge.exit_observed {
    return
  }
  bridge.attached = None
  event_loop.exit()
  bridge.observe_exit()
}

///|
fn MacosAsyncLoop::observe_exit(self : MacosAsyncLoop) -> Unit {
  if self.exit_observed {
    return
  }
  self.exit_observed = true
  macos_async_loop_set_attached(0)
  macos_stop_frame_clock()
  self.exited.broadcast()
}

///|
impl @external_loop_integration.ExternalEventLoop for MacosAsyncLoop with fn poll(
  self,
  timeout?,
) {
  match self.attached {
    Some((event_loop, app)) if !self.exit_observed => {
      // A display tick that arrived for a frame the runtime owes becomes an
      // AppKit redraw request now; the pump below dispatches it.
      if macos_async_frame_tick_take() != 0 {
        app.redraw_frame_tick_windows()
      }
      if macos_async_loop_should_pump(timeout) {
        match event_loop.pump_app_events(timeout, app) {
          Exit(_) => self.observe_exit()
          Continue => ()
        }
      }
    }
    // No AppKit handler yet, or the loop already exited: the bridge's own
    // wait keeps the runtime's wake callback working in the meantime.
    _ => ignore(macos_async_loop_wait(timeout.unwrap_or(-1)))
  }
}

///|
/// Runs on the runtime's waiter thread: a C call only, as the trait requires.
impl @external_loop_integration.ExternalEventLoop for MacosAsyncLoop with fn get_wakeup_callback_for_foreign_thread(
  _self,
) {
  fn() { macos_async_wake_main_loop() }
}

///|
impl @external_loop_integration.ExternalEventLoop for MacosAsyncLoop with fn terminate(
  _self,
) {
  macos_async_loop_set_attached(0)
  macos_stop_frame_clock()
}

///|
/// Start the display link that wakes the loop for owed frames. Returns
/// whether it runs; a headless host returns false and owed frames fall back
/// to a main-queue timer.
fn macos_async_frame_clock_start(window : @window_macos.Window) -> Bool {
  match macos_native_view_handle(window) {
    Some(view) => macos_async_frame_clock_start_extern(view) != 0
    None => false
  }
}
