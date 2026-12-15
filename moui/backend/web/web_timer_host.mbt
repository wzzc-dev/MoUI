///|
priv struct WebTimerRegistration {
  token : Int32
  interval_ms : Double
  last_time_ms : Double
  dispatch : (@core.Frame) -> Unit
  schedule_wake : ((Double) -> Unit)?
}

///|
priv struct WebTimerRegistry {
  mut next_token : Int32
  mut registrations : Array[WebTimerRegistration]
}

///|
fn WebTimerRegistry::new() -> WebTimerRegistry {
  { next_token: 1, registrations: [], }
}

///|
let web_timer_registry : Ref[WebTimerRegistry] = Ref(WebTimerRegistry::new())

///|
/// Construct a browser timer source backed by the browser event-loop's
/// monotonic `performance.now()` clock. The Web host drains due registrations
/// on each event-loop turn, and the returned cleanup removes its registration.
pub fn web_timer_source() -> @services.TimerSource {
  web_timer_source_from_clock_with_wake(() => web_timer_now_ms().to_double(), delay_ms => {
    web_timer_schedule_timeout(delay_ms.max(1.0).ceil().to_int())
  })
}

///|
fn web_timer_source_from_clock_with_wake(
  clock : () -> Double,
  schedule_wake : (Double) -> Unit,
) -> @services.TimerSource {
  @services.TimerSource::new(start=(interval_ms, dispatch) => {
    let token = web_timer_registry.val.next_token
    web_timer_registry.val.next_token = token + 1
    let now_ms = clock()
    web_timer_registry.val.registrations.push({
      token,
      interval_ms: interval_ms.max(1.0),
      last_time_ms: now_ms,
      dispatch,
      schedule_wake: Some(schedule_wake),
    })
    web_timer_arm_next_at(now_ms)
    Some(() => web_timer_remove(token))
  })
}

///|
fn web_timer_dispatch_due() -> Unit {
  web_timer_dispatch_due_at(web_timer_now_ms().to_double())
}

///|
fn web_timer_dispatch_due_at(now_ms : Double) -> Unit {
  let next : Array[WebTimerRegistration] = []
  for registration in web_timer_registry.val.registrations {
    let elapsed = (now_ms - registration.last_time_ms).max(0.0)
    if elapsed >= registration.interval_ms {
      (registration.dispatch)(
        @core.Frame::new(time_ms=now_ms, delta_ms=elapsed),
      )
      next.push({ ..registration, last_time_ms: now_ms, })
    } else {
      next.push(registration)
    }
  }
  web_timer_registry.val.registrations = next
  web_timer_arm_next_at(now_ms)
}

///|
/// Arm the host event loop for the earliest pending timer. Without this the
/// browser would only call `new_events` after unrelated input, so an app timer
/// subscription would remain at its initial frame until the user clicked.
fn web_timer_arm_next_at(now_ms : Double) -> Unit {
  let mut earliest : Double? = None
  let mut scheduler : ((Double) -> Unit)? = None
  for registration in web_timer_registry.val.registrations {
    let elapsed = (now_ms - registration.last_time_ms).max(0.0)
    let remaining = (registration.interval_ms - elapsed).max(0.0)
    let next = match earliest {
      Some(current) =>
        if remaining < current {
          Some(remaining)
        } else {
          Some(current)
        }
      None => Some(remaining)
    }
    earliest = next
    if scheduler is None && registration.schedule_wake is Some(_) {
      scheduler = registration.schedule_wake
    }
  }
  match (earliest, scheduler) {
    (Some(delay_ms), Some(schedule)) => schedule(delay_ms)
    _ => ()
  }
}

///|
fn web_timer_remove(token : Int32) -> Unit {
  let next : Array[WebTimerRegistration] = []
  for registration in web_timer_registry.val.registrations {
    if registration.token != token {
      next.push(registration)
    }
  }
  web_timer_registry.val.registrations = next
}

///|
extern "wasm" fn web_timer_now_ms() -> Int64 = "window_web" "now_ms"

///|
extern "wasm" fn web_timer_schedule_timeout(delay_ms : Int32) -> Unit = "window_web" "schedule_timeout"
