///|
test "design system tokens generate existing theme presets" {
  let material_tokens = @common.DesignPreset::Material.tokens()
  let material_theme = @common.DesignPreset::Material.theme()
  assert_true(material_tokens.to_theme() == material_theme)
  assert_true(material_tokens.palette.primary == material_theme.palette.primary)
  assert_true(
    material_tokens.components.button.primary.radius ==
    material_tokens.radius.md,
  )
  inspect(material_tokens.typography.body.size, content="14")
  inspect(material_tokens.radius.md, content="12")
  inspect(material_tokens.motion.fast_ms, content="200")
  inspect(material_tokens.motion.normal_ms, content="300")
  inspect(material_tokens.motion.slow_ms, content="400")
  assert_true(
    material_tokens.components.text_field.focused.border ==
    material_tokens.palette.focus,
  )
  assert_true(
    material_tokens.components.text_field.font ==
    material_tokens.typography.body,
  )
  assert_true(
    material_tokens.components.text_field.core_style().font ==
    material_tokens.typography.body,
  )
  assert_true(
    material_tokens.components.choice_control.selected_color ==
    material_tokens.palette.primary,
  )
  assert_true(
    material_tokens.components.progress.foreground ==
    material_tokens.palette.primary,
  )
  assert_true(
    material_tokens.components.slider.thumb_color ==
    material_tokens.palette.primary,
  )
  assert_true(
    material_tokens.components.picker.foreground ==
    material_tokens.palette.foreground,
  )
  assert_true(
    material_tokens.components.picker.background.fallback_color() ==
    @core.Color::rgba(r=243.0 / 255.0, g=237.0 / 255.0, b=247.0 / 255.0),
  )
  assert_true(
    material_tokens.components.date_picker.radius == material_tokens.radius.md,
  )
  assert_true(
    material_tokens.components.feedback.success.foreground ==
    material_tokens.palette.success,
  )
  assert_true(
    material_tokens.components.badge.danger.background ==
    material_tokens.palette.danger,
  )
  assert_true(
    material_tokens.components.form_validation.foreground ==
    material_tokens.palette.danger,
  )
  assert_true(
    material_tokens.components.progress.core_style().foreground ==
    material_tokens.palette.primary,
  )
  assert_true(
    material_tokens.components.feedback.core_style().success.foreground ==
    material_tokens.palette.success,
  )
  assert_true(
    material_tokens.components.badge.core_style().danger.background ==
    material_tokens.palette.danger,
  )
  assert_true(
    material_tokens.components.form_validation.core_style().border ==
    material_tokens.palette.danger.multiply_alpha(0.72),
  )
  assert_true(
    material_tokens.to_theme().palette.success ==
    material_tokens.palette.success,
  )
  assert_true(
    material_tokens.to_theme().palette.danger == material_tokens.palette.danger,
  )
}

///|
test "design system tokens carry density and variant adapters" {
  let compact = @common.DesignPreset::Material.tokens(density=Compact)
  let comfortable = @common.DesignPreset::Material.tokens(density=Comfortable)
  assert_true(compact.spacing.sm < comfortable.spacing.sm)
  inspect(compact.density.label(), content="compact")
  let high_contrast = @common.DesignPreset::Fluent.tokens_for_variant(
    variant=SchemeHighContrast,
    system_scheme=Dark,
  )
  assert_true(high_contrast.variant == SchemeHighContrast)
  assert_true(high_contrast.scheme == Dark)
  assert_true(high_contrast.palette.outline == @core.Color::white())
  inspect(high_contrast.motion.normal_ms, content="0")
  let system = @common.DesignPreset::Material.tokens_for_variant(
    variant=SchemeSystem,
    system_scheme=Dark,
  )
  assert_true(system.variant == SchemeSystem)
  assert_true(system.scheme == Dark)
}

