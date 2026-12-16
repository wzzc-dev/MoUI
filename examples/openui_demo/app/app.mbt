///|
/// A canned assistant response, split at statement boundaries so the timer
/// can feed it to `OpenUiStream` one visible step at a time.
fn response_chunks() -> Array[String] {
  [
    "$tab = \"overview\"\n$priority = \"all\"\n$speed = \"weekly\"\n$note = \"\"\n$email = \"\"\n$status = \"open\"\n$title = \"Printer offline\"\n",
    "root = Stack([header, validationCard, actions, interactionRow, metrics, ticketCard, chartCard, footer], \"column\")\n",
    "header = Card(\"OpenUI Revenue Desk\", [Text(\"A revenue dashboard generated from streamed OpenUI Lang.\", \"heading\"), Text(\"Tabs, inputs, selects, and buttons write through the host state store.\", \"body\")])\n",
    "ticketCard = Card(\"Ticket desk\", [ticketSummary, ticketTable, titleField, mutationLine])\n",
    "ticketSummary = Text(\"Tickets in view: \" + @Count(tickets.rows))\n", "ticketTable = Table([Col(\"ID\", tickets.rows.id), Col(\"Title\", tickets.rows.title), Col(\"Status\", tickets.rows.status)])\n",
    "statusSelect = Select(\"status\", [SelectItem(\"open\", \"Open\"), SelectItem(\"closed\", \"Closed\")], $status)\n",
    "titleField = FormControl(\"Ticket title\", [Input(\"title\", \"New ticket title\", \"text\", {}, $title)])\n",
    "createTicketButton = Button(\"Create\", Action([@Run(newTicket), @Run(tickets), @ToAssistant(\"Created\")]), \"primary\")\n",
    "copyTicketButton = Button(\"Copy status\", @CopyToClipboard(\"OpenUI ticket desk\"))\n",
    "docsButton = Button(\"Open docs\", @OpenUrl(\"https://openui.com\"))\n", "mutationLine = Text(\"Create state: \" + newTicket.status + \", last id: \" + newTicket.data.id)\n",
    "tickets = Query(\"listTickets\", {status: $status}, {rows: []})\n", "newTicket = Mutation(\"createTicket\", {title: $title})\n",
    "metrics = Stack([metricOpen, metricWon, metricCycle, metricTickets], \"row\")\n",
    "metricOpen = Metric(\"Open pipeline\", 18)\n", "metricWon = Metric(\"Won this week\", 42)\n",
    "metricCycle = Metric(\"Avg cycle\", @Round(3.14159, 2))\n", "metricTickets = Metric(\"Tickets\", @Count(tickets.rows))\n",
    "tabsCard = Card(\"Pipeline\", [panel], width=480.0)\n", "panel = Tabs([overviewTab, forecastTab], $tab)\n",
    "overviewTab = TabItem(\"overview\", \"Overview\", [pipelineTable])\n", "forecastTab = TabItem(\"forecast\", \"Forecast\", [forecastTable, noteLine])\n",
    "pipelineTable = Table([Col(\"Owner\", [\"Ada Lovelace\", \"Linus Torvalds\", \"Grace Hopper\"]), Col(\"Stage\", [\"Won\", \"Open\", \"Won\"]), Col(\"ARR\", [\"$42k\", \"$18k\", \"$27k\"])])\n",
    "forecastTable = Table([Col(\"Quarter\", [\"Q1\", \"Q2\", \"Q3\"]), Col(\"Forecast\", [\"$120k\", \"$160k\", \"$210k\"])])\n",
    "chart = BarChart([\"Mon\", \"Tue\", \"Wed\", \"Thu\"], [3, 7, 5, 9])\n", "chartCard = Card(\"Weekly volume\", [chart])\n",
    "filtersCard = Card(\"Filters\", [statusSelect, form, speedSelect, noteLine], width=480.0)\n",
    "interactionRow = Stack([filtersCard, tabsCard], \"row\")\n", "actions = Buttons([createTicketButton, copyTicketButton, docsButton, Button(\"Prioritize\", @Set($priority, \"high\"), \"primary\"), Button(\"Reset priority\", @Reset($priority)), Button(\"Ask assistant\", @ToAssistant(\"Summarize this revenue dashboard\"))])\n",
    "form = Form(\"notes\", [FormControl(\"Note\", [Input(\"note\", \"Add a note\", \"text\", {}, $note)])])\n",
    "emailInput = Input(\"email\", \"Work email\", \"text\", { required: true, email: true }, $email)\n",
    "emailSubmit = Button(\"Submit email\", Action([@ToAssistant(\"Email submitted\")]), \"primary\")\n",
    "signupForm = Form(\"signup\", [emailInput, emailSubmit])\n", "validationCard = Card(\"Validation demo\", [signupForm])\n",
    "speedSelect = Select(\"speed\", [SelectItem(\"daily\", \"Daily\"), SelectItem(\"weekly\", \"Weekly\"), SelectItem(\"monthly\", \"Monthly\")], $speed)\n",
    "noteLine = Text(\"Note: \" + $note)\n", "footer = Stack([Text(\"Priority: \" + $priority, \"body\"), Text(\"Speed: \" + $speed, \"body\"), Text(\"Ticket filter: \" + $status, \"body\"), Text(\"Queries and mutations run through the host tool registry.\", \"body\")], \"column\")\n",
  ]
}

