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
test "recording viewport keeps stream and interaction targets visible" {
  let harness = @test_support.WidgetHarness::from_program(
    program=@app.program_static(),
    width=1040.0,
    height=820.0,
  )
  let viewport = harness.size()
  for
    text in [
      "OpenUI Lang 1.1 renderer", "stream complete", "Prioritize", "Forecast", "Overview",
      "Closed", "Note", "Finish now", "Replay stream",
    ] {
    guard harness.text_frame(text) is Some(frame) else {
      fail("expected visible text frame for " + text)
    }
    assert_true(frame.origin.x >= 0.0)
    assert_true(frame.origin.y >= 0.0)
    assert_true(frame.origin.x + frame.size.width <= viewport.width)
    assert_true(frame.origin.y + frame.size.height <= viewport.height)
  }
  assert_true(harness.has_text("Host event: none"))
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
  assert_true(requests.val[0].payload.contains("Build a Q4 revenue cockpit"))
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

///|
test "web query gates live streaming and keeps the canned path" {
  let environment = @services.AppEnvironment::new()
  assert_true(
    @app.stream_mode_from_query("?debug=1") is @app.StreamMode::Canned,
  )
  match
    @app.stream_mode_from_query(
      "?debug=1&stream_url=http%3A%2F%2F127.0.0.1%3A8787%2Fstream&model=openui-demo&headers=Authorization%3A%20Bearer%20demo%3B%20X-Route%3A%20alpha",
    ) {
    @app.StreamMode::Live(config) => {
      assert_eq(config.stream_url, "http://127.0.0.1:8787/stream")
      assert_eq(config.model, Some("openui-demo"))
      assert_eq(config.headers, [
        ("Authorization", "Bearer demo"),
        ("X-Route", "alpha"),
      ])
    }
    @app.StreamMode::Canned => fail("stream_url must enable live mode")
  }
  let factory_calls : Ref[Int32] = Ref(0)
  let canned = @app.program_for_query(environment, "?debug=1&model=ignored", config => {
    factory_calls.val += 1
    @app.LiveTransport::new(
      url=config.stream_url,
      start=_request => (),
      poll=() => [],
      cancel=() => (),
    )
  })
  let (canned_model, _) = canned.runtime_init()
  assert_eq(factory_calls.val, 0)
  assert_eq(@app.live_status(canned_model), "")
  let requests : Ref[Array[@app.LiveRequest]] = Ref([])
  let live = @app.program_for_query(
    environment,
    "?debug=1&stream_url=http%3A%2F%2F127.0.0.1%3A8787%2Fstream&model=openui-demo",
    config => {
      factory_calls.val += 1
      @app.LiveTransport::new(
        url=config.stream_url,
        headers=config.headers,
        model=config.model,
        start=request => requests.val.push(request),
        poll=() => [],
        cancel=() => (),
      )
    },
  )
  let (live_model, _) = live.runtime_init()
  assert_eq(factory_calls.val, 1)
  assert_eq(@app.live_status(live_model), "sending request to openui-demo")
  assert_eq(requests.val.length(), 1)
  assert_true(
    requests.val[0].url.has_prefix("http://127.0.0.1:8787/stream?payload="),
  )
  assert_true(requests.val[0].payload.contains("\"model\":\"openui-demo\""))
  assert_true(requests.val[0].payload.contains("Build a Q4 revenue cockpit"))
}

///|
test "web wire events map chunks, retry, failure, and abort callbacks" {
  let events : Ref[Array[@app.LiveEvent]] = Ref([])
  let cancelled : Ref[Bool] = Ref(false)
  let transport = @app.LiveTransport::new(
    url="http://127.0.0.1:8787/stream",
    start=_request => (),
    poll=() => {
      let queued = events.val
      events.val = []
      queued
    },
    cancel=() => cancelled.val = true,
  )
  let model = @app.live_model(transport, prompt="Build web live")
  let wire = "[" +
    "{\"type\":\"connecting\"}," +
    "{\"type\":\"connected\"}," +
    "{\"type\":\"chunk\",\"text\":\"]]>openui:content\\nroot = Stack([t])\\nt = Text(\\\"Web live\\\")\\n\"}," +
    "{\"type\":\"chunk\",\"text\":\"]]>openui:end\"}," +
    "{\"type\":\"complete\"}" +
    "]"
  let decoded = @app.decode_live_events(wire)
  assert_eq(decoded.length(), 5)
  for event in decoded {
    events.val.push(event)
  }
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
  assert_true(harness.has_text("Web live"))
  assert_true(harness.has_text("SSE chunks: 2"))
  let retrying = @app.decode_live_events(
    "[{\"type\":\"retrying\",\"attempt\":2,\"delay_ms\":500},{\"type\":\"failed\",\"kind\":\"protocol\",\"message\":\"relay down\"}]",
  )
  assert_eq(retrying.length(), 2)
  for event in retrying {
    events.val.push(event)
  }
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(@app.live_status(model), "stream failed: relay down")
  let failed_harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  assert_true(failed_harness.has_text("Retries: 1"))
  assert_eq(@app.decode_live_events("").length(), 0)
  let malformed = @app.decode_live_events("{not json")
  assert_eq(malformed.length(), 1)
  ignore(@app.update(model, @app.Msg::Abort))
  assert_true(cancelled.val)
  assert_eq(@app.live_status(model), "aborted")
}

///|
fn demo_ticket_rows(model : @app.Model) -> Array[@openui.OpenUiValue] {
  match @app.runtime_query_result(model, "tickets") {
    Some(@openui.OpenUiValue::Object(fields)) =>
      match fields.get("rows") {
        Some(@openui.OpenUiValue::Array(rows)) => rows
        _ => []
      }
    _ => []
  }
}

///|
fn demo_field(
  value : @openui.OpenUiValue,
  name : String,
) -> @openui.OpenUiValue {
  match value {
    @openui.OpenUiValue::Object(fields) =>
      fields.get(name).unwrap_or(@openui.OpenUiValue::Null)
    _ => @openui.OpenUiValue::Null
  }
}

///|
test "canned demo mounts runtime and renders query rows" {
  let model = @app.static_model()
  let calls = @app.runtime_tool_calls(model)
  assert_eq(calls.length(), 1)
  assert_eq(calls[0].tool, "listTickets")
  assert_eq(demo_field(calls[0].args, "status").to_text(), "open")
  let rows = demo_ticket_rows(model)
  assert_eq(rows.length(), 2)
  let harness = @test_support.WidgetHarness::from_program(
    program=@app.program_static(),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("Printer offline"))
  assert_true(harness.has_text("Tickets in view: 2"))
  assert_true(
    harness.has_text("Tools: 1 calls; last listTickets {status:\"open\"}"),
  )
}

///|
test "canned demo Create records createTicket and refreshes ticket count" {
  let model = @app.static_model()
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  assert_eq(demo_ticket_rows(model).length(), 2)
  harness.tap_text("Create")
  let calls = @app.runtime_tool_calls(model)
  assert_eq(calls.length(), 3)
  assert_eq(calls[1].tool, "createTicket")
  assert_eq(demo_field(calls[1].args, "title").to_text(), "Printer offline")
  assert_eq(calls[2].tool, "listTickets")
  let mutation = @app.runtime_mutation_result(model, "newTicket").unwrap()
  assert_eq(demo_field(mutation, "status").to_text(), "success")
  assert_eq(demo_field(demo_field(mutation, "data"), "id").to_debug_text(), "1")
  assert_eq(demo_ticket_rows(model).length(), 3)
  assert_true(harness.has_text("Tickets in view: 3"))
  assert_true(
    @app.last_host_event(model).contains("Actions [Run, Run, ToAssistant]"),
  )
}

///|
test "demo status select reruns listTickets with the new filter" {
  let model = @app.static_model()
  ignore(
    @app.update(
      model,
      @app.Msg::Ui(@openui.OpenUiEvent::SelectSet("$status", "closed")),
    ),
  )
  assert_eq(@app.state_value(model, "$status").to_text(), "closed")
  let calls = @app.runtime_tool_calls(model)
  assert_eq(calls.length(), 2)
  assert_eq(calls[1].tool, "listTickets")
  assert_eq(demo_field(calls[1].args, "status").to_text(), "closed")
  assert_eq(demo_ticket_rows(model).length(), 1)
  assert_true(@app.last_host_event(model).contains("SelectSet"))
}

///|
test "demo custom action and OpenUrl surface host and runtime events" {
  let model = @app.static_model()
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  harness.tap_text("Copy status")
  assert_eq(@app.last_host_event(model), "Action CopyToClipboard")
  assert_eq(@app.runtime_events(model)[0].event_type, "CopyToClipboard")
  assert_true(harness.has_text("Host event: Action CopyToClipboard"))
  harness.tap_text("Open docs")
  assert_eq(@app.last_host_event(model), "Action OpenUrl")
  let events = @app.runtime_events(model)
  assert_eq(events[events.length() - 1].event_type, "open_url")
  assert_true(harness.has_text("Host event: Action OpenUrl"))
}

///|
test "live completion mounts runtime and demo tools" {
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
      "]]>openui:content\n$status = \"open\"\nroot = Stack([Metric(\"Tickets\", @Count(tickets.rows))])\ntickets = Query(\"listTickets\", {status: $status}, {rows: []})\n]]>openui:end",
    ),
  )
  events.val.push(@app.LiveEvent::Complete)
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(@app.live_status(model), "stream complete")
  assert_eq(demo_ticket_rows(model).length(), 2)
  assert_eq(@app.runtime_tool_calls(model).length(), 1)
}

