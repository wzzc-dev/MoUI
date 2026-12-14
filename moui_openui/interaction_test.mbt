///|
fn interaction_test_library() -> OpenUiLibrary {
  OpenUiLibrary::new(
    root=Some("Stack"),
    components=[
      OpenUiComponentSpec::new("Stack", [
        OpenUiPropSpec::new("children", "component[]", required=true),
      ]),
      OpenUiComponentSpec::new("Text", [
        OpenUiPropSpec::new("text", "string", required=true),
      ]),
      OpenUiComponentSpec::new("Metric", [
        OpenUiPropSpec::new("label", "string", required=true),
        OpenUiPropSpec::new("value", "number", required=true),
      ]),
      OpenUiComponentSpec::new("Button", [
        OpenUiPropSpec::new("label", "string", required=true),
        OpenUiPropSpec::new("action", "ActionExpression"),
        OpenUiPropSpec::new("share", "ActionExpression"),
      ]),
      OpenUiComponentSpec::new("Form", [
        OpenUiPropSpec::new("name", "string", required=true),
        OpenUiPropSpec::new("children", "component[]", required=true),
      ]),
      OpenUiComponentSpec::new("Input", [
        OpenUiPropSpec::new("name", "string", required=true),
        OpenUiPropSpec::new("placeholder", "string"),
        OpenUiPropSpec::new("value", "$binding"),
        OpenUiPropSpec::new("rules", "object"),
      ]),
    ],
    actions=[
      OpenUiActionSpec::new("CopyToClipboard", [
        OpenUiPropSpec::new("text", "string", required=true),
      ]),
    ],
  )
}

///|
fn interaction_test_parse(source : String) -> OpenUiProgram {
  parse_with_library(source, interaction_test_library())
}

///|
fn interaction_test_field(value : OpenUiValue, name : String) -> OpenUiValue {
  match value {
    OpenUiValue::Object(fields) => fields.get(name).unwrap_or(OpenUiValue::Null)
    _ => OpenUiValue::Null
  }
}

///|
test "interaction click executes action plans in order" {
  let source = "$n = 1\n$m = 7\nroot = Stack([bump, go])\nbump = Button(\"Bump\", Action([@Set($m, 9)]))\ngo = Button(\"Go\", Action([@Set($n, 5), @Reset($m), @ToAssistant(\"done\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("bump")
  inspect(runtime.events().length(), content="0")
  inspect(runtime.state().get("$m").to_debug_text(), content="9")
  runtime.click("go")
  inspect(runtime.state().get("$n").to_debug_text(), content="5")
  inspect(runtime.state().get("$m").to_debug_text(), content="7")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].event_type, content="continue_conversation")
  inspect(runtime.events()[0].human_friendly_message, content="done")
}

///|
test "interaction click executes a plain action array in order" {
  let source = "$saved = false\nroot = Stack([save])\nsave = Button(\"Save\", [@Set($saved, true), @ToAssistant(\"Saved\")])\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("save")
  inspect(runtime.state().get("$saved").to_debug_text(), content="true")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].human_friendly_message, content="Saved")
}

///|
test "interaction tool-not-found stops the remaining action plan" {
  let source = "$title = \"Bug\"\nroot = Stack([create])\nnewTicket = Mutation(\"createTicket\", {title: $title})\ncreate = Button(\"Create\", Action([@Run(newTicket), @ToAssistant(\"Created\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("create")
  inspect(runtime.events().length(), content="0")
  inspect(runtime.tool_calls().length(), content="0")
  inspect(runtime.mutation_status("newTicket"), content="error")
  let result = runtime.evaluation().value("newTicket")
  inspect(interaction_test_field(result, "status").to_text(), content="error")
  inspect(
    interaction_test_field(interaction_test_field(result, "error"), "code").to_text(),
    content="tool-not-found",
  )
}

