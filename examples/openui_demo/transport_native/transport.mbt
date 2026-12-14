///|
/// One GET/SSE request queued for the async worker.
priv struct NativeSseWork {
  generation : Int32
  request : @app.LiveRequest
}

///|
/// One event tagged with the request generation that produced it. Late events
/// from an aborted or superseded request are dropped on poll.
priv struct NativeSseQueuedEvent {
  generation : Int32
  event : @app.LiveEvent
}

///|
/// Native host transport. The UI thread only enqueues work and drains events
/// synchronously; HTTP, retry sleeps, and parsing run on the async worker.
pub struct NativeSseTransport {
  priv work : @async.Queue[NativeSseWork]
  priv events : @async.Queue[NativeSseQueuedEvent]
  priv client : Ref[@http.Client?]
  priv cancelled : Ref[Bool]
  priv mut generation : Int32
  priv policy : @openui.OpenUiRetryPolicy
}

///|
pub fn NativeSseTransport::new(
  policy~ : @openui.OpenUiRetryPolicy = @openui.OpenUiRetryPolicy::new(),
) -> NativeSseTransport {
  {
    work: @async.Queue(kind=Unbounded),
    events: @async.Queue(kind=Unbounded),
    client: Ref(None),
    cancelled: Ref(false),
    generation: 0,
    policy,
  }
}

///|
/// Resolve the live demo configuration from the environment. Live mode is
/// opt-in: without a non-empty `OPENUI_DEMO_STREAM_URL`, callers keep the
/// canned offline stream.
pub fn native_transport_from_env() -> NativeSseTransport? {
  if !live_env_configured() {
    return None
  }
  Some(NativeSseTransport::new())
}

///|
pub fn live_env_configured() -> Bool {
  match @env.get_env_var("OPENUI_DEMO_STREAM_URL") {
    Some(url) => url.trim() != ""
    None => false
  }
}

///|
pub fn live_env_url() -> String? {
  match @env.get_env_var("OPENUI_DEMO_STREAM_URL") {
    Some(url) => if url.trim() == "" { None } else { Some(url) }
    None => None
  }
}

///|
pub fn live_env_model() -> String? {
  match @env.get_env_var("OPENUI_DEMO_MODEL") {
    Some(model) => if model.trim() == "" { None } else { Some(model) }
    None => None
  }
}

///|
pub fn live_env_headers() -> Array[(String, String)] {
  match @env.get_env_var("OPENUI_DEMO_HEADERS") {
    Some(raw) => parse_header_env(raw)
    None => []
  }
}

///|
/// Parse `Name: Value; Name2: Value2` into header pairs. Entries without a
/// colon are ignored; surrounding whitespace is trimmed on both sides.
pub fn parse_header_env(raw : String) -> Array[(String, String)] {
  let headers : Array[(String, String)] = []
  for part in raw.split(";") {
    let entry = part.trim()
    if entry == "" {
      continue
    }
    match entry.find(":") {
      Some(index) => {
        let name = entry[:index].trim().to_owned()
        let value = entry[index + 1:].trim().to_owned()
        if name != "" {
          headers.push((name, value))
        }
      }
      None => ()
    }
  }
  headers
}

///|
/// Build the app-facing transport handle. The worker must be run separately
/// through `worker_loop`, e.g. as a sibling of the macOS window task.
pub fn NativeSseTransport::live_transport(
  self : NativeSseTransport,
  url~ : String,
  headers~ : Array[(String, String)] = [],
  model~ : String? = None,
) -> @app.LiveTransport {
  @app.LiveTransport::new(
    url~,
    headers~,
    model~,
    start=request => self.start(request),
    poll=() => self.poll_events(),
    cancel=() => self.cancel(),
  )
}

///|
/// Enqueue one live request. The event generation is bumped so events from a
/// previously started or cancelled request are dropped by `poll_events`.
pub fn NativeSseTransport::start(
  self : NativeSseTransport,
  request : @app.LiveRequest,
) -> Unit {
  self.generation += 1
  self.cancelled.val = false
  self.close_current_client()
  let work = { generation: self.generation, request, }
  let _ = self.work.try_put(work) catch { _ => false }
}

