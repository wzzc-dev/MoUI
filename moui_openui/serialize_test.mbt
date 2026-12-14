///|
fn serialize_test_statement_names(program : OpenUiProgram) -> Array[String] {
  let names : Array[String] = []
  for statement in program.statements() {
    names.push(statement.name)
  }
  names
}

///|
fn serialize_test_action_signature(action : OpenUiAction) -> String {
  match action {
    OpenUiAction::Set(name, value) =>
      "Set(" + name + "," + serialize_test_value_signature(value) + ")"
    OpenUiAction::Reset(names) => "Reset(" + names.join(",") + ")"
    OpenUiAction::Run(name) => "Run(" + name + ")"
    OpenUiAction::ToAssistant(message, context) => {
      let suffix = match context {
        Some(value) => "," + serialize_test_value_signature(value)
        None => ""
      }
      "ToAssistant(" + message + suffix + ")"
    }
    OpenUiAction::OpenUrl(url) => "OpenUrl(" + url + ")"
    OpenUiAction::CopyToClipboard(text) => "CopyToClipboard(" + text + ")"
    OpenUiAction::Custom(name, values) => {
      let parts : Array[String] = []
      for value in values {
        parts.push(serialize_test_value_signature(value))
      }
      name + "(" + parts.join(",") + ")"
    }
  }
}

///|
fn serialize_test_value_signature(value : OpenUiValue) -> String {
  match value {
    OpenUiValue::Component(component) => {
      let parts : Array[String] = []
      for pair in component.props {
        parts.push(pair.0 + "=" + serialize_test_value_signature(pair.1))
      }
      "@" + component.name + "{" + parts.join(",") + "}"
    }
    OpenUiValue::Action(actions) => {
      let parts : Array[String] = []
      for action in actions {
        parts.push(serialize_test_action_signature(action))
      }
      "Action[" + parts.join("|") + "]"
    }
    _ => value.to_debug_text()
  }
}

///|
test "program source round-trips the full statement tree" {
  let source = "$n = 2\n" +
    "root = Stack([a, b], \"column\")\n" +
    "a = Text(\"A\\nB\", \"heading\")\n" +
    "b = Button(\"Go\", Action([@Set($n, 3), @ToAssistant(\"hi\", {n: $n})]), \"primary\")\n" +
    "q = Query(\"load\", {n: $n}, {rows: []})\n" +
    "m = Mutation(\"save\", {n: $n})\n" +
    "input = Input(\"note\", $draft = \"\")\n" +
    "obj = {\"weird key\": [1, -2, true, null], Count: 4}\n" +
    "sel = $n > 1 ? a : b\n" +
    "member = obj.\"weird key\"\n"
  let program = parse(source)
  let serialized = program.to_source()
  let reparsed = parse(serialized)
  assert_eq(
    serialize_test_statement_names(reparsed),
    serialize_test_statement_names(program),
  )
  let original = program.evaluate()
  let roundtripped = reparsed.evaluate()
  for statement in program.statements() {
    inspect(
      serialize_test_value_signature(roundtripped.value(statement.name)),
      content=serialize_test_value_signature(original.value(statement.name)),
    )
  }
  inspect(
    roundtripped.state().get("$n").to_debug_text(),
    content=original.state().get("$n").to_debug_text(),
  )
  assert_true(serialized.contains("q = Query("))
  assert_true(serialized.contains("m = Mutation("))
  assert_true(serialized.contains("$draft = "))
  assert_true(serialized.contains("@Set("))
}

///|
test "merged program source preserves statement order and semantics" {
  let program = parse(
    "root = Stack([a, b])\n$n = 1\na = Text(\"A\")\nb = Text(\"B\")\n",
  )
  let merged = program.merge(
    "root = Stack([a, b, c])\na = Text(\"A2\")\nc = Text(\"C\")\n",
  )
  let reparsed = parse(merged.to_source())
  assert_eq(serialize_test_statement_names(reparsed), [
    "root", "$n", "a", "b", "c",
  ])
  let merged_eval = merged.evaluate()
  let reparsed_eval = reparsed.evaluate()
  for name in serialize_test_statement_names(merged) {
    inspect(
      serialize_test_value_signature(reparsed_eval.value(name)),
      content=serialize_test_value_signature(merged_eval.value(name)),
    )
  }
  inspect(
    reparsed_eval.state().get("$n").to_debug_text(),
    content=merged_eval.state().get("$n").to_debug_text(),
  )
}