///|
test "interaction query reruns only state-dependent queries and dedupes calls" {
  let source = "$s = \"open\"\nroot = Stack([filter, Metric(\"a\", @Count(a.rows)), Metric(\"b\", @Count(b.rows))])\nfilter = Input(\"status\", \"Status\", $s)\na = Query(\"listA\", {status: $s}, {rows: []})\nb = Query(\"listB\", {status: \"fixed\"}, {rows: []})\n"
  let tools = OpenUiToolRegistry::new()
  let empty_rows : Map[String, OpenUiValue] = Map([])
  empty_rows.set("rows", OpenUiValue::Array([]))
  tools.set_tool_result("listA", OpenUiValue::Object(empty_rows))
  tools.set_tool_result("listB", OpenUiValue::Object(empty_rows))
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  inspect(runtime.tool_calls().length(), content="2")
  runtime.type_text("filter", "closed")
  inspect(runtime.tool_calls().length(), content="3")
  inspect(
    interaction_test_field(runtime.tool_calls()[0].args, "status").to_text(),
    content="open",
  )
  inspect(
    interaction_test_field(runtime.tool_calls()[2].args, "status").to_text(),
    content="closed",
  )
  inspect(runtime.state().get("$s").to_text(), content="closed")
}

///|
test "interaction run refreshes a query without stopping the plan" {
  let source = "$status = \"open\"\nroot = Stack([refresh, tickets, report])\nrefresh = Button(\"Refresh\", Action([@Run(tickets), @ToAssistant(\"Refreshed\")]))\ntickets = Query(\"listTickets\", {status: $status}, {rows: []})\nreport = Query(\"report\", {}, {rows: []})\n"
  let tools = OpenUiToolRegistry::new()
  let opened : Map[String, OpenUiValue] = Map([])
  opened.set("rows", OpenUiValue::Array([OpenUiValue::String("open")]))
  let closed : Map[String, OpenUiValue] = Map([])
  closed.set("rows", OpenUiValue::Array([OpenUiValue::String("closed")]))
  tools.set_tool_result("listTickets", OpenUiValue::Object(opened))
  tools.set_tool_result("report", OpenUiValue::Object(closed))
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  inspect(runtime.tool_calls().length(), content="2")
  runtime.click("refresh")
  inspect(runtime.tool_calls().length(), content="3")
  inspect(runtime.tool_calls()[2].tool, content="listTickets")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].human_friendly_message, content="Refreshed")
}

///|
test "interaction consecutive identical tool calls count once" {
  let source = "$s = \"open\"\nroot = Stack([filter, Metric(\"a\", @Count(a.rows)), Metric(\"b\", @Count(b.rows))])\nfilter = Input(\"status\", \"Status\", $s)\na = Query(\"same\", {status: $s}, {rows: []})\nb = Query(\"same\", {status: $s}, {rows: []})\n"
  let tools = OpenUiToolRegistry::new()
  let empty_rows : Map[String, OpenUiValue] = Map([])
  empty_rows.set("rows", OpenUiValue::Array([]))
  tools.set_tool_result("same", OpenUiValue::Object(empty_rows))
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  inspect(runtime.tool_calls().length(), content="1")
}

///|
test "interaction tick refreshes due queries and dedupes identical calls" {
  let source = "root = Stack([Metric(\"a\", @Count(a.rows)), Metric(\"b\", @Count(b.rows))])\na = Query(\"listA\", {}, {rows: []}, 5)\nb = Query(\"listB\", {}, {rows: []}, 20)\n"
  let tools = OpenUiToolRegistry::new()
  let rows : Map[String, OpenUiValue] = Map([])
  rows.set("rows", OpenUiValue::Array([]))
  tools.set_tool_result("listA", OpenUiValue::Object(rows))
  tools.set_tool_result("listB", OpenUiValue::Object(rows))
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  inspect(runtime.tool_calls().length(), content="2")
  runtime.tick(4999.0)
  inspect(runtime.tool_calls().length(), content="2")
  inspect(runtime.refresh_count("a"), content="0")
  runtime.tick(5000.0)
  inspect(runtime.refresh_count("a"), content="1")
  inspect(runtime.refresh_count("b"), content="0")
  inspect(runtime.tool_calls().length(), content="3")
  inspect(runtime.last_refresh_ms("a").unwrap(), content="5000")
  runtime.tick(5000.0)
  inspect(runtime.refresh_count("a"), content="1")
  runtime.tick(10000.0)
  inspect(runtime.refresh_count("a"), content="2")
  inspect(runtime.tool_calls().length(), content="3")
  runtime.tick(20000.0)
  inspect(runtime.refresh_count("b"), content="1")
  inspect(runtime.tool_calls().length(), content="4")
}

