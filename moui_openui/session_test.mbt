///|
fn session_test_library() -> OpenUiLibrary {
  OpenUiLibrary::new(root=Some("Stack"), components=[
    OpenUiComponentSpec::new("Stack", [
      OpenUiPropSpec::new("children", "component[]", required=true),
    ]),
    OpenUiComponentSpec::new("Text", [
      OpenUiPropSpec::new("text", "string", required=true),
    ]),
  ])
}

///|
fn session_test_text(program : OpenUiProgram, name : String) -> String {
  match program.evaluate().value(name) {
    OpenUiValue::Component(component) =>
      component.prop_or_null("text").to_text()
    _ => "<not-a-component>"
  }
}

///|
test "session extracts split markers and keeps prior turns" {
  let session = OpenUiSession::new(library=Some(session_test_library()))
  ignore(session.begin_turn("Build a dashboard"))
  session.feed_raw("]]>openui:con")
  session.feed_raw("tent\nroot = Stack([t])\nt = Te")
  session.feed_raw("xt(\"Hel")
  inspect(session.content(), content="root = Stack([t])\nt = Text(\"Hel")
  inspect(session.program().incomplete(), content="true")
  session.feed_raw("lo\")\n")
  inspect(session_test_text(session.program(), "t"), content="Hello")
  session.feed_raw("]]>openui:context\n{\"turn\":1}\n]]>openui:end")
  let turn = session.finish_turn().unwrap()
  inspect(turn.ended, content="true")
  inspect(turn.context_raw.unwrap(), content="{\"turn\":1}")
  inspect(turn.context.unwrap().stringify(), content="{\"turn\":1}")
  inspect(
    turn.assistant_content,
    content="root = Stack([t])\nt = Text(\"Hello\")",
  )
  inspect(session.turn_history().length(), content="1")
  ignore(session.begin_turn("Add a second line"))
  let payload = session.request_payload()
  inspect(payload.messages.length(), content="4")
  inspect(payload.messages[0].role, content="system")
  inspect(payload.messages[1].role, content="user")
  inspect(payload.messages[1].content, content="Build a dashboard")
  inspect(payload.messages[2].role, content="assistant")
  inspect(
    payload.messages[2].content,
    content="]]>openui:content\nroot = Stack([t])\nt = Text(\"Hello\")\n]]>openui:context\n{\"turn\":1}\n]]>openui:end",
  )
  inspect(payload.messages[3].role, content="user")
  inspect(payload.messages[3].content, content="Add a second line")
}

///|
test "session retry content restarts the stream when the winning block changes" {
  let session = OpenUiSession::new(library=Some(session_test_library()))
  ignore(session.begin_turn("Build"))
  session.feed_raw(
    "]]>openui:content\nroot = Stack([t])\nt = Text(\"first\")\n",
  )
  inspect(session_test_text(session.program(), "t"), content="first")
  session.feed_raw(
    "]]>openui:content?try=2\nroot = Stack([t])\nt = Text(\"second\")\n",
  )
  inspect(session_test_text(session.program(), "t"), content="second")
  let turn = session.finish_turn().unwrap()
  inspect(
    turn.assistant_content,
    content="root = Stack([t])\nt = Text(\"second\")\n",
  )
}

///|
test "session reset clears a partial attempt but keeps the turn open" {
  let session = OpenUiSession::new(library=Some(session_test_library()))
  ignore(session.begin_turn("Build"))
  session.feed_raw(
    "]]>openui:content\nroot = Stack([t])\nt = Text(\"partial\")\n",
  )
  inspect(session_test_text(session.program(), "t"), content="partial")
  session.reset_current_turn()
  inspect(session.active(), content="true")
  inspect(session.current_user(), content="Build")
  inspect(session.raw(), content="")
  inspect(session.content(), content="")
  inspect(session.program().statements().length(), content="0")
  session.feed_raw(
    "]]>openui:content\nroot = Stack([t])\nt = Text(\"retried\")\n]]>openui:end",
  )
  inspect(session_test_text(session.program(), "t"), content="retried")
  let turn = session.finish_turn().unwrap()
  inspect(
    turn.assistant_content,
    content="root = Stack([t])\nt = Text(\"retried\")",
  )
}

