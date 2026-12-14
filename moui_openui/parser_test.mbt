///|
test "source preparation strips marker, fence, and comments" {
  let source = "Here is the answer:\n```openui\nroot = Stack([a])\na = Text(\"a // not comment\") // tail\n# note\n```\nThanks."
  let prepared = openui_prepare_source(source)
  inspect(prepared, content="root = Stack([a])\na = Text(\"a // not comment\")")
  let program = parse(source)
  inspect(program.statements().length(), content="2")
  assert_true(program.entry() is Some("root"))
  inspect(program.diagnostics().length(), content="0")
}

///|
test "marker extraction keeps a same-line body and drops the end marker" {
  let source = "]]>openui:root = Stack([Text(\"marked\")])\n]]>\n"
  let prepared = openui_prepare_source(source)
  inspect(prepared, content="root = Stack([Text(\"marked\")])")
  let program = parse(source)
  inspect(program.statements().length(), content="1")
  assert_true(program.entry() is Some("root"))
}

///|
test "protocol message markers select the last content section" {
  let source = "]]>openui:content?library=support%401.2.0\nroot = Stack([old])\nold = Text(\"old\")\n]]>openui:context\n{\"attempt\":1}\n]]>openui:content\nroot = Stack([Text(\"new\")])\n]]>openui:end"
  let prepared = openui_prepare_source(source)
  inspect(prepared, content="root = Stack([Text(\"new\")])")
  let program = parse(source)
  inspect(program.statements().length(), content="1")
  assert_true(program.entry() is Some("root"))
}

///|
test "openui-js fence is skipped and an unterminated fence runs to EOF" {
  let source = "```openui-js\nroot = Stack([bad])\n```\n```openui\nroot = Stack([Text(\"ok\")])\n"
  let prepared = openui_prepare_source(source)
  inspect(prepared, content="root = Stack([Text(\"ok\")])")
  let program = parse(source)
  inspect(program.statements().length(), content="1")
  assert_true(program.entry() is Some("root"))
}

///|
test "lexes both quote styles, escapes, numbers, and unknown characters" {
  let source = "root = Stack([a, b, c])\na = Text(\"q\\\"d\\\\b\\tt\\u0041\")\nb = Text('it\\'s')\nc = Col(\"n\", [1 -2, 3, 4 - 1, -5])\n"
  let program = parse(source)
  inspect(program.statements().length(), content="4")
  match program.statements()[1].expr {
    OpenUiExpr::Call(call) =>
      match call.args[0] {
        OpenUiExpr::String(value) => inspect(value, content="q\"d\\b\ttA")
        _ => abort("expected string")
      }
    _ => abort("expected call")
  }
  match program.statements()[2].expr {
    OpenUiExpr::Call(call) =>
      match call.args[0] {
        OpenUiExpr::String(value) => inspect(value, content="it's")
        _ => abort("expected string")
      }
    _ => abort("expected call")
  }
}

///|
test "optional commas and nested object/array parsing" {
  let program = parse(
    "root = Stack([Text(\"a\") Text(\"b\"),])\no = {name: \"x\", \"quoted key\": 1, 2: \"two\", $s: 3, Card: 4}\n",
  )
  inspect(program.statements().length(), content="2")
  match program.statements()[0].expr {
    OpenUiExpr::Call(call) => inspect(call.args.length(), content="1")
    _ => abort("expected stack")
  }
  match program.statements()[1].expr {
    OpenUiExpr::Object(fields) => {
      inspect(fields.length(), content="5")
      inspect(fields[3].0, content="s")
    }
    _ => abort("expected object")
  }
}

///|
test "precedence and member digits parse" {
  let program = parse(
    "root = Stack([c])\nm = [[1, 2], [3, 4]]\no = {0: \"zero\"}\nc = Col(\"d\", [1 + 2 * 3 - 4 / 2, -2 * -3, 7 % 4, 10 - 2 - 3, 2 > 1 == true, !!\"x\" && \"ok\", 1 || 2 && 0, (1 + 2) * 3, m[1][0], o.0, m.0])\n",
  )
  inspect(program.statements().length(), content="4")
  inspect(program.unresolved().length(), content="0")
}

///|
test "bare built-in call is a reference and its arguments are dropped" {
  let program = parse("root = Stack([Text(\"x\")])\nc = Count([1, 2])\n")
  inspect(program.statements().length(), content="2")
  match program.statements()[1].expr {
    OpenUiExpr::Ref(name) => inspect(name, content="Count")
    _ => abort("expected a reference")
  }
}

///|
test "a state reference followed by a negative number is subtraction" {
  let source = "$n = 5\nroot = Stack([Text(\"x\")])\ny = $n -2\n"
  let result = parse(source).evaluate()
  inspect(result.value("y").to_debug_text(), content="3")
}

///|
test "multiline ternary is one statement" {
  let program = parse(
    "$dark = false\nroot = $dark\n  ? darkPage\n  : lightPage\ndarkPage = Card(\"Dark\")\nlightPage = Card(\"Light\")\n",
  )
  inspect(program.statements().length(), content="4")
  match program.statements()[1].expr {
    OpenUiExpr::Ternary(_, _, _) => ()
    _ => abort("expected ternary")
  }
  assert_true(program.entry() is Some("root"))
}

///|
test "unterminated string marks the program incomplete" {
  let program = parse("root = Stack([t])\nt = Text(\"abc\n")
  inspect(program.incomplete(), content="true")
  inspect(program.statements().length(), content="2")
}

///|
test "no-root and fallback entry" {
  let fallback = parse("page = Stack([Text(\"Orders\")])\n")
  assert_true(fallback.entry() is Some("page"))
  inspect(fallback.diagnostics().length(), content="1")
  inspect(fallback.diagnostics()[0].code, content="no-root")
  let missing = parse("title = Text(\"hello\")\n")
  assert_true(missing.entry() is None)
  inspect(missing.diagnostics()[0].code, content="no-root")
  inspect(missing.diagnostics()[0].severity.label(), content="fatal")
}

///|
// Adapted from
// https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/grammar/004-comment-strip
test "conformance comments are stripped only outside strings" {
  let source = "root = Stack([t, u, v]) // the page\n# a note line\nt = Text(\"a // not a comment\")\nu = Text('b # not a comment either')\nv = Text(\"line one\n// still inside the string\")\n"
  let program = parse(source)
  inspect(program.statements().length(), content="4")
  assert_true(program.entry() is Some("root"))
  let result = program.evaluate()
  match result.value("v") {
    OpenUiValue::Component(component) =>
      inspect(
        component.prop_or_null("text").to_text(),
        content="line one\n// still inside the string",
      )
    _ => abort("expected Text component")
  }
}
