///|
struct LiveSmokeArgs {
  url : String
  prompt : String
  model : String?
  timeout_ms : Int32
}

///|
fn live_smoke_usage() -> String {
  (
    #|Usage: moon run examples/openui_demo/live_smoke --target native -- [options]
    #|
    #|Streams one live OpenUI turn over SSE and exits non-zero on failure.
    #|
    #|Options:
    #|  --url <url>          SSE endpoint (default: OPENUI_DEMO_STREAM_URL or 127.0.0.1:8787/stream)
    #|  --prompt <text>      user prompt for the turn
    #|  --model <name>       model name sent in the request payload
    #|  --timeout-ms <n>     total turn timeout (default: 10000)
    #|  --help               show this help
  )
}

///|
fn live_smoke_parse_int(name : String, value : StringView) -> Int32 raise {
  let parsed = @string.parse_int(value) catch {
    _ => fail("live smoke: \{name} expects an integer, got \{value}")
  }
  if parsed < 0 {
    fail("live smoke: \{name} must be non-negative")
  }
  parsed.to_int()
}

///|
fn live_smoke_parse(args : Array[String]) -> LiveSmokeArgs raise {
  let mut url = match @env.get_env_var("OPENUI_DEMO_STREAM_URL") {
    Some(value) =>
      if value.trim() == "" {
        "http://127.0.0.1:8787/stream"
      } else {
        value
      }
    None => "http://127.0.0.1:8787/stream"
  }
  let mut prompt = "Build a revenue dashboard using openui-lang."
  let mut model : String? = Some("openui-demo")
  let mut timeout_ms = 10000
  let mut index = 0
  while index < args.length() {
    match args[index] {
      "--url" => {
        index += 1
        if index >= args.length() {
          fail("live smoke: --url requires a value")
        }
        url = args[index]
      }
      "--prompt" => {
        index += 1
        if index >= args.length() {
          fail("live smoke: --prompt requires a value")
        }
        prompt = args[index]
      }
      "--model" => {
        index += 1
        if index >= args.length() {
          fail("live smoke: --model requires a value")
        }
        model = Some(args[index])
      }
      "--timeout-ms" => {
        index += 1
        if index >= args.length() {
          fail("live smoke: --timeout-ms requires a value")
        }
        timeout_ms = live_smoke_parse_int("--timeout-ms", args[index])
      }
      "--help" | "-h" => fail("live smoke: --help is handled before parsing")
      unknown =>
        fail("live smoke: unknown argument \{unknown}\n\{live_smoke_usage()}")
    }
    index += 1
  }
  { url, prompt, model, timeout_ms, }
}

///|
async fn main {
  let all_args = @env.args()
  let args = if all_args.length() > 0 { all_args[1:].to_owned() } else { [] }
  for arg in args {
    if arg == "--help" || arg == "-h" {
      println(live_smoke_usage())
      return
    }
  }
  let options = live_smoke_parse(args)
  println("live smoke: connecting to \{options.url}")
  @async.with_task_group() <| group => {
    let transport = @transport_native.NativeSseTransport::new()
    defer transport.cancel()
    group.spawn_bg(no_wait=true) <| () => {
      @transport_native.worker_loop(transport)
    }
    let session = @openui.OpenUiSession::new(model=options.model)
    ignore(session.begin_turn(options.prompt))
    let payload = session.request_json()
    let separator = if options.url.contains("?") { "&" } else { "?" }
    let request_url = options.url +
      separator +
      "payload=" +
      @percent.encode(payload)
    transport.start(@app.LiveRequest::new(url=request_url, payload~))
    let deadline = @async.now() + options.timeout_ms.to_int64()
    let mut chunks = 0
    let mut retries = 0
    let mut connected = false
    let mut complete = false
    let mut failure : String? = None
    let mut turn : @openui.OpenUiSessionTurn? = None
    while !complete && failure is None {
      for event in transport.poll_events() {
        match event {
          @app.LiveEvent::Connecting => ()
          @app.LiveEvent::Connected => connected = true
          @app.LiveEvent::Chunk(chunk) => {
            session.feed_raw(chunk)
            chunks += 1
          }
          @app.LiveEvent::Retrying(attempt, delay_ms) => {
            session.reset_current_turn()
            retries += 1
            println("live smoke: retry #\{attempt} in \{delay_ms.to_int()} ms")
          }
          @app.LiveEvent::Complete => {
            turn = session.finish_turn()
            complete = true
          }
          @app.LiveEvent::Failed(kind, message) => {
            session.mark_failed(kind, message)
            failure = Some(message)
            turn = session.finish_turn()
          }
        }
      }
      if complete || failure is Some(_) {
        break
      }
      if @async.now() >= deadline {
        fail(
          "live smoke: timed out after \{options.timeout_ms} ms with \{chunks} chunks",
        )
      }
      @async.sleep(10)
    }
    match failure {
      Some(message) => fail("live smoke: stream failed: \{message}")
      None => ()
    }
    let finished = match turn {
      Some(value) => value
      None => fail("live smoke: stream ended without a finished turn")
    }
    if !finished.ended {
      fail("live smoke: turn ended without the OpenUI end marker")
    }
    let root = match finished.program.entry() {
      Some(name) => name
      None => fail("live smoke: extracted program has no root entry")
    }
    let statement_count = finished.program.statements().length()
    if statement_count == 0 {
      fail("live smoke: extracted program has no statements")
    }
    println(
      "live smoke: connected=\{connected} chunks=\{chunks} retries=\{retries}",
    )
    println(
      "live smoke: turn ended=\{finished.ended} root=\{root} statements=\{statement_count} chars=\{finished.assistant_content.length()}",
    )
    println("live smoke: OK")
  }
}
