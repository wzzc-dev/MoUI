///|
test "gallery view renders the desktop specimen sections" {
  let runtime = @runtime.new_program_with_dimensions(
    program=@app.program(),
    width=1040.0,
    height=780.0,
    environment=@moui.Environment::neutral().with_theme_spec(
      @views.desktop_theme_spec(),
    ),
  )
  let commands = runtime.draw_commands()
  assert_true(@test_support.widget_has_text(commands, "MoUI Gallery"))
  assert_true(@test_support.widget_has_text(commands, "Typography"))
  assert_true(@test_support.widget_has_text(commands, "Buttons"))
  assert_true(@test_support.widget_has_text(commands, "Form"))
  assert_true(@test_support.widget_has_text(commands, "Active users"))
  assert_true(@test_support.widget_has_text(commands, "Surfaces and elevation"))
}

///|
test "gallery update keeps control state" {
  let model = @app.Model::new()
    .update(@app.SetDark(true))
    .update(@app.SetServiceName("worker"))
    .update(@app.SetVolume(30.0))
    .update(@app.SetNotifications(false))
  assert_true(model.dark)
  assert_eq(model.service_name, "worker")
  assert_eq(model.volume, 30.0)
  assert_false(model.notifications)
}

///|
test "gallery dark program still renders the header" {
  let runtime = @runtime.new_program_with_dimensions(
    program=@app.program_with_model(
      @app.Model::new().update(@app.SetDark(true)),
    ),
    width=1040.0,
    height=780.0,
    environment=@moui.Environment::neutral().with_theme_spec(
      @views.desktop_theme_spec(),
    ),
  )
  assert_true(
    @test_support.widget_has_text(runtime.draw_commands(), "MoUI Gallery"),
  )
}

///|
test "modern preview scene covers the core control patterns" {
  let model = @app.preview_model(
    @app.PreviewPreset::Modern,
    false,
    @app.PreviewDensity::Standard,
  )
  let runtime = @runtime.new_program_with_dimensions(
    program=@app.preview_program_with_model(model),
    width=1080.0,
    height=820.0,
    environment=@moui.Environment::neutral().with_theme_spec(
      @views.desktop_theme_spec(),
    ),
  )
  let commands = runtime.draw_commands()
  assert_true(@test_support.widget_has_text(commands, "Nimbus Console"))
  assert_true(@test_support.widget_has_text(commands, "Desktop"))
  assert_true(@test_support.widget_has_text(commands, "Modern"))
  assert_true(@test_support.widget_has_text(commands, "Light"))
  assert_true(@test_support.widget_has_text(commands, "Dark"))
  assert_true(@test_support.widget_has_text(commands, "Compact"))
  assert_true(@test_support.widget_has_text(commands, "Standard"))
  assert_true(@test_support.widget_has_text(commands, "Comfort"))
  assert_true(@test_support.widget_has_text(commands, "Actions"))
  assert_true(@test_support.widget_has_text(commands, "Primary"))
  assert_true(@test_support.widget_has_text(commands, "Tonal"))
  assert_true(@test_support.widget_has_text(commands, "Outline"))
  assert_true(@test_support.widget_has_text(commands, "Ghost"))
  assert_true(@test_support.widget_has_text(commands, "Disabled"))
  assert_true(@test_support.widget_has_text(commands, "Fields"))
  assert_true(@test_support.widget_has_text(commands, "gateway-prod"))
  assert_true(@test_support.widget_has_text(commands, "api-gateway"))
  assert_true(@test_support.widget_has_text(commands, "Selection"))
  assert_true(@test_support.widget_has_text(commands, "Telemetry"))
  assert_true(@test_support.widget_has_text(commands, "Notifications"))
  assert_true(@test_support.widget_has_text(commands, "Email"))
  assert_true(@test_support.widget_has_text(commands, "Push"))
  assert_true(@test_support.widget_has_text(commands, "Overview"))
  assert_true(@test_support.widget_has_text(commands, "Activity"))
  assert_true(@test_support.widget_has_text(commands, "Settings"))
  assert_true(@test_support.widget_has_text(commands, "Deployments"))
  assert_true(@test_support.widget_has_text(commands, "Publish changes"))
  assert_true(@test_support.widget_has_text(commands, "Menu & popover"))
  assert_true(@test_support.widget_has_text(commands, "Progress & focus"))
  assert_true(@test_support.widget_has_text(commands, "Rollout"))
  assert_true(@test_support.widget_has_text(commands, "Focused sample"))
  assert_true(@test_support.widget_has_text(commands, "2 px focus ring"))
}

