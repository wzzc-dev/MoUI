///|
test "static OpenUI response renders reference components" {
  let harness = @test_support.WidgetHarness::from_program(
    program=@app.program_static(),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("OpenUI Revenue Desk"))
  assert_true(harness.has_text("Open pipeline"))
  assert_true(harness.has_text("Ada Lovelace"))
  assert_true(harness.has_text("Mon"))
  assert_true(harness.has_text("Prioritize"))
  assert_true(harness.has_text("Reset priority"))
}

///|
test "OpenUI button action updates host state" {
  let model = @app.static_model()
  assert_eq(@app.state_value(model, "$priority").to_text(), "all")
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("Priority: all"))
  harness.tap_text("Prioritize")
  assert_eq(@app.state_value(model, "$priority").to_text(), "high")
  assert_true(harness.has_text("Priority: high"))
}

///|
test "OpenUI tabs switch through the bound state store" {
  let harness = @test_support.WidgetHarness::from_program(
    program=@app.program_static(),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("Q1") == false)
  harness.tap_text("Forecast")
  assert_true(harness.has_text("Q1"))
}

///|
test "live model streams SSE events into the session and renders" {
  let requests : Ref[Array[@app.LiveRequest]] = Ref([])
  let events : Ref[Array[@app.LiveEvent]] = Ref([])
  let cancelled : Ref[Bool] = Ref(false)
  let transport = @app.LiveTransport::new(
    url="http://localhost/stream",
    model=Some("fake-model"),
    start=request => requests.val.push(request),
    poll=() => {
      let queued = events.val
      events.val = []
      queued
    },
    cancel=() => cancelled.val = true,
  )
  let model = @app.live_model(transport)
  assert_true(
    requests.val[0].url.has_prefix("http://localhost/stream?payload="),
  )
  assert_true(requests.val[0].payload.contains("\"model\":\"fake-model\""))
  assert_true(requests.val[0].payload.contains("Build a revenue dashboard"))
  events.val.push(
    @app.LiveEvent::Chunk(
      "]]>openui:content\nroot = Stack([t])\nt = Text(\"Live ready\")\n",
    ),
  )
  events.val.push(@app.LiveEvent::Chunk("]]>openui:end"))
  events.val.push(@app.LiveEvent::Complete)
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(@app.live_status(model), "stream complete")
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("Live ready"))
  assert_true(harness.has_text("SSE chunks: 2"))
}

///|
test "live model surfaces retry and abort status" {
  let events : Ref[Array[@app.LiveEvent]] = Ref([])
  let requests : Ref[Array[@app.LiveRequest]] = Ref([])
  let cancelled : Ref[Bool] = Ref(false)
  let transport = @app.LiveTransport::new(
    url="http://localhost/stream",
    start=request => requests.val.push(request),
    poll=() => {
      let queued = events.val
      events.val = []
      queued
    },
    cancel=() => cancelled.val = true,
  )
  let model = @app.live_model(transport, prompt="Build live")
  events.val.push(@app.LiveEvent::Retrying(1, 500.0))
  events.val.push(
    @app.LiveEvent::Failed(@openui.OpenUiFailureKind::Transport, "reset"),
  )
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(@app.live_status(model), "stream failed: reset")
  assert_true(@app.live_request_payload(model).contains("Build live"))
  ignore(@app.update(model, @app.Msg::Retry))
  assert_eq(requests.val.length(), 2)
  assert_eq(@app.live_session(model).unwrap().turn_history().length(), 0)
  ignore(@app.update(model, @app.Msg::Abort))
  assert_true(cancelled.val)
  assert_eq(@app.live_status(model), "aborted")
}

///|
test "live retry drops a partial attempt before replaying the response" {
  let events : Ref[Array[@app.LiveEvent]] = Ref([])
  let transport = @app.LiveTransport::new(
    url="http://localhost/stream",
    start=_request => (),
    poll=() => {
      let queued = events.val
      events.val = []
      queued
    },
    cancel=() => (),
  )
  let model = @app.live_model(transport, prompt="Build live")
  events.val.push(
    @app.LiveEvent::Chunk(
      "]]>openui:content\nroot = Stack([t])\nt = Text(\"partial\")\n",
    ),
  )
  ignore(@app.update(model, @app.Msg::Tick))
  events.val.push(@app.LiveEvent::Retrying(2, 500.0))
  events.val.push(
    @app.LiveEvent::Chunk(
      "]]>openui:content\nroot = Stack([t])\nt = Text(\"fresh\")\n]]>openui:end",
    ),
  )
  events.val.push(@app.LiveEvent::Complete)
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(@app.live_status(model), "stream complete")
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("fresh"))
  assert_true(harness.has_text("partial") == false)
}
