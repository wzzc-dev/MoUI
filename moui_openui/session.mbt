///|
/// One completed or aborted model turn. `assistant_raw` preserves the full
/// response so later requests can replay the conversation; `assistant_content`
/// is the winning `]]>openui:content` block after envelope extraction.
pub(all) struct OpenUiSessionTurn {
  user : String
  assistant_raw : String
  assistant_content : String
  context : @json.Json?
  context_raw : String?
  ended : Bool
  aborted : Bool
  abort_reason : String?
  diagnostics : Array[OpenUiDiagnostic]
  message_diagnostics : Array[OpenUiMessageDiagnostic]
  program : OpenUiProgram
}

///|
/// A host-supplied tool example included in the request prompt. Values are
/// rendered with the OpenUI debug spelling, so examples stay deterministic.
pub(all) struct OpenUiToolExample {
  tool : String
  args : OpenUiValue
  result : OpenUiValue
}

///|
pub fn OpenUiToolExample::new(
  tool~ : String,
  args~ : OpenUiValue = OpenUiValue::Null,
  result~ : OpenUiValue = OpenUiValue::Null,
) -> OpenUiToolExample {
  { tool, args, result, }
}

///|
pub(all) struct OpenUiRequestMessage {
  role : String
  content : String
}

///|
pub fn OpenUiRequestMessage::new(
  role~ : String,
  content~ : String,
) -> OpenUiRequestMessage {
  { role, content, }
}

///|
/// A transport-neutral chat request assembled from the library prompt and the
/// session history. Hosts map it to their wire protocol; `request_payload`
/// emits the common OpenAI-compatible JSON shape.
pub(all) struct OpenUiRequestPayload {
  model : String?
  system_prompt : String
  messages : Array[OpenUiRequestMessage]
}

///|
pub fn OpenUiRequestPayload::json(self : OpenUiRequestPayload) -> String {
  let mut output = "{\"stream\":true"
  match self.model {
    Some(model) => output += ",\"model\":" + openui_session_json_string(model)
    None => ()
  }
  output += ",\"messages\":["
  let mut first = true
  for message in self.messages {
    if !first {
      output += ","
    }
    first = false
    output += "{\"role\":" +
      openui_session_json_string(message.role) +
      ",\"content\":" +
      openui_session_json_string(message.content) +
      "}"
  }
  output + "]}"
}

///|
pub(all) enum OpenUiFailureKind {
  Transport
  Protocol
  Parse
  Abort
}

///|
pub(all) struct OpenUiFailure {
  kind : OpenUiFailureKind
  message : String
}

///|
pub fn OpenUiFailure::new(
  kind~ : OpenUiFailureKind,
  message~ : String,
) -> OpenUiFailure {
  { kind, message, }
}

///|
/// Transport and protocol failures are retryable; parse and abort failures
/// are terminal for the turn.
pub fn OpenUiFailure::retryable(self : OpenUiFailure) -> Bool {
  match self.kind {
    OpenUiFailureKind::Transport => true
    OpenUiFailureKind::Protocol => true
    OpenUiFailureKind::Parse => false
    OpenUiFailureKind::Abort => false
  }
}

///|
/// Deterministic exponential backoff. `attempt` is zero-based and counts
/// failed attempts; the first retry receives `initial_delay_ms`. `None` means
/// the total attempt budget (`max_attempts`) is exhausted.
pub(all) struct OpenUiRetryPolicy {
  max_attempts : Int32
  initial_delay_ms : Double
  max_delay_ms : Double
  multiplier : Double
}

///|
pub fn OpenUiRetryPolicy::new(
  max_attempts~ : Int32 = 3,
  initial_delay_ms~ : Double = 500.0,
  max_delay_ms~ : Double = 8000.0,
  multiplier~ : Double = 2.0,
) -> OpenUiRetryPolicy {
  { max_attempts, initial_delay_ms, max_delay_ms, multiplier, }
}

///|
pub fn OpenUiRetryPolicy::next_delay_ms(
  self : OpenUiRetryPolicy,
  attempt : Int32,
) -> Double? {
  if attempt < 0 || attempt + 1 >= self.max_attempts {
    return None
  }
  let mut delay = self.initial_delay_ms
  let mut index = 0
  while index < attempt {
    delay = delay * self.multiplier
    index += 1
  }
  Some(delay.min(self.max_delay_ms))
}

///|
/// Multi-turn OpenUI session. It owns the prompt/history assembly, the message
/// envelope extraction, and the incremental `OpenUiStream`; it performs no I/O.
pub struct OpenUiSession {
  library : OpenUiLibrary
  state : OpenUiStateStore
  prompt_options : OpenUiPromptOptions
  model : String?
  tool_examples : Array[OpenUiToolExample]
  mut stream : OpenUiStream
  mut raw : String
  mut extracted : String
  mut current_user : String
  mut active : Bool
  mut aborted : Bool
  mut abort_reason : String?
  mut failure : OpenUiFailure?
  mut message : OpenUiMessage
  history : Array[OpenUiSessionTurn]
}

