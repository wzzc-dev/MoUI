///|
// Adapted from
// https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/streaming/001-worked-example
fn worked_chunks() -> Array[String] {
  [
    "root = Stack([header, kpis])\nheader = Te", "xt(\"Tickets\", \"heading\")\nkpis = Stack([open",
    ", closed])\nopen = Metric(\"Open\", @Count(@Filter(tickets.rows, \"status\", \"==\", \"open\")))\n",
    "closed = Metric(\"Closed\", 8)\ntickets = Query(\"listTickets\", {}, { rows: [] })\n",
  ]
}

///|
fn statement_names(program : OpenUiProgram) -> Array[String] {
  let names : Array[String] = []
  for statement in program.statements() {
    names.push(statement.name)
  }
  names
}

///|
fn text_prop(value : OpenUiValue) -> String {
  match value {
    OpenUiValue::Component(component) =>
      component.prop_or_null("text").to_text()
    _ => "<not-a-component>"
  }
}

///|
test "every worked-example chunk produces a renderable program" {
  let stream = OpenUiStream::new()
  let mut expected_roots = 0
  for chunk in worked_chunks() {
    stream.feed(chunk)
    let program = stream.program()
    let evaluation = stream.evaluation()
    match evaluation.root() {
      Some(OpenUiValue::Component(_)) => expected_roots += 1
      _ => abort("chunk should render a component root")
    }
    for diagnostic in program.diagnostics() {
      assert_false(diagnostic.is_fatal())
    }
  }
  inspect(expected_roots, content="4")
  let finished = stream.finish()
  let batch = parse(worked_chunks().join(""))
  assert_eq(statement_names(finished), statement_names(batch))
  assert_true(finished.entry() is Some("root"))
  assert_false(finished.incomplete())
}

///|
test "unterminated strings and brackets close pending statements" {
  let stream = OpenUiStream::new()
  stream.feed("root = Stack([t])\nt = Text(\"a")
  inspect(stream.program().incomplete(), content="true")
  inspect(stream.program().statements().length(), content="2")
  let first = stream.evaluation()
  inspect(text_prop(first.value("t")), content="a")
  stream.feed("\\")
  inspect(text_prop(stream.evaluation().value("t")), content="a\\")
  stream.feed("\\\")\n")
  let finalized = stream.finish()
  inspect(finalized.incomplete(), content="false")
  inspect(finalized.statements().length(), content="2")
}

///|
test "multiline ternary is one pending statement across chunks" {
  let stream = OpenUiStream::new()
  stream.feed("$n = 0\nroot = Stack([Text(s)])\ns = $n > 0\n")
  stream.feed("  ? \"some\"\n")
  inspect(statement_names(stream.program()).contains("s"), content="false")
  stream.feed("  : \"none\"\n")
  let program = stream.program()
  inspect(statement_names(program).contains("s"), content="true")
  inspect(stream.evaluation().value("s").to_debug_text(), content="\"none\"")
  let finished = stream.finish()
  inspect(finished.statements().length(), content="3")
}

///|
test "finish equals batch parse for several chunkings" {
  let cases : Array[(Array[String], String)] = [
    (
      ["root = Stack([a])\na = Text(\"one", "\")\n$b = 2\n"],
      "root = Stack([a])\na = Text(\"one\")\n$b = 2\n",
    ),
    (
      ["```openui\nroot = Card([t])\n", "t = Text(\"late fence\")\n```\nThanks"],
      "```openui\nroot = Card([t])\nt = Text(\"late fence\")\n```\nThanks",
    ),
    (
      [
        "root = Stack([header, body])\nheader = Text(\"H\")\nbody = ", "Text(\"B",
        "\")\n",
      ],
      "root = Stack([header, body])\nheader = Text(\"H\")\nbody = Text(\"B\")\n",
    ),
  ]
  for item in cases {
    let stream = OpenUiStream::new()
    for chunk in item.0 {
      stream.feed(chunk)
    }
    let finished = stream.finish()
    let batch = parse(item.1)
    assert_eq(statement_names(finished), statement_names(batch))
    assert_eq(finished.entry(), batch.entry())
    assert_eq(finished.incomplete(), batch.incomplete())
    let finished_eval = finished.evaluate(state=Some(stream.state()))
    let batch_eval = batch.evaluate()
    for statement in batch.statements() {
      if statement.kind is OpenUiStatementKind::State {
        inspect(
          finished_eval.state().get(statement.name).to_debug_text(),
          content=batch_eval.state().get(statement.name).to_debug_text(),
        )
      }
    }
  }
}

///|
test "pending implicit close never overwrites a completed statement" {
  let stream = OpenUiStream::new()
  stream.feed("root = Stack([t])\nt = Text(\"done\")\nt = Text(\"partial")
  let pending = stream.evaluation()
  inspect(text_prop(pending.value("t")), content="done")
  stream.feed("\")\n")
  let finalized = stream.finish()
  inspect(text_prop(finalized.evaluate().value("t")), content="partial")
}

///|
test "late fence opener restarts the prepared prefix" {
  let stream = OpenUiStream::new()
  stream.feed("Here is the program:\n")
  inspect(stream.program().statements().length(), content="0")
  stream.feed("```openui\nroot = Stack([Text(\"ok\")])\n")
  assert_true(stream.program().entry() is Some("root"))
  inspect(
    stream.evaluation().root() is Some(OpenUiValue::Component(_)),
    content="true",
  )
  stream.feed("```\n")
  assert_true(stream.finish().entry() is Some("root"))
}

///|
test "queries stay dormant while streaming and become descriptors at finish" {
  let stream = OpenUiStream::new()
  stream.feed(
    "root = Stack([t])\ntickets = Query(\"listTickets\", {}, { rows: [] })\n",
  )
  inspect(stream.evaluation().queries().length(), content="0")
  let finalized = stream.finish()
  let evaluation = finalized.evaluate(state=Some(stream.state()))
  inspect(evaluation.queries().length(), content="1")
  inspect(evaluation.queries()[0].tool, content="listTickets")
}