///|
test "token group resolver reports tie core token groups to neutral surfaces" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let report = @audit.token_group_resolver_report(preset)
    assert_true(report.length() == 7)
    assert_true(@audit.token_group_resolver_count(preset) == 7)
    assert_true(@audit.token_group_resolver_gap_count(preset) == 0)
    assert_true(@audit.token_group_resolver_source_gap_count(preset) == 0)
    assert_true(
      @audit.token_group_resolver_official_parity_gap_count(preset) == 7,
    )
    for item in report {
      assert_true(item.source_declared)
      assert_true(item.source_locked)
      assert_true(item.source_ref != "")
      assert_true(item.token_surface != "")
      assert_true(item.tokens_api.contains("DesignPreset::tokens"))
      assert_true(item.theme_api != "")
      assert_true(item.resolves_tokens)
      assert_true(item.resolves_neutral_surface)
      assert_true(item.status != NotMapped)
    }
  }
  guard @audit.token_group_resolver_for(Material, SemanticPalette)
    is Some(material_palette) else {
    fail("expected Material semantic palette token-group resolver")
  }
  assert_true(material_palette.source_label == "Material Web color theming")
  assert_true(material_palette.token_surface.contains("DesignSemanticPalette"))
  assert_true(material_palette.remaining_gap.contains("semantic palette"))
  guard @audit.token_group_resolver_for(Fluent, Motion) is Some(fluent_motion) else {
    fail("expected Fluent motion token-group resolver")
  }
  assert_true(fluent_motion.source_label == "Fluent 2 design tokens")
  assert_true(fluent_motion.theme_api.contains("DesignMotionTokens"))
}

///|
test "density resolver reports tie spacing scales to source mapped adapters" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let report = @audit.density_resolver_report(preset, scheme=Light)
    assert_true(report.length() == 3)
    assert_true(@audit.density_resolver_count(preset) == 3)
    assert_true(@audit.density_resolver_gap_count(preset) == 0)
    assert_true(@audit.density_resolver_source_gap_count(preset) == 0)
    if preset == Material {
      assert_true(
        @audit.density_resolver_official_parity_gap_count(preset) == 3,
      )
    } else {
      assert_true(
        @audit.density_resolver_official_parity_gap_count(preset) == 0,
      )
    }
    for item in report {
      assert_true(item.source_declared)
      assert_true(item.source_locked)
      assert_true(item.source_ref != "")
      assert_true(item.tokens_api.contains("density"))
      assert_true(item.theme_api.contains("density"))
      assert_true(item.resolves_tokens)
      assert_true(item.resolves_theme)
      assert_true(item.resolves_components)
      assert_true(item.spacing_sm == item.theme_spacing_sm)
      assert_true(item.spacing_md == item.theme_spacing_md)
      assert_true(item.surface_padding == item.spacing_md)
      assert_true(item.feedback_padding == item.spacing_sm)
    }
  }
  guard @audit.density_resolver_for(Material, Comfortable)
    is Some(material_comfortable) else {
    fail("expected Material comfortable density resolver")
  }
  assert_true(material_comfortable.spacing_md > material_comfortable.spacing_sm)
  assert_true(material_comfortable.remaining_gap.contains("Material Web"))
  guard @audit.density_resolver_for(Fluent, Standard, scheme=Dark)
    is Some(fluent_standard_dark) else {
    fail("expected Fluent standard dark density resolver")
  }
  assert_true(fluent_standard_dark.scheme == Dark)
  assert_true(fluent_standard_dark.source_label == "Fluent 2 design tokens")
}

///|
test "variant theme helpers expose high contrast and system themes" {
  let high_contrast_tokens = @common.DesignPreset::Material.tokens_for_variant(
    variant=SchemeHighContrast,
    system_scheme=Dark,
    density=Compact,
  )
  let high_contrast_theme = @common.preset_for_variant(
    Material,
    variant=SchemeHighContrast,
    system_scheme=Dark,
    density=Compact,
  )
  assert_true(high_contrast_theme == high_contrast_tokens.to_theme())
  assert_true(high_contrast_theme.scheme == Dark)
  assert_true(high_contrast_theme.palette.outline == @core.Color::white())
  inspect(high_contrast_theme.motion.normal_ms, content="0")
  inspect(high_contrast_theme.spacing_scale.sm, content="6.56")
  let system_theme = @common.DesignPreset::Material.theme_for_variant(
    variant=SchemeSystem,
    system_scheme=Dark,
  )
  assert_true(system_theme == @common.DesignPreset::Material.theme(scheme=Dark))
  assert_true(system_theme.scheme == Dark)
}

