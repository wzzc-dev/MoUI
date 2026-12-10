///|
test "official token anchors expose mapped coverage and required gaps" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    assert_true(@audit.official_token_anchor_count(preset) >= 8)
    assert_true(@audit.mapped_official_token_anchor_count(preset) > 0)
    assert_true(@audit.unmapped_official_token_anchor_count(preset) > 0)
    assert_true(@audit.unanchored_golden_mapping_count(preset) == 0)
    assert_true(
      @audit.golden_mappings_without_official_anchor(preset).length() == 0,
    )
    if preset == Material {
      assert_true(
        @audit.official_token_anchor_source_lock_count(preset) ==
        @audit.official_token_anchor_count(preset) - 1,
      )
    } else {
      assert_true(
        @audit.official_token_anchor_source_lock_count(preset) ==
        @audit.official_token_anchor_count(preset),
      )
    }
    assert_true(@audit.official_token_anchor_source_gap_count(preset) == 0)
    assert_true(
      @audit.undeclared_official_token_anchor_source_count(preset) == 0,
    )
    assert_true(@audit.has_official_token_source_locks(preset))
    assert_true(
      @audit.official_token_source_usage(preset).length() ==
      @audit.sources(preset).length(),
    )
    assert_true(
      @audit.official_token_source_usage(preset).any(item => {
        item.anchor_count > 0 && item.source_locked && item.source_ref != ""
      }),
    )
    assert_false(@audit.is_design_system_complete(preset))
    assert_true(
      @audit.has_official_token_anchor(
        preset,
        @audit.official_token_anchors(preset)[0].official_token,
      ),
    )
    for mapping in @audit.golden_mappings(preset) {
      assert_true(
        @audit.has_official_token_anchor(preset, mapping.official_token),
      )
    }
  }
  guard @audit.official_token_coverage_for(Material, "--md-sys-color-primary")
    is Some(material_primary) else {
    fail("expected Material official token coverage")
  }
  assert_true(material_primary.mapped)
  assert_true(material_primary.source_declared)
  assert_true(material_primary.source_locked)
  inspect(material_primary.source_kind, content="official-docs")
  inspect(material_primary.source_ref, content="live")
  inspect(material_primary.moui_token, content="DesignSemanticPalette.primary")
  guard @audit.official_token_coverage_for(
      Material,
      "--md-sys-elevation-level1",
    )
    is Some(material_elevation) else {
    fail("expected Material level1 elevation official token coverage")
  }
  assert_true(material_elevation.mapped)
  assert_true(material_elevation.source_declared)
  assert_true(material_elevation.source_locked)
  assert_true(
    material_elevation.moui_token == "DesignElevationTokens.sm.offset.y",
  )
  guard @audit.official_token_coverage_for(
      Material,
      "--md-sys-elevation-level3",
    )
    is Some(material_elevation_level3) else {
    fail("expected Material level3 elevation official token coverage")
  }
  assert_true(material_elevation_level3.mapped)
  assert_true(material_elevation_level3.source_declared)
  assert_true(material_elevation_level3.source_locked)
  assert_true(
    material_elevation_level3.moui_token == "DesignElevationTokens.md.offset.y",
  )
  guard @audit.official_token_coverage_for(
      Material,
      "--md-sys-elevation-level5",
    )
    is Some(material_elevation_level5) else {
    fail("expected Material level5 elevation official token coverage")
  }
  assert_true(material_elevation_level5.mapped)
  assert_true(material_elevation_level5.source_declared)
  assert_true(material_elevation_level5.source_locked)
  assert_true(
    material_elevation_level5.moui_token == "DesignElevationTokens.lg.offset.y",
  )
  guard @audit.official_token_coverage_for(
      Material,
      "--md-sys-motion-duration-short4",
    )
    is Some(material_motion_short4) else {
    fail("expected Material short4 motion official token coverage")
  }
  assert_true(material_motion_short4.mapped)
  assert_true(material_motion_short4.source_declared)
  assert_true(material_motion_short4.source_locked)
  assert_true(material_motion_short4.moui_token == "DesignMotionTokens.fast_ms")
  guard @audit.official_token_coverage_for(
      Material,
      "--md-sys-motion-duration-medium2",
    )
    is Some(material_motion_medium2) else {
    fail("expected Material medium2 motion official token coverage")
  }
  assert_true(material_motion_medium2.mapped)
  assert_true(material_motion_medium2.source_declared)
  assert_true(material_motion_medium2.source_locked)
  assert_true(
    material_motion_medium2.moui_token == "DesignMotionTokens.normal_ms",
  )
  guard @audit.official_token_coverage_for(
      Material,
      "--md-sys-motion-duration-medium4",
    )
    is Some(material_motion_medium4) else {
    fail("expected Material medium4 motion official token coverage")
  }
  assert_true(material_motion_medium4.mapped)
  assert_true(material_motion_medium4.source_declared)
  assert_true(material_motion_medium4.source_locked)
  assert_true(
    material_motion_medium4.moui_token == "DesignMotionTokens.slow_ms",
  )
  guard @audit.official_token_coverage_for(
      Material,
      "--md-sys-motion-easing-standard",
    )
    is Some(material_motion_easing) else {
    fail("expected Material standard easing official token coverage")
  }
  assert_true(material_motion_easing.mapped)
  assert_true(material_motion_easing.source_declared)
  assert_true(material_motion_easing.source_locked)
  assert_true(material_motion_easing.status == PreviewMapped)
  assert_true(material_motion_easing.moui_token == "DesignMotionTokens.easing")
  guard @audit.official_token_coverage_for(Material, "--md-sys-spacing-*")
    is Some(material_spacing) else {
    fail("expected Material spacing official token gap")
  }
  assert_false(material_spacing.required)
  assert_false(material_spacing.mapped)
  assert_true(material_spacing.status == NotMapped)
  assert_fluent_preview_global_color_official_coverage(
    "red.primary", "DesignSemanticPalette.danger",
  )
  assert_fluent_preview_global_color_official_coverage(
    "green.primary", "DesignSemanticPalette.success",
  )
  assert_fluent_preview_global_color_official_coverage(
    "lightGreen.primary", "DesignSemanticPalette.success",
  )
  assert_fluent_preview_global_color_official_coverage(
    "cranberry.primary", "DesignSemanticPalette.danger",
  )
  assert_fluent_preview_global_color_official_coverage(
    "darkOrange.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_official_coverage(
    "orange.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_official_coverage(
    "yellow.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_official_coverage(
    "marigold.primary", "DesignSemanticPalette.warning",
  )
  assert_fluent_preview_global_color_official_coverage(
    "blue.primary", "DesignSemanticPalette.info",
  )
  guard @audit.official_token_coverage_for(Fluent, "spacingHorizontalM")
    is Some(fluent_spacing) else {
    fail("expected Fluent spacing official token coverage")
  }
  assert_true(fluent_spacing.mapped)
  assert_true(fluent_spacing.source_declared)
  assert_true(fluent_spacing.source_locked)
  assert_true(fluent_spacing.moui_token == "DesignSpacingTokens.md")
  guard @audit.official_token_coverage_for(Fluent, "spacingHorizontalXL")
    is Some(fluent_spacing_xl) else {
    fail("expected Fluent extra-large spacing official token coverage")
  }
  assert_true(fluent_spacing_xl.mapped)
  assert_true(fluent_spacing_xl.source_declared)
  assert_true(fluent_spacing_xl.source_locked)
  assert_true(fluent_spacing_xl.moui_token == "DesignSpacingTokens.lg")
  assert_fluent_preview_spacing_official_coverage(
    "spacingHorizontalNone", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingHorizontalXXS", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingHorizontalSNudge", "DesignSpacingTokens.sm",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingHorizontalMNudge", "DesignSpacingTokens.md",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingHorizontalL", "DesignSpacingTokens.lg",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingHorizontalXXL", "DesignSpacingTokens.xl",
  )
  assert_fluent_mapped_spacing_official_coverage(
    "spacingHorizontalXXXL", "DesignSpacingTokens.xl",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingVerticalNone", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingVerticalXXS", "DesignSpacingTokens.xs",
  )
  assert_fluent_mapped_spacing_official_coverage(
    "spacingVerticalXS", "DesignSpacingTokens.xs",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingVerticalSNudge", "DesignSpacingTokens.sm",
  )
  assert_fluent_mapped_spacing_official_coverage(
    "spacingVerticalS", "DesignSpacingTokens.sm",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingVerticalMNudge", "DesignSpacingTokens.md",
  )
  assert_fluent_mapped_spacing_official_coverage(
    "spacingVerticalM", "DesignSpacingTokens.md",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingVerticalL", "DesignSpacingTokens.lg",
  )
  assert_fluent_mapped_spacing_official_coverage(
    "spacingVerticalXL", "DesignSpacingTokens.lg",
  )
  assert_fluent_preview_spacing_official_coverage(
    "spacingVerticalXXL", "DesignSpacingTokens.xl",
  )
  assert_fluent_mapped_spacing_official_coverage(
    "spacingVerticalXXXL", "DesignSpacingTokens.xl",
  )
  guard @audit.official_token_coverage_for(Fluent, "fontWeightSemibold")
    is Some(fluent_semibold) else {
    fail("expected Fluent semibold official token coverage")
  }
  assert_true(fluent_semibold.mapped)
  assert_true(fluent_semibold.source_declared)
  assert_true(fluent_semibold.source_locked)
  assert_true(
    fluent_semibold.moui_token == "DesignTypographyTokens.control.weight",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontSizeBase100", "DesignTypographyTokens.caption.size",
  )
  assert_fluent_mapped_typography_official_coverage(
    "fontSizeBase200", "DesignTypographyTokens.caption.size",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontSizeBase400", "DesignTypographyTokens.control.size",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontSizeBase600", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontSizeHero700", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontSizeHero800", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontSizeHero900", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontSizeHero1000", "DesignTypographyTokens.title.size",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightBase100", "DesignTypographyTokens.caption.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightBase200", "DesignTypographyTokens.caption.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightBase300", "DesignTypographyTokens.body.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightBase400", "DesignTypographyTokens.control.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightBase500", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightBase600", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightHero700", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightHero800", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightHero900", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "lineHeightHero1000", "DesignTypographyTokens.title.line_height",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontWeightMedium", "DesignTypographyTokens.control.weight",
  )
  assert_fluent_mapped_typography_official_coverage(
    "fontWeightBold", "DesignTypographyTokens.title.weight",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontFamilyBase", "DesignTypographyTokens.body.families",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontFamilyMonospace", "DesignTypographyTokens.control.families",
  )
  assert_fluent_preview_typography_official_coverage(
    "fontFamilyNumeric", "DesignTypographyTokens.body.families",
  )
  assert_fluent_mapped_stroke_width_official_coverage(
    "strokeWidthThin", "DesignComponentTokens.text_field.normal.border_width",
  )
  assert_fluent_mapped_stroke_width_official_coverage(
    "strokeWidthThick", "DesignComponentTokens.text_field.focused.border_width",
  )
  assert_fluent_preview_stroke_width_official_coverage(
    "strokeWidthThicker", "DesignComponentTokens.text_field.focused.border_width",
  )
  assert_fluent_preview_stroke_width_official_coverage(
    "strokeWidthThickest", "DesignComponentTokens.text_field.focused.border_width",
  )
  guard @audit.official_token_coverage_for(Fluent, "borderRadiusCircular")
    is Some(fluent_radius_circular) else {
    fail("expected Fluent circular radius official token coverage")
  }
  assert_true(fluent_radius_circular.mapped)
  assert_true(fluent_radius_circular.source_declared)
  assert_true(fluent_radius_circular.source_locked)
  assert_true(fluent_radius_circular.moui_token == "DesignRadiusTokens.pill")
  assert_true(fluent_radius_circular.status == PreviewMapped)
  assert_fluent_preview_radius_official_coverage(
    "borderRadiusNone", "DesignRadiusTokens.sm",
  )
  assert_fluent_preview_radius_official_coverage(
    "borderRadiusLarge", "DesignRadiusTokens.lg",
  )
  assert_fluent_preview_radius_official_coverage(
    "borderRadius2XLarge", "DesignRadiusTokens.lg",
  )
  assert_fluent_preview_radius_official_coverage(
    "borderRadius3XLarge", "DesignRadiusTokens.lg",
  )
  assert_fluent_preview_radius_official_coverage(
    "borderRadius4XLarge", "DesignRadiusTokens.pill",
  )
  assert_fluent_preview_radius_official_coverage(
    "borderRadius5XLarge", "DesignRadiusTokens.pill",
  )
  assert_fluent_preview_radius_official_coverage(
    "borderRadius6XLarge", "DesignRadiusTokens.pill",
  )
  guard @audit.official_token_coverage_for(Fluent, "durationUltraFast")
    is Some(fluent_duration_ultra_fast) else {
    fail("expected Fluent ultra-fast duration official token coverage")
  }
  assert_true(fluent_duration_ultra_fast.mapped)
  assert_true(fluent_duration_ultra_fast.source_declared)
  assert_true(fluent_duration_ultra_fast.source_locked)
  assert_true(fluent_duration_ultra_fast.status == PreviewMapped)
  assert_true(
    fluent_duration_ultra_fast.moui_token == "DesignMotionTokens.fast_ms",
  )
  guard @audit.official_token_coverage_for(Fluent, "durationFaster")
    is Some(fluent_duration_fast) else {
    fail("expected Fluent faster duration official token coverage")
  }
  assert_true(fluent_duration_fast.mapped)
  assert_true(fluent_duration_fast.source_declared)
  assert_true(fluent_duration_fast.source_locked)
  assert_true(fluent_duration_fast.status == ThemeMapped)
  assert_true(fluent_duration_fast.moui_token == "DesignMotionTokens.fast_ms")
  guard @audit.official_token_coverage_for(Fluent, "durationFast")
    is Some(fluent_duration_fast_preview) else {
    fail("expected Fluent fast duration official token coverage")
  }
  assert_true(fluent_duration_fast_preview.mapped)
  assert_true(fluent_duration_fast_preview.source_declared)
  assert_true(fluent_duration_fast_preview.source_locked)
  assert_true(fluent_duration_fast_preview.status == PreviewMapped)
  assert_true(
    fluent_duration_fast_preview.moui_token == "DesignMotionTokens.fast_ms",
  )
  guard @audit.official_token_coverage_for(Fluent, "durationNormal")
    is Some(fluent_duration) else {
    fail("expected Fluent duration official token coverage")
  }
  assert_true(fluent_duration.mapped)
  assert_true(fluent_duration.source_declared)
  assert_true(fluent_duration.source_locked)
  assert_true(fluent_duration.status == ThemeMapped)
  assert_true(fluent_duration.moui_token == "DesignMotionTokens.normal_ms")
  guard @audit.official_token_coverage_for(Fluent, "durationGentle")
    is Some(fluent_duration_gentle) else {
    fail("expected Fluent gentle duration official token coverage")
  }
  assert_true(fluent_duration_gentle.mapped)
  assert_true(fluent_duration_gentle.source_declared)
  assert_true(fluent_duration_gentle.source_locked)
  assert_true(fluent_duration_gentle.status == PreviewMapped)
  assert_true(
    fluent_duration_gentle.moui_token == "DesignMotionTokens.normal_ms",
  )
  guard @audit.official_token_coverage_for(Fluent, "durationSlow")
    is Some(fluent_duration_slow) else {
    fail("expected Fluent slow duration official token coverage")
  }
  assert_true(fluent_duration_slow.mapped)
  assert_true(fluent_duration_slow.source_declared)
  assert_true(fluent_duration_slow.source_locked)
  assert_true(fluent_duration_slow.status == ThemeMapped)
  assert_true(fluent_duration_slow.moui_token == "DesignMotionTokens.slow_ms")
  guard @audit.official_token_coverage_for(Fluent, "durationSlower")
    is Some(fluent_duration_slower) else {
    fail("expected Fluent slower duration official token coverage")
  }
  assert_true(fluent_duration_slower.mapped)
  assert_true(fluent_duration_slower.source_declared)
  assert_true(fluent_duration_slower.source_locked)
  assert_true(fluent_duration_slower.status == PreviewMapped)
  assert_true(fluent_duration_slower.moui_token == "DesignMotionTokens.slow_ms")
  guard @audit.official_token_coverage_for(Fluent, "durationUltraSlow")
    is Some(fluent_duration_ultra_slow) else {
    fail("expected Fluent ultra-slow duration official token coverage")
  }
  assert_true(fluent_duration_ultra_slow.mapped)
  assert_true(fluent_duration_ultra_slow.source_declared)
  assert_true(fluent_duration_ultra_slow.source_locked)
  assert_true(fluent_duration_ultra_slow.status == PreviewMapped)
  assert_true(
    fluent_duration_ultra_slow.moui_token == "DesignMotionTokens.slow_ms",
  )
  guard @audit.official_token_coverage_for(
      Fluent,
      "colorCompoundBrandBackground",
    )
    is Some(fluent_compound_brand) else {
    fail("expected Fluent compound brand official token coverage")
  }
  assert_true(fluent_compound_brand.mapped)
  assert_true(fluent_compound_brand.source_declared)
  assert_true(fluent_compound_brand.source_locked)
  assert_true(fluent_compound_brand.status == ComponentMapped)
  assert_true(
    fluent_compound_brand.moui_token ==
    "DesignComponentTokens.button.primary.background",
  )
  guard @audit.official_token_coverage_for(
      Fluent,
      "ProgressBar.indicator.backgroundColor",
    )
    is Some(fluent_progress) else {
    fail("expected Fluent progress official token coverage")
  }
  assert_true(fluent_progress.mapped)
  assert_true(fluent_progress.source_declared)
  assert_true(fluent_progress.source_locked)
  assert_true(fluent_progress.status == ComponentMapped)
  assert_true(
    fluent_progress.moui_token == "DesignComponentTokens.progress.foreground",
  )
  assert_fluent_preview_curve_official_coverage("curveAccelerateMax")
  assert_fluent_preview_curve_official_coverage("curveAccelerateMid")
  assert_fluent_preview_curve_official_coverage("curveAccelerateMin")
  assert_fluent_preview_curve_official_coverage("curveDecelerateMax")
  assert_fluent_preview_curve_official_coverage("curveDecelerateMid")
  assert_fluent_preview_curve_official_coverage("curveDecelerateMin")
  assert_fluent_preview_curve_official_coverage("curveEasyEaseMax")
  guard @audit.official_token_coverage_for(Fluent, "curveEasyEase")
    is Some(fluent_curve) else {
    fail("expected Fluent curve official token coverage")
  }
  assert_true(fluent_curve.mapped)
  assert_true(fluent_curve.source_declared)
  assert_true(fluent_curve.source_locked)
  assert_true(fluent_curve.status == PreviewMapped)
  assert_true(fluent_curve.moui_token == "DesignMotionTokens.easing")
  assert_fluent_preview_curve_official_coverage("curveLinear")
}

///|
