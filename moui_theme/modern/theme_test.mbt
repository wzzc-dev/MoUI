///|
test "modern light and dark resolve without changing core defaults" {
  let light = @modern.light_theme()
  let dark = @modern.dark_theme()
  assert_true(light.scheme == @core.Light)
  assert_true(dark.scheme == @core.Dark)
  assert_eq(@modern.ModernDensity::Standard.label(), "standard")
  assert_eq(@modern.ModernDensity::Compact.label(), "compact")
  assert_eq(@modern.ModernDensity::Comfortable.label(), "comfortable")
  let minimal = @core.resolve_minimal_theme(
    @core.ThemeSpec::minimal_light(),
    @core.Light,
  )
  assert_eq(minimal.layout_scale.control_height, 40.0)
  assert_eq(minimal.typography.body.size, 16.0)
}

///|
test "modern density changes layout while keeping the spacing rhythm" {
  let compact = @modern.light_theme(density=Compact)
  let standard = @modern.light_theme(density=Standard)
  let comfortable = @modern.light_theme(density=Comfortable)
  assert_eq(compact.layout_scale.control_height, 28.0)
  assert_eq(standard.layout_scale.control_height, 32.0)
  assert_eq(comfortable.layout_scale.control_height, 36.0)
  assert_eq(compact.layout_scale.row_height, 28.0)
  assert_eq(standard.layout_scale.row_height, 32.0)
  assert_eq(comfortable.layout_scale.row_height, 36.0)
  assert_eq(compact.layout_scale.card_padding, 10.0)
  assert_eq(standard.layout_scale.card_padding, 12.0)
  assert_eq(comfortable.layout_scale.card_padding, 16.0)
  assert_eq(compact.layout_scale.overlay_padding, 6.0)
  assert_eq(standard.layout_scale.overlay_padding, 8.0)
  assert_eq(comfortable.layout_scale.overlay_padding, 10.0)
  assert_eq(compact.layout_scale.dialog_padding, 8.0)
  assert_eq(standard.layout_scale.dialog_padding, 12.0)
  assert_eq(comfortable.layout_scale.dialog_padding, 16.0)
  assert_eq(compact.spacing_scale.xs, 4.0)
  assert_eq(standard.spacing_scale.sm, 8.0)
  assert_eq(comfortable.spacing_scale.md, 12.0)
  assert_eq(standard.spacing_scale.lg, 16.0)
  assert_eq(standard.spacing_scale.xl, 24.0)
  assert_eq(compact.layout_scale.control_padding_x, 10.0)
  assert_eq(standard.layout_scale.control_padding_x, 12.0)
  assert_eq(comfortable.layout_scale.control_padding_x, 14.0)
}

///|
test "modern type and radius tokens are restrained desktop metrics" {
  let theme = @modern.light_theme()
  assert_eq(theme.typography.display.size, 42.0)
  assert_eq(theme.typography.display.weight, 600)
  assert_eq(theme.typography.display.line_height, Some(52.0))
  assert_eq(theme.typography.headline.size, 20.0)
  assert_eq(theme.typography.headline.weight, 600)
  assert_eq(theme.typography.headline.line_height, Some(28.0))
  assert_eq(theme.typography.body.size, 14.0)
  assert_eq(theme.typography.body.weight, 400)
  assert_eq(theme.typography.body.line_height, Some(20.0))
  assert_eq(theme.typography.label.size, 14.0)
  assert_eq(theme.typography.label.weight, 500)
  assert_eq(theme.typography.label.line_height, Some(20.0))
  assert_eq(theme.typography.title.size, 16.0)
  assert_eq(theme.typography.title.weight, 600)
  assert_eq(theme.typography.title.line_height, Some(22.0))
  assert_eq(theme.typography.caption.size, 12.0)
  assert_eq(theme.typography.caption.line_height, Some(16.0))
  assert_eq(theme.typography.overline.size, 11.0)
  assert_eq(theme.typography.overline.weight, 600)
  assert_eq(theme.typography.control, theme.typography.label)
  assert_eq(theme.radius_scale.sm, 6.0)
  assert_eq(theme.radius_scale.md, 10.0)
  assert_eq(theme.radius_scale.lg, 12.0)
  assert_eq(theme.radius_scale.pill, 999.0)
  assert_eq(@modern.page_radius(), 28.0)
  assert_eq(theme.layout_scale.control_padding_x, 12.0)
  assert_eq(theme.layout_scale.overlay_padding, 8.0)
  assert_eq(theme.layout_scale.dialog_padding, 12.0)
}

