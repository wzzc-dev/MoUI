///|
/// Events emitted by a live transport. The app owns status rendering and
/// session updates; transports never touch the view directly.
pub(all) enum LiveEvent {
  Connecting
  Connected
  Chunk(String)
  Retrying(Int32, Double)
  Complete
  Failed(@openui.OpenUiFailureKind, String)
}

///|
pub(all) struct LiveRequest {
  url : String
  headers : Array[(String, String)]
  payload : String
}

///|
pub fn LiveRequest::new(
  url~ : String,
  headers~ : Array[(String, String)] = [],
  payload~ : String = "",
) -> LiveRequest {
  { url, headers, payload, }
}

///|
/// Host-neutral transport handle injected by a native entrypoint. Web builds
/// use the browser SSE bridge. `observe_fn` publishes the app's real state and
/// extracted OpenUI source to a recording/debug host; native tests default it
/// to a no-op.
pub struct LiveTransport {
  url : String
  headers : Array[(String, String)]
  model : String?
  validation_profile : String
  start_fn : (LiveRequest) -> Unit
  poll_fn : () -> Array[LiveEvent]
  cancel_fn : () -> Unit
  observe_fn : (String) -> Unit
}

///|
pub fn LiveTransport::new(
  url~ : String,
  headers~ : Array[(String, String)] = [],
  model~ : String? = None,
  validation_profile~ : String = "render",
  start~ : (LiveRequest) -> Unit,
  poll~ : () -> Array[LiveEvent],
  cancel~ : () -> Unit,
  observe~ : (String) -> Unit = _value => (),
) -> LiveTransport {
  {
    url,
    headers,
    model,
    validation_profile,
    start_fn: start,
    poll_fn: poll,
    cancel_fn: cancel,
    observe_fn: observe,
  }
}

///|
struct LiveRuntime {
  session : @openui.OpenUiSession
  transport : LiveTransport
  layout : String
  mut status : String
  mut phase : String
  mut done : Bool
  mut chunks : Int32
  mut retries : Int32
  mut corrections : Int32
  mut last_user : String
  mut original_user : String
  mut prompt_text : String
  mut validation : String
  mut last_error : String
}

///|
fn live_initial_prompt() -> String {
  "Build a Q4 revenue cockpit with three metrics, Overview and Forecast tabs, a compact support-ticket table, an email signup form, and a Prioritize button that updates shared state."
}

///|
fn live_max_corrections() -> Int32 {
  2
}

///|
fn live_request(transport : LiveTransport, payload : String) -> LiveRequest {
  let separator = if transport.url.contains("?") { "&" } else { "?" }
  LiveRequest::new(
    url=transport.url + separator + "payload=" + @percent.encode(payload),
    headers=transport.headers,
    payload~,
  )
}