///|
pub fn OpenUiSession::new(
  library~ : OpenUiLibrary? = None,
  state~ : OpenUiStateStore? = None,
  prompt_options~ : OpenUiPromptOptions = OpenUiPromptOptions::new(),
  model~ : String? = None,
  tool_examples~ : Array[OpenUiToolExample] = [],
) -> OpenUiSession {
  let library = match library {
    Some(value) => value
    None => OpenUiLibrary::default()
  }
  let state = match state {
    Some(value) => value
    None => OpenUiStateStore::new()
  }
  let stream = OpenUiStream::new(library=Some(library), state=Some(state))
  {
    library,
    state,
    prompt_options,
    model,
    tool_examples,
    stream,
    raw: "",
    extracted: "",
    current_user: "",
    active: false,
    aborted: false,
    abort_reason: None,
    failure: None,
    message: OpenUiMessage::parse(""),
    history: [],
  }
}

///|
pub fn OpenUiSession::system_prompt(self : OpenUiSession) -> String {
  let base = self.library.prompt(options=self.prompt_options)
  if self.tool_examples.length() == 0 {
    return base
  }
  let lines : Array[String] = [base, "", "## Tool examples", ""]
  for example in self.tool_examples {
    lines.push(
      "- " +
      example.tool +
      "(" +
      example.args.to_debug_text() +
      ") -> " +
      example.result.to_debug_text(),
    )
  }
  lines.join("\n")
}

///|
pub fn OpenUiSession::request_payload(
  self : OpenUiSession,
) -> OpenUiRequestPayload {
  let messages : Array[OpenUiRequestMessage] = [
    OpenUiRequestMessage::new(role="system", content=self.system_prompt()),
  ]
  for turn in self.history {
    messages.push(OpenUiRequestMessage::new(role="user", content=turn.user))
    if turn.assistant_raw != "" {
      messages.push(
        OpenUiRequestMessage::new(role="assistant", content=turn.assistant_raw),
      )
    }
  }
  if self.current_user != "" {
    messages.push(
      OpenUiRequestMessage::new(role="user", content=self.current_user),
    )
  }
  { model: self.model, system_prompt: self.system_prompt(), messages, }
}

///|
pub fn OpenUiSession::request_json(self : OpenUiSession) -> String {
  self.request_payload().json()
}

///|
/// Start a user turn. Any still-open previous turn is finalized first, then a
/// fresh stream is installed over the shared state store.
pub fn OpenUiSession::begin_turn(
  self : OpenUiSession,
  user : String,
) -> OpenUiSessionTurn? {
  let previous = if self.active { self.finish_turn() } else { None }
  self.stream = OpenUiStream::new(
    library=Some(self.library),
    state=Some(self.state),
  )
  self.raw = ""
  self.extracted = ""
  self.current_user = user
  self.active = true
  self.aborted = false
  self.abort_reason = None
  self.failure = None
  self.message = OpenUiMessage::parse("")
  previous
}

///|
/// Feed one raw model chunk. Marker extraction is recomputed from the
/// accumulated text so a split marker, retry attempt, or late end block cannot
/// leave stale program text in the stream.
pub fn OpenUiSession::feed_raw(self : OpenUiSession, chunk : String) -> Unit {
  if self.aborted {
    return
  }
  if !self.active {
    self.active = true
  }
  self.raw += chunk
  self.message = OpenUiMessage::parse(self.raw, streaming=true)
  self.feed_extracted(self.message.content)
}

///|
/// Clear the partial response for the current turn while keeping the turn
/// open. Transports call this before replaying a retried request so a failed
/// attempt cannot leak stale program text into the next one.
pub fn OpenUiSession::reset_current_turn(self : OpenUiSession) -> Unit {
  if !self.active {
    return
  }
  self.stream = OpenUiStream::new(
    library=Some(self.library),
    state=Some(self.state),
  )
  self.raw = ""
  self.extracted = ""
  self.message = OpenUiMessage::parse("")
}

///|
/// Reopen the user turn for a retry. An active turn is reset in place; a
/// finalized turn is dropped from history when it did not end normally or was
/// aborted, so a failed assistant partial cannot leak into the next request.
pub fn OpenUiSession::retry_last_turn(self : OpenUiSession) -> String? {
  if self.active {
    let user = self.current_user
    self.reset_current_turn()
    self.aborted = false
    self.abort_reason = None
    self.failure = None
    if user == "" {
      return None
    }
    return Some(user)
  }
  if self.history.length() == 0 {
    return None
  }
  let last = self.history[self.history.length() - 1]
  if last.ended && !last.aborted {
    return None
  }
  let _ = self.history.pop()
  ignore(self.begin_turn(last.user))
  Some(last.user)
}