///|
test "modern palette matches the live Astryx neutral ramp" {
  let light = @modern.palette(scheme=Light)
  let dark = @modern.palette(scheme=Dark)
  assert_eq(light.primary, test_color_byte(r=0, g=100, b=224))
  assert_eq(light.on_primary, test_color_byte(r=255, g=255, b=255))
  assert_eq(light.background, test_color_byte(r=241, g=244, b=247))
  assert_eq(light.surface, test_color_byte(r=255, g=255, b=255))
  assert_eq(
    light.surface_variant,
    test_color_byte(r=0, g=0, b=0, a=15.0 / 255.0),
  )
  assert_eq(light.foreground, test_color_byte(r=10, g=19, b=23))
  assert_eq(light.muted, test_color_byte(r=68, g=85, b=100))
  assert_eq(light.outline, test_color_byte(r=5, g=54, b=89, a=25.0 / 255.0))
  assert_eq(
    light.outline_variant,
    test_color_byte(r=5, g=54, b=89, a=25.0 / 255.0),
  )
  assert_eq(
    light.secondary_container,
    test_color_byte(r=0, g=0, b=0, a=15.0 / 255.0),
  )
  assert_eq(
    light.primary_container,
    test_color_byte(r=0, g=130, b=251, a=51.0 / 255.0),
  )
  assert_eq(light.focus, light.primary)
  assert_eq(dark.primary, test_color_byte(r=1, g=113, b=227))
  assert_eq(dark.on_primary, test_color_byte(r=255, g=255, b=255))
  assert_eq(dark.background, test_color_byte(r=17, g=17, b=18))
  assert_eq(dark.surface, test_color_byte(r=31, g=31, b=34))
  assert_eq(
    dark.surface_variant,
    test_color_byte(r=255, g=255, b=255, a=26.0 / 255.0),
  )
  assert_eq(dark.foreground, test_color_byte(r=223, g=226, b=229))
  assert_eq(dark.muted, test_color_byte(r=176, g=181, b=187))
  assert_eq(dark.outline, test_color_byte(r=242, g=244, b=246, a=25.0 / 255.0))
  assert_eq(
    dark.outline_variant,
    test_color_byte(r=242, g=244, b=246, a=25.0 / 255.0),
  )
  assert_eq(
    dark.secondary_container,
    test_color_byte(r=255, g=255, b=255, a=26.0 / 255.0),
  )
  assert_eq(
    dark.primary_container,
    test_color_byte(r=0, g=130, b=251, a=63.0 / 255.0),
  )
  assert_eq(dark.focus, dark.primary)
}

///|
test "modern extra neutral tokens match the Astryx source values" {
  assert_eq(
    @modern.muted_fill(scheme=Light),
    test_color_byte(r=5, g=54, b=89, a=12.0 / 255.0),
  )
  assert_eq(
    @modern.muted_fill(scheme=Dark),
    test_color_byte(r=17, g=17, b=18, a=127.0 / 255.0),
  )
  assert_eq(
    @modern.neutral_fill(scheme=Light),
    test_color_byte(r=0, g=0, b=0, a=15.0 / 255.0),
  )
  assert_eq(
    @modern.neutral_fill(scheme=Dark),
    test_color_byte(r=255, g=255, b=255, a=26.0 / 255.0),
  )
  assert_eq(
    @modern.accent_muted(scheme=Light),
    test_color_byte(r=0, g=130, b=251, a=51.0 / 255.0),
  )
  assert_eq(
    @modern.control_border(scheme=Light),
    test_color_byte(r=135, g=141, b=149),
  )
  assert_eq(
    @modern.control_border(scheme=Dark),
    test_color_byte(r=102, g=106, b=112),
  )
  assert_eq(
    @modern.disabled_text(scheme=Light),
    test_color_byte(r=164, g=176, b=188),
  )
  assert_eq(
    @modern.disabled_text(scheme=Dark),
    test_color_byte(r=111, g=116, b=124),
  )
  assert_eq(
    @modern.emphasized_border(scheme=Light),
    test_color_byte(r=204, g=211, b=219),
  )
  assert_eq(
    @modern.emphasized_border(scheme=Dark),
    test_color_byte(r=73, g=77, b=83),
  )
  assert_eq(
    @modern.error_muted(scheme=Light),
    test_color_byte(r=227, g=25, b=59, a=51.0 / 255.0),
  )
  assert_eq(
    @modern.popover_surface(scheme=Light),
    test_color_byte(r=255, g=255, b=255),
  )
  assert_eq(
    @modern.popover_surface(scheme=Dark),
    test_color_byte(r=40, g=41, b=44),
  )
}