///|
fn live_prompt_options() -> @openui.OpenUiPromptOptions {
  let example =
    #|]]>openui:content
    #|root = Stack([header, metrics, tabs, actions, footer, signupCard], "column", 12)
    #|$tab = "overview"
    #|$priority = "normal"
    #|header = Stack([title, liveTag], "row", 8)
    #|title = Text("Q4 Revenue Cockpit", "heading")
    #|liveTag = Tag("Live model output", "green")
    #|metrics = Stack([revenueMetric, targetMetric, achievedMetric], "row", 12)
    #|revenueMetric = Metric("Q4 revenue ($)", 840000)
    #|targetMetric = Metric("Q4 target ($)", 1000000)
    #|achievedMetric = Metric("Target achieved (%)", 84)
    #|tabs = Tabs([overviewTab, forecastTab], $tab)
    #|overviewTab = TabItem("overview", "Overview", [ticketTable])
    #|forecastTab = TabItem("forecast", "Forecast", [forecastText])
    #|ticketTable = Table([Col("ID", ["T-101", "T-102"]), Col("Subject", ["Printer offline", "VPN expired"]), Col("Status", ["Open", "Open"])])
    #|forecastText = Text("$160,000 more revenue is needed to hit the Q4 target.", "body")
    #|actions = Buttons([prioritizeButton, resetButton])
    #|prioritizeButton = Button("Prioritize", @Set($priority, "high"), "primary")
    #|resetButton = Button("Reset priority", @Set($priority, "normal"), "secondary")
    #|footer = Text("Priority: " + $priority, "body")
    #|signupCard = Form("signup", [emailInput])
    #|emailInput = FormControl("Email", [Input("email", "you@example.com", "email", {required: true, email: true})])
    #|]]>openui:end
  @openui.OpenUiPromptOptions::new(
    preamble=Some(
      "You are the live OpenUI Lang generator for a MoUI renderer demo. Your ENTIRE response is one OpenUI message envelope. Do not use markdown, fences, analysis, or commentary.",
    ),
    examples=[example],
    additional_rules=[
      "Output exactly one envelope: the first line must be ]]>openui:content and the last line must be ]]>openui:end.",
      "The first source line after the opening marker must be `root = Stack(...)`. Keep the program compact, with roughly 16-24 simple one-line statements.",
      "Use only positional component arguments from the supplied signatures. Never use key:value arguments, braces, markdown, or block syntax.",
      "Text variants are only \"body\" or \"heading\". Table takes `Table([Col(...), ...])`; Form takes `Form(name, [children...])`; Tabs takes `Tabs([TabItem(...), ...], $tab)`.",
      "Declare `$tab = \"overview\"` and bind it as the second Tabs argument. Include an Overview TabItem and a Forecast TabItem.",
      "Include exactly three Metric(...) components with numeric values, a Table, an Input wrapped in FormControl and Form, and a Button(\"Prioritize\", @Set($priority, \"high\"), \"primary\").",
      "Declare `$priority = \"normal\"` and include footer = Text(\"Priority: \" + $priority, \"body\"). Every non-root definition must be reachable from root.",
      "Adapt the example to the user's request while preserving the required components and exact envelope.",
    ],
    tool_calls=Some(false),
    bindings=Some(true),
    builtin_functions=Some(true),
  )
}

///|
fn live_new_session(
  transport : LiveTransport,
  state : @openui.OpenUiStateStore,
) -> @openui.OpenUiSession {
  @openui.OpenUiSession::new(
    state=Some(state),
    prompt_options=live_prompt_options(),
    model=transport.model,
  )
}

///|
fn live_json_int(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double(), repr=value.to_string())
}

///|
fn observe_live(model : Model) -> Unit {
  let live = model.live.unwrap()
  let fields : Map[String, @json.Json] = Map([])
  let model_name = live.transport.model.unwrap_or("")
  let content = live.session.content()
  fields.set("phase", @json.Json::string(live.phase))
  fields.set("status", @json.Json::string(live.status))
  fields.set("model", @json.Json::string(model_name))
  fields.set("content", @json.Json::string(content))
  fields.set(
    "tab",
    @json.Json::string(live.session.state().get("$tab").to_text()),
  )
  fields.set(
    "priority",
    @json.Json::string(live.session.state().get("$priority").to_text()),
  )
  fields.set("chars", live_json_int(content.length()))
  fields.set("chunks", live_json_int(live.chunks))
  fields.set("retries", live_json_int(live.retries))
  fields.set("corrections", live_json_int(live.corrections))
  fields.set("done", @json.Json::boolean(live.done))
  fields.set("validation", @json.Json::string(live.validation))
  fields.set("lastUser", @json.Json::string(live.last_user))
  fields.set("originalUser", @json.Json::string(live.original_user))
  fields.set("prompt", @json.Json::string(live.prompt_text))
  fields.set("error", @json.Json::string(live.last_error))
  (live.transport.observe_fn)(@json.Json::object(fields).stringify())
}

///|
fn live_cancel_active(live : LiveRuntime, reason : String) -> Unit {
  if live.session.active() {
    (live.transport.cancel_fn)()
    live.session.abort(reason)
    let _ = live.session.finish_turn()
  } else {
    (live.transport.cancel_fn)()
  }
}

///|
fn begin_live_transport(model : Model, user : String) -> Unit {
  let live = model.live.unwrap()
  clear_runtime(model)
  model.last_event = ""
  live.last_user = user
  live.status = "sending request to \{live.transport.model.unwrap_or("model")}"
  live.phase = "sending"
  live.done = false
  live.chunks = 0
  live.retries = 0
  live.last_error = ""
  let payload = live.session.request_json()
  (live.transport.start_fn)(live_request(live.transport, payload))
  observe_live(model)
}