///|
test "modern preview densities keep key controls in the viewport" {
  for
    density in [
      @app.PreviewDensity::Compact,
      @app.PreviewDensity::Standard,
      @app.PreviewDensity::Comfortable,
    ] {
    let model = @app.preview_model(@app.PreviewPreset::Modern, false, density)
    let runtime = @runtime.new_program_with_dimensions(
      program=@app.preview_program_with_model(model),
      width=1080.0,
      height=820.0,
      environment=@moui.Environment::neutral().with_theme_spec(
        @views.desktop_theme_spec(),
      ),
    )
    let commands = runtime.draw_commands()
    for label in ["Primary", "Publish changes", "Publish", "Focused sample"] {
      guard @test_support.widget_text_frame(commands, label) is Some(frame) else {
        fail("missing preview label: " + label)
      }
      assert_true(frame.origin.x >= 0.0)
      assert_true(frame.origin.y >= 0.0)
      assert_true(frame.origin.x + frame.size.width <= 1080.0)
      assert_true(frame.origin.y + frame.size.height <= 820.0)
    }
    let card_padding = match density {
      @app.PreviewDensity::Compact =>
        @modern.light_theme(density=@modern.ModernDensity::Compact).layout_scale.card_padding
      @app.PreviewDensity::Standard =>
        @modern.light_theme(density=@modern.ModernDensity::Standard).layout_scale.card_padding
      @app.PreviewDensity::Comfortable =>
        @modern.light_theme(density=@modern.ModernDensity::Comfortable).layout_scale.card_padding
    }
    guard @test_support.widget_text_frame(commands, "Actions") is Some(actions) else {
      fail("missing Actions card title")
    }
    guard @test_support.widget_text_frame(commands, "v1.4") is Some(version) else {
      fail("missing Actions version tag")
    }
    let actions_inner_right = actions.origin.x + 376.0 - card_padding * 2.0
    assert_true(
      version.origin.x + version.size.width + 9.0 <= actions_inner_right,
    )
  }
}

///|
test "modern preview controls update preset density and scheme" {
  let model = @app.PreviewModel::new()
    .update(@app.SetPreset(@app.PreviewPreset::Desktop))
    .update(@app.SetDark(true))
    .update(@app.SetDensity(@app.PreviewDensity::Comfortable))
    .update(@app.SetTab("activity"))
    .update(@app.SetPicker("worker"))
    .update(@app.SetPickerExpanded(true))
  assert_eq(model.preset, @app.PreviewPreset::Desktop)
  assert_true(model.dark)
  assert_eq(model.density, @app.PreviewDensity::Comfortable)
  assert_eq(model.selected_tab, "activity")
  assert_eq(model.picker_selected, "worker")
  assert_true(model.picker_expanded)
}

///|
test "official gallery program remains on the Desktop baseline" {
  let model = @app.Model::new()
  assert_false(model.dark)
  assert_eq(model.service_name, "api-gateway")
  let runtime = @runtime.new_program_with_dimensions(
    program=@app.program_with_model(model),
    width=1080.0,
    height=820.0,
    environment=@moui.Environment::neutral().with_theme_spec(
      @views.desktop_theme_spec(),
    ),
  )
  let commands = runtime.draw_commands()
  assert_true(@test_support.widget_has_text(commands, "MoUI Gallery"))
  assert_true(
    @test_support.widget_has_text(
      commands, "Desktop preset · 14 px body · 32 px controls · layered elevation",
    ),
  )
  assert_false(@test_support.widget_has_text(commands, "Modern preview"))
}
