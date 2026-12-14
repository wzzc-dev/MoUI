///|
test "coercion arithmetic and loose equality" {
  let source = "root = Stack([Text(\"x\")])\na = \"5\" * 2\nb = \"abc\" * 2\nc = true + 1\nd = null + 1\ne = \"a\" + null\nf = 5 == \"5\"\ng = \"\" == 0\nh = null == 0\ni = 7 / 0\nj = 7 % 0\nk = \"a\" + 1\nl = 1 + 2 + \"x\"\n$u = null\nm = $u || \"fallback\"\nn = 0 && \"no\"\no = !0\np = -\"3\"\nq = 3 >= \"3\"\nr = true == \"1\"\ns = false == \"0\"\n"
  let result = parse(source).evaluate()
  inspect(result.value("a").to_debug_text(), content="10")
  inspect(result.value("b").to_debug_text(), content="0")
  inspect(result.value("c").to_debug_text(), content="2")
  inspect(result.value("d").to_debug_text(), content="1")
  inspect(result.value("e").to_debug_text(), content="\"a\"")
  inspect(result.value("f").to_debug_text(), content="true")
  inspect(result.value("g").to_debug_text(), content="true")
  inspect(result.value("h").to_debug_text(), content="false")
  inspect(result.value("i").to_debug_text(), content="0")
  inspect(result.value("j").to_debug_text(), content="0")
  inspect(result.value("k").to_debug_text(), content="\"a1\"")
  inspect(result.value("l").to_debug_text(), content="\"3x\"")
  inspect(result.value("m").to_debug_text(), content="\"fallback\"")
  inspect(result.value("n").to_debug_text(), content="0")
  inspect(result.value("o").to_debug_text(), content="true")
  inspect(result.value("p").to_debug_text(), content="-3")
  inspect(result.value("q").to_debug_text(), content="true")
  inspect(result.value("r").to_debug_text(), content="true")
  inspect(result.value("s").to_debug_text(), content="true")
}

///|
test "member pluck length indexing and component-as-object" {
  let source = "root = Stack([t])\nm = [[1, 2], [3, 4]]\no = {0: \"zero\", name: \"n\"}\nt = Table([Col(\"d\", [m[1][0], o.0, m.0, m.length])])\n"
  let result = parse(source).evaluate()
  inspect(result.value("m").to_debug_text(), content="[[1,2],[3,4]]")
  match result.value("m") {
    OpenUiValue::Array(rows) => {
      inspect(rows.length(), content="2")
      match rows[1] {
        OpenUiValue::Array(values) =>
          inspect(values[0].to_debug_text(), content="3")
        _ => abort("expected row")
      }
    }
    _ => abort("expected array")
  }
  match result.value("o") {
    OpenUiValue::Object(fields) =>
      inspect(
        fields.get("0").unwrap_or(OpenUiValue::Null).to_debug_text(),
        content="\"zero\"",
      )
    _ => abort("expected object")
  }
}

///|
test "default builtins" {
  let source = "root = Stack([t])\nrows = [{amount: 1, name: \"b\"}, {amount: 2, name: \"a\"}, {amount: 3, name: \"B\"}]\nc = @Count(rows)\nf = @First(rows).name\nl = @Last(rows).name\ns = @Sum(rows.amount)\navg = @Avg(rows.amount)\nmi = @Min(rows.amount)\nma = @Max(rows.amount)\nflt = @Filter(rows, \"name\", \"==\", \"a\")\nsorted = @Sort(rows, \"name\")\nrev = @Sort(rows, \"amount\", \"desc\")\nr = @Round(1.25, 1)\nra = @Abs([-1, [2, -3]])\nrf = @Floor([1.9])\nrc = @Ceil([1.1])\nt = Text(\"x\")\n"
  let result = parse(source).evaluate()
  inspect(result.value("c").to_debug_text(), content="3")
  inspect(result.value("f").to_debug_text(), content="\"b\"")
  inspect(result.value("l").to_debug_text(), content="\"B\"")
  inspect(result.value("s").to_debug_text(), content="6")
  inspect(result.value("avg").to_debug_text(), content="2")
  inspect(result.value("mi").to_debug_text(), content="1")
  inspect(result.value("ma").to_debug_text(), content="3")
  inspect(
    result.value("flt").to_debug_text(),
    content="[{amount:2,name:\"a\"}]",
  )
  inspect(
    result.value("rev").to_debug_text(),
    content="[{amount:3,name:\"B\"},{amount:2,name:\"a\"},{amount:1,name:\"b\"}]",
  )
  inspect(result.value("r").to_debug_text(), content="1.3")
  inspect(result.value("ra").to_debug_text(), content="[1,[2,3]]")
  inspect(result.value("rf").to_debug_text(), content="[1]")
  inspect(result.value("rc").to_debug_text(), content="[2]")
}