///|
fn start_live_turn(model : Model, user : String, reset~ : Bool = true) -> Unit {
  let live = model.live.unwrap()
  live_cancel_active(live, "superseded")
  let _ = live.session.begin_turn(user)
  if reset {
    live.original_user = user
    live.corrections = 0
  }
  live.validation = "pending"
  begin_live_transport(model, user)
}

///|
fn live_blocking_diagnostic(
  diagnostics : Array[@openui.OpenUiDiagnostic],
) -> String? {
  for diagnostic in diagnostics {
    match diagnostic.severity {
      @openui.OpenUiSeverity::Fatal | @openui.OpenUiSeverity::Error =>
        return Some(diagnostic.summary())
      @openui.OpenUiSeverity::Warning => ()
    }
  }
  None
}

///|
fn live_first_source_line_is_root(source : String) -> Bool {
  for line_view in source.split("\n") {
    let line = line_view.trim()
    if line == "" {
      continue
    }
    return line.has_prefix("root = ")
  }
  false
}

///|
fn live_count_marker(source : String, marker : String) -> Int32 {
  let mut pieces = 0
  for _part in source.split(marker) {
    pieces += 1
  }
  pieces - 1
}

///|
fn live_validate_demo_source(source : String) -> String? {
  if !live_first_source_line_is_root(source) {
    return Some("the first source line is not `root = ...`")
  }
  if live_count_marker(source, "Metric(") < 3 {
    return Some("expected exactly three Metric(...) components")
  }
  if !source.contains("Tabs(") || !source.contains("Forecast") {
    return Some("expected bound Tabs with an Overview and Forecast tab")
  }
  if !source.contains("Table(") || !source.contains("Col(") {
    return Some("expected a Table built from Col(...) components")
  }
  if !source.contains("Form(") ||
    !source.contains("FormControl(") ||
    !source.contains("Input(") {
    return Some("expected an Input wrapped in FormControl and Form")
  }
  let mut tab_bound = false
  let mut priority_action = false
  let mut priority_footer = false
  for line_view in source.split("\n") {
    let line = line_view
      .to_owned()
      .replace_all(old=" ", new="")
      .replace_all(old="\t", new="")
    if line.contains("Tabs(") && line.contains(",$tab)") {
      tab_bound = true
    }
    if line.contains("Button(\"Prioritize\"") &&
      line.contains("@Set($priority,\"high\")") {
      priority_action = true
    }
    if line.contains("Text(\"Priority:\"+$priority") {
      priority_footer = true
    }
  }
  if !tab_bound {
    return Some("Tabs is not bound to $tab as its second argument")
  }
  if !priority_action {
    return Some(
      "expected Button(\"Prioritize\", @Set($priority, \"high\"), \"primary\")",
    )
  }
  if !priority_footer {
    return Some("expected footer Text(\"Priority: \" + $priority, ...)")
  }
  None
}

///|
fn live_validate_turn(
  model : Model,
  turn : @openui.OpenUiSessionTurn,
) -> String? {
  let live = model.live.unwrap()
  if !turn.ended {
    return Some("missing the closing ]]>openui:end marker")
  }
  match turn.program.entry() {
    Some("root") => ()
    Some(name) =>
      return Some("program entry is \"" + name + "\" instead of \"root\"")
    None => return Some("the extracted program has no root entry")
  }
  match live_blocking_diagnostic(turn.program.diagnostics()) {
    Some(message) => return Some("parser diagnostic: " + message)
    None => ()
  }
  let evaluation = turn.program.evaluate(
    library=Some(@openui.OpenUiLibrary::default()),
    state=Some(live.session.state()),
  )
  match live_blocking_diagnostic(evaluation.diagnostics()) {
    Some(message) => return Some("evaluation diagnostic: " + message)
    None => ()
  }
  match evaluation.root() {
    Some(_) => ()
    None => return Some("evaluation produced no renderable root component")
  }
  if turn.assistant_content.trim() == "" {
    return Some("the model returned an empty OpenUI source body")
  }
  if live.transport.validation_profile == "demo" {
    match live_validate_demo_source(turn.assistant_content) {
      Some(message) => return Some(message)
      None => ()
    }
  }
  None
}