///|
test "interaction tick skips queries without a registered tool" {
  let source = "root = Stack([Metric(\"a\", @Count(a.rows))])\na = Query(\"listA\", {}, {rows: []}, 5)\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.tick(5000.0)
  inspect(runtime.refresh_count("a"), content="0")
  inspect(runtime.tool_calls().length(), content="0")
}

///|
test "interaction idle query defaults stay until a tool returns" {
  let source = "$s = \"open\"\nroot = Stack([filter, Metric(\"a\", @Count(a.rows))])\nfilter = Input(\"status\", \"Status\", $s)\na = Query(\"list\", {status: $s}, {rows: []})\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  inspect(runtime.tool_calls().length(), content="0")
  runtime.type_text("filter", "closed")
  inspect(runtime.tool_calls().length(), content="0")
  inspect(
    interaction_test_field(runtime.evaluation().value("a"), "rows").to_debug_text(),
    content="[]",
  )
  let result : Map[String, OpenUiValue] = Map([])
  result.set("rows", OpenUiValue::Array([OpenUiValue::String("row")]))
  runtime.set_tool_result("list", OpenUiValue::Object(result))
  runtime.type_text("filter", "cancelled")
  inspect(runtime.tool_calls().length(), content="1")
  inspect(
    interaction_test_field(
      runtime.query_result("a").unwrap_or(OpenUiValue::Null),
      "rows",
    ).to_debug_text(),
    content="[\"row\"]",
  )
}

///|
test "interaction mutation success exposes status data and error" {
  let source = "$title = \"Bug\"\nroot = Stack([create])\nnewTicket = Mutation(\"createTicket\", {title: $title})\ncreate = Button(\"Create\", Action([@Run(newTicket), @ToAssistant(\"Created\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  let created : Map[String, OpenUiValue] = Map([])
  created.set("id", OpenUiValue::Number(7.0))
  runtime.set_tool_result("createTicket", OpenUiValue::Object(created))
  runtime.click("create")
  inspect(runtime.tool_calls().length(), content="1")
  inspect(
    interaction_test_field(runtime.tool_calls()[0].args, "title").to_text(),
    content="Bug",
  )
  inspect(runtime.mutation_status("newTicket"), content="success")
  let result = runtime.evaluation().value("newTicket")
  inspect(interaction_test_field(result, "status").to_text(), content="success")
  inspect(
    interaction_test_field(interaction_test_field(result, "data"), "id").to_debug_text(),
    content="7",
  )
  inspect(
    interaction_test_field(result, "error").to_debug_text(),
    content="null",
  )
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].human_friendly_message, content="Created")
}

///|
test "interaction mutation result message emits continue_conversation" {
  let source = "$title = \"Bug\"\nroot = Stack([create])\nnewTicket = Mutation(\"createTicket\", {title: $title})\ncreate = Button(\"Create\", Action([@Run(newTicket)]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  let created : Map[String, OpenUiValue] = Map([])
  created.set("id", OpenUiValue::Number(7.0))
  created.set("message", OpenUiValue::String("Saved"))
  runtime.set_tool_result("createTicket", OpenUiValue::Object(created))
  runtime.click("create")
  inspect(runtime.mutation_status("newTicket"), content="success")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].event_type, content="continue_conversation")
  inspect(runtime.events()[0].human_friendly_message, content="Saved")
}

///|
test "interaction form scope is carried into the event" {
  let source = "root = Stack([Form(\"contact\", [email, send])])\nemail = Input(\"email\", \"Email\")\nsend = Button(\"Send\", Action([@ToAssistant(\"Send\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.type_text("email", "a@b.co")
  runtime.click("send")
  inspect(runtime.events().length(), content="1")
  let event = runtime.events()[0]
  inspect(event.form_name.unwrap_or(""), content="contact")
  let contact = event.form_state.get("contact").unwrap_or(OpenUiValue::Null)
  let email = interaction_test_field(contact, "email")
  inspect(interaction_test_field(email, "value").to_text(), content="a@b.co")
  inspect(
    interaction_test_field(email, "componentType").to_text(),
    content="input",
  )
}

