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
test "modern preview renders the Astryx-style component catalog" {
  let model = @app.preview_model(
    @app.PreviewPreset::Modern,
    false,
    @app.PreviewDensity::Standard,
  )
  let runtime = @runtime.new_program_with_dimensions(
    program=@app.preview_program_with_size(model, 1080.0, 3200.0),
    width=1080.0,
    height=3200.0,
    environment=@moui.Environment::neutral().with_theme_spec(
      @views.desktop_theme_spec(),
    ),
  )
  let commands = runtime.draw_commands()
  for
    label in [
      "MoUI", "Components", "Browse the library", "Install core library", "View examples",
      "Desktop", "Modern", "Light", "Dark", "Compact", "Standard", "Comfort",
    ] {
    assert_true(@test_support.widget_has_text(commands, label))
  }
  let sections = [
    "Action", "Container", "Content", "Feedback & Status", "Form Controls", "Layout",
    "Navigation", "Overlay", "Table & List",
  ]
  let mut previous_y = -1.0
  for section in sections {
    guard @test_support.widget_text_frame(commands, section) is Some(frame) else {
      fail("missing catalog section: " + section)
    }
    assert_true(frame.origin.y > previous_y)
    previous_y = frame.origin.y
  }
  for
    label in [
      "Button", "Button group", "Segmented control", "Primary", "Secondary", "Ghost",
      "Destructive", "Text field", "Service name", "gateway-prod", "Picker", "Environment",
      "Choice controls", "Auto-publish", "Notifications", "Email", "Push", "Tabs",
      "Overview", "Activity", "Settings", "Breadcrumb", "Menu bar", "Dialog", "Publish component",
      "Publish", "Cancel", "Command menu", "Copy install command", "Tooltip", "Copy path",
      "Copied to clipboard", "Table", "Selectable list", "Tokens", "Metadata list",
      "Radius", "Card", "Surface", "Page shell", "Typography", "Helper text", "Icons",
      "Responsive grid", "Spacing scale", "Divider", "Progress", "Bundle size", "Slider",
      "Volume", "Status badges", "Stable", "Beta", "Paused", "Error",
    ] {
    assert_true(@test_support.widget_has_text(commands, label))
  }
  for
    old_dashboard_label in [
      "Nimbus Console", "Telemetry", "Deployments", "Publish changes", "KPI",
    ] {
    assert_false(@test_support.widget_has_text(commands, old_dashboard_label))
  }
  let first_row = ["Button", "Button group", "Segmented control"]
  let baseline_y = match
    @test_support.widget_text_frame(commands, first_row[0]) {
    Some(first) => first.origin.y
    None => fail("missing first-row card title: " + first_row[0])
  }
  let mut previous_x = -1.0
  for label in first_row {
    let frame = match @test_support.widget_text_frame(commands, label) {
      Some(frame) => frame
      None => fail("missing first-row card title: " + label)
    }
    assert_true(frame.origin.x > previous_x)
    previous_x = frame.origin.x
    assert_eq(frame.origin.y, baseline_y)
  }
  guard @test_support.widget_text_frame(commands, "Button") is Some(first) else {
    fail("missing Button card title")
  }
  guard @test_support.widget_text_frame(commands, "Button group")
    is Some(second) else {
    fail("missing Button group card title")
  }
  guard @test_support.widget_text_frame(commands, "Segmented control")
    is Some(third) else {
    fail("missing Segmented control card title")
  }
  let first_gap = second.origin.x - first.origin.x
  let second_gap = third.origin.x - second.origin.x
  assert_true(first_gap >= 300.0)
  assert_true(second_gap >= 300.0)
  assert_true(first_gap <= 340.0)
  assert_true(second_gap <= 340.0)
  for
    (title, description) in [
      ("Button", "Solid primary, muted secondary, ghost"),
      ("Button group", "Compact actions share a neutral track"),
      ("Segmented control", "Raised selection on an inset track"),
    ] {
    guard @test_support.widget_text_frame(commands, title) is Some(title_frame) else {
      fail("missing card title: " + title)
    }
    guard @test_support.widget_text_frame(commands, description)
      is Some(description_frame) else {
      fail("missing card description: " + description)
    }
    assert_eq(description_frame.origin.x, title_frame.origin.x)
  }
  guard @test_support.widget_text_frame(commands, "Install core library")
    is Some(cta_frame) else {
    fail("missing hero primary action")
  }
  guard @test_support.widget_text_frame(commands, "Action")
    is Some(action_frame) else {
    fail("missing Action section heading")
  }
  let mut has_hero_divider = false
  for command in commands {
    match command {
      @core.DrawCommand::FillRect(rect, _) =>
        if rect.origin.y > cta_frame.origin.y + cta_frame.size.height &&
          rect.origin.y < action_frame.origin.y &&
          rect.size.width >= 900.0 &&
          rect.size.height <= 2.0 {
          has_hero_divider = true
        }
      _ => ()
    }
  }
  assert_true(has_hero_divider)
}

