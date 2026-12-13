///|
/// A canned assistant response, split at statement boundaries so the timer
/// can feed it to `OpenUiStream` one visible step at a time.
fn response_chunks() -> Array[String] {
  [
    "$tab = \"overview\"\n$priority = \"all\"\n$speed = \"weekly\"\n$note = \"\"\n",
    "root = Stack([header, actions, metrics, tabsCard, filtersCard, footer], \"column\")\n",
    "header = Card(\"OpenUI Revenue Desk\", [Text(\"A revenue dashboard generated from streamed OpenUI Lang.\", \"heading\"), Text(\"Tabs, inputs, selects, and buttons write through the host state store.\", \"body\")])\n",
    "metrics = Stack([metricOpen, metricWon, metricCycle], \"row\")\n", "metricOpen = Metric(\"Open pipeline\", 18)\n",
    "metricWon = Metric(\"Won this week\", 42)\n", "metricCycle = Metric(\"Avg cycle\", @Round(3.14159, 2))\n",
    "tabsCard = Card(\"Pipeline\", [panel])\n", "panel = Tabs([overviewTab, forecastTab], $tab)\n",
    "overviewTab = TabItem(\"overview\", \"Overview\", [pipelineTable, chart])\n",
    "forecastTab = TabItem(\"forecast\", \"Forecast\", [forecastTable, noteLine])\n",
    "pipelineTable = Table([Col(\"Owner\", [\"Ada Lovelace\", \"Linus Torvalds\", \"Grace Hopper\"]), Col(\"Stage\", [\"Won\", \"Open\", \"Won\"]), Col(\"ARR\", [\"$42k\", \"$18k\", \"$27k\"])])\n",
    "forecastTable = Table([Col(\"Quarter\", [\"Q1\", \"Q2\", \"Q3\"]), Col(\"Forecast\", [\"$120k\", \"$160k\", \"$210k\"])])\n",
    "chart = BarChart([\"Mon\", \"Tue\", \"Wed\", \"Thu\"], [3, 7, 5, 9])\n", "filtersCard = Card(\"Filters\", [form, speedSelect, noteLine])\n",
    "actions = Buttons([Button(\"Prioritize\", @Set($priority, \"high\"), \"primary\"), Button(\"Reset priority\", @Reset($priority)), Button(\"Ask assistant\", @ToAssistant(\"Summarize this revenue dashboard\"))])\n",
    "form = Form(\"notes\", [FormControl(\"Note\", [Input(\"note\", \"Add a note\", \"text\", {}, $note)])])\n",
    "speedSelect = Select(\"speed\", [SelectItem(\"daily\", \"Daily\"), SelectItem(\"weekly\", \"Weekly\"), SelectItem(\"monthly\", \"Monthly\")], $speed)\n",
    "noteLine = Text(\"Note: \" + $note)\n", "footer = Stack([Text(\"Priority: \" + $priority, \"body\"), Text(\"Speed: \" + $speed, \"body\"), Text(\"Queries and mutations stay host-owned descriptors.\", \"body\")], \"column\")\n",
  ]
}

///|
pub(all) enum Msg {
  Tick
  Ui(@openui.OpenUiEvent)
  Restart
  Complete
}

///|
pub struct Model {
  mut stream : @openui.OpenUiStream
  mut renderer : @openui.OpenUiRenderer
  mut chunk_index : Int32
  mut finished : Bool
  mut events : Int32
}

///|
pub fn Model::new() -> Model {
  let renderer = @openui.OpenUiRenderer::new()
  let stream = @openui.OpenUiStream::new(state=Some(renderer.state()))
  { stream, renderer, chunk_index: 0, finished: false, events: 0, }
}

///|
fn feed_next(model : Model) -> Unit {
  if model.finished {
    return
  }
  let chunks = response_chunks()
  if model.chunk_index < chunks.length() {
    model.stream.feed(chunks[model.chunk_index])
    model.chunk_index = model.chunk_index + 1
  }
  if model.chunk_index >= chunks.length() {
    let _ = model.stream.finish()
    model.finished = true
  }
}

///|
fn reset_stream(model : Model) -> Unit {
  let renderer = @openui.OpenUiRenderer::new()
  model.renderer = renderer
  model.stream = @openui.OpenUiStream::new(state=Some(renderer.state()))
  model.chunk_index = 0
  model.finished = false
  model.events = 0
  feed_next(model)
}

///|
pub fn update(model : Model, msg : Msg) -> Model {
  match msg {
    Tick => feed_next(model)
    Ui(event) => {
      model.renderer.apply_event(event)
      model.events = model.events + 1
    }
    Restart => reset_stream(model)
    Complete =>
      while !model.finished {
        feed_next(model)
      }
  }
  model
}

///|
fn subscription(timer : @services.TimerSource?) -> @moui.Subscription[Msg] {
  match timer {
    Some(timer) =>
      @services.TimerSource::subscription(
        timer,
        interval_ms=180.0,
        map=_frame => Tick,
        key="openui-demo:stream",
        label="OpenUI demo stream",
      )
    None => @moui.Subscription::none()
  }
}

///|
pub fn view(model : Model) -> @moui.View[Msg] {
  let chunks = response_chunks()
  let total = chunks.length()
  let fraction = if total == 0 {
    1.0
  } else {
    model.chunk_index.to_double() / total.to_double()
  }
  let status = if model.finished {
    "stream complete"
  } else {
    "streaming chunk \{model.chunk_index}/\{total}"
  }
  let source = model.stream.program()
  let rendered = model.renderer.render(source, event => Ui(event))
  let controls = @views.row(
    [
      @views.button("Replay stream", on_click=Restart),
      @views.button("Finish now", on_click=Complete),
      @views.text("Events: \{model.events}"),
      @views.text("Tab: \{model.renderer.state().get("$tab").to_text()}"),
      @views.text(
        "Priority: \{model.renderer.state().get("$priority").to_text()}",
      ),
    ],
    spacing=12.0,
    align=@views.CrossAlign::Center,
  )
  let shell = @views.column(
    [
      @views.text("OpenUI Lang 1.1 renderer", role=@views.TextRole::Title),
      @views.text(status, role=@views.TextRole::Caption),
      @views.progress(fraction, label="stream", value_text=status),
      controls,
      rendered,
    ],
    spacing=12.0,
  )
  @views.container(
    @views.scroll_view(shell, width=980.0, height=760.0),
    width=1020.0,
    padding=20.0,
  )
}

///|
pub fn program_with_environment(
  environment : @services.AppEnvironment,
) -> @moui.Program[Model, Msg] {
  let timer = environment.timer()
  @moui.Program::new_with_environment(
    init=() => (Model::new(), @moui.Effect::none()),
    update=(model, msg) => (update(model, msg), @moui.Effect::none()),
    view=(model, _env) => view(model),
    subscriptions=_model => subscription(timer),
  )
}

///|
pub fn program() -> @moui.Program[Model, Msg] {
  program_with_environment(@services.AppEnvironment::new())
}

///|
/// Deterministic mode for tests and screenshots: feed every chunk and finish
/// before the first frame.
pub fn static_model() -> Model {
  let model = Model::new()
  while !model.finished {
    feed_next(model)
  }
  model
}

///|
pub fn program_static() -> @moui.Program[Model, Msg] {
  @moui.Program::simple(init=static_model(), update~, view~)
}

///|
pub fn state_value(model : Model, name : String) -> @openui.OpenUiValue {
  model.renderer.state().get(name)
}
