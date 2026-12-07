///|
test "print payload decoder accepts text-only requests and normalizes mime" {
  match
    @services.decode_print_request_payload(
      "{\"title\":\"MoUI\",\"text\":\"Hello\",\"mime_type\":\"text/plain\"}",
    ) {
    Ok(request) => {
      assert_eq(request.title, "MoUI")
      assert_eq(request.text, "Hello")
      assert_eq(request.mime_type, "text/plain")
    }
    Err(message) => fail("expected a valid print payload: " + message)
  }
  match
    @services.decode_print_request_payload(
      "{\"title\":\"\",\"text\":\"Hello\\nWorld\",\"mime_type\":\"text/plain\"}",
    ) {
    Ok(request) => {
      assert_eq(request.title, "")
      assert_eq(request.text, "Hello\nWorld")
    }
    Err(message) => fail("expected an empty title to be accepted: " + message)
  }
  match
    @services.decode_print_request_payload(
      "{\"title\":\"MoUI\",\"text\":\"Hello\",\"mime_type\":\"\"}",
    ) {
    Ok(request) => assert_eq(request.mime_type, "text/plain")
    Err(message) =>
      fail("expected an empty mime_type to decode as text/plain: " + message)
  }
}

///|
test "print payload decoder rejects malformed and wrong-type payloads" {
  let cases = [
    "{", "[]", "null", "{\"title\":42,\"text\":\"Hello\",\"mime_type\":\"text/plain\"}",
    "{\"title\":\"MoUI\",\"text\":null,\"mime_type\":\"text/plain\"}", "{\"title\":\"MoUI\",\"text\":\"Hello\"}",
    "{\"text\":\"Hello\",\"mime_type\":\"text/plain\"}", "{\"title\":\"MoUI\",\"text\":\"Hello\",\"mime_type\":42}",
  ]
  for payload in cases {
    match @services.decode_print_request_payload(payload) {
      Ok(_) => fail("expected print payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
}

///|
test "print payload decoder rejects empty and unsupported text" {
  let empty_cases = [
    "{\"title\":\"MoUI\",\"text\":\"\",\"mime_type\":\"text/plain\"}", "{\"title\":\"MoUI\",\"text\":\" \\t\\n\",\"mime_type\":\"text/plain\"}",
  ]
  for payload in empty_cases {
    match @services.decode_print_request_payload(payload) {
      Ok(_) => fail("expected empty print text to fail: " + payload)
      Err(message) => assert_true(message.contains("non-whitespace"))
    }
  }
  match
    @services.decode_print_request_payload(
      "{\"title\":\"MoUI\",\"text\":\"Hello\",\"mime_type\":\"text/html\"}",
    ) {
    Ok(_) => fail("expected unsupported MIME type to fail")
    Err(message) =>
      assert_true(message.contains("unsupported mime_type: text/html"))
  }
}
