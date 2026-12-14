///|
test "message parses content context attributes and end" {
  let parsed = OpenUiMessage::parse(
    "]]>openui:content?library=support%401.2.0&view=inline+compact\nroot = Stack([])\n]]>openui:context\n{\"id\":7,\"ok\":true}\n]]>openui:end",
  )
  inspect(parsed.content, content="root = Stack([])")
  inspect(parsed.attribute("library").unwrap(), content="support@1.2.0")
  inspect(parsed.attribute("view").unwrap(), content="inline compact")
  inspect(parsed.attributes.length(), content="2")
  inspect(parsed.context_raw.unwrap(), content="{\"id\":7,\"ok\":true}")
  inspect(parsed.context.unwrap().stringify(), content="{\"id\":7,\"ok\":true}")
  inspect(parsed.ended, content="true")
  inspect(parsed.diagnostics.length(), content="0")
}

///|
test "message build emits markers and URLSearchParams attributes" {
  let built = OpenUiMessage::new(
    "hello",
    context_raw=Some("{\"id\":7}"),
    attributes=[("library", "support@1.2.0"), ("note", "x!*'()~ y")],
    ended=true,
  ).build()
  inspect(
    built,
    content="]]>openui:content?library=support%401.2.0&note=x%21*%27%28%29%7E+y\nhello\n]]>openui:context\n{\"id\":7}\n]]>openui:end",
  )
  let reparsed = OpenUiMessage::parse(built)
  inspect(reparsed.content, content="hello")
  inspect(reparsed.attribute("note").unwrap(), content="x!*'()~ y")
  inspect(reparsed.context_raw.unwrap(), content="{\"id\":7}")
  inspect(reparsed.ended, content="true")
}

///|
test "message round-trips content, context, end, and attributes" {
  let messages = [
    "]]>openui:content\nbody", "]]>openui:content?library=support%401.2.0\nbody",
    "]]>openui:content\nbody\n]]>openui:context\n{\"id\":7}", "]]>openui:content?x=y\nbody\n]]>openui:context\nplain\n]]>openui:end",
  ]
  for raw in messages {
    inspect(OpenUiMessage::parse(raw).build(), content=raw)
  }
}

///|
test "message last content wins and end belongs to the winning attempt" {
  let parsed = OpenUiMessage::parse(
    "intro\n]]>openui:content\nfirst\n]]>openui:context\n{\"old\":true}\n]]>openui:content?try=2\nsecond\n]]>openui:end\ntail",
  )
  inspect(parsed.content, content="second\ntail")
  inspect(parsed.attribute("try").unwrap(), content="2")
  inspect(parsed.context is None, content="true")
  inspect(parsed.ended, content="true")
}

///|
test "message context before content is ignored" {
  let parsed = OpenUiMessage::parse(
    "]]>openui:content\nfirst\n]]>openui:context\n{\"a\":1}\n]]>openui:content\nsecond",
  )
  inspect(parsed.content, content="second")
  inspect(parsed.context_raw is None, content="true")
  inspect(parsed.ended, content="false")
}

///|
test "message text before the first marker is content without a content marker" {
  let parsed = OpenUiMessage::parse(
    "intro\n]]>openui:context\n{\"k\":1}\n]]>openui:end",
  )
  inspect(parsed.content, content="intro")
  inspect(parsed.context_raw.unwrap(), content="{\"k\":1}")
  inspect(parsed.context.unwrap().stringify(), content="{\"k\":1}")
  inspect(parsed.ended, content="true")
}

///|
test "message unknown markers are stripped with their body and diagnosed" {
  let parsed = OpenUiMessage::parse(
    "]]>openui:content\nok\n]]>openui:mystery\nhidden\n]]>openui:context\nplain",
  )
  inspect(parsed.content, content="ok")
  inspect(parsed.context_raw.unwrap(), content="plain")
  inspect(parsed.diagnostics.length(), content="1")
  inspect(parsed.diagnostics[0].code, content="unknown-marker")
}

///|
test "message retry marker starts a new content line" {
  let parsed = OpenUiMessage::parse("cut]]>openui:content\nnew")
  inspect(parsed.content, content="new")
}

///|
test "streaming holds partial and complete trailing markers" {
  let partial = OpenUiMessage::parse("hello ]]>openui:con", streaming=true)
  inspect(partial.content, content="hello ")
  let complete = OpenUiMessage::parse(
    "]]>openui:content\nbody\n]]>openui:end",
    streaming=true,
  )
  inspect(complete.content, content="body")
  inspect(complete.ended, content="false")
}

///|
test "message malformed markers and attributes are diagnosed without loss" {
  let parsed = OpenUiMessage::parse(
    "]]>openui:Bad\nkept\n]]>openui:content?ok=%ZZ\nbody",
  )
  inspect(parsed.content, content="body")
  inspect(parsed.attribute("ok").unwrap(), content="%ZZ")
  inspect(parsed.diagnostics.length(), content="2")
  inspect(parsed.diagnostics[0].code, content="malformed-marker")
  inspect(parsed.diagnostics[1].code, content="malformed-attribute")
}

///|
test "message keeps non-JSON context raw" {
  let parsed = OpenUiMessage::parse(
    "]]>openui:content\nbody\n]]>openui:context\n{not json",
  )
  inspect(parsed.content, content="body")
  inspect(parsed.context is None, content="true")
  inspect(parsed.context_raw.unwrap(), content="{not json")
  inspect(parsed.diagnostics.length(), content="0")
}

///|
test "message handles CRLF without leaking carriage returns" {
  let parsed = OpenUiMessage::parse(
    "pre\r\n]]>openui:content\r\none\r\n]]>openui:context\r\nplain\r\n]]>openui:end\r\n",
  )
  inspect(parsed.content, content="one")
  inspect(parsed.context_raw.unwrap(), content="plain")
  inspect(parsed.ended, content="true")
}

///|
test "message duplicate attributes keep the last value" {
  let parsed = OpenUiMessage::parse("]]>openui:content?x=1&x=2\nbody")
  inspect(parsed.attributes.length(), content="1")
  inspect(parsed.attribute("x").unwrap(), content="2")
  inspect(parsed.build(), content="]]>openui:content?x=2\nbody")
}