///|
/// Full canned response and its streaming boundaries, exposed to the Web demo
/// recorder so the source panel stays byte-for-byte aligned with the renderer.
pub fn demo_source() -> String {
  response_chunks().join("")
}

///|
pub fn demo_source_chunks_json() -> String {
  @json.Json::array(response_chunks().map(chunk => @json.Json::string(chunk))).stringify()
}

///|
pub(all) enum Msg {
  Tick
  Ui(@openui.OpenUiEvent)
  PromptChanged(String)
  SubmitPrompt
  Restart
  Complete
  Abort
  Retry
}

///|
pub struct Model {
  mut stream : @openui.OpenUiStream
  mut renderer : @openui.OpenUiRenderer
  mut tools : @openui.OpenUiToolRegistry
  mut runtime : @openui.OpenUiInteractionRuntime?
  mut runtime_source : String
  mut last_event : String
  mut chunk_index : Int32
  mut finished : Bool
  mut events : Int32
  live : LiveRuntime?
}

///|
pub fn Model::new() -> Model {
  let renderer = @openui.OpenUiRenderer::new()
  let stream = @openui.OpenUiStream::new(state=Some(renderer.state()))
  {
    stream,
    renderer,
    tools: demo_tool_registry(),
    runtime: None,
    runtime_source: "",
    last_event: "",
    chunk_index: 0,
    finished: false,
    events: 0,
    live: None,
  }
}

///|
fn ensure_runtime(model : Model) -> Unit {
  let program = match model.live {
    Some(live) => if live.done { Some(live.session.program()) } else { None }
    None => if model.finished { Some(model.stream.program()) } else { None }
  }
  match program {
    Some(program) =>
      if model.runtime is None || model.runtime_source != program.source() {
        model.runtime = Some(
          @openui.OpenUiInteractionRuntime::mount(
            program,
            state=Some(model.renderer.state()),
            tools=Some(model.tools),
          ),
        )
        model.runtime_source = program.source()
      }
    None => ()
  }
}

///|
fn clear_runtime(model : Model) -> Unit {
  model.runtime = None
  model.runtime_source = ""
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
    ensure_runtime(model)
  }
}

///|
fn reset_stream(model : Model) -> Unit {
  let renderer = @openui.OpenUiRenderer::new()
  model.renderer = renderer
  model.stream = @openui.OpenUiStream::new(state=Some(renderer.state()))
  model.tools = demo_tool_registry()
  clear_runtime(model)
  model.last_event = ""
  model.chunk_index = 0
  model.finished = false
  model.events = 0
  feed_next(model)
}