///|
test "interaction page-level input writes top-level form state" {
  let source = "root = Stack([note, send])\nnote = Input(\"note\", \"Note\")\nsend = Button(\"Send\", Action([@ToAssistant(\"Send\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.type_text("note", "rush")
  runtime.click("send")
  let event = runtime.events()[0]
  inspect(event.form_name is None, content="true")
  let note = event.form_state.get("note").unwrap_or(OpenUiValue::Null)
  inspect(interaction_test_field(note, "value").to_text(), content="rush")
  inspect(
    interaction_test_field(note, "componentType").to_text(),
    content="input",
  )
}

///|
test "interaction binding writes state and page form state" {
  let source = "$query = \"\"\nroot = Stack([search, Text(\"You typed: \" + $query)])\nsearch = Input(\"search\", \"Search\", $query)\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.type_text("search", "late")
  inspect(runtime.state().get("$query").to_text(), content="late")
  inspect(runtime.events().length(), content="0")
}

///|
test "interaction custom action emits schema-ordered params" {
  let source = "root = Stack([copy, both])\ncopy = Button(\"Copy\", @CopyToClipboard(\"hello\"))\nboth = Button(\"Both\", Action([@CopyToClipboard(\"a b\"), @ToAssistant(\"Copied\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("copy")
  runtime.click("both")
  inspect(runtime.events().length(), content="3")
  inspect(runtime.events()[0].event_type, content="CopyToClipboard")
  inspect(runtime.events()[0].human_friendly_message, content="")
  inspect(
    runtime.events()[0].params
    .get("text")
    .unwrap_or(OpenUiValue::Null)
    .to_text(),
    content="hello",
  )
  inspect(runtime.events()[1].event_type, content="CopyToClipboard")
  inspect(
    runtime.events()[1].params
    .get("text")
    .unwrap_or(OpenUiValue::Null)
    .to_text(),
    content="a b",
  )
  inspect(runtime.events()[2].event_type, content="continue_conversation")
  inspect(runtime.events()[2].human_friendly_message, content="Copied")
}

///|
test "interaction assistant context and open-url event shapes" {
  let source = "root = Stack([save, zero, docs])\nsave = Button(\"Save\", Action([@ToAssistant(\"Save order\", {orderId: 42, tags: [\"rush\"]})]))\nzero = Button(\"Zero\", Action([@ToAssistant(\"Pick zero\", 0)]))\ndocs = Button(\"Docs\", @OpenUrl(\"https://openui.com\"))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("save")
  runtime.click("zero")
  runtime.click("docs")
  inspect(runtime.events().length(), content="3")
  inspect(
    runtime.events()[0].params
    .get("context")
    .unwrap_or(OpenUiValue::Null)
    .to_debug_text(),
    content="{orderId:42,tags:[\"rush\"]}",
  )
  inspect(
    runtime.events()[1].params
    .get("context")
    .unwrap_or(OpenUiValue::Null)
    .to_debug_text(),
    content="0",
  )
  inspect(runtime.events()[2].event_type, content="open_url")
  inspect(runtime.events()[2].human_friendly_message, content="")
  inspect(
    runtime.events()[2].params.get("url").unwrap_or(OpenUiValue::Null).to_text(),
    content="https://openui.com",
  )
  let value = runtime.events()[2].to_value()
  inspect(interaction_test_field(value, "type").to_text(), content="open_url")
  inspect(
    interaction_test_field(interaction_test_field(value, "params"), "url").to_text(),
    content="https://openui.com",
  )
}

///|
test "interaction dispatch actions share click execution and form scope" {
  let source = "$n = 1\n$m = 7\nroot = Stack([go])\ngo = Button(\"Go\", Action([@Set($n, 5), @ToAssistant(\"done\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.dispatch(
    OpenUiEvent::Action(OpenUiAction::Set("$m", OpenUiValue::Number(9.0))),
  )
  inspect(runtime.state().get("$m").to_debug_text(), content="9")
  runtime.dispatch(
    OpenUiEvent::Actions([
      OpenUiAction::Reset(["$m"]),
      OpenUiAction::Set("$n", OpenUiValue::Number(5.0)),
      OpenUiAction::ToAssistant("done", None),
    ]),
    form_name=Some("dispatched"),
  )
  inspect(runtime.state().get("$n").to_debug_text(), content="5")
  inspect(runtime.state().get("$m").to_debug_text(), content="7")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].human_friendly_message, content="done")
  inspect(runtime.events()[0].form_name.unwrap_or(""), content="dispatched")
}