///|
test "Each scopes a loop variable and shadows statements" {
  let source = "root = Stack([t])\nt = Text(\"x\")\nrows = [{v: 1}, {v: 2}]\nout = @Each(rows, \"t\", Row([Text(\"row\")]))\n"
  let result = parse(source).evaluate()
  inspect(result.value("out").to_debug_text(), content="[@Row,@Row]")
  match result.value("out") {
    OpenUiValue::Array(items) => {
      inspect(items.length(), content="2")
      match items[0] {
        OpenUiValue::Component(component) =>
          inspect(component.name, content="Row")
        _ => abort("expected component")
      }
    }
    _ => abort("expected array")
  }
}

///|
test "state defaults, persisted state, set and reset" {
  let source = "$price = 10\n$tax = $price * 0.2\nroot = Stack([Text(\"x\")])\n"
  let state = OpenUiStateStore::new()
  let first = parse(source).evaluate(state=Some(state))
  inspect(first.state.get("$price").to_debug_text(), content="10")
  inspect(first.state.get("$tax").to_debug_text(), content="2")
  first.state.set("$price", OpenUiValue::Number(20))
  let second = parse(source).evaluate(state=Some(state))
  inspect(second.state.get("$price").to_debug_text(), content="20")
  second.state.apply_action(OpenUiAction::Reset(["$price"]))
  inspect(second.state.get("$price").to_debug_text(), content="10")
}

///|
test "unknown component and unknown function keep going" {
  let source = "root = Stack([Text(\"ok\"), Missing(\"x\")])\nbad = @Nope(1)\n"
  let result = parse(source).evaluate()
  let codes : Array[String] = []
  for diagnostic in result.diagnostics() {
    codes.push(diagnostic.code)
  }
  inspect(codes.contains("unknown-component"), content="true")
  inspect(codes.contains("unknown-function"), content="true")
  match result.root() {
    Some(OpenUiValue::Component(component)) =>
      inspect(component.name, content="Stack")
    _ => abort("expected Stack")
  }
}

///|
test "unknown component in an array is dropped from the value tree" {
  let source = "root = Stack([Text(\"ok\"), Missing(\"x\")])\n"
  let result = parse(source).evaluate()
  match result.root() {
    Some(OpenUiValue::Component(component)) =>
      match component.prop_or_null("children") {
        OpenUiValue::Array(children) => inspect(children.length(), content="1")
        _ => abort("expected children array")
      }
    _ => abort("expected Stack")
  }
  let codes : Array[String] = []
  for diagnostic in result.diagnostics() {
    codes.push(diagnostic.code)
  }
  inspect(codes.contains("unknown-component"), content="true")
}

///|
test "reference cycle is unresolved and does not crash" {
  let source = "root = Stack([a])\na = Card(\"A\", [b])\nb = Card(\"B\", [a])\n"
  let result = parse(source).evaluate()
  inspect(result.unresolved.contains("a"), content="true")
  match result.root() {
    Some(OpenUiValue::Component(component)) =>
      inspect(component.name, content="Stack")
    _ => abort("expected Stack")
  }
}