///|
fn describe_host_event(event : @openui.OpenUiEvent) -> String {
  match event {
    @openui.OpenUiEvent::Action(action) => "Action " + action.name()
    @openui.OpenUiEvent::Actions(actions) => {
      let names : Array[String] = []
      for action in actions {
        names.push(action.name())
      }
      "Actions [" + names.join(", ") + "]"
    }
    @openui.OpenUiEvent::FormAction(form_name, action) =>
      "Action " + action.name() + " in form " + form_name
    @openui.OpenUiEvent::FormActions(form_name, actions) => {
      let names : Array[String] = []
      for action in actions {
        names.push(action.name())
      }
      "Actions [" + names.join(", ") + "] in form " + form_name
    }
    @openui.OpenUiEvent::InputSet(name, value) =>
      "InputSet " + name + " = \"" + value + "\""
    @openui.OpenUiEvent::SelectSet(name, value) =>
      "SelectSet " + name + " = \"" + value + "\""
    @openui.OpenUiEvent::TabSelect(name, value) =>
      "TabSelect " + name + " = \"" + value + "\""
  }
}

///|
fn apply_ui_event(model : Model, event : @openui.OpenUiEvent) -> Unit {
  model.events = model.events + 1
  model.last_event = describe_host_event(event)
  match model.runtime {
    Some(runtime) => runtime.dispatch(event)
    None => ()
  }
  model.renderer.apply_event(event)
}

///|
pub fn update(model : Model, msg : Msg) -> Model {
  if model.live is Some(_) {
    update_live(model, msg)
    return model
  }
  match msg {
    Tick => feed_next(model)
    Ui(event) => apply_ui_event(model, event)
    PromptChanged(_) | SubmitPrompt => ()
    Restart => reset_stream(model)
    Complete =>
      while !model.finished {
        feed_next(model)
      }
    Abort | Retry => ()
  }
  model
}

///|
fn subscription(
  timer : @services.TimerSource?,
  live : Bool,
) -> @moui.Subscription[Msg] {
  match timer {
    Some(timer) =>
      @services.TimerSource::subscription(
        timer,
        interval_ms=if live { 80.0 } else { 180.0 },
        map=_frame => Tick,
        key="openui-demo:stream",
        label="OpenUI demo stream",
      )
    None => @moui.Subscription::none()
  }
}

///|
fn render_program(
  model : Model,
  program : @openui.OpenUiProgram,
) -> @moui.View[Msg] {
  match model.runtime {
    Some(runtime) =>
      model.renderer.render_evaluation(runtime.evaluation(), event => Ui(event))
    None => model.renderer.render(program, event => Ui(event))
  }
}

///|
fn field_of(value : @openui.OpenUiValue, name : String) -> @openui.OpenUiValue {
  match value {
    @openui.OpenUiValue::Object(fields) =>
      fields.get(name).unwrap_or(@openui.OpenUiValue::Null)
    _ => @openui.OpenUiValue::Null
  }
}

///|
fn rows_of(value : @openui.OpenUiValue) -> Array[@openui.OpenUiValue] {
  match field_of(value, "rows") {
    @openui.OpenUiValue::Array(rows) => rows
    _ => []
  }
}