///|
/// Cancel the active request and close its socket. Late events are dropped.
pub fn NativeSseTransport::cancel(self : NativeSseTransport) -> Unit {
  self.generation += 1
  self.cancelled.val = true
  self.close_current_client()
}

///|
/// Drain events produced by the worker. This is synchronous and safe to call
/// from the host UI loop or a headless smoke driver.
pub fn NativeSseTransport::poll_events(
  self : NativeSseTransport,
) -> Array[@app.LiveEvent] {
  let result : Array[@app.LiveEvent] = []
  while true {
    let queued = self.events.try_get() catch { _ => break }
    match queued {
      Some(value) =>
        if value.generation == self.generation && !self.cancelled.val {
          result.push(value.event)
        }
      None => break
    }
  }
  result
}

///|
fn NativeSseTransport::close_current_client(self : NativeSseTransport) -> Unit {
  match self.client.val {
    Some(client) => {
      client.close()
      self.client.val = None
    }
    None => ()
  }
}

///|
fn NativeSseTransport::stale(
  self : NativeSseTransport,
  generation : Int32,
) -> Bool {
  self.cancelled.val || generation != self.generation
}

///|
fn NativeSseTransport::emit(
  self : NativeSseTransport,
  generation : Int32,
  event : @app.LiveEvent,
) -> Unit {
  if self.stale(generation) {
    return
  }
  let _ = self.events.try_put({ generation, event, }) catch { _ => false }
}

///|
/// Worker loop: consume queued GET/SSE requests until the host cancels it.
/// Run it as a `run_window_with_workers` worker so it is cancelled when the
/// window closes.
pub async fn worker_loop(owner : NativeSseTransport) -> Unit {
  while true {
    let work = owner.work.get()
    if owner.stale(work.generation) {
      continue
    }
    run_work(owner, work)
  }
}

///|
async fn run_work(owner : NativeSseTransport, work : NativeSseWork) -> Unit {
  let mut attempt = 0
  owner.emit(work.generation, @app.LiveEvent::Connecting)
  while true {
    if owner.stale(work.generation) {
      return
    }
    let failure = stream_once(owner, work)
    match failure {
      None => {
        owner.emit(work.generation, @app.LiveEvent::Complete)
        return
      }
      Some(failure) => {
        match failure.kind {
          @openui.OpenUiFailureKind::Abort => return
          _ => ()
        }
        if !failure.retryable() {
          owner.emit(
            work.generation,
            @app.LiveEvent::Failed(failure.kind, failure.message),
          )
          return
        }
        match owner.policy.next_delay_ms(attempt) {
          Some(delay) => {
            owner.emit(
              work.generation,
              @app.LiveEvent::Retrying(attempt + 2, delay),
            )
            @async.sleep(delay.to_int())
            attempt += 1
          }
          None => {
            owner.emit(
              work.generation,
              @app.LiveEvent::Failed(failure.kind, failure.message),
            )
            return
          }
        }
      }
    }
  }
}

