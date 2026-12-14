///|
fn relay_usage() -> String {
  (
    #|Usage: moon run examples/openui_demo/mock_relay --target native -- [options]
    #|
    #|Options:
    #|  --port <n>           listen port (default: OPENUI_DEMO_RELAY_PORT or 8787)
    #|  --chunk-ms <n>       pause between SSE data chunks (default: 40)
    #|  --chunk-chars <n>    characters per SSE data chunk (default: 24)
    #|  --fail-after <n>     return HTTP 503 for the first n /stream requests
    #|  --help               show this help
    #|
    #|GET /stream?payload=<url-encoded JSON> serves text/event-stream.
    #|GET /health returns ok.
  )
}

///|
fn relay_parse_int(name : String, value : StringView) -> Int32 raise {
  let parsed = @string.parse_int(value) catch {
    _ => fail("mock relay: \{name} expects an integer, got \{value}")
  }
  parsed
}

///|
fn relay_parse_config(args : Array[String]) -> @relay.RelayConfig raise {
  let mut port : UInt16 = 8787
  match @env.get_env_var("OPENUI_DEMO_RELAY_PORT") {
    Some(value) =>
      if value.trim() != "" {
        let parsed = relay_parse_int("OPENUI_DEMO_RELAY_PORT", value.trim())
        if parsed < 1 || parsed > 65535 {
          fail("mock relay: port must be between 1 and 65535")
        }
        port = parsed.to_uint16()
      }
    None => ()
  }
  let mut chunk_ms = 40
  let mut chunk_chars = 24
  let mut fail_first_requests = 0
  let mut index = 0
  while index < args.length() {
    match args[index] {
      "--port" => {
        index += 1
        if index >= args.length() {
          fail("mock relay: --port requires a value")
        }
        let parsed = relay_parse_int("--port", args[index])
        if parsed < 1 || parsed > 65535 {
          fail("mock relay: port must be between 1 and 65535")
        }
        port = parsed.to_uint16()
      }
      "--chunk-ms" => {
        index += 1
        if index >= args.length() {
          fail("mock relay: --chunk-ms requires a value")
        }
        chunk_ms = relay_parse_int("--chunk-ms", args[index])
      }
      "--chunk-chars" => {
        index += 1
        if index >= args.length() {
          fail("mock relay: --chunk-chars requires a value")
        }
        chunk_chars = relay_parse_int("--chunk-chars", args[index])
      }
      "--fail-after" => {
        index += 1
        if index >= args.length() {
          fail("mock relay: --fail-after requires a value")
        }
        fail_first_requests = relay_parse_int("--fail-after", args[index])
      }
      "--help" | "-h" => fail("mock relay: --help is handled before parsing")
      unknown =>
        fail("mock relay: unknown argument \{unknown}\n\{relay_usage()}")
    }
    index += 1
  }
  @relay.RelayConfig::new(port~, chunk_ms~, chunk_chars~, fail_first_requests~)
}

///|
async fn main {
  let all_args = @env.args()
  let args = if all_args.length() > 0 { all_args[1:].to_owned() } else { [] }
  for arg in args {
    if arg == "--help" || arg == "-h" {
      println(relay_usage())
      return
    }
  }
  let config = relay_parse_config(args)
  let relay = @relay.MockRelay::start(config)
  println("mock relay listening on \{relay.stream_url()}")
  println(
    "mock relay knobs: port=\{relay.port()} chunk_ms=\{config.chunk_ms} chunk_chars=\{config.chunk_chars} fail_after=\{config.fail_first_requests}",
  )
  relay.serve_forever()
}