///|
fn runtime_status_rows(model : Model) -> Array[@moui.View[Msg]] {
  let host_event = if model.last_event == "" {
    "Host event: none"
  } else {
    "Host event: " + model.last_event
  }
  match model.runtime {
    None =>
      [
        @views.text(host_event, role=@views.TextRole::Body),
        @views.text(
          "Runtime: waiting for the stream to finish",
          role=@views.TextRole::Body,
          wrap=true,
        ),
      ]
    Some(runtime) => {
      let calls = runtime.tool_calls()
      let last_call = if calls.length() == 0 {
        "none"
      } else {
        let call = calls[calls.length() - 1]
        call.tool + " " + call.args.to_debug_text()
      }
      let query = match runtime.query_result("tickets") {
        Some(value) => {
          let rows = rows_of(value)
          let first = if rows.length() == 0 {
            "none"
          } else {
            field_of(rows[0], "title").to_text()
          }
          "Query tickets: \{rows.length()} rows; first: " + first
        }
        None => "Query tickets: no result yet"
      }
      let mutation = match runtime.mutation_result("newTicket") {
        Some(value) =>
          "Mutation newTicket: " +
          field_of(value, "status").to_text() +
          " " +
          field_of(value, "data").to_debug_text()
        None => "Mutation newTicket: idle"
      }
      let events = runtime.events()
      let runtime_event = if events.length() == 0 {
        "none"
      } else {
        events[events.length() - 1].event_type
      }
      let validation_errors = runtime.validation_errors()
      let validation = if validation_errors.length() == 0 {
        "Validation: fields pass"
      } else {
        let first = validation_errors[0]
        "Validation " + first.field_name + ": " + first.error.unwrap_or("")
      }
      let submit = match runtime.last_blocked_submit() {
        Some(blocked) =>
          if runtime.form_valid(blocked.form_name) {
            "Submit: ready"
          } else {
            let rule = if blocked.fields.length() == 0 {
              ""
            } else {
              blocked.fields[0].error.unwrap_or("")
            }
            "Submit " + blocked.form_name + ": blocked: " + rule
          }
        None => "Submit: ready"
      }
      [
        @views.text(host_event, role=@views.TextRole::Body),
        @views.text(
          "Tools: \{calls.length()} calls; last " + last_call,
          role=@views.TextRole::Body,
          wrap=true,
        ),
        @views.text(query, role=@views.TextRole::Body, wrap=true),
        @views.text(mutation, role=@views.TextRole::Body, wrap=true),
        @views.text(
          "Runtime events: \{events.length()}; last " + runtime_event,
          role=@views.TextRole::Body,
          wrap=true,
        ),
        @views.text(validation, role=@views.TextRole::Body, wrap=true),
        @views.text(submit, role=@views.TextRole::Body, wrap=true),
      ]
    }
  }
}

///|
fn runtime_status_card(model : Model) -> @moui.View[Msg] {
  @views.card(
    @views.column(runtime_status_rows(model), spacing=3.0),
    width=980.0,
    padding=12.0,
  )
}

///|
pub fn view(model : Model) -> @moui.View[Msg] {
  if model.live is Some(_) {
    return view_live(model)
  }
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
  let rendered = render_program(model, source)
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
      @views.text(
        "OpenUI Lang 1.1 renderer",
        role=@views.TextRole::Title,
        width=980.0,
      ),
      @views.text(status, role=@views.TextRole::Caption, width=980.0),
      @views.progress(fraction, label="stream", value_text=status),
      controls,
      rendered,
      runtime_status_card(model),
    ],
    spacing=12.0,
  )
  @views.container(
    @views.scroll_view(shell, width=980.0, height=1100.0),
    width=1020.0,
    padding=20.0,
  )
}