///|
pub fn OpenUiSession::finish_turn(self : OpenUiSession) -> OpenUiSessionTurn? {
  if !self.active {
    return None
  }
  self.message = OpenUiMessage::parse(self.raw, streaming=false)
  self.feed_extracted(self.message.content)
  let program = self.stream.finish()
  let diagnostics : Array[OpenUiDiagnostic] = []
  for diagnostic in program.diagnostics() {
    diagnostics.push(diagnostic)
  }
  let turn = {
    user: self.current_user,
    assistant_raw: self.raw,
    assistant_content: self.extracted,
    context: self.message.context,
    context_raw: self.message.context_raw,
    ended: self.message.ended,
    aborted: self.aborted,
    abort_reason: self.abort_reason,
    diagnostics,
    message_diagnostics: self.message.diagnostics,
    program,
  }
  if self.current_user != "" || self.raw != "" {
    self.history.push(turn)
  }
  self.active = false
  self.current_user = ""
  Some(turn)
}

///|
pub fn OpenUiSession::abort(self : OpenUiSession, reason : String) -> Unit {
  self.aborted = true
  self.abort_reason = Some(reason)
  self.failure = Some(
    OpenUiFailure::new(kind=OpenUiFailureKind::Abort, message=reason),
  )
}

///|
pub fn OpenUiSession::mark_failed(
  self : OpenUiSession,
  kind : OpenUiFailureKind,
  message : String,
) -> Unit {
  self.failure = Some(OpenUiFailure::new(kind~, message~))
}

///|
pub fn OpenUiSession::retryable(self : OpenUiSession) -> Bool {
  match self.failure {
    Some(failure) => failure.retryable()
    None => false
  }
}

///|
pub fn OpenUiSession::failure(self : OpenUiSession) -> OpenUiFailure? {
  self.failure
}

///|
pub fn OpenUiSession::aborted(self : OpenUiSession) -> Bool {
  self.aborted
}

///|
pub fn OpenUiSession::abort_reason(self : OpenUiSession) -> String? {
  self.abort_reason
}

///|
pub fn OpenUiSession::active(self : OpenUiSession) -> Bool {
  self.active
}

///|
pub fn OpenUiSession::current_user(self : OpenUiSession) -> String {
  self.current_user
}

///|
pub fn OpenUiSession::raw(self : OpenUiSession) -> String {
  self.raw
}

///|
pub fn OpenUiSession::content(self : OpenUiSession) -> String {
  self.extracted
}

///|
pub fn OpenUiSession::context(self : OpenUiSession) -> @json.Json? {
  self.message.context
}

///|
pub fn OpenUiSession::context_raw(self : OpenUiSession) -> String? {
  self.message.context_raw
}

///|
pub fn OpenUiSession::ended(self : OpenUiSession) -> Bool {
  self.message.ended
}

///|
pub fn OpenUiSession::program(self : OpenUiSession) -> OpenUiProgram {
  self.stream.program()
}

///|
pub fn OpenUiSession::state(self : OpenUiSession) -> OpenUiStateStore {
  self.state
}

///|
pub fn OpenUiSession::apply_action(
  self : OpenUiSession,
  action : OpenUiAction,
) -> Unit {
  self.stream.apply_action(action)
}

///|
pub fn OpenUiSession::turn_history(
  self : OpenUiSession,
) -> Array[OpenUiSessionTurn] {
  self.history
}

///|
pub fn OpenUiSession::diagnostics(
  self : OpenUiSession,
) -> Array[OpenUiDiagnostic] {
  let diagnostics : Array[OpenUiDiagnostic] = []
  for diagnostic in self.stream.program().diagnostics() {
    diagnostics.push(diagnostic)
  }
  diagnostics
}

///|
pub fn OpenUiSession::message_diagnostics(
  self : OpenUiSession,
) -> Array[OpenUiMessageDiagnostic] {
  self.message.diagnostics
}

///|
fn OpenUiSession::feed_extracted(
  self : OpenUiSession,
  content : String,
) -> Unit {
  if content == self.extracted {
    return
  }
  if content.has_prefix(self.extracted) {
    self.stream.feed(content[self.extracted.length():].to_owned())
  } else {
    self.stream = OpenUiStream::new(
      library=Some(self.library),
      state=Some(self.state),
    )
    if content != "" {
      self.stream.feed(content)
    }
  }
  self.extracted = content
}

///|
fn openui_session_json_string(value : String) -> String {
  @json.Json::string(value).stringify()
}
