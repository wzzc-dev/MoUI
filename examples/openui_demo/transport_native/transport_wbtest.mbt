///|
/// White-box tests exercise the transport's synchronous helpers without any
/// network or async runtime.
test "header env parsing trims names and values and skips malformed entries" {
  let headers = parse_header_env(
    " Authorization: Bearer demo ; X-Trace: abc:def ; broken",
  )
  inspect(headers.length(), content="2")
  inspect(headers[0].0, content="Authorization")
  inspect(headers[0].1, content="Bearer demo")
  inspect(headers[1].0, content="X-Trace")
  inspect(headers[1].1, content="abc:def")
}

///|
test "SSE data decoding prefers OpenAI delta content" {
  match
    sse_data_payload(
      "{\"choices\":[{\"delta\":{\"content\":\"root = Text(\\\"hi\\\")\"}}]}",
    ) {
    SseData::Chunk(text) => inspect(text, content="root = Text(\"hi\")")
    _ => fail("expected an OpenAI delta chunk")
  }
}

///|
test "SSE data decoding forwards plain text and ignores role-only deltas" {
  match sse_data_payload("plain model chunk") {
    SseData::Chunk(text) => inspect(text, content="plain model chunk")
    _ => fail("expected a plain text chunk")
  }
  match
    sse_data_payload("{\"choices\":[{\"delta\":{\"role\":\"assistant\"}}]}") {
    SseData::Ignore => ()
    _ => fail("expected role-only delta to be ignored")
  }
}

///|
test "SSE data decoding handles done, errors and malformed JSON" {
  match sse_data_payload("[DONE]") {
    SseData::Done => ()
    _ => fail("expected [DONE]")
  }
  match sse_data_payload("{\"error\":\"quota exhausted\"}") {
    SseData::Error(message) => inspect(message, content="quota exhausted")
    _ => fail("expected a protocol error")
  }
  match sse_data_payload("{\"choices\":") {
    SseData::Error(message) =>
      inspect(message, content="malformed JSON in SSE data")
    _ => fail("expected malformed JSON to fail")
  }
}

///|
test "HTTP status classification separates retryable transport failures" {
  inspect(sse_status_failure(200) is None, content="true")
  match sse_status_failure(429).unwrap().kind {
    @openui.OpenUiFailureKind::Transport => ()
    _ => fail("expected 429 to classify as transport")
  }
  match sse_status_failure(500).unwrap().kind {
    @openui.OpenUiFailureKind::Transport => ()
    _ => fail("expected 500 to classify as transport")
  }
  match sse_status_failure(400).unwrap().kind {
    @openui.OpenUiFailureKind::Protocol => ()
    _ => fail("expected 400 to classify as protocol")
  }
  inspect(sse_status_failure(400).unwrap().retryable(), content="true")
}

///|
test "transport drops superseded and cancelled events" {
  let transport = NativeSseTransport::new()
  transport.start(@app.LiveRequest::new(url="http://localhost/stream"))
  let generation = transport.generation
  transport.emit(generation, @app.LiveEvent::Chunk("stale"))
  transport.cancel()
  inspect(transport.poll_events().length(), content="0")
  inspect(transport.cancelled.val, content="true")
}