///|
test "demo validation blocks submit and allows it after fixing the email" {
  let model = @app.static_model()
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("Validation demo"))
  assert_true(harness.has_text("Submit email"))
  assert_eq(
    @app.runtime_field_error(model, "emailInput").unwrap_or(""),
    "required",
  )
  assert_true(harness.has_text("Validation email: required"))
  assert_true(harness.has_text("Submit: ready"))
  harness.tap_text("Submit email")
  assert_eq(@app.runtime_events(model).length(), 0)
  assert_eq(@app.runtime_form_valid(model, "signup"), false)
  let blocked = @app.runtime_last_blocked_submit(model).unwrap()
  assert_eq(blocked.form_name, "signup")
  assert_eq(blocked.fields[0].field_name, "email")
  assert_eq(blocked.fields[0].error.unwrap_or(""), "required")
  assert_true(harness.has_text("Submit signup: blocked: required"))
  ignore(
    @app.update(
      model,
      @app.Msg::Ui(@openui.OpenUiEvent::InputSet("$email", "nope")),
    ),
  )
  assert_eq(
    @app.runtime_field_error(model, "emailInput").unwrap_or(""),
    "email",
  )
  harness.tap_text("Submit email")
  assert_eq(@app.runtime_events(model).length(), 0)
  assert_true(harness.has_text("Validation email: email"))
  assert_true(harness.has_text("Submit signup: blocked: email"))
  ignore(
    @app.update(
      model,
      @app.Msg::Ui(@openui.OpenUiEvent::InputSet("$email", "a@b.co")),
    ),
  )
  assert_true(@app.runtime_field_error(model, "emailInput") is None)
  assert_true(@app.runtime_form_valid(model, "signup"))
  harness.tap_text("Submit email")
  let events = @app.runtime_events(model)
  assert_eq(events.length(), 1)
  assert_eq(events[0].event_type, "continue_conversation")
  assert_eq(events[0].human_friendly_message, "Email submitted")
  assert_true(@app.runtime_last_blocked_submit(model) is None)
  assert_true(harness.has_text("Validation: fields pass"))
  assert_true(harness.has_text("Submit: ready"))
  assert_true(harness.has_text("Runtime events: 1; last continue_conversation"))
}