///|
test "session retry rolls back a failed partial turn from history" {
  let session = OpenUiSession::new(library=Some(session_test_library()))
  ignore(session.begin_turn("Build"))
  session.feed_raw(
    "]]>openui:content\nroot = Stack([t])\nt = Text(\"partial\")\n",
  )
  session.mark_failed(OpenUiFailureKind::Transport, "connection reset")
  let _ = session.finish_turn()
  inspect(session.turn_history().length(), content="1")
  let user = session.retry_last_turn().unwrap()
  inspect(user, content="Build")
  inspect(session.turn_history().length(), content="0")
  inspect(session.active(), content="true")
  inspect(session.raw(), content="")
  inspect(session.failure() is None, content="true")
  let payload = session.request_payload()
  inspect(payload.messages.length(), content="2")
  inspect(payload.messages[1].role, content="user")
  inspect(payload.messages[1].content, content="Build")
  session.feed_raw(
    "]]>openui:content\nroot = Stack([t])\nt = Text(\"fresh\")\n]]>openui:end",
  )
  let turn = session.finish_turn().unwrap()
  inspect(turn.ended, content="true")
  inspect(session.turn_history().length(), content="1")
}

///|
test "session abort is sticky and classified terminal" {
  let session = OpenUiSession::new(library=Some(session_test_library()))
  ignore(session.begin_turn("Build"))
  session.feed_raw("root = Stack([t])\n")
  session.abort("user cancelled")
  session.feed_raw("t = Text(\"late\")\n")
  inspect(session.aborted(), content="true")
  inspect(session.abort_reason().unwrap(), content="user cancelled")
  inspect(session.program().statements().length(), content="1")
  inspect(session.retryable(), content="false")
  inspect(
    session.failure().unwrap().kind is OpenUiFailureKind::Abort,
    content="true",
  )
}

///|
test "retry policy is deterministic and bounded" {
  let policy = OpenUiRetryPolicy::new(
    max_attempts=4,
    initial_delay_ms=100.0,
    max_delay_ms=350.0,
    multiplier=2.0,
  )
  inspect(policy.next_delay_ms(0).unwrap(), content="100")
  inspect(policy.next_delay_ms(1).unwrap(), content="200")
  inspect(policy.next_delay_ms(2).unwrap(), content="350")
  inspect(policy.next_delay_ms(3) is None, content="true")
  inspect(policy.next_delay_ms(-1) is None, content="true")
  inspect(
    OpenUiFailure::new(
      kind=OpenUiFailureKind::Transport,
      message="connection reset",
    ).retryable(),
    content="true",
  )
  inspect(
    OpenUiFailure::new(
      kind=OpenUiFailureKind::Protocol,
      message="unexpected close",
    ).retryable(),
    content="true",
  )
  inspect(
    OpenUiFailure::new(kind=OpenUiFailureKind::Parse, message="bad program").retryable(),
    content="false",
  )
}

///|
test "session request payload is a stable golden document" {
  let session = OpenUiSession::new(
    library=Some(session_test_library()),
    model=Some("openui-demo"),
    prompt_options=OpenUiPromptOptions::new(
      preamble=Some("SYSTEM"),
      tool_calls=Some(true),
    ),
    tool_examples=[
      OpenUiToolExample::new(
        tool="listTickets",
        args=OpenUiValue::Object(Map([("status", OpenUiValue::String("open"))])),
        result=OpenUiValue::Object(Map([("rows", OpenUiValue::Array([]))])),
      ),
    ],
  )
  ignore(session.begin_turn("Build a revenue dashboard"))
  session.feed_raw(
    "]]>openui:content\nroot = Stack([t])\nt = Text(\"Ready\")\n]]>openui:end",
  )
  let _ = session.finish_turn()
  ignore(session.begin_turn("Add a metric"))
  let payload = session.request_payload()
  inspect(
    payload.messages[0].content.has_prefix("SYSTEM\n\n## Syntax Rules"),
    content="true",
  )
  inspect(
    payload.messages[0].content.has_suffix(
      "- listTickets({status:\"open\"}) -> {rows:[]}",
    ),
    content="true",
  )
  let json = payload.json()
  inspect(
    json.has_prefix(
      "{\"stream\":true,\"model\":\"openui-demo\",\"messages\":[{\"role\":\"system\",\"content\":\"SYSTEM",
    ),
    content="true",
  )
  inspect(
    json.has_suffix("{\"role\":\"user\",\"content\":\"Add a metric\"}]}"),
    content="true",
  )
  inspect(
    json.contains(
      "{\"role\":\"assistant\",\"content\":\"]]>openui:content\\nroot = Stack([t])\\nt = Text(\\\"Ready\\\")\\n]]>openui:end\"}",
    ),
    content="true",
  )
}
