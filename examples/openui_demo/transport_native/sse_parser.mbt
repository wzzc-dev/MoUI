///|
/// One dispatched server-sent event. `data` is the multi-line data field
/// joined with `\n`; `event` and `id` keep the server spelling.
pub(all) struct SseEvent {
  event : String?
  data : String
  id : String?
}

///|
/// Incremental SSE parser. It keeps a partial line across feeds, ignores
/// comment/heartbeat lines, and dispatches only on a blank line (or `finish`).
pub struct SseParser {
  mut input : String
  mut data_lines : Array[String]
  mut event_name : String?
  mut event_id : String?
  mut retry_ms : Int32?
  mut events : Array[SseEvent]
}

///|
pub fn SseParser::new() -> SseParser {
  {
    input: "",
    data_lines: [],
    event_name: None,
    event_id: None,
    retry_ms: None,
    events: [],
  }
}

///|
pub fn SseParser::feed(self : SseParser, text : String) -> Unit {
  self.input += text
  while self.input.find("\n") is Some(position) {
    let line = self.input[:position].to_owned()
    self.input = self.input[position + 1:].to_owned()
    self.process_line(line)
  }
}

///|
pub fn SseParser::feed_bytes(self : SseParser, bytes : Bytes) -> Unit {
  self.feed(@utf8.decode_lossy(bytes[:], ignore_bom=false))
}

///|
pub fn SseParser::drain(self : SseParser) -> Array[SseEvent] {
  let events = self.events
  self.events = []
  events
}

///|
/// Flush a final partial line and any pending data block at EOF.
pub fn SseParser::finish(self : SseParser) -> Array[SseEvent] {
  if self.input != "" {
    let line = self.input
    self.input = ""
    self.process_line(line)
  }
  self.dispatch()
  self.drain()
}

///|
pub fn SseParser::retry_ms(self : SseParser) -> Int32? {
  self.retry_ms
}

///|
fn SseParser::process_line(self : SseParser, line : String) -> Unit {
  let clean = if line.has_suffix("\r") {
    line[:line.length() - 1].to_owned()
  } else {
    line
  }
  if clean == "" {
    self.dispatch()
    return
  }
  if clean.has_prefix(":") {
    return
  }
  let separator = clean.find(":")
  let (field, value) = match separator {
    Some(position) => {
      let value = clean[position + 1:].to_owned()
      (
        clean[:position].to_owned(),
        if value.has_prefix(" ") {
          value[1:].to_owned()
        } else {
          value
        },
      )
    }
    None => (clean, "")
  }
  match field {
    "data" => self.data_lines.push(value)
    "event" => self.event_name = Some(value)
    "id" => self.event_id = Some(value)
    "retry" =>
      match sse_parse_retry(value) {
        Some(delay) => self.retry_ms = Some(delay)
        None => ()
      }
    _ => ()
  }
}

///|
fn SseParser::dispatch(self : SseParser) -> Unit {
  if self.data_lines.length() == 0 {
    self.event_name = None
    self.event_id = None
    return
  }
  self.events.push({
    event: self.event_name,
    data: self.data_lines.join("\n"),
    id: self.event_id,
  })
  self.data_lines = []
  self.event_name = None
  self.event_id = None
}

///|
fn sse_parse_retry(value : String) -> Int32? {
  let text = value.trim()
  if text == "" {
    return None
  }
  let mut result = 0
  for ch in text {
    if ch < '0' || ch > '9' {
      return None
    }
    result = result * 10 + (ch.to_int() - '0'.to_int())
  }
  Some(result)
}