///|
test "live demo validation blocks a form submit without starting a turn" {
  let requests : Ref[Array[@app.LiveRequest]] = Ref([])
  let events : Ref[Array[@app.LiveEvent]] = Ref([])
  let transport = @app.LiveTransport::new(
    url="http://localhost/stream",
    start=request => requests.val.push(request),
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
      "]]>openui:content\n$email = \"\"\nroot = Stack([Form(\"signup\", [emailInput, send])])\nemailInput = Input(\"email\", \"Live email\", \"text\", { required: true, email: true }, $email)\nsend = Button(\"Submit live\", Action([@ToAssistant(\"Live sent\")]))\n]]>openui:end",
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
  assert_true(harness.has_text("Validation email: required"))
  harness.tap_text("Submit live")
  assert_eq(@app.runtime_events(model).length(), 0)
  assert_eq(requests.val.length(), 1)
  assert_true(harness.has_text("Submit signup: blocked: required"))
  ignore(
    @app.update(
      model,
      @app.Msg::Ui(@openui.OpenUiEvent::InputSet("$email", "a@b.co")),
    ),
  )
  harness.tap_text("Submit live")
  assert_eq(requests.val.length(), 2)
  assert_eq(@app.live_status(model), "sending request to model")
  assert_true(@app.runtime_last_blocked_submit(model) is None)
}

///|
fn live_test_valid_demo_source() -> String {
  "]]>openui:content\n" +
  "root = Stack([header, metrics, tabs, actions, footer, signupCard], \"column\", 12)\n" +
  "$tab = \"overview\"\n" +
  "$priority = \"normal\"\n" +
  "header = Text(\"Live Q4 Revenue\", \"heading\")\n" +
  "metrics = Stack([m1, m2, m3], \"row\", 12)\n" +
  "m1 = Metric(\"Revenue\", 840000)\n" +
  "m2 = Metric(\"Target\", 1000000)\n" +
  "m3 = Metric(\"Achieved\", 84)\n" +
  "tabs = Tabs([overviewTab, forecastTab], $tab)\n" +
  "overviewTab = TabItem(\"overview\", \"Overview\", [ticketTable])\n" +
  "forecastTab = TabItem(\"forecast\", \"Forecast\", [forecastText])\n" +
  "ticketTable = Table([Col(\"ID\", [\"T-101\"]), Col(\"Subject\", [\"Billing sync\"]), Col(\"Status\", [\"Open\"])])\n" +
  "forecastText = Text(\"Forecast detail from the real response\", \"body\")\n" +
  "actions = Buttons([prioritizeButton])\n" +
  "prioritizeButton = Button(\"Prioritize\", @Set($priority, \"high\"), \"primary\")\n" +
  "footer = Text(\"Priority: \" + $priority, \"body\")\n" +
  "signupCard = Form(\"signup\", [emailInput])\n" +
  "emailInput = FormControl(\"Email\", [Input(\"email\", \"you@example.com\", \"email\", { required: true, email: true })])\n" +
  "]]>openui:end"
}

///|
test "live recording layout keeps the prompt source and renderer interactive" {
  let events : Ref[Array[@app.LiveEvent]] = Ref([])
  let requests : Ref[Array[@app.LiveRequest]] = Ref([])
  let transport = @app.LiveTransport::new(
    url="http://localhost/stream",
    model=Some("nx/test-model"),
    validation_profile="demo",
    start=request => requests.val.push(request),
    poll=() => {
      let queued = events.val
      events.val = []
      queued
    },
    cancel=() => (),
  )
  let prompt = "Build a live Q4 revenue cockpit"
  let model = @app.live_model(
    transport,
    prompt~,
    autostart=false,
    layout="recording",
  )
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1440.0,
    height=810.0,
  )
  assert_true(harness.has_text("Live model request"))
  assert_true(harness.has_text("OpenUI Lang source from the real stream"))
  assert_true(harness.has_text("Rendered by MoUI"))
  harness.tap_text("Send")
  assert_eq(requests.val.length(), 1)
  assert_true(requests.val[0].payload.contains(prompt))

  events.val.push(@app.LiveEvent::Chunk(live_test_valid_demo_source()))
  events.val.push(@app.LiveEvent::Complete)
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(@app.live_phase(model), "complete")
  assert_eq(@app.live_validation(model), "valid")
  assert_true(
    @app.live_session(model).unwrap().content().contains("Live Q4 Revenue"),
  )
  let completed = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1440.0,
    height=810.0,
  )
  assert_true(completed.has_text("Live Q4 Revenue"))
  assert_true(completed.has_text("Forecast"))

  completed.tap_text("Prioritize")
  assert_eq(
    @app.live_session(model).unwrap().state().get("$priority").to_text(),
    "high",
  )
  completed.tap_text("Forecast")
  assert_eq(
    @app.live_session(model).unwrap().state().get("$tab").to_text(),
    "forecast",
  )
  assert_true(completed.has_text("Forecast detail from the real response"))
}

