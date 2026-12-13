///|
test "static OpenUI response renders reference components" {
  let harness = @test_support.WidgetHarness::from_program(
    program=@app.program_static(),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("OpenUI Revenue Desk"))
  assert_true(harness.has_text("Open pipeline"))
  assert_true(harness.has_text("Ada Lovelace"))
  assert_true(harness.has_text("Mon"))
  assert_true(harness.has_text("Prioritize"))
  assert_true(harness.has_text("Reset priority"))
}

///|
test "OpenUI button action updates host state" {
  let model = @app.static_model()
  assert_eq(@app.state_value(model, "$priority").to_text(), "all")
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::simple(
      init=model,
      update=@app.update,
      view=@app.view,
    ),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("Priority: all"))
  harness.tap_text("Prioritize")
  assert_eq(@app.state_value(model, "$priority").to_text(), "high")
  assert_true(harness.has_text("Priority: high"))
}

///|
test "OpenUI tabs switch through the bound state store" {
  let harness = @test_support.WidgetHarness::from_program(
    program=@app.program_static(),
    width=1100.0,
    height=900.0,
  )
  assert_true(harness.has_text("Q1") == false)
  harness.tap_text("Forecast")
  assert_true(harness.has_text("Q1"))
}
