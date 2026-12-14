///|
test "relay picks the follow-up response after a prior user turn" {
  let first = "{\"messages\":[{\"role\":\"system\",\"content\":\"s\"},{\"role\":\"user\",\"content\":\"hello\"}]}"
  let second = "{\"messages\":[{\"role\":\"system\",\"content\":\"s\"},{\"role\":\"user\",\"content\":\"hello\"},{\"role\":\"assistant\",\"content\":\"a\"},{\"role\":\"user\",\"content\":\"again\"}]}"
  inspect(count_user_messages(Some(first)), content="1")
  inspect(count_user_messages(Some(second)), content="2")
  inspect(count_user_messages(Some("not json")), content="0")
  inspect(count_user_messages(None), content="0")
}

///|
test "relay extracts and decodes the payload query parameter" {
  let payload = "{\"messages\":[{\"role\":\"user\",\"content\":\"a b\"}]}"
  let encoded = @percent.encode(payload)
  let path = "/stream?payload=" + encoded + "&trace=1"
  inspect(request_payload(path).unwrap(), content=payload)
  inspect(request_payload("/health") is None, content="true")
}

///|
test "relay chunking is deterministic and SSE JSON escapes newlines" {
  let chunks = split_text("abc\ndef", 3)
  inspect(chunks.length(), content="3")
  inspect(chunks[0], content="abc")
  inspect(chunks[1], content="\nde")
  inspect(chunks[2], content="f")
  let again = split_text("abc\ndef", 3)
  inspect(again.length(), content="3")
  inspect(
    sse_delta_json("a\nb"),
    content="{\"choices\":[{\"delta\":{\"content\":\"a\\nb\"}}]}",
  )
}

///|
test "relay responses carry the content/end envelope and a follow-up action" {
  let first = first_response()
  inspect(first.contains("@ToAssistant(\"Show the forecast\")"), content="true")
  inspect(first.contains("Mock Relay Dashboard"), content="true")
  inspect(first.contains("Query(\"listTickets\""), content="true")
  inspect(first.contains("Mutation(\"createTicket\""), content="true")
  inspect(follow_up_response().contains("Mock Relay Follow-up"), content="true")
}
