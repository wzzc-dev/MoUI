///|
/// Deterministic local model relay for the OpenUI demo. It serves one SSE
/// response per GET and selects a follow-up program when the request history
/// already contains a previous user turn.
pub(all) struct RelayConfig {
  port : UInt16
  chunk_ms : Int32
  chunk_chars : Int32
  fail_first_requests : Int32
}

///|
pub fn RelayConfig::new(
  port~ : UInt16 = 8787,
  chunk_ms~ : Int32 = 40,
  chunk_chars~ : Int32 = 24,
  fail_first_requests~ : Int32 = 0,
) -> RelayConfig {
  {
    port,
    chunk_ms: if chunk_ms < 0 {
      0
    } else {
      chunk_ms
    },
    chunk_chars: if chunk_chars < 1 {
      1
    } else {
      chunk_chars
    },
    fail_first_requests: if fail_first_requests < 0 {
      0
    } else {
      fail_first_requests
    },
  }
}

///|
/// Mutable counters shared by the relay handler. They are exposed for tests,
/// live smoke diagnostics, and abort detection.
pub struct RelayStats {
  mut requests : Int32
  mut completed : Int32
  mut failed : Int32
  mut aborted : Int32
  mut last_user_messages : Int32
}

///|
pub fn RelayStats::new() -> RelayStats {
  { requests: 0, completed: 0, failed: 0, aborted: 0, last_user_messages: 0, }
}

///|
pub struct MockRelay {
  priv server : @http.Server
  priv config : RelayConfig
  priv stats : RelayStats
}

///|
pub async fn MockRelay::start(config : RelayConfig) -> MockRelay {
  let server = @http.Server(
    @socket.Addr::parse("127.0.0.1:\{config.port}"),
    reuse_addr=true,
  )
  { server, config, stats: RelayStats::new(), }
}

///|
pub fn MockRelay::port(self : MockRelay) -> UInt16 {
  @socket.Addr::port(self.server.addr).to_uint16()
}

///|
pub fn MockRelay::base_url(self : MockRelay) -> String {
  "http://127.0.0.1:\{self.port()}"
}

///|
pub fn MockRelay::stream_url(self : MockRelay) -> String {
  self.base_url() + "/stream"
}

///|
pub fn MockRelay::health_url(self : MockRelay) -> String {
  self.base_url() + "/health"
}

///|
pub fn MockRelay::stats(self : MockRelay) -> RelayStats {
  self.stats
}

///|
/// Browser demo headers. CORS is intentionally open because the relay only
/// serves deterministic demo data on loopback.
fn relay_headers(
  extra~ : Array[(String, String)] = [],
) -> Map[@http.CaseInsensitiveString, String] {
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  headers.set(@http.CaseInsensitiveString("Access-Control-Allow-Origin"), "*")
  headers.set(
    @http.CaseInsensitiveString("Access-Control-Allow-Headers"),
    "Content-Type, Authorization",
  )
  headers.set(
    @http.CaseInsensitiveString("Access-Control-Allow-Methods"),
    "GET, OPTIONS",
  )
  headers.set(
    @http.CaseInsensitiveString("Access-Control-Expose-Headers"),
    "Retry-After",
  )
  headers.set(@http.CaseInsensitiveString("Cache-Control"), "no-cache")
  for (name, value) in extra {
    headers.set(@http.CaseInsensitiveString(name), value)
  }
  headers
}

///|
pub fn MockRelay::close(self : MockRelay) -> Unit {
  self.server.close()
}

///|
pub async fn MockRelay::serve_forever(self : MockRelay) -> Unit {
  self.server.run_forever() <| ((request, body, conn) => {
    self.handle(request, body, conn)
  })
}

///|
async fn MockRelay::handle(
  self : MockRelay,
  request : @http.Request,
  _body : &@io.Reader,
  conn : @http.ServerConnection,
) -> Unit {
  let path = request.path
  match request.meth {
    @http.RequestMethod::Options => {
      let requested = match
        request.headers.get(
          @http.CaseInsensitiveString("Access-Control-Request-Headers"),
        ) {
        Some(value) => value
        None => "Content-Type, Authorization"
      }
      conn.send_response(
        204,
        "No Content",
        extra_headers=relay_headers(extra=[
          ("Access-Control-Allow-Headers", requested),
          ("Access-Control-Max-Age", "600"),
        ]),
      )
      conn.end_response()
      return
    }
    _ => ()
  }
  if path == "/health" || path.has_prefix("/health?") {
    conn.send_response(
      200,
      "OK",
      extra_headers=relay_headers(extra=[("Content-Type", "text/plain")]),
    )
    let _ = relay_write(conn, "ok\n")
    conn.end_response()
    return
  }
  if !(path == "/stream" || path.has_prefix("/stream?")) {
    conn.send_response(
      404,
      "Not Found",
      extra_headers=relay_headers(extra=[("Content-Type", "text/plain")]),
    )
    let _ = relay_write(conn, "mock relay: use GET /stream?payload=...\n")
    conn.end_response()
    return
  }
  self.stats.requests += 1
  if self.stats.requests <= self.config.fail_first_requests {
    self.stats.failed += 1
    conn.send_response(
      503,
      "Service Unavailable",
      extra_headers=relay_headers(extra=[
        ("Content-Type", "text/plain"),
        ("Retry-After", "0"),
      ]),
    )
    let _ = relay_write(conn, "mock relay: forced failure\n")
    conn.end_response()
    return
  }
  let payload = request_payload(path)
  let user_messages = count_user_messages(payload)
  self.stats.last_user_messages = user_messages
  let source = if user_messages >= 2 {
    follow_up_response()
  } else {
    first_response()
  }
  conn.send_response(
    200,
    "OK",
    extra_headers=relay_headers(extra=[
      ("Content-Type", "text/event-stream"),
      ("X-OpenUI-Mock-Relay", "deterministic"),
    ]),
  )
  let chunks = split_text(
    "]]>openui:content\n" + source + "]]>openui:end",
    self.config.chunk_chars,
  )
  for chunk in chunks {
    let data = sse_delta_json(chunk)
    if !relay_write(conn, "data: " + data + "\n\n") {
      self.stats.aborted += 1
      return
    }
    if self.config.chunk_ms > 0 {
      @async.sleep(self.config.chunk_ms)
    }
  }
  if !relay_write(conn, "data: [DONE]\n\n") {
    self.stats.aborted += 1
    return
  }
  conn.end_response()
  self.stats.completed += 1
}