///|
test "live prompt editing submits the typed request through Send" {
  let requests : Ref[Array[@app.LiveRequest]] = Ref([])
  let observations : Ref[Array[String]] = Ref([])
  let transport = @app.LiveTransport::new(
    url="http://localhost/stream",
    model=Some("nx/test-model"),
    start=request => requests.val.push(request),
    poll=() => [],
    cancel=() => (),
    observe=json => observations.val.push(json),
  )
  let model = @app.live_model(transport, prompt="", autostart=false)
  assert_eq(requests.val.length(), 0)
  assert_eq(@app.live_phase(model), "editing")
  assert_eq(@app.live_status(model), "ready for prompt")

  let typed = "Build a support cockpit with live revenue, forecast tabs, and a priority ticket action."
  ignore(@app.update(model, @app.Msg::PromptChanged(typed)))
  assert_eq(@app.live_prompt(model), typed)
  assert_true(observations.val[observations.val.length() - 1].contains(typed))

  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  harness.tap_text("Send")
  assert_eq(requests.val.length(), 1)
  assert_eq(@app.live_phase(model), "sending")
  assert_eq(@app.live_status(model), "sending request to nx/test-model")
  assert_true(requests.val[0].payload.contains(typed))
  let latest = observations.val[observations.val.length() - 1]
  assert_true(latest.contains("\"phase\":\"sending\""))
  assert_true(latest.contains("\"lastUser\":"))
  assert_true(latest.contains(typed))
}