///|
fn live_correction_prompt(live : LiveRuntime, reason : String) -> String {
  "The previous response was rejected by the live MoUI renderer: " +
  reason +
  ". Return a complete replacement OpenUI Lang response for the original request: " +
  live.original_user +
  ". Begin with ]]>openui:content, put `root = Stack(...)` on the first source line, include all required tabs/table/form/metrics/Prioritize state components from the system example, end with ]]>openui:end, and output nothing else."
}

///|
fn begin_live_correction(model : Model, reason : String) -> Unit {
  let live = model.live.unwrap()
  live.corrections += 1
  live.validation = "invalid: " + reason
  let correction = live_correction_prompt(live, reason)
  let _ = live.session.begin_turn(correction)
  clear_runtime(model)
  model.last_event = ""
  live.last_user = correction
  live.status = "validation failed; requesting real correction #\{live.corrections}"
  live.phase = "sending"
  live.done = false
  live.chunks = 0
  live.retries = 0
  live.last_error = ""
  let payload = live.session.request_json()
  (live.transport.start_fn)(live_request(live.transport, payload))
  observe_live(model)
}

///|
pub fn live_model(
  transport : LiveTransport,
  prompt~ : String = live_initial_prompt(),
  autostart~ : Bool = true,
  layout~ : String = "default",
) -> Model {
  let renderer = @openui.OpenUiRenderer::new()
  let session = live_new_session(transport, renderer.state())
  let model = {
    stream: @openui.OpenUiStream::new(state=Some(renderer.state())),
    renderer,
    tools: demo_tool_registry(),
    runtime: None,
    runtime_source: "",
    last_event: "",
    chunk_index: 0,
    finished: false,
    events: 0,
    live: Some({
      session,
      transport,
      layout,
      status: if autostart {
        "starting live model"
      } else {
        "ready for prompt"
      },
      phase: if autostart {
        "sending"
      } else {
        "editing"
      },
      done: false,
      chunks: 0,
      retries: 0,
      corrections: 0,
      last_user: prompt,
      original_user: prompt,
      prompt_text: prompt,
      validation: if autostart {
        "pending"
      } else {
        "not-run"
      },
      last_error: "",
    }),
  }
  if autostart {
    start_live_turn(model, prompt)
  } else {
    observe_live(model)
  }
  model
}

///|
fn poll_live_events(model : Model) -> Unit {
  let live = match model.live {
    Some(value) => value
    None => return
  }
  let events = (live.transport.poll_fn)()
  for event in events {
    match event {
      LiveEvent::Connecting => {
        live.phase = "sending"
        live.status = "connecting to the real model relay"
      }
      LiveEvent::Connected => {
        live.phase = "receiving"
        live.status = "connected; waiting for model tokens"
      }
      LiveEvent::Chunk(chunk) => {
        live.session.feed_raw(chunk)
        live.chunks += 1
        live.phase = "receiving"
        live.status = "receiving chunk \{live.chunks} · \{live.session.content().length()} chars"
      }
      LiveEvent::Retrying(attempt, delay_ms) => {
        live.session.reset_current_turn()
        clear_runtime(model)
        live.retries += 1
        live.phase = "sending"
        live.status = "transport retry #\{attempt} in \{delay_ms.to_int()} ms"
      }
      LiveEvent::Complete => {
        let turn = live.session.finish_turn()
        live.phase = "validating"
        live.status = "stream complete; validating model output"
        observe_live(model)
        match turn {
          None => {
            live.done = true
            live.phase = "failed"
            live.validation = "missing completed turn"
            live.last_error = "the live stream ended without a finished turn"
            live.status = "stream failed: no completed turn"
            ensure_runtime(model)
          }
          Some(finished) =>
            match live_validate_turn(model, finished) {
              None => {
                live.done = true
                live.phase = "complete"
                live.validation = "valid"
                live.status = "stream complete"
                ensure_runtime(model)
              }
              Some(reason) =>
                if live.corrections < live_max_corrections() {
                  begin_live_correction(model, reason)
                } else {
                  live.done = true
                  live.phase = "failed"
                  live.validation = "invalid: " + reason
                  live.last_error = "model output failed validation after real corrections"
                  live.status = "validation failed: " + reason
                  ensure_runtime(model)
                }
            }
        }
      }
      LiveEvent::Failed(kind, message) => {
        live.session.mark_failed(kind, message)
        let _ = live.session.finish_turn()
        live.done = true
        live.phase = "failed"
        live.validation = "stream failed"
        live.last_error = message
        live.status = "stream failed: \{message}"
        ensure_runtime(model)
      }
    }
  }
  observe_live(model)
}