///|
test "interaction dispatch input writes form field binding and reruns query" {
  let source = "$query = \"\"\nroot = Stack([Form(\"contact\", [search]), Metric(\"n\", @Count(lookup.rows))])\nsearch = Input(\"search\", \"Search\", $query)\nlookup = Query(\"find\", {q: $query}, {rows: []})\n"
  let tools = OpenUiToolRegistry::new()
  let empty : Map[String, OpenUiValue] = Map([])
  empty.set("rows", OpenUiValue::Array([]))
  tools.set_tool_result("find", OpenUiValue::Object(empty))
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  runtime.dispatch(OpenUiEvent::InputSet("$query", "late"))
  inspect(runtime.state().get("$query").to_text(), content="late")
  inspect(runtime.tool_calls().length(), content="2")
  inspect(
    interaction_test_field(runtime.tool_calls()[1].args, "q").to_text(),
    content="late",
  )
  runtime.dispatch(OpenUiEvent::Action(OpenUiAction::ToAssistant("send", None)))
  let contact = runtime.events()[0].form_state
    .get("contact")
    .unwrap_or(OpenUiValue::Null)
  let field = interaction_test_field(contact, "search")
  inspect(interaction_test_field(field, "value").to_text(), content="late")
  inspect(
    interaction_test_field(field, "componentType").to_text(),
    content="input",
  )
}

///|
test "interaction dispatch select reruns state-dependent queries" {
  let source = "$status = \"open\"\nroot = Stack([Metric(\"n\", @Count(tickets.rows))])\ntickets = Query(\"listTickets\", {status: $status}, {rows: []})\n"
  let tools = OpenUiToolRegistry::new()
  let opened : Map[String, OpenUiValue] = Map([])
  opened.set(
    "rows",
    OpenUiValue::Array([OpenUiValue::String("a"), OpenUiValue::String("b")]),
  )
  tools.set_tool_result("listTickets", OpenUiValue::Object(opened))
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  runtime.dispatch(OpenUiEvent::SelectSet("$status", "closed"))
  inspect(runtime.state().get("$status").to_text(), content="closed")
  inspect(runtime.tool_calls().length(), content="2")
  inspect(
    interaction_test_field(runtime.tool_calls()[1].args, "status").to_text(),
    content="closed",
  )
}

///|
test "interaction dispatch tab select reruns dependent queries" {
  let source = "$tab = \"overview\"\nroot = Stack([Metric(\"n\", @Count(rows.rows))])\nrows = Query(\"loadTab\", {tab: $tab}, {rows: []})\n"
  let tools = OpenUiToolRegistry::new()
  let data : Map[String, OpenUiValue] = Map([])
  data.set("rows", OpenUiValue::Array([OpenUiValue::String("forecast")]))
  tools.set_tool_result("loadTab", OpenUiValue::Object(data))
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  runtime.dispatch(OpenUiEvent::TabSelect("$tab", "forecast"))
  inspect(runtime.state().get("$tab").to_text(), content="forecast")
  inspect(runtime.tool_calls().length(), content="2")
  inspect(
    interaction_test_field(runtime.tool_calls()[1].args, "tab").to_text(),
    content="forecast",
  )
}

///|
test "interaction dispatch mutation handler and host events" {
  let source = "$title = \"Bug\"\nroot = Stack([create, copy, docs])\nnewTicket = Mutation(\"createTicket\", {title: $title})\ncreate = Button(\"Create\", Action([@Run(newTicket)]))\ncopy = Button(\"Copy\", @CopyToClipboard(\"ticket\"))\ndocs = Button(\"Docs\", @OpenUrl(\"https://openui.com\"))\n"
  let tools = OpenUiToolRegistry::new()
  tools.set_tool_handler("createTicket", args => {
    let fields : Map[String, OpenUiValue] = Map([])
    fields.set("id", OpenUiValue::Number(7.0))
    fields.set("title", interaction_test_field(args, "title"))
    Some(OpenUiValue::Object(fields))
  })
  let runtime = OpenUiInteractionRuntime::mount(
    interaction_test_parse(source),
    tools=Some(tools),
  )
  runtime.dispatch(OpenUiEvent::Action(OpenUiAction::Run("newTicket")))
  inspect(runtime.mutation_status("newTicket"), content="success")
  inspect(runtime.tool_calls().length(), content="1")
  inspect(
    interaction_test_field(runtime.tool_calls()[0].args, "title").to_text(),
    content="Bug",
  )
  runtime.dispatch(
    OpenUiEvent::Action(
      OpenUiAction::Custom("CopyToClipboard", [OpenUiValue::String("ticket")]),
    ),
  )
  runtime.dispatch(
    OpenUiEvent::Action(OpenUiAction::OpenUrl("https://openui.com")),
  )
  inspect(runtime.events().length(), content="2")
  inspect(runtime.events()[0].event_type, content="CopyToClipboard")
  inspect(runtime.events()[1].event_type, content="open_url")
}