///|
test "query and mutation descriptors are host visible" {
  let source = "root = Stack([t])\ntickets = Query(\"listTickets\", {status: \"open\"}, {rows: []}, 30)\nclose = Mutation(\"closeTicket\", {id: 1})\n"
  let result = parse(source).evaluate()
  inspect(result.queries().length(), content="1")
  inspect(result.queries()[0].tool, content="listTickets")
  inspect(result.queries()[0].refresh_seconds.unwrap_or(0.0), content="30")
  inspect(result.mutations().length(), content="1")
  inspect(result.mutations()[0].tool, content="closeTicket")
}

///|
// Adapted from
// https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/grammar/006-lex-minus-and-skip
test "conformance minus starts a number only after a non-value token" {
  let source = "root = Stack([Table([c])]);\nc = Col(\"n\", [1 -2, 3, 4 - 1, -5])\n"
  let result = parse(source).evaluate()
  match result.value("c") {
    OpenUiValue::Component(component) =>
      inspect(
        component.prop_or_null("data").to_debug_text(),
        content="[-1,3,3,-5]",
      )
    _ => abort("expected Col component")
  }
}

///|
// Adapted from
// https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/evaluation/005-op-coerce-values
test "conformance coercion arithmetic and boolean fixtures" {
  let source = "root = Stack([Table([c, o])])\nc = Col(\"coerce\", [\"5\" * 2, \"abc\" * 2, true + 1, null + 1, \"a\" + null, 5 == \"5\", \"\" == 0, null == 0])\no = Col(\"op\", [7 / 0, 7 % 0, \"a\" + 1, 1 + 2 + \"x\", $u || \"fallback\", 0 && \"no\", !0, -\"3\", 3 >= \"3\"])\n"
  let result = parse(source).evaluate()
  match result.value("c") {
    OpenUiValue::Component(component) =>
      inspect(
        component.prop_or_null("data").to_debug_text(),
        content="[10,0,2,1,\"a\",true,true,false]",
      )
    _ => abort("expected Col component")
  }
  match result.value("o") {
    OpenUiValue::Component(component) =>
      inspect(
        component.prop_or_null("data").to_debug_text(),
        content="[0,0,\"a1\",\"3x\",\"fallback\",0,true,-3,true]",
      )
    _ => abort("expected Col component")
  }
}

///|
// Adapted from
// https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/evaluation/010-function-registered
test "conformance registered function calls evaluate" {
  let source = "root = Stack([Text(@Upper(\"hi\")), Text(@Count([1, 2]) + \"\")])\n"
  let result = parse(source).evaluate()
  match result.root() {
    Some(OpenUiValue::Component(root)) =>
      match root.prop_or_null("children") {
        OpenUiValue::Array(children) => {
          inspect(children.length(), content="2")
          let expected = ["HI", "2"]
          for index, text in expected {
            match children[index] {
              OpenUiValue::Component(component) =>
                inspect(component.prop_or_null("text").to_text(), content=text)
              _ => abort("expected Text component")
            }
          }
        }
        _ => abort("expected children array")
      }
    _ => abort("expected root component")
  }
}

///|
// Adapted from
// https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/actions/001-several-actions
test "conformance action lists preserve order and targets" {
  let source = "$n = 1\n$m = 7\nbump = Button(\"Bump\", @Set($m, 9))\ngo = Button(\"Go\", Action([@Set($n, 5), @Reset($m), @ToAssistant(\"done\")]))\nroot = Stack([bump, go])\n"
  let result = parse(source).evaluate()
  match result.value("bump") {
    OpenUiValue::Component(component) =>
      match component.prop_or_null("action") {
        OpenUiValue::Action(actions) => {
          inspect(actions.length(), content="1")
          match actions[0] {
            OpenUiAction::Set(name, value) => {
              inspect(name, content="$m")
              inspect(value.to_debug_text(), content="9")
            }
            _ => abort("expected Set action")
          }
        }
        _ => abort("expected action value")
      }
    _ => abort("expected Button component")
  }
  match result.value("go") {
    OpenUiValue::Component(component) =>
      match component.prop_or_null("action") {
        OpenUiValue::Action(actions) => {
          inspect(actions.length(), content="3")
          let names : Array[String] = []
          for action in actions {
            names.push(action.name())
          }
          inspect(names.join(","), content="Set,Reset,ToAssistant")
        }
        _ => abort("expected action value")
      }
    _ => abort("expected Button component")
  }
}