///|
async fn relay_write(conn : @http.ServerConnection, text : String) -> Bool {
  conn.write_string(text) catch {
    _ => return false
  }
  conn.flush() catch {
    _ => return false
  }
  true
}

///|
pub fn first_response() -> String {
  "$priority = \"all\"\n" +
  "$status = \"open\"\n" +
  "$title = \"Relay ticket\"\n" +
  "root = Stack([header, metrics, ticketCard, actions, footer], \"column\")\n" +
  "header = Card(\"Mock Relay Dashboard\", [Text(\"Streamed over a real 127.0.0.1 socket.\", \"heading\")])\n" +
  "metrics = Stack([metricOpen, metricWon], \"row\")\n" +
  "metricOpen = Metric(\"Open pipeline\", 18)\n" +
  "metricWon = Metric(\"Won this week\", 42)\n" +
  "ticketCard = Card(\"Relay tickets\", [ticketSummary, ticketTable, statusSelect, create])\n" +
  "ticketSummary = Text(\"Tickets in view: \" + @Count(tickets.rows))\n" +
  "ticketTable = Table([Col(\"ID\", tickets.rows.id), Col(\"Title\", tickets.rows.title), Col(\"Status\", tickets.rows.status)])\n" +
  "statusSelect = Select(\"status\", [SelectItem(\"open\", \"Open\"), SelectItem(\"closed\", \"Closed\")], $status)\n" +
  "create = Button(\"Create relay ticket\", Action([@Run(newTicket), @Run(tickets), @ToAssistant(\"Created relay ticket\")]), \"primary\")\n" +
  "tickets = Query(\"listTickets\", {status: $status}, {rows: []})\n" +
  "newTicket = Mutation(\"createTicket\", {title: $title})\n" +
  "actions = Buttons([Button(\"Prioritize\", @Set($priority, \"high\"), \"primary\"), Button(\"Ask forecast\", @ToAssistant(\"Show the forecast\"))])\n" +
  "footer = Text(\"Priority: \" + $priority, \"body\")\n"
}

///|
pub fn follow_up_response() -> String {
  "root = Stack([header, forecast, actions], \"column\")\n" +
  "header = Card(\"Mock Relay Follow-up\", [Text(\"The second turn was requested by a @ToAssistant button.\", \"heading\")])\n" +
  "forecast = Table([Col(\"Quarter\", [\"Q1\", \"Q2\"]), Col(\"Forecast\", [\"120\", \"160\"])])\n" +
  "actions = Buttons([Button(\"Wrap up\", @ToAssistant(\"Wrap up\"))])\n"
}

///|
pub fn request_payload(path : String) -> String? {
  let marker = "payload="
  match path.find(marker) {
    Some(index) => {
      let raw = path[index + marker.length():]
      let encoded = match raw.find("&") {
        Some(end) => raw[:end]
        None => raw
      }
      Some(@percent.decode_lossy(encoded))
    }
    None => None
  }
}

///|
pub fn count_user_messages(payload : String?) -> Int32 {
  match payload {
    Some(text) => {
      let parsed = @json.parse(text) catch { _ => return 0 }
      match parsed {
        @json.Json::Object(object) =>
          match object.get("messages") {
            Some(@json.Json::Array(messages)) => {
              let mut count = 0
              for message in messages {
                match message {
                  @json.Json::Object(fields) =>
                    match fields.get("role") {
                      Some(@json.Json::String(role)) =>
                        if role == "user" {
                          count += 1
                        }
                      _ => ()
                    }
                  _ => ()
                }
              }
              count
            }
            _ => 0
          }
        _ => 0
      }
    }
    None => 0
  }
}

///|
pub fn split_text(text : String, chunk_chars : Int32) -> Array[String] {
  let size = if chunk_chars < 1 { 1 } else { chunk_chars }
  let chunks : Array[String] = []
  let builder = StringBuilder()
  let mut count = 0
  for ch in text {
    builder.write_char(ch)
    count += 1
    if count >= size {
      chunks.push(builder.to_string())
      builder.reset()
      count = 0
    }
  }
  if count > 0 {
    chunks.push(builder.to_string())
  }
  chunks
}

///|
pub fn sse_delta_json(text : String) -> String {
  "{\"choices\":[{\"delta\":{\"content\":" +
  @json.Json::string(text).stringify() +
  "}}]}"
}