///|
/// One HTTP attempt. `None` means the stream completed; `Some(failure)`
/// distinguishes transport, protocol, parse, and abort failures.
async fn stream_once(
  owner : NativeSseTransport,
  work : NativeSseWork,
) -> @openui.OpenUiFailure? {
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  for (name, value) in work.request.headers {
    headers.set(@http.CaseInsensitiveString(name), value)
  }
  headers.set(@http.CaseInsensitiveString("Accept"), "text/event-stream")
  let response_client = @async.with_timeout_opt(10000, async fn() {
    @http.get_stream(work.request.url, headers~)
  }) catch {
    err =>
      return Some(
        @openui.OpenUiFailure::new(
          kind=@openui.OpenUiFailureKind::Transport,
          message="SSE connect failed: \{err}",
        ),
      )
  }
  let (response, client) = match response_client {
    Some(value) => value
    None =>
      return Some(
        @openui.OpenUiFailure::new(
          kind=@openui.OpenUiFailureKind::Transport,
          message="SSE connect timed out",
        ),
      )
  }
  match sse_status_failure(response.code) {
    Some(failure) => {
      client.close()
      return Some(failure)
    }
    None => ()
  }
  if owner.stale(work.generation) {
    client.close()
    return Some(abort_failure("superseded"))
  }
  owner.client.val = Some(client)
  owner.emit(work.generation, @app.LiveEvent::Connected)
  let parser = SseParser::new()
  let saw_chunk : Ref[Bool] = Ref(false)
  let mut completed = false
  while !completed {
    if owner.stale(work.generation) {
      break
    }
    let bytes = client.read_some(max_len=8192) catch {
      err => {
        client.close()
        owner.client.val = None
        if owner.stale(work.generation) {
          return Some(abort_failure("aborted"))
        }
        return Some(
          @openui.OpenUiFailure::new(
            kind=@openui.OpenUiFailureKind::Transport,
            message="SSE read failed: \{err}",
          ),
        )
      }
    }
    match bytes {
      Some(data) => {
        parser.feed_bytes(data)
        match sse_apply_events(owner, work.generation, parser, saw_chunk) {
          Some(SseTerminal::SseDone) => completed = true
          Some(SseTerminal::SseFailed(failure)) => {
            client.close()
            owner.client.val = None
            return Some(failure)
          }
          None => ()
        }
      }
      None => {
        let remaining = parser.finish()
        match sse_dispatch(owner, work.generation, remaining, saw_chunk) {
          Some(SseTerminal::SseDone) => completed = true
          Some(SseTerminal::SseFailed(failure)) => {
            client.close()
            owner.client.val = None
            return Some(failure)
          }
          None => {
            completed = true
            if !saw_chunk.val {
              client.close()
              owner.client.val = None
              return Some(
                @openui.OpenUiFailure::new(
                  kind=@openui.OpenUiFailureKind::Protocol,
                  message="SSE stream ended without a model chunk",
                ),
              )
            }
          }
        }
      }
    }
  }
  client.close()
  owner.client.val = None
  None
}

///|
fn abort_failure(reason : String) -> @openui.OpenUiFailure {
  @openui.OpenUiFailure::new(
    kind=@openui.OpenUiFailureKind::Abort,
    message=reason,
  )
}

///|
fn sse_status_failure(code : Int32) -> @openui.OpenUiFailure? {
  if code >= 200 && code < 300 {
    return None
  }
  let kind = if code == 408 || code == 425 || code == 429 || code >= 500 {
    @openui.OpenUiFailureKind::Transport
  } else {
    @openui.OpenUiFailureKind::Protocol
  }
  Some(
    @openui.OpenUiFailure::new(
      kind~,
      message="SSE endpoint returned HTTP \{code}",
    ),
  )
}

///|
priv enum SseTerminal {
  SseDone
  SseFailed(@openui.OpenUiFailure)
}

///|
fn sse_apply_events(
  owner : NativeSseTransport,
  generation : Int32,
  parser : SseParser,
  saw_chunk : Ref[Bool],
) -> SseTerminal? {
  sse_dispatch(owner, generation, parser.drain(), saw_chunk)
}

///|
fn sse_dispatch(
  owner : NativeSseTransport,
  generation : Int32,
  events : Array[SseEvent],
  saw_chunk : Ref[Bool],
) -> SseTerminal? {
  for event in events {
    let is_error = match event.event {
      Some(name) => name == "error"
      None => false
    }
    if is_error {
      return Some(
        SseTerminal::SseFailed(
          @openui.OpenUiFailure::new(
            kind=@openui.OpenUiFailureKind::Protocol,
            message=event.data,
          ),
        ),
      )
    }
    match sse_data_payload(event.data) {
      SseData::Done => return Some(SseTerminal::SseDone)
      SseData::Chunk(text) => {
        saw_chunk.val = true
        owner.emit(generation, @app.LiveEvent::Chunk(text))
      }
      SseData::Error(message) =>
        return Some(
          SseTerminal::SseFailed(
            @openui.OpenUiFailure::new(
              kind=@openui.OpenUiFailureKind::Protocol,
              message~,
            ),
          ),
        )
      SseData::Ignore => ()
    }
  }
  None
}