///|
test "interaction validation tracks required email and form scope" {
  let source = "$email = \"\"\nroot = Stack([Form(\"signup\", [emailInput, send])])\nemailInput = Input(\"email\", \"Email\", $email, { required: true, email: true })\nsend = Button(\"Send\", Action([@ToAssistant(\"Submitted\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  inspect(runtime.field_error("emailInput").unwrap_or(""), content="required")
  inspect(runtime.field_valid("emailInput"), content="false")
  inspect(runtime.form_valid("signup"), content="false")
  inspect(runtime.page_valid(), content="true")
  let errors = runtime.validation_errors()
  inspect(errors.length(), content="1")
  inspect(errors[0].field_name, content="email")
  inspect(errors[0].form_name.unwrap_or(""), content="signup")
  runtime.type_text("emailInput", "nope")
  inspect(runtime.field_error("emailInput").unwrap_or(""), content="email")
  runtime.type_text("emailInput", "a@b.co")
  inspect(runtime.field_error("emailInput") is None, content="true")
  inspect(runtime.form_valid("signup"), content="true")
  runtime.type_text("emailInput", "")
  inspect(runtime.field_error("emailInput").unwrap_or(""), content="required")
}

///|
test "interaction validation dispatch input and first rule order" {
  let source = "root = Stack([Form(\"a\", [firstInput]), Form(\"b\", [secondInput, send])])\nfirstInput = Input(\"first\", \"First\", null, { minLength: 3, email: true })\nsecondInput = Input(\"second\", \"Second\", null, { email: true, minLength: 3 })\nsend = Button(\"Send\", Action([@ToAssistant(\"Sent\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  inspect(runtime.validation_errors().length(), content="0")
  runtime.type_text("firstInput", "ab")
  runtime.type_text("secondInput", "ab")
  inspect(runtime.field_error("firstInput").unwrap_or(""), content="minLength")
  inspect(runtime.field_error("secondInput").unwrap_or(""), content="email")
  let errors = runtime.validation_errors()
  inspect(errors.length(), content="2")
  inspect(errors[0].field_name, content="first")
  inspect(errors[1].field_name, content="second")
  runtime.dispatch(OpenUiEvent::InputSet("$second", "ab@c.de"))
  inspect(runtime.field_error("secondInput") is None, content="true")
  runtime.dispatch(OpenUiEvent::InputSet("$second", "x"))
  inspect(runtime.field_error("secondInput").unwrap_or(""), content="email")
}

///|
test "interaction validation page-level fields stay out of form scope" {
  let source = "root = Stack([note, send])\nnote = Input(\"note\", \"Note\", null, { numeric: true })\nsend = Button(\"Send\", Action([@ToAssistant(\"Page sent\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  inspect(runtime.page_valid(), content="true")
  runtime.type_text("note", "abc")
  inspect(runtime.field_error("note").unwrap_or(""), content="numeric")
  inspect(runtime.page_valid(), content="false")
  inspect(runtime.form_valid("signup"), content="true")
  runtime.click("send")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].event_type, content="continue_conversation")
  runtime.type_text("note", "12abc")
  inspect(runtime.page_valid(), content="true")
}