///|
test "conformance query and mutation state references use defaults" {
  let source = "$items = Query(\"listTickets\", {}, {rows: []})\n$ticket = Mutation(\"closeTicket\", {id: 1})\nroot = Stack([Metric(\"n\", @Count($items.rows)), Text($ticket.status)])\n"
  let result = parse(source).evaluate()
  inspect(result.queries().length(), content="1")
  inspect(result.mutations().length(), content="1")
  match result.root() {
    Some(OpenUiValue::Component(root)) =>
      match root.prop_or_null("children") {
        OpenUiValue::Array(children) => {
          inspect(children.length(), content="2")
          match children[0] {
            OpenUiValue::Component(metric) =>
              inspect(metric.prop_or_null("value").to_debug_text(), content="0")
            _ => abort("expected Metric component")
          }
          match children[1] {
            OpenUiValue::Component(text) =>
              inspect(text.prop_or_null("text").to_text(), content="idle")
            _ => abort("expected Text component")
          }
        }
        _ => abort("expected children")
      }
    _ => abort("expected root component")
  }
  inspect(result.diagnostics().length(), content="0")
}

///|
test "conformance slot arrays drop data but keep explicit null" {
  let source = "root = Stack([Text(\"ok\"), \"plain\", {x: 1}, 5, null, missing])\nc = Col(\"d\", [1, \"x\", null])\n"
  let result = parse(source).evaluate()
  match result.root() {
    Some(OpenUiValue::Component(root)) =>
      match root.prop_or_null("children") {
        OpenUiValue::Array(children) => {
          inspect(children.length(), content="2")
          inspect(children[1].to_debug_text(), content="null")
        }
        _ => abort("expected children")
      }
    _ => abort("expected root component")
  }
  match result.value("c") {
    OpenUiValue::Component(component) =>
      inspect(
        component.prop_or_null("data").to_debug_text(),
        content="[1,\"x\",null]",
      )
    _ => abort("expected Col component")
  }
  let mut mismatches = 0
  for diagnostic in result.diagnostics() {
    if diagnostic.code == "type-mismatch" {
      mismatches += 1
    }
  }
  inspect(mismatches, content="3")
  inspect(result.unresolved.contains("missing"), content="true")
}

///|
test "conformance enum matching is exact" {
  let source = "root = Stack([bad, good])\nbad = Tag(\"x\", \"purple\")\ngood = Tag(\"ok\", \"red\")\n"
  let result = parse(source).evaluate()
  match result.root() {
    Some(OpenUiValue::Component(root)) =>
      match root.prop_or_null("children") {
        OpenUiValue::Array(children) => {
          inspect(children.length(), content="2")
          match children[0] {
            OpenUiValue::Component(component) =>
              inspect(
                component.prop_or_null("color").to_debug_text(),
                content="null",
              )
            _ => abort("expected Tag component")
          }
          match children[1] {
            OpenUiValue::Component(component) =>
              inspect(
                component.prop_or_null("color").to_debug_text(),
                content="\"red\"",
              )
            _ => abort("expected Tag component")
          }
        }
        _ => abort("expected children")
      }
    _ => abort("expected root component")
  }
  let mut mismatches = 0
  for diagnostic in result.diagnostics() {
    if diagnostic.code == "type-mismatch" {
      mismatches += 1
    }
  }
  inspect(mismatches, content="1")
}