///|
test "variant resolver reports tie scheme variants to source mapped adapters" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let report = @audit.variant_resolver_report(
      preset,
      system_scheme=Dark,
      density=Compact,
    )
    assert_true(report.length() == @audit.variant_coverage(preset).length())
    assert_true(@audit.variant_resolver_count(preset) == report.length())
    assert_true(@audit.variant_resolver_source_gap_count(preset) == 0)
    assert_true(@audit.variant_resolver_gap_count(preset) == 2)
    assert_true(@audit.variant_resolver_official_parity_gap_count(preset) == 4)
    for item in report {
      assert_true(item.source_declared)
      assert_true(item.source_locked)
      assert_true(item.source_ref != "")
      assert_true(item.tokens_api.contains("tokens_for_variant"))
      assert_true(item.theme_api.contains("theme_for_variant"))
      assert_true(item.resolves_tokens)
      assert_true(item.resolves_theme)
      assert_true(item.density == Compact)
    }
  }
  guard @audit.variant_resolver_for(
      Material,
      SchemeHighContrast,
      system_scheme=Dark,
      density=Compact,
    )
    is Some(material_high_contrast) else {
    fail("expected Material high-contrast variant resolver")
  }
  assert_true(material_high_contrast.variant == SchemeHighContrast)
  assert_true(material_high_contrast.resolved_scheme == Dark)
  assert_true(material_high_contrast.status == ThemeMapped)
  assert_true(material_high_contrast.official_source.contains("material-web"))
  guard @audit.variant_resolver_for(Fluent, SchemeSystem, system_scheme=Dark)
    is Some(fluent_system) else {
    fail("expected Fluent system variant resolver")
  }
  assert_true(fluent_system.resolved_scheme == Dark)
  assert_true(fluent_system.source_label == "Fluent theming")
}

///|
test "custom design system tokens inherit and recompute dependent groups" {
  let base = @common.DesignPreset::Material.tokens()
  let palette = {
    ..base.palette,
    primary: @core.Color::rgba(r=0.86, g=0.18, b=0.42),
    focus: @core.Color::rgba(r=0.86, g=0.18, b=0.42),
  }
  let spacing = { ..base.spacing, sm: 11.0, md: 17.0, }
  let customized = @common.custom_tokens(base, palette~, spacing~)
  assert_true(customized.palette.primary == palette.primary)
  inspect(customized.spacing.sm, content="11")
  assert_true(
    customized.components.button.primary.background == palette.primary,
  )
  assert_true(customized.components.progress.foreground == palette.primary)
  assert_true(customized.components.slider.thumb_color == palette.primary)
  assert_true(customized.components.picker.foreground == palette.foreground)
  assert_true(
    customized.components.text_field.font == customized.typography.body,
  )
  assert_true(
    customized.components.text_field.core_style().cursor_color == palette.focus,
  )
  assert_true(
    customized.components.text_field.core_style().normal.background ==
    @core.Brush::solid(palette.surface),
  )
  assert_true(
    customized.components.feedback.success.foreground == palette.success,
  )
  assert_true(
    customized.components.form_validation.foreground == palette.danger,
  )
  assert_true(customized.components.surface.base_padding == 17.0)
  assert_true(customized.to_theme().palette.primary == palette.primary)
  assert_true(customized.to_theme().palette.success == palette.success)
}

///|
test "official design presets expose source mapped golden token mappings" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let mappings = @audit.golden_mappings(preset)
    assert_true(mappings.length() >= 8)
    assert_true(@audit.golden_mapped_count(preset) >= 6)
    assert_true(@audit.golden_gap_count(preset) >= 1)
    assert_false(mappings.any(item => item.moui_token.contains("moui/views.")))
    assert_true(mappings.any(item => item.category == Color))
    assert_true(
      mappings.any(item => {
        item.category == ComponentStyle && item.status == ComponentMapped
      }),
    )
    assert_true(
      mappings.any(item => {
        item.status == SourceMapped ||
        item.status == PreviewMapped ||
        item.status == NotMapped
      }),
    )
  }
}

///|
test "golden mappings trace back to declared manifest sources" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let usages = @audit.source_usage(preset)
    assert_true(usages.length() == @audit.sources(preset).length())
    assert_true(@audit.undeclared_golden_source_count(preset) == 0)
    assert_true(usages.any(item => item.golden_mapping_count > 0))
    assert_true(@audit.unused_official_source_count(preset) > 0)
    assert_true(
      usages.any(item => {
        item.source_kind == "official-source" &&
        item.source_ref != "" &&
        item.token_path != "" &&
        item.source_status == SourceMapped &&
        item.golden_mapping_count == 0
      }),
    )
  }
}