///|
test "interaction validation blocks form submit and allows it after fix" {
  let source = "$email = \"\"\nroot = Stack([Form(\"signup\", [emailInput, send])])\nemailInput = Input(\"email\", \"Email\", $email, { required: true, email: true })\nsend = Button(\"Send\", Action([@ToAssistant(\"Submitted\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("send")
  inspect(runtime.events().length(), content="0")
  let blocked = runtime.last_blocked_submit().unwrap()
  inspect(blocked.form_name, content="signup")
  inspect(blocked.message, content="Submitted")
  inspect(blocked.fields.length(), content="1")
  inspect(blocked.fields[0].field_name, content="email")
  inspect(blocked.fields[0].error.unwrap_or(""), content="required")
  runtime.type_text("emailInput", "nope")
  runtime.click("send")
  inspect(runtime.events().length(), content="0")
  inspect(runtime.blocked_submits().length(), content="2")
  inspect(
    runtime.last_blocked_submit().unwrap().fields[0].error.unwrap_or(""),
    content="email",
  )
  runtime.type_text("emailInput", "a@b.co")
  runtime.click("send")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].event_type, content="continue_conversation")
  inspect(runtime.events()[0].human_friendly_message, content="Submitted")
  inspect(runtime.blocked_submits().length(), content="0")
}

///|
test "interaction validation keeps non-submit actions in a blocked plan" {
  let source = "$email = \"\"\n$status = \"idle\"\nroot = Stack([Form(\"signup\", [emailInput, submitPlan])])\nemailInput = Input(\"email\", \"Email\", $email, { required: true, email: true })\nsubmitPlan = Button(\"Submit plan\", Action([@Set($status, \"saved\"), @CopyToClipboard(\"hi\"), @OpenUrl(\"https://openui.com\"), @ToAssistant(\"Submitted\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("submitPlan")
  inspect(runtime.events().length(), content="2")
  inspect(runtime.events()[0].event_type, content="CopyToClipboard")
  inspect(runtime.events()[1].event_type, content="open_url")
  inspect(runtime.state().get("$status").to_text(), content="saved")
  inspect(runtime.blocked_submits().length(), content="1")
  runtime.type_text("emailInput", "a@b.co")
  runtime.click("submitPlan")
  inspect(runtime.events().length(), content="5")
  inspect(runtime.events()[4].event_type, content="continue_conversation")
  inspect(runtime.events()[4].human_friendly_message, content="Submitted")
  inspect(runtime.blocked_submits().length(), content="0")
}

///|
test "interaction validation dispatch form action carries submit scope" {
  let source = "$email = \"\"\nroot = Stack([Form(\"signup\", [emailInput])])\nemailInput = Input(\"email\", \"Email\", $email, { required: true, email: true })\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.dispatch(
    OpenUiEvent::FormAction(
      "signup",
      OpenUiAction::ToAssistant("Dispatched", None),
    ),
  )
  inspect(runtime.events().length(), content="0")
  inspect(runtime.blocked_submits().length(), content="1")
  runtime.dispatch(OpenUiEvent::InputSet("$email", "a@b.co"))
  runtime.dispatch(
    OpenUiEvent::FormAction(
      "signup",
      OpenUiAction::ToAssistant("Dispatched", None),
    ),
  )
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].human_friendly_message, content="Dispatched")
}

///|
test "interaction validation gates default form submit buttons" {
  let source = "$email = \"\"\nroot = Form(\"signup\", [emailInput, send])\nemailInput = Input(\"email\", \"Email\", $email, { required: true, email: true })\nsend = Button(\"Send\")\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  runtime.click("send")
  inspect(runtime.events().length(), content="0")
  inspect(runtime.last_blocked_submit().unwrap().message, content="Send")
  runtime.type_text("emailInput", "a@b.co")
  runtime.click("send")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].event_type, content="continue_conversation")
  inspect(runtime.events()[0].human_friendly_message, content="Send")
}

///|
test "interaction validation sees an earlier set before submit" {
  let source = "$email = \"\"\nroot = Form(\"signup\", [emailInput, send])\nemailInput = Input(\"email\", \"Email\", $email, { required: true, email: true })\nsend = Button(\"Send\", Action([@Set($email, \"a@b.co\"), @ToAssistant(\"Submitted\")]))\n"
  let runtime = OpenUiInteractionRuntime::mount(interaction_test_parse(source))
  inspect(runtime.field_error("emailInput").unwrap_or(""), content="required")
  runtime.click("send")
  inspect(runtime.events().length(), content="1")
  inspect(runtime.events()[0].human_friendly_message, content="Submitted")
  inspect(runtime.blocked_submits().length(), content="0")
}
