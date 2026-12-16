///|
/// Live configuration for the Web demo, resolved from `window.location.search`.
pub(all) struct LiveConfig {
  stream_url : String
  model : String?
  headers : Array[(String, String)]
  autostart : Bool
  validation_profile : String
  layout : String
}

///|
/// The Web entry's URL gate. `Canned` keeps the original offline stream;
/// `Live` injects a host transport built from the query parameters.
pub(all) enum StreamMode {
  Canned
  Live(LiveConfig)
}

///|
fn query_component(raw : String) -> String {
  @percent.decode_lossy(raw.replace_all(old="+", new=" "))
}

///|
fn query_parameter(query : String, name : String) -> String? {
  let normalized = if query.has_prefix("?") {
    query[1:].to_owned()
  } else {
    query
  }
  for pair_view in normalized.split("&") {
    let pair = pair_view.to_owned()
    if pair == "" {
      continue
    }
    match pair.find("=") {
      Some(index) =>
        if pair[:index].to_owned() == name {
          return Some(query_component(pair[index + 1:].to_owned()))
        }
      None => if pair == name { return Some("") }
    }
  }
  None
}

///|
/// Parse the demo's `Name: Value; Name2: Value2` header list. Entries without
/// a colon are ignored; names and values are trimmed.
pub fn parse_header_list(raw : String) -> Array[(String, String)] {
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
/// Decode `?stream_url=...&model=...&headers=...` into a live configuration.
/// An empty or missing `stream_url` keeps the canned offline demo.
pub fn live_config_from_query(query : String) -> LiveConfig? {
  let stream_url = match query_parameter(query, "stream_url") {
    Some(value) => value.trim().to_owned()
    None => ""
  }
  if stream_url == "" {
    return None
  }
  let model = match query_parameter(query, "model") {
    Some(value) =>
      if value.trim() == "" {
        None
      } else {
        Some(value.trim().to_owned())
      }
    None => None
  }
  let headers = match query_parameter(query, "headers") {
    Some(value) => parse_header_list(value)
    None => []
  }
  let autostart = match query_parameter(query, "autostart") {
    Some(value) => value != "0" && value != "false"
    None => true
  }
  let validation_profile = match query_parameter(query, "validation") {
    Some(value) =>
      if value.trim() == "" {
        "render"
      } else {
        value.trim().to_owned()
      }
    None => "render"
  }
  let layout = match query_parameter(query, "layout") {
    Some(value) =>
      if value.trim() == "" {
        "default"
      } else {
        value.trim().to_owned()
      }
    None => "default"
  }
  Some({ stream_url, model, headers, autostart, validation_profile, layout, })
}

///|
pub fn stream_mode_from_query(query : String) -> StreamMode {
  match live_config_from_query(query) {
    Some(config) => StreamMode::Live(config)
    None => StreamMode::Canned
  }
}

///|
/// Build the demo program for one host query string. The transport factory is
/// only invoked in live mode, so the canned path remains byte-for-byte the
/// original offline program.
pub fn program_for_query(
  environment : @services.AppEnvironment,
  query : String,
  transport_for : (LiveConfig) -> LiveTransport,
) -> @moui.Program[Model, Msg] {
  match stream_mode_from_query(query) {
    StreamMode::Live(config) =>
      program_with_environment(
        environment,
        transport=Some(transport_for(config)),
        autostart=config.autostart,
        initial_prompt=if config.autostart { live_initial_prompt() } else { "" },
        layout=config.layout,
      )
    StreamMode::Canned => program_with_environment(environment)
  }
}

///|
/// Read an integer query parameter, falling back when it is absent or invalid.
pub fn query_int(query : String, name : String, fallback : Int32) -> Int32 {
  match query_parameter(query, name) {
    Some(value) => {
      let parsed = @string.parse_int(value.trim()) catch { _ => fallback }
      if parsed > 0 {
        parsed.to_int()
      } else {
        fallback
      }
    }
    None => fallback
  }
}

///|
fn wire_text(
  fields : Map[String, @json.Json],
  name : String,
  fallback : String,
) -> String {
  match fields.get(name) {
    Some(@json.Json::String(text)) => text
    _ => fallback
  }
}

///|
fn wire_int(
  fields : Map[String, @json.Json],
  name : String,
  fallback : Int32,
) -> Int32 {
  match fields.get(name) {
    Some(@json.Json::Number(value, ..)) => value.to_int()
    _ => fallback
  }
}

///|
fn wire_double(
  fields : Map[String, @json.Json],
  name : String,
  fallback : Double,
) -> Double {
  match fields.get(name) {
    Some(@json.Json::Number(value, ..)) => value
    _ => fallback
  }
}

///|
fn wire_failure_kind(raw : String) -> @openui.OpenUiFailureKind {
  if raw == "abort" {
    @openui.OpenUiFailureKind::Abort
  } else if raw == "protocol" {
    @openui.OpenUiFailureKind::Protocol
  } else {
    @openui.OpenUiFailureKind::Transport
  }
}

///|
fn decode_live_event(value : @json.Json) -> LiveEvent? {
  match value {
    @json.Json::Object(fields) => {
      let kind = wire_text(fields, "type", "")
      match kind {
        "connecting" => Some(LiveEvent::Connecting)
        "connected" => Some(LiveEvent::Connected)
        "chunk" => Some(LiveEvent::Chunk(wire_text(fields, "text", "")))
        "retrying" =>
          Some(
            LiveEvent::Retrying(
              wire_int(fields, "attempt", 2),
              wire_double(fields, "delay_ms", 0.0),
            ),
          )
        "complete" => Some(LiveEvent::Complete)
        "failed" =>
          Some(
            LiveEvent::Failed(
              wire_failure_kind(wire_text(fields, "kind", "transport")),
              wire_text(fields, "message", "stream failed"),
            ),
          )
        _ => None
      }
    }
    _ => None
  }
}

///|
/// Decode the Web bridge's poll payload (a JSON array of event objects). An
/// empty payload means "no events yet"; malformed payloads become a protocol
/// failure instead of being silently dropped.
pub fn decode_live_events(raw : String) -> Array[LiveEvent] {
  let events : Array[LiveEvent] = []
  let trimmed = raw.trim()
  if trimmed == "" {
    return events
  }
  let parsed = @json.parse(trimmed) catch {
    _ => {
      events.push(
        LiveEvent::Failed(
          @openui.OpenUiFailureKind::Protocol,
          "malformed transport event JSON",
        ),
      )
      return events
    }
  }
  match parsed {
    @json.Json::Array(values) =>
      for value in values {
        match decode_live_event(value) {
          Some(event) => events.push(event)
          None => ()
        }
      }
    _ =>
      events.push(
        LiveEvent::Failed(
          @openui.OpenUiFailureKind::Protocol,
          "malformed transport event JSON",
        ),
      )
  }
  events
}