///|
fn live_event_message(event : @openui.OpenUiEvent) -> String? {
  for action in event.actions() {
    match action {
      @openui.OpenUiAction::ToAssistant(message, _) => return Some(message)
      _ => ()
    }
  }
  None
}

///|
fn runtime_emitted_continue(
  model : Model,
  before : Int32,
  message : String,
) -> Bool {
  let events = runtime_events(model)
  let mut index = before
  while index < events.length() {
    let event = events[index]
    if event.event_type == "continue_conversation" &&
      event.human_friendly_message == message {
      return true
    }
    index += 1
  }
  false
}

///|
fn update_live(model : Model, msg : Msg) -> Unit {
  match msg {
    Tick => poll_live_events(model)
    PromptChanged(text) => {
      let live = model.live.unwrap()
      live.prompt_text = text
      if live.phase == "editing" {
        live.status = "ready for prompt"
      }
      observe_live(model)
    }
    SubmitPrompt => {
      let live = model.live.unwrap()
      let prompt = live.prompt_text.trim().to_owned()
      if prompt == "" {
        live.phase = "editing"
        live.status = "enter a prompt before sending"
        live.validation = "not-run"
        observe_live(model)
      } else {
        start_live_turn(model, prompt)
      }
    }
    Ui(event) => {
      let before = runtime_events(model).length()
      apply_ui_event(model, event)
      match live_event_message(event) {
        Some(message) =>
          if runtime_emitted_continue(model, before, message) &&
            !model.live.unwrap().session.active() {
            start_live_turn(model, message)
          }
        None => ()
      }
      observe_live(model)
    }
    Restart => {
      let live = model.live.unwrap()
      let prompt = if live.prompt_text.trim() == "" {
        live_initial_prompt()
      } else {
        live.prompt_text.trim().to_owned()
      }
      start_live_turn(model, prompt)
    }
    Complete => {
      let live = model.live.unwrap()
      if live.session.active() {
        (live.transport.cancel_fn)()
        live.session.abort("finished by host")
        let _ = live.session.finish_turn()
      }
      live.done = true
      live.phase = "complete"
      live.status = "stream finished by host"
      observe_live(model)
    }
    Abort => {
      let live = model.live.unwrap()
      (live.transport.cancel_fn)()
      if live.session.active() {
        live.session.abort("aborted by host")
        let _ = live.session.finish_turn()
      }
      live.done = true
      live.phase = "aborted"
      live.validation = "aborted"
      live.status = "aborted"
      observe_live(model)
    }
    Retry => {
      let live = model.live.unwrap()
      (live.transport.cancel_fn)()
      match live.session.retry_last_turn() {
        Some(user) => begin_live_transport(model, user)
        None =>
          if live.last_user != "" {
            start_live_turn(model, live.last_user)
          }
      }
    }
  }
}

///|
pub fn live_status(model : Model) -> String {
  match model.live {
    Some(live) => live.status
    None => ""
  }
}

///|
pub fn live_phase(model : Model) -> String {
  match model.live {
    Some(live) => live.phase
    None => ""
  }
}

///|
pub fn live_validation(model : Model) -> String {
  match model.live {
    Some(live) => live.validation
    None => ""
  }
}

///|
pub fn live_corrections(model : Model) -> Int32 {
  match model.live {
    Some(live) => live.corrections
    None => 0
  }
}

///|
pub fn live_prompt(model : Model) -> String {
  match model.live {
    Some(live) => live.prompt_text
    None => ""
  }
}

///|
pub fn live_request_payload(model : Model) -> String {
  match model.live {
    Some(live) => live.session.request_json()
    None => ""
  }
}

///|
pub fn live_session(model : Model) -> @openui.OpenUiSession? {
  match model.live {
    Some(live) => Some(live.session)
    None => None
  }
}
