///|
pub(all) enum RenderMsg {
  Ui(OpenUiEvent)
}

///|
fn render_update(
  model : Int32,
  message : RenderMsg,
  renderer : OpenUiRenderer,
) -> Int32 {
  match message {
    Ui(event) => {
      renderer.apply_event(event)
      model + 1
    }
  }
}

///|
fn render_program(
  source : String,
  renderer : OpenUiRenderer,
) -> @moui.Program[Int32, RenderMsg] {
  let program = parse(source)
  @moui.Program::simple(
    init=0,
    update=(model, message) => render_update(model, message, renderer),
    view=model => {
      @views.column(
        [
          @views.text("Events: \{model}"),
          render(program, event => Ui(event), state=Some(renderer.state())),
        ],
        spacing=8.0,
      )
    },
  )
}

///|
fn commands_contain(
  commands : Array[@core.DrawCommand],
  needle : String,
) -> Bool {
  commands.any(command => {
    command is DrawText({ text: value, .. }) && value.contains(needle)
  })
}

///|
test "default components map to MoUI views" {
  let source = "$tab = \"a\"\nroot = Stack([head, card, table, chart, actions], \"column\")\nhead = Text(\"Revenue\", \"heading\")\ncard = Card(\"Summary\", [Metric(\"Open\", 3), Tag(\"fresh\", \"green\")])\ntable = Table([Col(\"Name\", [\"Ada\", \"Linus\"]), Col(\"Score\", [42, 51])])\nchart = BarChart([\"Mon\", \"Tue\"], [3, 7])\nactions = Buttons([Button(\"Save\", @ToAssistant(\"Save\"), \"primary\"), Button(\"Cancel\")])\n"
  let renderer = OpenUiRenderer::new()
  let harness = @test_support.WidgetHarness::from_program(
    program=render_program(source, renderer),
    width=760.0,
    height=960.0,
  )
  assert_true(harness.has_text("Revenue"))
  assert_true(harness.has_text("Summary"))
  assert_true(harness.has_text("Open"))
  assert_true(harness.has_text("fresh"))
  assert_true(harness.has_text("Name"))
  assert_true(harness.has_text("Ada"))
  assert_true(harness.has_text("42"))
  assert_true(harness.has_text("Mon"))
  assert_true(harness.has_text("3"))
  assert_true(harness.has_text("Save"))
  assert_true(harness.has_text("Cancel"))
}

///|
test "button action dispatches and updates the host model" {
  let source = "root = Stack([Button(\"Save\", @ToAssistant(\"Save order\"), \"primary\")])\n"
  let renderer = OpenUiRenderer::new()
  let harness = @test_support.WidgetHarness::from_program(
    program=render_program(source, renderer),
    width=520.0,
    height=420.0,
  )
  assert_true(harness.has_text("Events: 0"))
  harness.tap_text("Save")
  assert_true(harness.has_text("Events: 1"))
}

///|
test "form buttons dispatch scoped action events" {
  let source = "root = Stack([Form(\"signup\", [Button(\"Submit\", @ToAssistant(\"Submit\"))])])\n"
  let program = parse(source)
  let seen : Ref[Array[OpenUiEvent]] = Ref([])
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=0,
      update=(model, message) => {
        match message {
          Ui(event) => {
            seen.val.push(event)
            model + 1
          }
        }
      },
      view=model => {
        @views.column(
          [@views.text("Events: \{model}"), render(program, event => Ui(event))],
          spacing=8.0,
        )
      },
    ),
    width=520.0,
    height=420.0,
  )
  harness.tap_text("Submit")
  match seen.val[0] {
    FormAction(scope, action) => {
      inspect(scope, content="signup")
      inspect(action.name(), content="ToAssistant")
    }
    _ => fail("expected a form-scoped action event")
  }
}

///|
test "tabs select state and render the selected child" {
  let source = "$tab = \"a\"\nroot = Stack([tabs])\ntabs = Tabs([TabItem(\"a\", \"A\", [Text(\"Alpha\")]), TabItem(\"b\", \"B\", [Text(\"Beta\")])], $tab)\n"
  let renderer = OpenUiRenderer::new()
  let harness = @test_support.WidgetHarness::from_program(
    program=render_program(source, renderer),
    width=640.0,
    height=640.0,
  )
  assert_true(harness.has_text("Alpha"))
  harness.tap_text("B")
  assert_true(harness.has_text("Beta"))
  assert_false(harness.has_text("Alpha"))
  assert_eq(renderer.state().get("$tab").to_text(), "b")
}

///|
test "input and select events write through the state store" {
  let renderer = OpenUiRenderer::new()
  renderer.apply_event(OpenUiEvent::InputSet("$query", "late"))
  renderer.apply_event(OpenUiEvent::SelectSet("$speed", "fast"))
  assert_eq(renderer.state().get("$query").to_text(), "late")
  assert_eq(renderer.state().get("$speed").to_text(), "fast")
  renderer.apply_event(
    OpenUiEvent::Action(
      OpenUiAction::Set("$speed", OpenUiValue::String("slow")),
    ),
  )
  assert_eq(renderer.state().get("$speed").to_text(), "slow")
}

///|
test "input renders current store value and dispatches binding updates" {
  let source = "$query = \"late\"\nroot = Stack([Input(\"query\", \"Search\", \"text\", $query), Select(\"speed\", [SelectItem(\"fast\", \"Fast\"), SelectItem(\"slow\", \"Slow\")], $speed)])\n"
  let renderer = OpenUiRenderer::new()
  let program = parse(source)
  let _ = program.evaluate(state=Some(renderer.state()))
  let harness = @test_support.WidgetHarness::from_program(
    program=render_program(source, renderer),
    width=720.0,
    height=640.0,
  )
  assert_true(harness.has_text("Search"))
  assert_true(harness.has_text("Fast"))
  assert_true(harness.has_text("Slow"))
  harness.tap_text("Fast")
  assert_eq(renderer.state().get("$speed").to_text(), "fast")
}

///|
test "unknown root renders a compact diagnostic instead of crashing" {
  let source = "root = Missing(\"x\")\n"
  let renderer = OpenUiRenderer::new()
  let program = parse(source)
  let view = render(program, event => Ui(event), state=Some(renderer.state()))
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(init=0, update=(model, _msg) => model, view=_ =>
      view),
    width=520.0,
    height=320.0,
  )
  assert_true(commands_contain(harness.commands(), "unknown-component"))
}

///|
test "no root without fallback reports a fatal diagnostic card" {
  let renderer = OpenUiRenderer::new()
  let program = parse("only = Text(\"not an entry\")\n")
  let view = render(program, event => Ui(event), state=Some(renderer.state()))
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(init=0, update=(model, _msg) => model, view=_ =>
      view),
    width=520.0,
    height=320.0,
  )
  assert_true(commands_contain(harness.commands(), "no-root"))
}
