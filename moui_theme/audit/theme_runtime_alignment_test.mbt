///|
test "runtime token alignment ties resolved source imports to design tokens" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let rows = @audit.runtime_token_alignment_report(preset)
    assert_true(rows.length() == @audit.official_token_anchor_count(preset))
    assert_true(@audit.runtime_token_alignment_count(preset) == rows.length())
    assert_true(@audit.runtime_token_alignment_gap_count(preset) > 0)
    assert_false(@audit.is_design_system_complete(preset))
    for item in rows {
      assert_true(item.official_token != "")
      let material_spacing_placeholder = preset == Material &&
        item.official_token == "--md-sys-spacing-*"
      if material_spacing_placeholder {
        assert_false(item.required)
      } else {
        assert_true(item.required)
      }
      if item.runtime_aligned {
        assert_true(item.source_imported)
        assert_true(item.source_value_resolved)
        assert_true(item.runtime_value_available)
        assert_true(item.expected_runtime_value == item.runtime_value)
      }
    }
  }
  guard @audit.runtime_token_alignment_for(Fluent, "colorNeutralForeground1")
    is Some(fluent_foreground) else {
    fail("expected Fluent foreground runtime alignment")
  }
  assert_true(fluent_foreground.runtime_aligned)
  assert_true(fluent_foreground.source_value_resolved)
  assert_true(fluent_foreground.runtime_value_available)
  assert_true(
    fluent_foreground.expected_runtime_value == fluent_foreground.runtime_value,
  )
  guard @audit.runtime_token_alignment_for(Fluent, "colorBrandBackground")
    is Some(fluent_brand) else {
    fail("expected Fluent brand runtime alignment")
  }
  assert_true(fluent_brand.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Fluent,
      "colorCompoundBrandBackground",
    )
    is Some(fluent_compound_brand) else {
    fail("expected Fluent compound brand runtime alignment")
  }
  assert_true(fluent_compound_brand.source_imported)
  assert_true(fluent_compound_brand.source_value_resolved)
  assert_true(fluent_compound_brand.runtime_value_available)
  assert_true(fluent_compound_brand.runtime_aligned)
  assert_fluent_preview_global_color_runtime_alignment(
    "red.primary", "rgba(0.8196078431372549,0.20392156862745098,0.2196078431372549,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "green.primary", "rgba(0.06274509803921569,0.48627450980392156,0.06274509803921569,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "lightGreen.primary", "rgba(0.07450980392156863,0.6313725490196078,0.054901960784313725,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "cranberry.primary", "rgba(0.7725490196078432,0.058823529411764705,0.12156862745098039,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "darkOrange.primary", "rgba(0.8549019607843137,0.23137254901960785,0.00392156862745098,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "orange.primary", "rgba(0.9686274509803922,0.38823529411764707,0.047058823529411764,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "yellow.primary", "rgba(0.9921568627450981,0.8901960784313725,0,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "marigold.primary", "rgba(0.9176470588235294,0.6392156862745098,0,1)",
  )
  assert_fluent_preview_global_color_runtime_alignment(
    "blue.primary", "rgba(0,0.47058823529411764,0.8313725490196079,1)",
  )
  guard @audit.runtime_token_alignment_for(
      Fluent,
      "ProgressBar.indicator.backgroundColor",
    )
    is Some(fluent_progress) else {
    fail("expected Fluent progress runtime alignment")
  }
  assert_true(fluent_progress.source_imported)
  assert_true(fluent_progress.source_value_resolved)
  assert_true(fluent_progress.runtime_value_available)
  assert_true(fluent_progress.runtime_aligned)
  assert_true(fluent_progress.status == ComponentMapped)
  assert_true(
    fluent_progress.moui_token == "DesignComponentTokens.progress.foreground",
  )
  guard @audit.runtime_token_alignment_for(Fluent, "colorNeutralBackground2")
    is Some(fluent_surface) else {
    fail("expected Fluent surface runtime alignment")
  }
  assert_true(fluent_surface.runtime_aligned)
  guard @audit.runtime_token_alignment_for(Fluent, "colorNeutralBackground3")
    is Some(fluent_surface_variant) else {
    fail("expected Fluent surface-variant runtime alignment")
  }
  assert_true(fluent_surface_variant.runtime_aligned)
  guard @audit.runtime_token_alignment_for(Fluent, "colorNeutralStroke1")
    is Some(fluent_outline) else {
    fail("expected Fluent outline runtime alignment")
  }
  assert_true(fluent_outline.runtime_aligned)
  guard @audit.runtime_token_alignment_for(Fluent, "colorNeutralForeground3")
    is Some(fluent_muted) else {
    fail("expected Fluent muted runtime alignment")
  }
  assert_true(fluent_muted.runtime_aligned)
  guard @audit.runtime_token_alignment_for(Fluent, "borderRadiusMedium")
    is Some(fluent_radius) else {
    fail("expected Fluent radius runtime alignment")
  }
  assert_true(fluent_radius.runtime_aligned)
  inspect(fluent_radius.runtime_value, content="4")
  guard @audit.runtime_token_alignment_for(Fluent, "fontSizeBase300")
    is Some(fluent_body_font_size) else {
    fail("expected Fluent body font-size runtime alignment")
  }
  assert_true(fluent_body_font_size.runtime_aligned)
  inspect(fluent_body_font_size.runtime_value, content="14")
  guard @audit.runtime_token_alignment_for(Fluent, "fontSizeBase500")
    is Some(fluent_title_font_size) else {
    fail("expected Fluent title font-size runtime alignment")
  }
  assert_true(fluent_title_font_size.source_value_resolved)
  assert_true(fluent_title_font_size.runtime_value_available)
  // Fluent 2 title maps to 20px (subtitle1), aligning with the resolved
  // runtime value from the design token set.
  assert_true(fluent_title_font_size.runtime_aligned)
  assert_true(fluent_title_font_size.status == PreviewMapped)
  inspect(fluent_title_font_size.expected_runtime_value, content="20")
  inspect(fluent_title_font_size.runtime_value, content="20")
  assert_fluent_preview_typography_runtime_alignment(
    "fontSizeBase100", "10", "12",
  )
  assert_fluent_preview_typography_runtime_alignment(
    "fontSizeBase400", "16", "14",
  )
  assert_fluent_preview_typography_runtime_alignment(
    "fontSizeBase600", "24", "20",
  )
  assert_fluent_preview_typography_runtime_alignment(
    "fontSizeHero700", "28", "20",
  )
  assert_fluent_preview_typography_runtime_alignment(
    "fontSizeHero800", "32", "20",
  )
  assert_fluent_preview_typography_runtime_alignment(
    "fontSizeHero900", "40", "20",
  )
  assert_fluent_preview_typography_runtime_alignment(
    "fontSizeHero1000", "68", "20",
  )
  assert_fluent_typography_destination_gap("lineHeightBase100", "14")
  assert_fluent_typography_destination_gap("lineHeightBase200", "16")
  assert_fluent_typography_destination_gap("lineHeightBase300", "20")
  assert_fluent_typography_destination_gap("lineHeightBase400", "22")
  assert_fluent_typography_destination_gap("lineHeightBase500", "28")
  assert_fluent_typography_destination_gap("lineHeightBase600", "32")
  assert_fluent_typography_destination_gap("lineHeightHero700", "36")
  assert_fluent_typography_destination_gap("lineHeightHero800", "40")
  assert_fluent_typography_destination_gap("lineHeightHero900", "52")
  assert_fluent_typography_destination_gap("lineHeightHero1000", "92")
  assert_fluent_preview_typography_runtime_alignment(
    "fontWeightMedium", "500", "600",
  )
  guard @audit.runtime_token_alignment_for(Fluent, "fontWeightSemibold")
    is Some(fluent_semibold) else {
    fail("expected Fluent semibold runtime alignment")
  }
  assert_true(fluent_semibold.runtime_aligned)
  inspect(fluent_semibold.runtime_value, content="600")
  assert_fluent_mapped_typography_runtime_alignment("fontWeightBold", "700")
  guard @audit.runtime_token_alignment_for(Fluent, "fontFamilyBase")
    is Some(fluent_family_base) else {
    fail("expected Fluent base font-family runtime alignment")
  }
  assert_true(fluent_family_base.source_value_resolved)
  assert_true(fluent_family_base.runtime_value_available)
  assert_false(fluent_family_base.runtime_aligned)
  assert_true(fluent_family_base.status == PreviewMapped)
  assert_true(fluent_family_base.expected_runtime_value.contains("Segoe UI"))
  inspect(fluent_family_base.runtime_value, content="system-ui")
  guard @audit.runtime_token_alignment_for(Fluent, "fontFamilyMonospace")
    is Some(fluent_family_monospace) else {
    fail("expected Fluent monospace font-family runtime alignment")
  }
  assert_true(
    fluent_family_monospace.expected_runtime_value.contains("Consolas"),
  )
  inspect(fluent_family_monospace.runtime_value, content="system-ui")
  guard @audit.runtime_token_alignment_for(Fluent, "fontFamilyNumeric")
    is Some(fluent_family_numeric) else {
    fail("expected Fluent numeric font-family runtime alignment")
  }
  assert_true(
    fluent_family_numeric.expected_runtime_value.contains("Bahnschrift"),
  )
  inspect(fluent_family_numeric.runtime_value, content="system-ui")
  assert_fluent_mapped_stroke_width_runtime_alignment("strokeWidthThin", "1")
  assert_fluent_mapped_stroke_width_runtime_alignment("strokeWidthThick", "2")
  assert_fluent_preview_stroke_width_runtime_alignment(
    "strokeWidthThicker", "3", "2",
  )
  assert_fluent_preview_stroke_width_runtime_alignment(
    "strokeWidthThickest", "4", "2",
  )
  guard @audit.runtime_token_alignment_for(Fluent, "spacingHorizontalM")
    is Some(fluent_spacing) else {
    fail("expected Fluent spacing runtime alignment")
  }
  assert_true(fluent_spacing.runtime_aligned)
  inspect(fluent_spacing.runtime_value, content="12")
  guard @audit.runtime_token_alignment_for(Fluent, "spacingHorizontalXL")
    is Some(fluent_spacing_xl) else {
    fail("expected Fluent extra-large spacing runtime alignment")
  }
  assert_true(fluent_spacing_xl.runtime_aligned)
  inspect(fluent_spacing_xl.runtime_value, content="20")
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingHorizontalNone", "0", "4",
  )
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingHorizontalXXS", "2", "4",
  )
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingHorizontalSNudge", "6", "8",
  )
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingHorizontalMNudge", "10", "12",
  )
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingHorizontalL", "16", "20",
  )
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingHorizontalXXL", "24", "32",
  )
  assert_fluent_mapped_spacing_runtime_alignment("spacingHorizontalXXXL", "32")
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingVerticalNone", "0", "4",
  )
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingVerticalXXS", "2", "4",
  )
  assert_fluent_mapped_spacing_runtime_alignment("spacingVerticalXS", "4")
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingVerticalSNudge", "6", "8",
  )
  assert_fluent_mapped_spacing_runtime_alignment("spacingVerticalS", "8")
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingVerticalMNudge", "10", "12",
  )
  assert_fluent_mapped_spacing_runtime_alignment("spacingVerticalM", "12")
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingVerticalL", "16", "20",
  )
  assert_fluent_mapped_spacing_runtime_alignment("spacingVerticalXL", "20")
  assert_fluent_preview_spacing_runtime_alignment(
    "spacingVerticalXXL", "24", "32",
  )
  assert_fluent_mapped_spacing_runtime_alignment("spacingVerticalXXXL", "32")
  guard @audit.runtime_token_alignment_for(Fluent, "borderRadiusCircular")
    is Some(fluent_radius_circular) else {
    fail("expected Fluent circular radius runtime alignment")
  }
  assert_true(fluent_radius_circular.source_value_resolved)
  assert_true(fluent_radius_circular.runtime_value_available)
  assert_false(fluent_radius_circular.runtime_aligned)
  assert_true(fluent_radius_circular.status == PreviewMapped)
  inspect(fluent_radius_circular.expected_runtime_value, content="10000")
  inspect(fluent_radius_circular.runtime_value, content="999")
  assert_fluent_preview_radius_runtime_alignment("borderRadiusNone", "0", "2")
  assert_fluent_preview_radius_runtime_alignment("borderRadiusLarge", "6", "8")
  assert_fluent_preview_radius_runtime_alignment(
    "borderRadius2XLarge", "12", "8",
  )
  assert_fluent_preview_radius_runtime_alignment(
    "borderRadius3XLarge", "16", "8",
  )
  assert_fluent_preview_radius_runtime_alignment(
    "borderRadius4XLarge", "24", "999",
  )
  assert_fluent_preview_radius_runtime_alignment(
    "borderRadius5XLarge", "32", "999",
  )
  assert_fluent_preview_radius_runtime_alignment(
    "borderRadius6XLarge", "40", "999",
  )
  guard @audit.runtime_token_alignment_for(Fluent, "durationUltraFast")
    is Some(fluent_duration_ultra_fast) else {
    fail("expected Fluent ultra-fast duration runtime alignment")
  }
  assert_true(fluent_duration_ultra_fast.source_value_resolved)
  assert_true(fluent_duration_ultra_fast.runtime_value_available)
  assert_false(fluent_duration_ultra_fast.runtime_aligned)
  assert_true(fluent_duration_ultra_fast.status == PreviewMapped)
  inspect(fluent_duration_ultra_fast.expected_runtime_value, content="50")
  inspect(fluent_duration_ultra_fast.runtime_value, content="100")
  guard @audit.runtime_token_alignment_for(Fluent, "durationFaster")
    is Some(fluent_duration_fast) else {
    fail("expected Fluent faster duration runtime alignment")
  }
  assert_true(fluent_duration_fast.runtime_aligned)
  assert_true(fluent_duration_fast.status == ThemeMapped)
  inspect(fluent_duration_fast.runtime_value, content="100")
  guard @audit.runtime_token_alignment_for(Fluent, "durationFast")
    is Some(fluent_duration_fast_preview) else {
    fail("expected Fluent fast duration runtime alignment")
  }
  assert_true(fluent_duration_fast_preview.source_value_resolved)
  assert_true(fluent_duration_fast_preview.runtime_value_available)
  assert_false(fluent_duration_fast_preview.runtime_aligned)
  assert_true(fluent_duration_fast_preview.status == PreviewMapped)
  inspect(fluent_duration_fast_preview.expected_runtime_value, content="150")
  inspect(fluent_duration_fast_preview.runtime_value, content="100")
  guard @audit.runtime_token_alignment_for(Fluent, "durationNormal")
    is Some(fluent_duration) else {
    fail("expected Fluent duration runtime alignment")
  }
  assert_true(fluent_duration.runtime_aligned)
  assert_true(fluent_duration.status == ThemeMapped)
  inspect(fluent_duration.runtime_value, content="150")
  guard @audit.runtime_token_alignment_for(Fluent, "durationGentle")
    is Some(fluent_duration_gentle) else {
    fail("expected Fluent gentle duration runtime alignment")
  }
  assert_true(fluent_duration_gentle.source_value_resolved)
  assert_true(fluent_duration_gentle.runtime_value_available)
  assert_false(fluent_duration_gentle.runtime_aligned)
  assert_true(fluent_duration_gentle.status == PreviewMapped)
  inspect(fluent_duration_gentle.expected_runtime_value, content="200")
  inspect(fluent_duration_gentle.runtime_value, content="150")
  guard @audit.runtime_token_alignment_for(Fluent, "durationSlow")
    is Some(fluent_duration_slow) else {
    fail("expected Fluent slow duration runtime alignment")
  }
  assert_true(fluent_duration_slow.runtime_aligned)
  assert_true(fluent_duration_slow.status == ThemeMapped)
  inspect(fluent_duration_slow.runtime_value, content="250")
  guard @audit.runtime_token_alignment_for(Fluent, "durationSlower")
    is Some(fluent_duration_slower) else {
    fail("expected Fluent slower duration runtime alignment")
  }
  assert_true(fluent_duration_slower.source_value_resolved)
  assert_true(fluent_duration_slower.runtime_value_available)
  assert_false(fluent_duration_slower.runtime_aligned)
  assert_true(fluent_duration_slower.status == PreviewMapped)
  inspect(fluent_duration_slower.expected_runtime_value, content="400")
  inspect(fluent_duration_slower.runtime_value, content="250")
  guard @audit.runtime_token_alignment_for(Fluent, "durationUltraSlow")
    is Some(fluent_duration_ultra_slow) else {
    fail("expected Fluent ultra-slow duration runtime alignment")
  }
  assert_true(fluent_duration_ultra_slow.source_value_resolved)
  assert_true(fluent_duration_ultra_slow.runtime_value_available)
  assert_false(fluent_duration_ultra_slow.runtime_aligned)
  assert_true(fluent_duration_ultra_slow.status == PreviewMapped)
  inspect(fluent_duration_ultra_slow.expected_runtime_value, content="500")
  inspect(fluent_duration_ultra_slow.runtime_value, content="250")
  assert_fluent_preview_curve_runtime_alignment(
    "curveAccelerateMax", "cubic-bezier(0.9,0.1,1,0.2)",
  )
  assert_fluent_preview_curve_runtime_alignment(
    "curveAccelerateMid", "cubic-bezier(1,0,1,1)",
  )
  assert_fluent_preview_curve_runtime_alignment(
    "curveAccelerateMin", "cubic-bezier(0.8,0,0.78,1)",
  )
  assert_fluent_preview_curve_runtime_alignment(
    "curveDecelerateMax", "cubic-bezier(0.1,0.9,0.2,1)",
  )
  assert_fluent_preview_curve_runtime_alignment(
    "curveDecelerateMid", "cubic-bezier(0,0,0,1)",
  )
  assert_fluent_preview_curve_runtime_alignment(
    "curveDecelerateMin", "cubic-bezier(0.33,0,0.1,1)",
  )
  assert_fluent_preview_curve_runtime_alignment(
    "curveEasyEaseMax", "cubic-bezier(0.8,0,0.2,1)",
  )
  guard @audit.runtime_token_alignment_for(Fluent, "curveEasyEase")
    is Some(fluent_curve) else {
    fail("expected Fluent curve runtime alignment row")
  }
  assert_true(fluent_curve.source_imported)
  assert_true(fluent_curve.source_value_resolved)
  assert_true(fluent_curve.runtime_value_available)
  assert_false(fluent_curve.runtime_aligned)
  assert_true(fluent_curve.status == PreviewMapped)
  inspect(
    fluent_curve.expected_runtime_value,
    content="cubic-bezier(0.33,0,0.67,1)",
  )
  inspect(fluent_curve.runtime_value, content="ease-in-out")
  assert_fluent_preview_curve_runtime_alignment(
    "curveLinear", "cubic-bezier(0,0,1,1)",
  )
  guard @audit.runtime_token_alignment_for(
      Fluent,
      "colorNeutralBackground1Hover",
    )
    is Some(fluent_hover) else {
    fail("expected Fluent hover runtime alignment row")
  }
  assert_false(fluent_hover.runtime_aligned)
  assert_true(fluent_hover.source_value_resolved)
  assert_true(fluent_hover.runtime_value_available)
  guard @audit.runtime_token_alignment_for(Material, "--md-sys-color-primary")
    is Some(material_primary) else {
    fail("expected Material primary runtime alignment row")
  }
  assert_true(material_primary.source_imported)
  assert_true(material_primary.source_value_resolved)
  assert_true(material_primary.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-color-on-primary",
    )
    is Some(material_on_primary) else {
    fail("expected Material on-primary runtime alignment row")
  }
  assert_true(material_on_primary.runtime_aligned)
  guard @audit.runtime_token_alignment_for(Material, "--md-sys-color-error")
    is Some(material_error) else {
    fail("expected Material error runtime alignment row")
  }
  assert_true(material_error.runtime_aligned)
  guard @audit.runtime_token_alignment_for(Material, "--md-sys-color-outline")
    is Some(material_outline) else {
    fail("expected Material outline runtime alignment row")
  }
  assert_true(material_outline.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-filled-button-container-color",
    )
    is Some(material_button_container) else {
    fail("expected Material filled-button container runtime alignment row")
  }
  assert_true(material_button_container.source_imported)
  assert_true(material_button_container.source_value_resolved)
  assert_true(material_button_container.runtime_value_available)
  assert_true(material_button_container.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-filled-button-label-text-color",
    )
    is Some(material_button_label) else {
    fail("expected Material filled-button label runtime alignment row")
  }
  assert_true(material_button_label.source_imported)
  assert_true(material_button_label.source_value_resolved)
  assert_true(material_button_label.runtime_value_available)
  assert_true(material_button_label.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-filled-button-pressed-state-layer-opacity",
    )
    is Some(material_button_pressed) else {
    fail("expected Material filled-button pressed runtime alignment row")
  }
  assert_true(material_button_pressed.source_imported)
  assert_true(material_button_pressed.source_value_resolved)
  assert_true(material_button_pressed.runtime_value_available)
  assert_true(material_button_pressed.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-typescale-body-medium-size",
    )
    is Some(material_body_size) else {
    fail("expected Material body type runtime alignment row")
  }
  assert_true(material_body_size.source_imported)
  assert_true(material_body_size.source_value_resolved)
  assert_true(material_body_size.runtime_value_available)
  assert_true(material_body_size.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-shape-corner-medium",
    )
    is Some(material_corner) else {
    fail("expected Material medium corner runtime alignment row")
  }
  assert_true(material_corner.source_imported)
  assert_true(material_corner.source_value_resolved)
  assert_true(material_corner.runtime_value_available)
  assert_true(material_corner.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-elevation-level1",
    )
    is Some(material_elevation) else {
    fail("expected Material level1 elevation runtime alignment row")
  }
  assert_true(material_elevation.source_imported)
  assert_true(material_elevation.source_value_resolved)
  assert_true(material_elevation.runtime_value_available)
  assert_true(material_elevation.runtime_aligned)
  inspect(material_elevation.runtime_value, content="1")
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-elevation-level3",
    )
    is Some(material_elevation_level3) else {
    fail("expected Material level3 elevation runtime alignment row")
  }
  assert_true(material_elevation_level3.source_imported)
  assert_true(material_elevation_level3.source_value_resolved)
  assert_true(material_elevation_level3.runtime_value_available)
  assert_true(material_elevation_level3.runtime_aligned)
  inspect(material_elevation_level3.runtime_value, content="6")
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-elevation-level5",
    )
    is Some(material_elevation_level5) else {
    fail("expected Material level5 elevation runtime alignment row")
  }
  assert_true(material_elevation_level5.source_imported)
  assert_true(material_elevation_level5.source_value_resolved)
  assert_true(material_elevation_level5.runtime_value_available)
  assert_true(material_elevation_level5.runtime_aligned)
  inspect(material_elevation_level5.runtime_value, content="12")
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-motion-duration-short4",
    )
    is Some(material_motion_short4) else {
    fail("expected Material short4 motion runtime alignment row")
  }
  assert_true(material_motion_short4.source_imported)
  assert_true(material_motion_short4.source_value_resolved)
  assert_true(material_motion_short4.runtime_value_available)
  assert_true(material_motion_short4.runtime_aligned)
  inspect(material_motion_short4.runtime_value, content="200")
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-motion-duration-medium2",
    )
    is Some(material_motion_medium2) else {
    fail("expected Material medium2 motion runtime alignment row")
  }
  assert_true(material_motion_medium2.source_imported)
  assert_true(material_motion_medium2.source_value_resolved)
  assert_true(material_motion_medium2.runtime_value_available)
  assert_true(material_motion_medium2.runtime_aligned)
  inspect(material_motion_medium2.runtime_value, content="300")
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-motion-duration-medium4",
    )
    is Some(material_motion_medium4) else {
    fail("expected Material medium4 motion runtime alignment row")
  }
  assert_true(material_motion_medium4.source_imported)
  assert_true(material_motion_medium4.source_value_resolved)
  assert_true(material_motion_medium4.runtime_value_available)
  assert_true(material_motion_medium4.runtime_aligned)
  inspect(material_motion_medium4.runtime_value, content="400")
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-sys-motion-easing-standard",
    )
    is Some(material_motion_easing) else {
    fail("expected Material standard easing runtime alignment row")
  }
  assert_true(material_motion_easing.source_imported)
  assert_true(material_motion_easing.source_value_resolved)
  assert_true(material_motion_easing.runtime_value_available)
  assert_false(material_motion_easing.runtime_aligned)
  assert_true(material_motion_easing.status == PreviewMapped)
  inspect(
    material_motion_easing.expected_runtime_value,
    content="cubic-bezier(0.2,0,0,1)",
  )
  inspect(material_motion_easing.runtime_value, content="ease-out")
  guard @audit.runtime_token_alignment_for(Material, "--md-sys-motion-*")
    is Some(material_motion) else {
    fail("expected Material motion runtime alignment row")
  }
  assert_true(material_motion.source_imported)
  assert_true(material_motion.source_value_resolved)
  assert_true(material_motion.runtime_value_available)
  assert_true(material_motion.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-linear-progress-active-indicator-color",
    )
    is Some(material_progress) else {
    fail("expected Material progress runtime alignment row")
  }
  assert_true(material_progress.source_imported)
  assert_true(material_progress.source_value_resolved)
  assert_true(material_progress.runtime_value_available)
  assert_true(material_progress.runtime_aligned)
  guard @audit.runtime_token_alignment_for(
      Material,
      "--md-menu-container-color",
    )
    is Some(material_menu) else {
    fail("expected Material menu runtime alignment row")
  }
  assert_true(material_menu.source_imported)
  assert_true(material_menu.source_value_resolved)
  assert_true(material_menu.runtime_value_available)
  assert_true(material_menu.runtime_aligned)
  guard @audit.runtime_token_alignment_for(Material, "--md-sys-spacing-*")
    is Some(material_spacing) else {
    fail("expected Material spacing runtime alignment gap")
  }
  assert_false(material_spacing.source_imported)
  assert_false(material_spacing.required)
  assert_false(material_spacing.runtime_aligned)
}

///|
