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
/// pass `None` and keep the canned stream.
pub struct LiveTransport {
  url : String
  headers : Array[(String, String)]
  model : String?
  start_fn : (LiveRequest) -> Unit
  poll_fn : () -> Array[LiveEvent]
  cancel_fn : () -> Unit
}

///|
pub fn LiveTransport::new(
  url~ : String,
  headers~ : Array[(String, String)] = [],
  model~ : String? = None,
  start~ : (LiveRequest) -> Unit,
  poll~ : () -> Array[LiveEvent],
  cancel~ : () -> Unit,
) -> LiveTransport {
  { url, headers, model, start_fn: start, poll_fn: poll, cancel_fn: cancel, }
}

///|
struct LiveRuntime {
  session : @openui.OpenUiSession
  transport : LiveTransport
  mut status : String
  mut done : Bool
  mut chunks : Int32
  mut retries : Int32
  mut last_user : String
}

///|
fn live_initial_prompt() -> String {
  "Build a revenue dashboard using openui-lang. Include a header, three metrics, tabs, a table, a bar chart, a filter form, and buttons that use @Set, @Reset, and @ToAssistant."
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
fn start_live_turn(model : Model, user : String) -> Unit {
  let live = model.live.unwrap()
  if live.session.active() {
    (live.transport.cancel_fn)()
    live.session.abort("superseded")
    let _ = live.session.finish_turn()
  }
  let _ = live.session.begin_turn(user)
  begin_live_transport(model, user)
}

///|
fn begin_live_transport(model : Model, user : String) -> Unit {
  let live = model.live.unwrap()
  clear_runtime(model)
  model.last_event = ""
  live.last_user = user
  live.status = "connecting"
  live.done = false
  live.chunks = 0
  live.retries = 0
  let payload = live.session.request_json()
  (live.transport.start_fn)(live_request(live.transport, payload))
}

///|
pub fn live_model(
  transport : LiveTransport,
  prompt~ : String = live_initial_prompt(),
) -> Model {
  let renderer = @openui.OpenUiRenderer::new()
  let session = @openui.OpenUiSession::new(
    state=Some(renderer.state()),
    model=transport.model,
  )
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
      status: "connecting",
      done: false,
      chunks: 0,
      retries: 0,
      last_user: prompt,
    }),
  }
  start_live_turn(model, prompt)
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
      LiveEvent::Connecting => live.status = "connecting"
      LiveEvent::Connected => live.status = "connected; waiting for OpenUI"
      LiveEvent::Chunk(chunk) => {
        live.session.feed_raw(chunk)
        live.chunks += 1
        live.status = "streaming SSE chunk \{live.chunks}"
      }
      LiveEvent::Retrying(attempt, delay_ms) => {
        live.session.reset_current_turn()
        clear_runtime(model)
        live.retries += 1
        live.status = "retrying #\{attempt} in \{delay_ms.to_int()} ms"
      }
      LiveEvent::Complete => {
        let _ = live.session.finish_turn()
        live.done = true
        live.status = "stream complete"
        ensure_runtime(model)
      }
      LiveEvent::Failed(kind, message) => {
        live.session.mark_failed(kind, message)
        let _ = live.session.finish_turn()
        live.done = true
        live.status = "stream failed: \{message}"
        ensure_runtime(model)
      }
    }
  }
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
    }
    Restart => start_live_turn(model, live_initial_prompt())
    Complete => {
      let live = model.live.unwrap()
      if live.session.active() {
        (live.transport.cancel_fn)()
        live.session.abort("finished by host")
        let _ = live.session.finish_turn()
      }
      live.done = true
      live.status = "stream finished by host"
    }
    Abort => {
      let live = model.live.unwrap()
      (live.transport.cancel_fn)()
      if live.session.active() {
        live.session.abort("aborted by host")
        let _ = live.session.finish_turn()
      }
      live.done = true
      live.status = "aborted"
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