///|
test "conformance number props reject strings and carry diagnostics" {
  let source = "root = Stack([chart])\nchart = Metric(\"Revenue\", \"3\")\n"
  let result = parse(source).evaluate()
  match result.root() {
    Some(OpenUiValue::Component(root)) =>
      match root.prop_or_null("children") {
        OpenUiValue::Array(children) => inspect(children.length(), content="0")
        _ => abort("expected children")
      }
    _ => abort("expected root component")
  }
  inspect(result.diagnostics().length(), content="1")
  let diagnostic = result.diagnostics()[0]
  inspect(diagnostic.code, content="type-mismatch")
  inspect(diagnostic.statement_id.unwrap_or(""), content="chart")
  inspect(diagnostic.component.unwrap_or(""), content="Metric")
  inspect(diagnostic.path.unwrap_or(""), content="/value")
}

///|
test "conformance library functions validate literals and preserve null" {
  let source = "root = Stack([Text(\"ok\")])\nfunctionValue = @Upper(\"hi\")\nunsetValue = @Upper($unset)\nmissingValue = @Upper(missing)\nextra = @Upper(\"x\", \"y\")\nwrong = @Upper(3)\nabsent = @Upper()\n"
  let result = parse(source).evaluate()
  inspect(result.value("functionValue").to_debug_text(), content="\"HI\"")
  inspect(result.value("unsetValue").to_debug_text(), content="null")
  inspect(result.value("missingValue").to_debug_text(), content="null")
  inspect(result.value("extra").to_debug_text(), content="\"X\"")
  inspect(result.unresolved.contains("missing"), content="true")
  let mut excess = 0
  let mut mismatches = 0
  let mut missing_required = 0
  for diagnostic in result.diagnostics() {
    match diagnostic.code {
      "excess-args" => excess += 1
      "type-mismatch" => mismatches += 1
      "missing-required" => missing_required += 1
      _ => ()
    }
  }
  inspect(excess, content="1")
  inspect(mismatches, content="1")
  inspect(missing_required, content="1")
}

///|
test "conformance custom actions come from the library" {
  let source = "root = Stack([copy])\ncopy = Button(\"Copy\", @CopyToClipboard(\"hello\"))\n"
  let result = parse(source).evaluate()
  match result.value("copy") {
    OpenUiValue::Component(component) =>
      match component.prop_or_null("action") {
        OpenUiValue::Action(actions) => {
          inspect(actions.length(), content="1")
          match actions[0] {
            OpenUiAction::Custom(name, values) => {
              inspect(name, content="CopyToClipboard")
              inspect(values[0].to_debug_text(), content="\"hello\"")
            }
            _ => abort("expected custom action")
          }
        }
        _ => abort("expected action value")
      }
    _ => abort("expected Button component")
  }
  inspect(result.diagnostics().length(), content="0")
}

///|
test "conformance undeclared state reads become named null defaults" {
  let source = "$v = \"x\"\nroot = Stack([Text($name == null ? \"anon\" : $name)])\n"
  let result = parse(source).evaluate()
  inspect(result.state().keys().contains("$v"), content="true")
  inspect(result.state().keys().contains("$name"), content="true")
  inspect(result.state().get("$name").to_debug_text(), content="null")
  match result.root() {
    Some(OpenUiValue::Component(root)) =>
      match root.prop_or_null("children") {
        OpenUiValue::Array(children) =>
          match children[0] {
            OpenUiValue::Component(text) =>
              inspect(text.prop_or_null("text").to_text(), content="anon")
            _ => abort("expected Text component")
          }
        _ => abort("expected children")
      }
    _ => abort("expected root component")
  }
}

///|
test "conformance locale sort handles case accents and numeric strings" {
  let source = "root = Stack([Table([c])])\nc = Col(\"d\", [@Sort([\"b\", \"B\", \"a\", \"é\", \"Z\"], \"\"), @Sort([\"10\", \"9\", \"100\"], \"\"), @Sort(\"x\", \"\")])\n"
  let result = parse(source).evaluate()
  match result.value("c") {
    OpenUiValue::Component(component) =>
      inspect(
        component.prop_or_null("data").to_debug_text(),
        content="[[\"a\",\"b\",\"B\",\"é\",\"Z\"],[\"9\",\"10\",\"100\"],\"x\"]",
      )
    _ => abort("expected Col component")
  }
}
