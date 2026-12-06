///|
let desktop_route_max_bytes : Int32 = 8192

///|
let desktop_route_native_initial : Int32 = 0

///|
/// Source labels published through the existing app-facing `RouteSource`.
pub let desktop_route_initial_source : String = "desktop-initial"

///|
pub let desktop_route_open_url_source : String = "desktop-open-url"

///|
pub let desktop_route_open_file_source : String = "desktop-open-file"

///|
#derive(Eq, Debug)
pub struct DesktopRouteIntakeReport {
  mut accepted : Int32
  mut ignored : Int32
  mut rejected : Int32
  mut diagnostic : String
}

///|
priv enum DesktopRouteIntakeKind {
  Initial
  OpenUrl
  OpenFile
}

///|
priv struct PendingDesktopRoute {
  kind : DesktopRouteIntakeKind
  value : String
}

///|
priv struct DesktopRouteIntakeState {
  mut routes : @app_services.RouteSource?
  mut pending : Array[PendingDesktopRoute]
  mut ready : Bool
  mut disposed : Bool
  mut draining : Bool
  max_bytes : Int32
}

///|
/// FIFO route intake shared by desktop hosts. The state lives behind a `Ref`
/// so every value copy observes the same readiness, queue, and disposal.
pub struct DesktopRouteIntake {
  priv state : Ref[DesktopRouteIntakeState]
}

///|
pub fn DesktopRouteIntake::new(
  routes~ : @app_services.RouteSource? = None,
  max_bytes~ : Int32 = desktop_route_max_bytes,
) -> DesktopRouteIntake {
  {
    state: Ref({
      routes,
      pending: [],
      ready: false,
      disposed: false,
      draining: false,
      max_bytes: if max_bytes > 0 {
        max_bytes
      } else {
        desktop_route_max_bytes
      },
    }),
  }
}

///|
pub fn DesktopRouteIntake::pending_count(self : DesktopRouteIntake) -> Int32 {
  self.state.val.pending.length()
}

///|
pub fn DesktopRouteIntake::is_ready(self : DesktopRouteIntake) -> Bool {
  self.state.val.ready
}

///|
pub fn DesktopRouteIntake::is_disposed(self : DesktopRouteIntake) -> Bool {
  self.state.val.disposed
}

///|
fn DesktopRouteIntake::empty_report(
  self : DesktopRouteIntake,
) -> DesktopRouteIntakeReport {
  let _ = self
  { accepted: 0, ignored: 0, rejected: 0, diagnostic: "", }
}

///|
fn DesktopRouteIntake::reject(
  self : DesktopRouteIntake,
  diagnostic : String,
) -> DesktopRouteIntakeReport {
  let _ = self
  { accepted: 0, ignored: 0, rejected: 1, diagnostic, }
}

///|
fn DesktopRouteIntake::accept(
  self : DesktopRouteIntake,
  kind : DesktopRouteIntakeKind,
  value : String,
) -> DesktopRouteIntakeReport {
  let state = self.state.val
  if state.disposed {
    return self.reject("route intake is disposed")
  }
  match state.routes {
    None => return self.reject("route source is not configured")
    Some(_) => ()
  }
  if value.length() == 0 {
    return self.reject("empty route target")
  }
  let payload = @utf8.encode(value[:], bom=false)
  if payload.length() > state.max_bytes {
    return self.reject("route target exceeds the size limit")
  }
  state.pending.push({ kind, value, })
  if state.ready {
    ignore(self.drain())
  }
  { accepted: 1, ignored: 0, rejected: 0, diagnostic: "", }
}

///|
pub fn DesktopRouteIntake::submit_url(
  self : DesktopRouteIntake,
  value : String,
) -> DesktopRouteIntakeReport {
  self.accept(OpenUrl, value)
}

///|
pub fn DesktopRouteIntake::submit_file(
  self : DesktopRouteIntake,
  value : String,
) -> DesktopRouteIntakeReport {
  self.accept(OpenFile, value)
}

