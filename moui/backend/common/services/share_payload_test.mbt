///|
test "share payload decoder accepts text-only and URL-bearing requests" {
  match
    @services.decode_share_request_payload(
      "{\"title\":\"MoUI\",\"text\":\"Hello\",\"url\":null}",
    ) {
    Ok(request) => {
      assert_eq(request.title, "MoUI")
      assert_eq(request.text, "Hello")
      assert_eq(request.url, None)
    }
    Err(message) => fail("expected valid text-only share payload: " + message)
  }
  match
    @services.decode_share_request_payload(
      "{\"title\":\"\",\"text\":\"Hello\",\"url\":null}",
    ) {
    Ok(request) => {
      assert_eq(request.title, "")
      assert_eq(request.text, "Hello")
    }
    Err(message) => fail("expected an empty title to be accepted: " + message)
  }
  match
    @services.decode_share_request_payload(
      "{\"title\":\"MoUI\",\"text\":\"\",\"url\":\"https://example.test/path\"}",
    ) {
    Ok(request) => {
      assert_eq(request.text, "")
      assert_eq(request.url, Some("https://example.test/path"))
    }
    Err(message) => fail("expected valid URL-bearing share payload: " + message)
  }
  match
    @services.decode_share_request_payload(
      "{\"title\":\"MoUI\",\"text\":\"Hello\"}",
    ) {
    Ok(request) => assert_eq(request.url, None)
    Err(message) => fail("expected absent url to decode as None: " + message)
  }
  match
    @services.decode_share_request_payload(
      "{\"title\":\"\",\"text\":\"\",\"url\":\"https://example.test/path\"}",
    ) {
    Ok(request) => {
      assert_eq(request.title, "")
      assert_eq(request.text, "")
      assert_eq(request.url, Some("https://example.test/path"))
    }
    Err(message) => fail("expected a URL-only share payload: " + message)
  }
}

///|
test "share payload decoder rejects empty and malformed requests" {
  let cases = [
    "{\"title\":\" \",\"text\":\"\\t\",\"url\":null}", "{\"title\":\"\",\"text\":\"\",\"url\":\" \"}",
    "{\"title\":\"\",\"text\":\"\"}", "{\"title\":\"MoUI\",\"text\":\"Hello\",\"url\":\"\"}",
    "{\"title\":\"MoUI\",\"text\":\"Hello\",\"url\":42}", "{\"title\":42,\"text\":\"Hello\"}",
    "{\"title\":\"MoUI\",\"text\":null}", "{\"title\":\"MoUI\"}", "{\"text\":\"Hello\"}",
    "[]", "{",
  ]
  for payload in cases {
    match @services.decode_share_request_payload(payload) {
      Ok(_) => fail("expected share payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
}