///|
test "modern palette clears AA text contrast in both schemes" {
  let light = @modern.palette(scheme=Light)
  let dark = @modern.palette(scheme=Dark)
  assert_true(contrast_ratio(light.foreground, light.background) >= 4.5)
  assert_true(contrast_ratio(light.muted, light.background) >= 4.5)
  assert_true(contrast_ratio(light.primary, light.on_primary) >= 4.5)
  assert_true(contrast_ratio(light.focus, light.background) >= 3.0)
  assert_true(contrast_ratio(dark.foreground, dark.background) >= 4.5)
  assert_true(contrast_ratio(dark.muted, dark.background) >= 4.5)
  assert_true(contrast_ratio(dark.primary, dark.on_primary) >= 4.5)
  assert_true(contrast_ratio(dark.focus, dark.background) >= 3.0)
}

///|
test "modern control tokens keep one-pixel borders and two-pixel focus" {
  let theme = @modern.light_theme()
  let set = @views.minimal_control_theme_set(theme)
  assert_eq(set.text_field.normal.border_width, 1.0)
  assert_eq(set.text_field.focused.border_width, 2.0)
  assert_true(set.text_field.focused.border == theme.palette.focus)
  assert_eq(set.button.primary.radius, theme.radius_scale.md)
  assert_eq(set.text_field.font.size, 14.0)
  assert_eq(set.surface.raised_padding, theme.layout_scale.card_padding)
}

///|
test "modern elevation is restrained and present" {
  let theme = @modern.light_theme()
  assert_true(theme.shadow_scale.sm.blur_radius > 0.0)
  assert_true(theme.shadow_scale.md.blur_radius > 0.0)
  assert_true(theme.shadow_scale.lg.blur_radius > 0.0)
  assert_true(theme.shadow_scale.lg.color.a < 0.2)
  assert_true(theme.shadow_scale.md.offset.y > 0.0)
  assert_true(theme.shadow_scale.lg.offset.y <= 6.0)
}

///|
fn contrast_ratio(a : @core.Color, b : @core.Color) -> Double {
  let la = relative_luminance(a)
  let lb = relative_luminance(b)
  if la > lb {
    (la + 0.05) / (lb + 0.05)
  } else {
    (lb + 0.05) / (la + 0.05)
  }
}

///|
fn test_color_byte(
  r~ : Int32,
  g~ : Int32,
  b~ : Int32,
  a~ : Double = 1.0,
) -> @core.Color {
  @core.Color::rgba(
    r=r.to_double() / 255.0,
    g=g.to_double() / 255.0,
    b=b.to_double() / 255.0,
    a~,
  )
}

///|
fn relative_luminance(color : @core.Color) -> Double {
  let r = linear_channel(color.r)
  let g = linear_channel(color.g)
  let b = linear_channel(color.b)
  r * 0.2126 + g * 0.7152 + b * 0.0722
}

///|
fn linear_channel(value : Double) -> Double {
  if value <= 0.04045 {
    value / 12.92
  } else {
    @math.pow((value + 0.055) / 1.055, 2.4)
  }
}