///|
/// Accept initial argv in order. Empty and leading-dash framework arguments
/// are ignored; every other argument is queued with source `desktop-initial`.
/// URL-looking arguments use `RouteEvent::from_route`; all other arguments use
/// `RouteEvent::from_path` so their exact text is retained.
pub fn DesktopRouteIntake::submit_initial_args(
  self : DesktopRouteIntake,
  args : Array[String],
) -> DesktopRouteIntakeReport {
  let report = self.empty_report()
  for arg in args {
    if arg.length() == 0 || arg.has_prefix("-") {
      report.ignored = report.ignored + 1
    } else {
      let next = self.accept(Initial, arg)
      report.accepted = report.accepted + next.accepted
      report.ignored = report.ignored + next.ignored
      report.rejected = report.rejected + next.rejected
      if next.diagnostic != "" && report.diagnostic == "" {
        report.diagnostic = next.diagnostic
      }
    }
  }
  report
}

///|
/// Drop the executable prefix from the runtime command line before initial
/// argument intake. `@env.args()` includes argv[0]; apps pass the result of
/// this helper to both `submit_initial_args` and secondary forwarding.
pub fn desktop_process_launch_args(args : Array[String]) -> Array[String] {
  let launch_args : Array[String] = []
  for index in 1..<args.length() {
    launch_args.push(args[index])
  }
  launch_args
}

///|
/// Decode the bounded batch wire format used by native secondary processes.
/// Every entry is `u8 kind + u32 big-endian length + UTF-8 bytes`.
pub fn DesktopRouteIntake::submit_wire_payload(
  self : DesktopRouteIntake,
  payload : Bytes,
) -> DesktopRouteIntakeReport {
  let state = self.state.val
  if state.disposed {
    return self.reject("route intake is disposed")
  }
  if payload.length() == 0 {
    return self.reject("empty route payload")
  }
  if payload.length() > state.max_bytes {
    return self.reject("route payload exceeds the size limit")
  }
  match state.routes {
    None => return self.reject("route source is not configured")
    Some(_) => ()
  }
  let pending : Array[PendingDesktopRoute] = []
  let mut offset = 0
  while offset < payload.length() {
    if offset + 5 > payload.length() {
      return self.reject("truncated route payload")
    }
    let kind = payload[offset].to_int()
    offset = offset + 1
    let length = (payload[offset].to_int() << 24) |
      (payload[offset + 1].to_int() << 16) |
      (payload[offset + 2].to_int() << 8) |
      payload[offset + 3].to_int()
    offset = offset + 4
    if length <= 0 ||
      length > state.max_bytes ||
      offset + length > payload.length() {
      return self.reject("invalid route payload length")
    }
    let bytes : Array[Byte] = []
    for index in 0..<length {
      bytes.push(payload[offset + index])
    }
    let value = @utf8.decode(Bytes::from_array(bytes)[:], ignore_bom=false) catch {
      _ => return self.reject("route payload is not valid UTF-8")
    }
    if value.length() == 0 {
      return self.reject("empty route target")
    }
    offset = offset + length
    let target_kind = match kind {
      0 => Initial
      1 => OpenUrl
      2 => OpenFile
      _ => return self.reject("unknown route target kind")
    }
    pending.push({ kind: target_kind, value, })
  }
  // Validate the complete batch before mutating the live queue so a malformed
  // trailing entry cannot publish earlier entries.
  for target in pending {
    state.pending.push(target)
  }
  if state.ready {
    ignore(self.drain())
  }
  { accepted: pending.length(), ignored: 0, rejected: 0, diagnostic: "", }
}

///|
/// Native callbacks use one channel for typed targets, batched argv forwarding,
/// and plain reopen. Reopen only activates the primary; it never invents a
/// route event.
pub fn DesktopRouteIntake::accept_native_event(
  self : DesktopRouteIntake,
  kind : Int32,
  payload : Bytes,
) -> DesktopRouteIntakeReport {
  if self.state.val.disposed {
    return self.reject("route intake is disposed")
  }
  match kind {
    0 => self.submit_wire_payload(payload)
    1 =>
      self.accept(
        OpenUrl,
        @utf8.decode(payload[:], ignore_bom=false) catch {
          _ => return self.reject("route payload is not valid UTF-8")
        },
      )
    2 =>
      self.accept(
        OpenFile,
        @utf8.decode(payload[:], ignore_bom=false) catch {
          _ => return self.reject("route payload is not valid UTF-8")
        },
      )
    3 =>
      if payload.length() == 0 {
        { accepted: 0, ignored: 1, rejected: 0, diagnostic: "", }
      } else {
        self.reject("reopen payload must be empty")
      }
    _ => self.reject("unknown native route target kind")
  }
}

