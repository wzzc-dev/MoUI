///|
test "SSE parser dispatches data fields and joins multi-line data" {
  let parser = SseParser::new()
  parser.feed("data: one\n\nevent: message\ndata: a\ndata: b\n\n")
  let events = parser.drain()
  inspect(events.length(), content="2")
  inspect(events[0].data, content="one")
  inspect(events[0].event is None, content="true")
  inspect(events[1].event.unwrap(), content="message")
  inspect(events[1].data, content="a\nb")
}

///|
test "SSE parser keeps mid-line chunk boundaries" {
  let parser = SseParser::new()
  for part in [b"da", b"ta: hel", b"lo\n\ndata: [DO", b"NE]\n\n"] {
    parser.feed_bytes(part)
  }
  let events = parser.drain()
  inspect(events.length(), content="2")
  inspect(events[0].data, content="hello")
  inspect(events[1].data, content="[DONE]")
}

///|
test "SSE parser ignores comments and records retry fields" {
  let parser = SseParser::new()
  parser.feed(": heartbeat\n\ndata: ready\nretry: 1500\n\n")
  let events = parser.drain()
  inspect(events.length(), content="1")
  inspect(events[0].data, content="ready")
  inspect(parser.retry_ms().unwrap(), content="1500")
}

///|
test "SSE parser handles CRLF, ids, empty data and final flush" {
  let parser = SseParser::new()
  parser.feed("id: 7\r\ndata: x\r\n\r\ndata: tail")
  let events = parser.finish()
  inspect(events.length(), content="2")
  inspect(events[0].id.unwrap(), content="7")
  inspect(events[0].data, content="x")
  inspect(events[1].data, content="tail")
  let parser2 = SseParser::new()
  parser2.feed("data: tail")
  let flushed = parser2.finish()
  inspect(flushed.length(), content="1")
  inspect(flushed[0].data, content="tail")
  let parser3 = SseParser::new()
  parser3.feed("data:\n\n")
  inspect(parser3.drain()[0].data, content="")
}