///|
fn view_live(model : Model) -> @moui.View[Msg] {
  let live = model.live.unwrap()
  if live.layout == "recording" {
    return view_live_recording(model)
  }
  let session = live.session
  let status = live.status
  let source = session.program()
  let rendered = render_program(model, source)
  let fraction = if live.done {
    1.0
  } else if live.phase == "receiving" {
    0.58
  } else if live.phase == "validating" {
    0.86
  } else if live.phase == "sending" {
    0.18
  } else {
    0.0
  }
  let model_name = live.transport.model.unwrap_or("not configured")
  let phase_line = "Model: " +
    model_name +
    " · Phase: " +
    live.phase +
    " · Validation: " +
    live.validation
  let controls = @views.row(
    [
      @views.button("Send", on_click=SubmitPrompt),
      @views.button(
        "Stop stream",
        on_click=Abort,
        variant=@views.ButtonVariant::Outline,
      ),
      @views.button(
        "Retry turn",
        on_click=Retry,
        variant=@views.ButtonVariant::Outline,
      ),
      @views.button(
        "Replay prompt",
        on_click=Restart,
        variant=@views.ButtonVariant::Outline,
      ),
    ],
    spacing=10.0,
    align=@views.CrossAlign::Center,
  )
  let stats = @views.row(
    [
      @views.text("Events: \{model.events}", role=@views.TextRole::Caption),
      @views.text("SSE chunks: \{live.chunks}"),
      @views.text("Retries: \{live.retries}"),
      @views.text("Chars: \{session.content().length()}"),
      @views.text("Corrections: \{live.corrections}"),
    ],
    spacing=12.0,
    align=@views.CrossAlign::Center,
  )
  let state_line = "State: tab=" +
    session.state().get("$tab").to_text() +
    " · priority=" +
    session.state().get("$priority").to_text()
  let shell = @views.column(
    [
      @views.text(
        "Real model → OpenUI Lang → MoUI",
        role=@views.TextRole::Title,
        width=920.0,
      ),
      @views.text(
        phase_line,
        role=@views.TextRole::Caption,
        width=920.0,
        wrap=true,
      ),
      @views.text(status, role=@views.TextRole::Caption, width=920.0, wrap=true),
      @views.text_area(
        live.prompt_text,
        on_input=text => PromptChanged(text),
        placeholder="Describe the dashboard, then press Send",
        lines=4,
        width=920.0,
        line_height=24.0,
        on_submit=Some(SubmitPrompt),
      ),
      controls,
      stats,
      @views.text(state_line, role=@views.TextRole::Caption, width=920.0),
      @views.progress(fraction, label="live stream", value_text=status),
      rendered,
      runtime_status_card(model),
    ],
    spacing=12.0,
  )
  @views.container(
    @views.scroll_view(shell, width=980.0, height=1100.0),
    width=1020.0,
    padding=20.0,
  )
}

///|
/// Two-pane recording layout: an editable prompt and the real streamed source
/// on the left, the evaluated MoUI render tree on the right.
fn view_live_recording(model : Model) -> @moui.View[Msg] {
  let live = model.live.unwrap()
  let session = live.session
  let status = live.status
  let source = session.content()
  let rendered = render_program(model, session.program())
  let fraction = if live.done {
    1.0
  } else if live.phase == "receiving" {
    0.58
  } else if live.phase == "validating" {
    0.86
  } else if live.phase == "sending" {
    0.18
  } else {
    0.0
  }
  let model_name = live.transport.model.unwrap_or("not configured")
  let phase_line = "Model: " +
    model_name +
    " · Phase: " +
    live.phase +
    " · Validation: " +
    live.validation
  let controls = @views.row(
    [
      @views.button("Send", on_click=SubmitPrompt),
      @views.button(
        "Stop stream",
        on_click=Abort,
        variant=@views.ButtonVariant::Outline,
      ),
      @views.button(
        "Retry turn",
        on_click=Retry,
        variant=@views.ButtonVariant::Outline,
      ),
    ],
    spacing=8.0,
    align=@views.CrossAlign::Center,
  )
  let stats = "SSE chunks: " +
    live.chunks.to_string() +
    " · Chars: " +
    session.content().length().to_string() +
    " · Retries: " +
    live.retries.to_string() +
    " · Corrections: " +
    live.corrections.to_string()
  let state_line = "State: tab=" +
    session.state().get("$tab").to_text() +
    " · priority=" +
    session.state().get("$priority").to_text()
  let source_text = if source == "" {
    "// waiting for the first real model chunk…"
  } else {
    source
  }
  let source_card = @views.card(
    @views.scroll_view(
      @views.text(
        source_text,
        role=@views.TextRole::Mono,
        width=376.0,
        wrap=true,
        align=@text.TextAlign::TextStart,
      ),
      width=382.0,
      height=390.0,
    ),
    width=406.0,
    padding=12.0,
  )
  let left = @views.column(
    [
      @views.text(
        "Live model request",
        role=@views.TextRole::Title,
        width=406.0,
      ),
      @views.text(
        phase_line,
        role=@views.TextRole::Caption,
        width=406.0,
        wrap=true,
      ),
      @views.text(status, role=@views.TextRole::Caption, width=406.0, wrap=true),
      @views.text_area(
        live.prompt_text,
        on_input=text => PromptChanged(text),
        placeholder="Describe the dashboard, then press Send",
        lines=4,
        width=406.0,
        line_height=22.0,
        on_submit=Some(SubmitPrompt),
      ),
      controls,
      @views.text(stats, role=@views.TextRole::Caption, width=406.0, wrap=true),
      @views.progress(fraction, label="live model stream", value_text=status),
      @views.text(
        "OpenUI Lang source from the real stream",
        role=@views.TextRole::Label,
        width=406.0,
      ),
      source_card,
    ],
    spacing=8.0,
  )
  let host_event = if model.last_event == "" {
    "Host event: none"
  } else {
    "Host event: " + model.last_event
  }
  let right = @views.column(
    [
      @views.row(
        [
          @views.text("Rendered by MoUI", role=@views.TextRole::Title),
          @views.text(state_line, role=@views.TextRole::Caption),
        ],
        spacing=16.0,
        align=@views.CrossAlign::Center,
      ),
      @views.text(host_event, role=@views.TextRole::Caption, width=940.0),
      @views.scroll_view(rendered, width=940.0, height=660.0),
    ],
    spacing=8.0,
  )
  @views.container(
    @views.row([left, right], spacing=20.0, align=@views.CrossAlign::Start),
    width=1400.0,
    height=770.0,
    padding=16.0,
  )
}