///|
/// Decoded meaning of one SSE `data:` field.
pub(all) enum SseData {
  Chunk(String)
  Done
  Ignore
  Error(String)
}

///|
/// Decode a `data:` field. OpenAI-compatible delta JSON is preferred; a
/// non-JSON payload is forwarded verbatim as plain text.
pub fn sse_data_payload(data : String) -> SseData {
  let trimmed = data.trim()
  if trimmed == "[DONE]" {
    return SseData::Done
  }
  if trimmed == "" {
    return SseData::Ignore
  }
  if !trimmed.has_prefix("{") && !trimmed.has_prefix("[") {
    return SseData::Chunk(data)
  }
  let parsed = @json.parse(trimmed) catch {
    _ => return SseData::Error("malformed JSON in SSE data")
  }
  sse_json_payload(parsed)
}

///|
fn sse_json_payload(value : @json.Json) -> SseData {
  match value {
    @json.Json::Object(object) => {
      match object.get("error") {
        Some(error) =>
          match json_string_value(error) {
            Some(message) => return SseData::Error(message)
            None => return SseData::Error(error.stringify())
          }
        None => ()
      }
      match object.get("choices") {
        Some(@json.Json::Array(choices)) =>
          if choices.length() > 0 {
            match sse_choice_payload(choices[0]) {
              Some(text) => return SseData::Chunk(text)
              None => ()
            }
          }
        _ => ()
      }
      match object.get("delta") {
        Some(delta) =>
          match sse_delta_text(delta) {
            Some(text) => return SseData::Chunk(text)
            None => ()
          }
        None => ()
      }
      match object.get("content") {
        Some(content) =>
          match json_string_value(content) {
            Some(text) => return SseData::Chunk(text)
            None => ()
          }
        None => ()
      }
      match object.get("text") {
        Some(text) =>
          match json_string_value(text) {
            Some(chunk) => return SseData::Chunk(chunk)
            None => ()
          }
        None => ()
      }
      SseData::Ignore
    }
    @json.Json::String(text) => SseData::Chunk(text)
    _ => SseData::Ignore
  }
}

///|
fn sse_choice_payload(value : @json.Json) -> String? {
  match value {
    @json.Json::Object(choice) => {
      let delta_text = match choice.get("delta") {
        Some(delta) => sse_delta_text(delta)
        None => None
      }
      match delta_text {
        Some(text) => return Some(text)
        None => ()
      }
      match choice.get("message") {
        Some(message) =>
          match sse_message_text(message) {
            Some(text) => return Some(text)
            None => ()
          }
        None => ()
      }
      match choice.get("text") {
        Some(text) => json_string_value(text)
        None => None
      }
    }
    _ => None
  }
}

///|
fn sse_delta_text(value : @json.Json) -> String? {
  match value {
    @json.Json::Object(delta) => {
      match delta.get("content") {
        Some(content) =>
          match json_string_value(content) {
            Some(text) => return Some(text)
            None => ()
          }
        None => ()
      }
      match delta.get("text") {
        Some(text) => json_string_value(text)
        None => None
      }
    }
    _ => None
  }
}

///|
fn sse_message_text(value : @json.Json) -> String? {
  match value {
    @json.Json::Object(message) =>
      match message.get("content") {
        Some(content) => json_string_value(content)
        None => None
      }
    _ => None
  }
}

///|
fn json_string_value(value : @json.Json) -> String? {
  match value {
    @json.Json::String(text) => Some(text)
    _ => None
  }
}