///|
pub fn DesktopRouteIntake::mark_ready(self : DesktopRouteIntake) -> Int32 {
  let state = self.state.val
  if state.disposed || state.ready {
    return 0
  }
  state.ready = true
  self.drain()
}

///|
pub fn DesktopRouteIntake::drain(self : DesktopRouteIntake) -> Int32 {
  let state = self.state.val
  if state.disposed || !state.ready || state.draining {
    return 0
  }
  state.draining = true
  let mut published = 0
  while !state.pending.is_empty() {
    let pending = state.pending.copy()
    state.pending = []
    match state.routes {
      None => {
        state.draining = false
        return published
      }
      Some(routes) =>
        for target in pending {
          let event = match target.kind {
            Initial =>
              if desktop_route_looks_like_url(target.value) {
                @app_services.RouteEvent::from_route(
                  route=target.value,
                  source=desktop_route_initial_source,
                )
              } else {
                @app_services.RouteEvent::from_path(
                  target.value,
                  source=desktop_route_initial_source,
                )
              }
            OpenUrl =>
              @app_services.RouteEvent::from_route(
                route=target.value,
                source=desktop_route_open_url_source,
              )
            OpenFile =>
              @app_services.RouteEvent::from_path(
                target.value,
                source=desktop_route_open_file_source,
              )
          }
          ignore(routes.publish(event))
          published = published + 1
        }
    }
  }
  state.draining = false
  published
}

///|
/// Idempotent teardown. Pending targets are discarded and late native
/// callbacks become no-ops instead of republishing into a destroyed runtime.
pub fn DesktopRouteIntake::dispose(self : DesktopRouteIntake) -> Unit {
  let state = self.state.val
  if state.disposed {
    return ()
  }
  state.disposed = true
  state.draining = false
  state.pending = []
  state.routes = None
}

///|
/// Encode filtered initial argv for a secondary process to forward. Empty and
/// leading-dash arguments are omitted. Overlong targets fail closed by being
/// omitted rather than truncating.
pub fn encode_desktop_initial_targets(args : Array[String]) -> Bytes {
  let output : Array[Byte] = []
  for arg in args {
    if arg.length() == 0 || arg.has_prefix("-") {
      continue
    }
    let encoded = @utf8.encode(arg[:], bom=false)
    if encoded.length() == 0 ||
      encoded.length() > desktop_route_max_bytes ||
      output.length() + 5 + encoded.length() > desktop_route_max_bytes {
      continue
    }
    output.push(desktop_route_native_initial.to_byte())
    output.push(((encoded.length() >> 24) & 0xFF).to_byte())
    output.push(((encoded.length() >> 16) & 0xFF).to_byte())
    output.push(((encoded.length() >> 8) & 0xFF).to_byte())
    output.push((encoded.length() & 0xFF).to_byte())
    for index in 0..<encoded.length() {
      output.push(encoded[index])
    }
  }
  Bytes::from_array(output)
}

///|
fn desktop_route_looks_like_url(value : String) -> Bool {
  let mut scheme_length = 0
  let mut found_colon = false
  for ch in value {
    if found_colon {
      return ch == '/'
    }
    if scheme_length == 0 {
      if !desktop_route_ascii_alpha(ch) {
        return false
      }
    } else if ch == ':' {
      found_colon = true
    } else if !desktop_route_ascii_alpha(ch) &&
      !desktop_route_ascii_digit(ch) &&
      ch != '+' &&
      ch != '-' &&
      ch != '.' {
      return false
    }
    scheme_length = scheme_length + 1
  }
  false
}

///|
fn desktop_route_ascii_alpha(ch : Char) -> Bool {
  (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')
}

///|
fn desktop_route_ascii_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
}
