///|
/// Opaque JS string carried across the wasm-gc boundary. wasm-gc strings are
/// not raw JS strings, so the bridge uses the same create/read handle ABI as
/// `window/web`.
#external
priv type StreamString

///|
extern "wasm" fn stream_begin_create_string() -> StreamString = "openui_stream" "begin_create_string"

///|
extern "wasm" fn stream_string_append_char(
  handle : StreamString,
  ch : Char,
) -> Unit = "openui_stream" "string_append_char"

///|
extern "wasm" fn stream_finish_create_string(
  handle : StreamString,
) -> StreamString = "openui_stream" "finish_create_string"

///|
extern "wasm" fn stream_begin_read_string(value : StreamString) -> StreamString = "openui_stream" "begin_read_string"

///|
extern "wasm" fn stream_string_read_char(handle : StreamString) -> Int32 = "openui_stream" "string_read_char"

///|
extern "wasm" fn stream_finish_read_string(handle : StreamString) -> Unit = "openui_stream" "finish_read_string"

///|
extern "wasm" fn stream_query() -> StreamString = "openui_stream" "query"

///|
extern "wasm" fn stream_start(
  url : StreamString,
  headers_json : StreamString,
  payload_json : StreamString,
) -> Unit = "openui_stream" "start"

///|
extern "wasm" fn stream_poll() -> StreamString = "openui_stream" "poll"

///|
extern "wasm" fn stream_cancel() -> Unit = "openui_stream" "cancel"

///|
extern "wasm" fn stream_publish_source(text : StreamString) -> Unit = "openui_stream" "publish_source"

///|
extern "wasm" fn stream_publish_source_chunks(json : StreamString) -> Unit = "openui_stream" "publish_source_chunks"

///|
fn stream_to_extern(text : String) -> StreamString {
  let handle = stream_begin_create_string()
  for i in 0..<text.length() {
    stream_string_append_char(handle, text.code_unit_at(i).unsafe_to_char())
  }
  stream_finish_create_string(handle)
}

///|
fn stream_from_extern(value : StreamString) -> String {
  let buffer = StringBuilder()
  let handle = stream_begin_read_string(value)
  while true {
    let ch = stream_string_read_char(handle)
    if ch == -1 {
      break
    }
    buffer.write_char(ch.unsafe_to_char())
  }
  stream_finish_read_string(handle)
  buffer.to_string()
}

///|
fn web_query() -> String {
  stream_from_extern(stream_query())
}

///|
fn headers_json(headers : Array[(String, String)]) -> String {
  let fields : Map[String, @json.Json] = Map([])
  for (name, value) in headers {
    fields.set(name, @json.Json::string(value))
  }
  @json.Json::object(fields).stringify()
}

///|
fn web_transport(
  config : @openui_demo_app.LiveConfig,
) -> @openui_demo_app.LiveTransport {
  @openui_demo_app.LiveTransport::new(
    url=config.stream_url,
    headers=config.headers,
    model=config.model,
    start=request => {
      stream_start(
        stream_to_extern(request.url),
        stream_to_extern(headers_json(request.headers)),
        stream_to_extern(request.payload),
      )
    },
    poll=() => {
      @openui_demo_app.decode_live_events(stream_from_extern(stream_poll()))
    },
    cancel=() => stream_cancel(),
  )
}
