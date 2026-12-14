///|
fn merge_test_statement_names(program : OpenUiProgram) -> Array[String] {
  let names : Array[String] = []
  for statement in program.statements() {
    names.push(statement.name)
  }
  names
}

///|
fn merge_test_text(value : OpenUiValue) -> String {
  match value {
    OpenUiValue::Component(component) =>
      component.prop_or_null("text").to_text()
    _ => "<not-a-component>"
  }
}

///|
test "merge replaces statements in place and appends new names" {
  let program = parse(
    "root = Stack([a, b])\na = Text(\"A\")\nb = Text(\"B\")\n",
  )
  let merged = program.merge(
    "root = Stack([a, b, c])\na = Text(\"A2\")\nc = Text(\"C\")\n",
  )
  assert_eq(merge_test_statement_names(merged), ["root", "a", "b", "c"])
  let evaluation = merged.evaluate()
  inspect(merge_test_text(evaluation.value("a")), content="A2")
  inspect(merge_test_text(evaluation.value("b")), content="B")
  inspect(merge_test_text(evaluation.value("c")), content="C")
}

///|
test "merge deletes a statement and collects unreachable values" {
  let program = parse(
    "root = Stack([a, b, c])\n$x = 1\na = Text(\"A\")\nb = Text(\"B\")\nc = Text(\"C\")\n",
  )
  let merged = program.merge("root = Stack([a])\nb = null\n")
  assert_eq(merge_test_statement_names(merged), ["root", "$x", "a"])
  let evaluation = merged.evaluate()
  inspect(evaluation.state().get("$x").to_debug_text(), content="1")
  inspect(merge_test_text(evaluation.value("a")), content="A")
}

///|
test "merge keeps a state declaration that no statement references" {
  let program = parse("root = Stack([a])\n$unused = 7\na = Text(\"A\")\n")
  let merged = program.merge("a = Text(\"A2\")\n")
  assert_eq(merge_test_statement_names(merged), ["root", "$unused", "a"])
  inspect(merged.evaluate().state().get("$unused").to_debug_text(), content="7")
}

///|
test "merge deletes a state declaration with dollar-null" {
  let program = parse("root = Stack([a])\n$x = 1\na = Text(\"A\")\n")
  let merged = program.merge("$x = null\n")
  assert_eq(merge_test_statement_names(merged), ["root", "a"])
  inspect(merged.evaluate().state().keys().length(), content="0")
}

///|
test "merge gc keeps values reachable through a query" {
  let program = parse(
    "root = Stack([a, q])\n" +
    "q = Query(\"list\", {row: held}, {})\n" +
    "held = Text(\"Held\")\n" +
    "unused = Text(\"Unused\")\n" +
    "a = Text(\"A\")\n",
  )
  let merged = program.merge("root = Stack([a, q])\n")
  assert_eq(merge_test_statement_names(merged), ["root", "q", "held", "a"])
  inspect(merge_test_text(merged.evaluate().value("held")), content="Held")
}

///|
test "merge reads only fenced patch statements from prose replies" {
  let program = parse(
    "root = Stack([a, b])\na = Text(\"A\")\nb = Text(\"B\")\n",
  )
  let fenced = program.merge(
    "Sure! I changed the first line, don't worry.\n" +
    "```openui\n" +
    "a = Text(\"A2\")\n" +
    "```\n" +
    "Let me know if you want more.\n",
  )
  assert_eq(merge_test_statement_names(fenced), ["root", "a", "b"])
  inspect(merge_test_text(fenced.evaluate().value("a")), content="A2")
  let multiple = program.merge(
    "Intro\n" +
    "```openui\n" +
    "a = Text(\"A3\")\n" +
    "```\n" +
    "Middle\n" +
    "```openui\n" +
    "b = Text(\"B3\")\n" +
    "```\n" +
    "Done\n",
  )
  assert_eq(merge_test_statement_names(multiple), ["root", "a", "b"])
  let evaluation = multiple.evaluate()
  inspect(merge_test_text(evaluation.value("a")), content="A3")
  inspect(merge_test_text(evaluation.value("b")), content="B3")
}

///|
test "merge accepts an unfenced patch with prose around it" {
  let program = parse(
    "root = Stack([a, b])\na = Text(\"A\")\nb = Text(\"B\")\n",
  )
  let merged = program.merge(
    "Here is the patch:\na = Text(\"A2\")\nHope that helps!\n",
  )
  assert_eq(merge_test_statement_names(merged), ["root", "a", "b"])
  inspect(merge_test_text(merged.evaluate().value("a")), content="A2")
}

///|
test "merge without a root keeps statements and reports the fallback" {
  let program = parse("page = Stack([a])\na = Text(\"A\")\nx = Text(\"X\")\n")
  let merged = program.merge("x = Text(\"X2\")\n")
  assert_eq(merge_test_statement_names(merged), ["page", "a", "x"])
  assert_true(merged.entry() is Some("page"))
  inspect(merge_test_text(merged.evaluate().value("x")), content="X2")
  assert_true(merged.orphans().contains("x"))
}

///|
test "merge ignores an incomplete patch instead of half-merging" {
  let program = parse("root = Stack([a])\na = Text(\"A\")\n")
  let merged = program.merge("a = Text(\"partial")
  assert_eq(merge_test_statement_names(merged), ["root", "a"])
  inspect(merge_test_text(merged.evaluate().value("a")), content="A")
}