///|
test "modern preview densities keep the catalog usable in the viewport" {
  for
    density in [
      @app.PreviewDensity::Compact,
      @app.PreviewDensity::Standard,
      @app.PreviewDensity::Comfortable,
    ] {
    let model = @app.preview_model(@app.PreviewPreset::Modern, false, density)
    let runtime = @runtime.new_program_with_dimensions(
      program=@app.preview_program_with_size(model, 1080.0, 820.0),
      width=1080.0,
      height=820.0,
      environment=@moui.Environment::neutral().with_theme_spec(
        @views.desktop_theme_spec(),
      ),
    )
    let commands = runtime.draw_commands()
    for
      label in [
        "Browse the library", "Install core library", "View examples", "Primary",
        "Secondary",
      ] {
      guard @test_support.widget_text_frame(commands, label) is Some(frame) else {
        fail("missing preview label: " + label)
      }
      assert_true(frame.origin.x >= 0.0)
      assert_true(frame.origin.y >= 0.0)
      assert_true(frame.origin.x + frame.size.width <= 1080.0)
      assert_true(frame.origin.y + frame.size.height <= 820.0)
    }
    let theme = match density {
      @app.PreviewDensity::Compact =>
        @modern.light_theme(density=@modern.ModernDensity::Compact)
      @app.PreviewDensity::Standard =>
        @modern.light_theme(density=@modern.ModernDensity::Standard)
      @app.PreviewDensity::Comfortable =>
        @modern.light_theme(density=@modern.ModernDensity::Comfortable)
    }
    let expected_control_height = match density {
      @app.PreviewDensity::Compact => 28.0
      @app.PreviewDensity::Standard => 32.0
      @app.PreviewDensity::Comfortable => 36.0
    }
    let expected_card_padding = match density {
      @app.PreviewDensity::Compact => 10.0
      @app.PreviewDensity::Standard => 12.0
      @app.PreviewDensity::Comfortable => 16.0
    }
    assert_eq(theme.layout_scale.control_height, expected_control_height)
    assert_eq(theme.layout_scale.card_padding, expected_card_padding)
    assert_eq(theme.radius_scale.md, 10.0)
    assert_eq(theme.radius_scale.lg, 12.0)
    assert_eq(@modern.page_radius(), 28.0)
  }
}

///|
test "modern preview card captions stay complete across densities" {
  let descriptions = [
    "Solid primary, muted secondary, ghost", "Compact actions share a neutral track",
    "Raised selection on an inset track", "A quiet bordered surface", "A 12 px corner and 1 px border",
    "One calm popover surface", "A library inside a 28 px page", "A calm hierarchy",
    "Guidance stays near the control", "A 16 px glyph beside its label", "Low, flat tracks with accent fill",
    "A compact control with a quiet track", "Pale semantic fills, no heavy borders",
    "Surface fill and a 1 px border", "Selected value above a compact menu", "Checkbox, switch, and radio rhythm",
    "A 300 px minimum column", "4 / 8 / 12 / 16 / 24", "A quiet boundary between groups",
    "A 2 px accent route indicator", "A compact trail back to the library", "Quiet text menus with an active route",
    "Popover surface, restrained actions", "32 px rows in a low-elevation panel",
    "A single quiet label near its anchor", "A compact 32 px row rhythm", "Rows keep identity and selection",
    "Label and value rows share one surface",
  ]
  for
    density in [
      @app.PreviewDensity::Compact,
      @app.PreviewDensity::Standard,
      @app.PreviewDensity::Comfortable,
    ] {
    let model = @app.preview_model(@app.PreviewPreset::Modern, false, density)
    let runtime = @runtime.new_program_with_dimensions(
      program=@app.preview_program_with_size(model, 1080.0, 3200.0),
      width=1080.0,
      height=3200.0,
      environment=@moui.Environment::neutral().with_theme_spec(
        @views.desktop_theme_spec(),
      ),
    )
    let commands = runtime.draw_commands()
    for description in descriptions {
      assert_true(@test_support.widget_has_text(commands, description))
    }
    for
      specimen in [
        "Body copy reads at 14 / 20.", "One sentence explains the next step.", "Focus uses the accent-muted ring.",
      ] {
      assert_true(@test_support.widget_has_text(commands, specimen))
    }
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