///|
test "invalid live output requests a real correction before rendering" {
  let requests : Ref[Array[@app.LiveRequest]] = Ref([])
  let events : Ref[Array[@app.LiveEvent]] = Ref([])
  let transport = @app.LiveTransport::new(
    url="http://localhost/stream",
    model=Some("nx/test-model"),
    validation_profile="demo",
    start=request => requests.val.push(request),
    poll=() => {
      let queued = events.val
      events.val = []
      queued
    },
    cancel=() => (),
  )
  let prompt = "Build a live Q4 support cockpit"
  let model = @app.live_model(transport, prompt~)
  assert_eq(requests.val.length(), 1)

  events.val.push(
    @app.LiveEvent::Chunk(
      "]]>openui:content\nroot = Text(\"invalid first draft\")\n]]>openui:end",
    ),
  )
  events.val.push(@app.LiveEvent::Complete)
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(requests.val.length(), 2)
  assert_eq(@app.live_corrections(model), 1)
  assert_eq(@app.live_phase(model), "sending")
  assert_true(@app.live_status(model).contains("requesting real correction #1"))
  assert_true(requests.val[1].payload.contains("invalid first draft"))
  assert_true(
    requests.val[1].payload.contains("rejected by the live MoUI renderer"),
  )
  assert_true(requests.val[1].payload.contains(prompt))

  events.val.push(@app.LiveEvent::Chunk(live_test_valid_demo_source()))
  events.val.push(@app.LiveEvent::Complete)
  ignore(@app.update(model, @app.Msg::Tick))
  assert_eq(requests.val.length(), 2)
  assert_eq(@app.live_corrections(model), 1)
  assert_eq(@app.live_phase(model), "complete")
  assert_eq(@app.live_validation(model), "valid")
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
  assert_true(harness.has_text("Live Q4 Revenue"))
  harness.tap_text("Prioritize")
  assert_eq(@app.state_value(model, "$priority").to_text(), "high")
  harness.tap_text("Forecast")
  assert_true(harness.has_text("Forecast detail from the real response"))
}