///|
pub fn program_with_environment(
  environment : @services.AppEnvironment,
  transport~ : LiveTransport? = None,
  autostart~ : Bool = true,
  initial_prompt~ : String = live_initial_prompt(),
  layout~ : String = "default",
) -> @moui.Program[Model, Msg] {
  let timer = environment.timer()
  @moui.Program::new_with_environment(
    init=() => {
      (
        match transport {
          Some(value) =>
            live_model(value, prompt=initial_prompt, autostart~, layout~)
          None => Model::new()
        },
        @moui.Effect::none(),
      )
    },
    update=(model, msg) => (update(model, msg), @moui.Effect::none()),
    view=(model, _env) => view(model),
    subscriptions=model => subscription(timer, model.live is Some(_)),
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

///|
pub fn last_host_event(model : Model) -> String {
  model.last_event
}

///|
pub fn runtime_tool_calls(model : Model) -> Array[@openui.OpenUiToolCall] {
  match model.runtime {
    Some(runtime) => runtime.tool_calls()
    None => []
  }
}

///|
pub fn runtime_query_result(
  model : Model,
  name : String,
) -> @openui.OpenUiValue? {
  match model.runtime {
    Some(runtime) => runtime.query_result(name)
    None => None
  }
}

///|
pub fn runtime_mutation_result(
  model : Model,
  name : String,
) -> @openui.OpenUiValue? {
  match model.runtime {
    Some(runtime) => runtime.mutation_result(name)
    None => None
  }
}

///|
pub fn runtime_events(model : Model) -> Array[@openui.OpenUiInteractionEvent] {
  match model.runtime {
    Some(runtime) => runtime.events()
    None => []
  }
}

///|
pub fn runtime_field_error(model : Model, id : String) -> String? {
  match model.runtime {
    Some(runtime) => runtime.field_error(id)
    None => None
  }
}

///|
pub fn runtime_form_valid(model : Model, form_name : String) -> Bool {
  match model.runtime {
    Some(runtime) => runtime.form_valid(form_name)
    None => true
  }
}

///|
pub fn runtime_page_valid(model : Model) -> Bool {
  match model.runtime {
    Some(runtime) => runtime.page_valid()
    None => true
  }
}

///|
pub fn runtime_validation_errors(
  model : Model,
) -> Array[@openui.OpenUiFieldValidation] {
  match model.runtime {
    Some(runtime) => runtime.validation_errors()
    None => []
  }
}

///|
pub fn runtime_last_blocked_submit(
  model : Model,
) -> @openui.OpenUiBlockedSubmit? {
  match model.runtime {
    Some(runtime) => runtime.last_blocked_submit()
    None => None
  }
}
