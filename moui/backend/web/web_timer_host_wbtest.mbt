///|
test "web timer source dispatches elapsed browser frames and cleans up" {
  let frames : Array[@core.Frame] = []
  let source = web_timer_source_from_clock_with_wake(() => 100.0, _delay_ms => {
    ()
  })
  let subscription = source.subscription(
    interval_ms=250.0,
    key="web:timer-test",
    label="Web timer test",
    map=frame => frame,
  )
  let runtime_source = subscription.runtime_sources()[0]
  let cleanup = runtime_source.start(frame => frames.push(frame))
  web_timer_dispatch_due_at(349.0)
  inspect(frames.length(), content="0")
  web_timer_dispatch_due_at(350.0)
  inspect(frames.length(), content="1")
  inspect(frames[0].time_ms, content="350")
  inspect(frames[0].delta_ms, content="250")
  match cleanup {
    Some(cancel) => cancel()
    None => fail("expected browser timer cleanup")
  }
  web_timer_dispatch_due_at(700.0)
  inspect(frames.length(), content="1")
}

///|
test "web timer source arms the host loop for pending deadlines" {
  let wake_delays : Array[Double] = []
  let source = web_timer_source_from_clock_with_wake(() => 100.0, delay_ms => {
    wake_delays.push(delay_ms)
  })
  let subscription = source.subscription(
    interval_ms=250.0,
    key="web:timer-wake-test",
    label="Web timer wake test",
    map=frame => frame,
  )
  let runtime_source = subscription.runtime_sources()[0]
  let cleanup = runtime_source.start(_frame => ())
  inspect(wake_delays.length(), content="1")
  inspect(wake_delays[0], content="250")
  web_timer_dispatch_due_at(349.0)
  inspect(wake_delays.length(), content="2")
  inspect(wake_delays[1], content="1")
  web_timer_dispatch_due_at(350.0)
  inspect(wake_delays.length(), content="3")
  inspect(wake_delays[2], content="250")
  match cleanup {
    Some(cancel) => cancel()
    None => fail("expected browser timer cleanup")
  }
  web_timer_dispatch_due_at(700.0)
  inspect(wake_delays.length(), content="3")
}