///|
test "progress and slider golden mappings use component tokens" {
  guard @audit.golden_mapping_for(
      Material,
      "--md-linear-progress-active-indicator-color",
    )
    is Some(material_progress) else {
    fail("expected Material progress token mapping")
  }
  inspect(
    material_progress.moui_token,
    content="DesignComponentTokens.progress.foreground",
  )
  assert_true(material_progress.status == ComponentMapped)
}

///|
test "picker golden mappings use component tokens" {
  guard @audit.golden_mapping_for(Material, "--md-menu-container-color")
    is Some(material_picker) else {
    fail("expected Material picker token mapping")
  }
  inspect(
    material_picker.moui_token,
    content="DesignComponentTokens.picker.background",
  )
  assert_true(material_picker.status == ComponentMapped)
}

///|
test "status color golden mappings use semantic palette roles" {
  guard @audit.golden_mapping_for(Material, "--md-sys-color-error")
    is Some(material_error) else {
    fail("expected Material error token mapping")
  }
  inspect(material_error.moui_token, content="DesignSemanticPalette.danger")
  assert_true(material_error.status == ThemeMapped)
}

///|
test "golden mappings resolve known official token names" {
  guard @audit.golden_mapping_for(Material, "--md-sys-color-primary")
    is Some(material_primary) else {
    fail("expected Material primary token mapping")
  }
  inspect(material_primary.moui_token, content="DesignSemanticPalette.primary")
  assert_true(material_primary.status == ThemeMapped)
  guard @audit.golden_mapping_for(Material, "--md-sys-motion-duration-short4")
    is Some(material_motion_short4) else {
    fail("expected Material short4 motion token mapping")
  }
  inspect(
    material_motion_short4.moui_token,
    content="DesignMotionTokens.fast_ms",
  )
  assert_true(material_motion_short4.status == ThemeMapped)
  guard @audit.golden_mapping_for(Material, "--md-sys-motion-duration-medium2")
    is Some(material_motion_medium2) else {
    fail("expected Material medium2 motion token mapping")
  }
  inspect(
    material_motion_medium2.moui_token,
    content="DesignMotionTokens.normal_ms",
  )
  assert_true(material_motion_medium2.status == ThemeMapped)
  guard @audit.golden_mapping_for(Material, "--md-sys-motion-duration-medium4")
    is Some(material_motion_medium4) else {
    fail("expected Material medium4 motion token mapping")
  }
  inspect(
    material_motion_medium4.moui_token,
    content="DesignMotionTokens.slow_ms",
  )
  assert_true(material_motion_medium4.status == ThemeMapped)
  guard @audit.golden_mapping_for(Material, "--md-sys-motion-easing-standard")
    is Some(material_motion_easing) else {
    fail("expected Material standard easing token mapping")
  }
  inspect(
    material_motion_easing.moui_token,
    content="DesignMotionTokens.easing",
  )
  assert_true(material_motion_easing.status == PreviewMapped)
  assert_true(@audit.has_golden_mapping(Fluent, "colorBrandBackground"))
  assert_fluent_preview_global_color_golden_mapping(
    "red.primary", "DesignSemanticPalette.danger",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "green.primary", "DesignSemanticPalette.success",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "lightGreen.primary", "DesignSemanticPalette.success",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "cranberry.primary", "DesignSemanticPalette.danger",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "darkOrange.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "orange.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "yellow.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "marigold.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_golden_mapping(
    "blue.primary", "DesignSemanticPalette.info",
  )
  guard @audit.golden_mapping_for(Fluent, "durationUltraFast")
    is Some(fluent_duration_ultra_fast) else {
    fail("expected Fluent ultra-fast duration token mapping")
  }
  assert_true(
    fluent_duration_ultra_fast.moui_token == "DesignMotionTokens.fast_ms",
  )
  assert_true(fluent_duration_ultra_fast.status == PreviewMapped)
  guard @audit.golden_mapping_for(Fluent, "durationFaster")
    is Some(fluent_duration_fast) else {
    fail("expected Fluent faster duration token mapping")
  }
  assert_true(fluent_duration_fast.moui_token == "DesignMotionTokens.fast_ms")
  assert_true(fluent_duration_fast.status == ThemeMapped)
  guard @audit.golden_mapping_for(Fluent, "durationFast")
    is Some(fluent_duration_fast_preview) else {
    fail("expected Fluent fast duration token mapping")
  }
  assert_true(
    fluent_duration_fast_preview.moui_token == "DesignMotionTokens.fast_ms",
  )
  assert_true(fluent_duration_fast_preview.status == PreviewMapped)
  guard @audit.golden_mapping_for(Fluent, "durationNormal")
    is Some(fluent_duration) else {
    fail("expected Fluent duration token mapping")
  }
  assert_true(fluent_duration.moui_token == "DesignMotionTokens.normal_ms")
  assert_true(fluent_duration.status == ThemeMapped)
  guard @audit.golden_mapping_for(Fluent, "durationGentle")
    is Some(fluent_duration_gentle) else {
    fail("expected Fluent gentle duration token mapping")
  }
  assert_true(
    fluent_duration_gentle.moui_token == "DesignMotionTokens.normal_ms",
  )
  assert_true(fluent_duration_gentle.status == PreviewMapped)
  guard @audit.golden_mapping_for(Fluent, "durationSlow")
    is Some(fluent_duration_slow) else {
    fail("expected Fluent slow duration token mapping")
  }
  assert_true(fluent_duration_slow.moui_token == "DesignMotionTokens.slow_ms")
  assert_true(fluent_duration_slow.status == ThemeMapped)
  guard @audit.golden_mapping_for(Fluent, "durationSlower")
    is Some(fluent_duration_slower) else {
    fail("expected Fluent slower duration token mapping")
  }
  assert_true(fluent_duration_slower.moui_token == "DesignMotionTokens.slow_ms")
  assert_true(fluent_duration_slower.status == PreviewMapped)
  guard @audit.golden_mapping_for(Fluent, "durationUltraSlow")
    is Some(fluent_duration_ultra_slow) else {
    fail("expected Fluent ultra-slow duration token mapping")
  }
  assert_true(
    fluent_duration_ultra_slow.moui_token == "DesignMotionTokens.slow_ms",
  )
  assert_true(fluent_duration_ultra_slow.status == PreviewMapped)
  guard @audit.golden_mapping_for(Fluent, "spacingHorizontalM")
    is Some(fluent_spacing) else {
    fail("expected Fluent spacing token mapping")
  }
  assert_true(fluent_spacing.moui_token == "DesignSpacingTokens.md")
  assert_true(fluent_spacing.status == ThemeMapped)
  guard @audit.golden_mapping_for(Fluent, "spacingHorizontalXL")
    is Some(fluent_spacing_xl) else {
    fail("expected Fluent extra-large spacing token mapping")
  }
  assert_true(fluent_spacing_xl.moui_token == "DesignSpacingTokens.lg")
  assert_true(fluent_spacing_xl.status == ThemeMapped)
  assert_fluent_preview_spacing_golden_mapping(
    "spacingHorizontalNone", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingHorizontalXXS", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingHorizontalSNudge", "DesignSpacingTokens.sm",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingHorizontalMNudge", "DesignSpacingTokens.md",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingHorizontalL", "DesignSpacingTokens.lg",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingHorizontalXXL", "DesignSpacingTokens.xl",
  )
  assert_fluent_mapped_spacing_golden_mapping(
    "spacingHorizontalXXXL", "DesignSpacingTokens.xl",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingVerticalNone", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingVerticalXXS", "DesignSpacingTokens.xs",
  )
  assert_fluent_mapped_spacing_golden_mapping(
    "spacingVerticalXS", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingVerticalSNudge", "DesignSpacingTokens.sm",
  )
  assert_fluent_mapped_spacing_golden_mapping(
    "spacingVerticalS", "DesignSpacingTokens.sm",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingVerticalMNudge", "DesignSpacingTokens.md",
  )
  assert_fluent_mapped_spacing_golden_mapping(
    "spacingVerticalM", "DesignSpacingTokens.md",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingVerticalL", "DesignSpacingTokens.lg",
  )
  assert_fluent_mapped_spacing_golden_mapping(
    "spacingVerticalXL", "DesignSpacingTokens.lg",
  )
  assert_fluent_preview_spacing_golden_mapping(
    "spacingVerticalXXL", "DesignSpacingTokens.xl",
  )
  assert_fluent_mapped_spacing_golden_mapping(
    "spacingVerticalXXXL", "DesignSpacingTokens.xl",
  )
  guard @audit.golden_mapping_for(Fluent, "fontWeightSemibold")
    is Some(fluent_semibold) else {
    fail("expected Fluent semibold token mapping")
  }
  assert_true(
    fluent_semibold.moui_token == "DesignTypographyTokens.control.weight",
  )
  assert_true(fluent_semibold.status == ThemeMapped)
  assert_fluent_preview_typography_golden_mapping(
    "fontSizeBase100", "DesignTypographyTokens.caption.size",
  )
  assert_fluent_mapped_typography_golden_mapping(
    "fontSizeBase200", "DesignTypographyTokens.caption.size",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontSizeBase400", "DesignTypographyTokens.control.size",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontSizeBase600", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontSizeHero700", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontSizeHero800", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontSizeHero900", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontSizeHero1000", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightBase100", "DesignTypographyTokens.caption.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightBase200", "DesignTypographyTokens.caption.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightBase300", "DesignTypographyTokens.body.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightBase400", "DesignTypographyTokens.control.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightBase500", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightBase600", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightHero700", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightHero800", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightHero900", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "lineHeightHero1000", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontWeightMedium", "DesignTypographyTokens.control.weight",
  )
  assert_fluent_mapped_typography_golden_mapping(
    "fontWeightBold", "DesignTypographyTokens.title.weight",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontFamilyBase", "DesignTypographyTokens.body.families",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontFamilyMonospace", "DesignTypographyTokens.control.families",
  )
  assert_fluent_preview_typography_golden_mapping(
    "fontFamilyNumeric", "DesignTypographyTokens.body.families",
  )
  assert_fluent_mapped_stroke_width_golden_mapping(
    "strokeWidthThin", "DesignComponentTokens.text_field.normal.border_width",
  )
  assert_fluent_mapped_stroke_width_golden_mapping(
    "strokeWidthThick", "DesignComponentTokens.text_field.focused.border_width",
  )
  assert_fluent_preview_stroke_width_golden_mapping(
    "strokeWidthThicker", "DesignComponentTokens.text_field.focused.border_width",
  )
  assert_fluent_preview_stroke_width_golden_mapping(
    "strokeWidthThickest", "DesignComponentTokens.text_field.focused.border_width",
  )
  guard @audit.golden_mapping_for(Fluent, "borderRadiusCircular")
    is Some(fluent_radius_circular) else {
    fail("expected Fluent circular radius token mapping")
  }
  assert_true(fluent_radius_circular.moui_token == "DesignRadiusTokens.pill")
  assert_true(fluent_radius_circular.status == PreviewMapped)
  assert_fluent_preview_radius_golden_mapping(
    "borderRadiusNone", "DesignRadiusTokens.sm",
  )
  assert_fluent_preview_radius_golden_mapping(
    "borderRadiusLarge", "DesignRadiusTokens.lg",
  )
  assert_fluent_preview_radius_golden_mapping(
    "borderRadius2XLarge", "DesignRadiusTokens.lg",
  )
  assert_fluent_preview_radius_golden_mapping(
    "borderRadius3XLarge", "DesignRadiusTokens.lg",
  )
  assert_fluent_preview_radius_golden_mapping(
    "borderRadius4XLarge", "DesignRadiusTokens.pill",
  )
  assert_fluent_preview_radius_golden_mapping(
    "borderRadius5XLarge", "DesignRadiusTokens.pill",
  )
  assert_fluent_preview_radius_golden_mapping(
    "borderRadius6XLarge", "DesignRadiusTokens.pill",
  )
  assert_fluent_preview_curve_golden_mapping("curveAccelerateMax")
  assert_fluent_preview_curve_golden_mapping("curveAccelerateMid")
  assert_fluent_preview_curve_golden_mapping("curveAccelerateMin")
  assert_fluent_preview_curve_golden_mapping("curveDecelerateMax")
  assert_fluent_preview_curve_golden_mapping("curveDecelerateMid")
  assert_fluent_preview_curve_golden_mapping("curveDecelerateMin")
  assert_fluent_preview_curve_golden_mapping("curveEasyEaseMax")
  guard @audit.golden_mapping_for(Fluent, "curveEasyEase") is Some(fluent_curve) else {
    fail("expected Fluent curve token mapping")
  }
  assert_true(fluent_curve.moui_token == "DesignMotionTokens.easing")
  assert_true(fluent_curve.status == PreviewMapped)
  assert_fluent_preview_curve_golden_mapping("curveLinear")
}

///|
