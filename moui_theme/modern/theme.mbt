///|
/// First-party Modern theme preview.
///
/// The preset is intentionally an addon package: applications opt in by
/// passing `@modern.light_theme()` / `@modern.dark_theme()` to a root view,
/// while the framework defaults and every existing preset remain unchanged.
/// Astryx is used only as a visual/token/interaction reference.

///|
#derive(Eq, Debug, ToJson)
pub(all) enum ModernDensity {
  Compact
  Standard
  Comfortable
}

///|
pub extend ModernDensity with Debug::{to_repr}

///|
pub extend ModernDensity with Eq::{not_equal, equal}

///|
pub extend ModernDensity with ToJson::{to_json}

///|
pub fn ModernDensity::label(self : ModernDensity) -> String {
  match self {
    Compact => "compact"
    Standard => "standard"
    Comfortable => "comfortable"
  }
}

///|
pub fn theme(
  scheme~ : @core.ColorScheme = Light,
  density~ : ModernDensity = Standard,
) -> @core.Theme {
  let base = match scheme {
    Light =>
      @core.resolve_minimal_theme(@core.ThemeSpec::minimal_light(), Light)
    Dark => @core.resolve_minimal_theme(@core.ThemeSpec::minimal_dark(), Dark)
  }
  let palette = palette(scheme~)
  base
  .with_palette(palette)
  .with_spacing_scale(modern_spacing())
  .with_radius_scale(modern_radius())
  .with_layout_scale(modern_layout(density))
  .with_typography(modern_typography())
  .with_shadow_scale(modern_shadow_scale(scheme))
  .with_motion({
    fast_ms: 175.0,
    normal_ms: 260.0,
    slow_ms: 410.0,
    easing: @core.EaseInOut,
  })
  .with_surfaces(modern_surfaces(palette, scheme))
}

///|
pub fn light_theme(density~ : ModernDensity = Standard) -> @core.Theme {
  theme(scheme=Light, density~)
}

///|
pub fn dark_theme(density~ : ModernDensity = Standard) -> @core.Theme {
  theme(scheme=Dark, density~)
}

///|
pub fn palette(scheme~ : @core.ColorScheme = Light) -> @core.ColorPalette {
  match scheme {
    Light => modern_light_palette()
    Dark => modern_dark_palette()
  }
}

///|
fn modern_light_palette() -> @core.ColorPalette {
  let primary = color_byte(r=0, g=100, b=224)
  let foreground = color_byte(r=10, g=19, b=23)
  let muted = color_byte(r=68, g=85, b=100)
  let outline = color_byte(r=5, g=54, b=89, a=25.0 / 255.0)
  {
    ..@core.ColorPalette::from_seed(
      primary~,
      Light,
      foreground~,
      background=color_byte(r=241, g=244, b=247),
      surface=color_byte(r=255, g=255, b=255),
      surface_variant=neutral_fill(scheme=Light),
      outline~,
      muted~,
    ),
    secondary: color_byte(r=78, g=96, b=111),
    on_secondary: @core.Color::white(),
    secondary_container: neutral_fill(scheme=Light),
    on_secondary_container: foreground,
    primary_container: accent_muted(scheme=Light),
    on_primary_container: primary,
    on_surface: foreground,
    on_surface_variant: muted,
    tertiary: muted,
    on_tertiary: @core.Color::white(),
    tertiary_container: muted_fill(scheme=Light),
    on_tertiary_container: foreground,
    error: color_byte(r=227, g=25, b=59),
    on_error: @core.Color::white(),
    error_container: error_muted(scheme=Light),
    on_error_container: color_byte(r=123, g=2, b=16),
    outline_variant: outline,
    success: color_byte(r=13, g=134, b=38),
    on_success: @core.Color::white(),
    warning: color_byte(r=233, g=175, b=8),
    on_warning: color_byte(r=10, g=19, b=23),
    info: primary,
    on_info: @core.Color::white(),
    danger: color_byte(r=227, g=25, b=59),
    on_danger: @core.Color::white(),
    focus: primary,
    scrim: color(r=0.0, g=0.0, b=0.0, a=0.34),
  }
}

///|
fn modern_dark_palette() -> @core.ColorPalette {
  let primary = color_byte(r=1, g=113, b=227)
  let foreground = color_byte(r=223, g=226, b=229)
  let muted = color_byte(r=176, g=181, b=187)
  let outline = color_byte(r=242, g=244, b=246, a=25.0 / 255.0)
  {
    ..@core.ColorPalette::from_seed(
      primary~,
      Dark,
      foreground~,
      background=color_byte(r=17, g=17, b=18),
      surface=color_byte(r=31, g=31, b=34),
      surface_variant=neutral_fill(scheme=Dark),
      outline~,
      muted~,
    ),
    secondary: muted,
    on_secondary: color_byte(r=10, g=19, b=23),
    secondary_container: neutral_fill(scheme=Dark),
    on_secondary_container: foreground,
    primary_container: accent_muted(scheme=Dark),
    on_primary_container: color_byte(r=62, g=158, b=251),
    on_surface: foreground,
    on_surface_variant: muted,
    tertiary: muted,
    on_tertiary: color_byte(r=10, g=19, b=23),
    tertiary_container: muted_fill(scheme=Dark),
    on_tertiary_container: foreground,
    error: color_byte(r=245, g=57, b=79),
    on_error: color_byte(r=10, g=19, b=23),
    error_container: error_muted(scheme=Dark),
    on_error_container: color_byte(r=255, g=178, b=184),
    outline_variant: outline,
    success: color_byte(r=13, g=134, b=38),
    on_success: @core.Color::white(),
    warning: color_byte(r=242, g=192, b=11),
    on_warning: color_byte(r=10, g=19, b=23),
    info: color_byte(r=0, g=100, b=224),
    on_info: @core.Color::white(),
    danger: color_byte(r=245, g=57, b=79),
    on_danger: color_byte(r=10, g=19, b=23),
    focus: primary,
    scrim: color(r=0.0, g=0.0, b=0.0, a=0.62),
  }
}

///|
fn modern_spacing() -> @core.SpacingScale {
  { xs: 4.0, sm: 8.0, md: 12.0, lg: 16.0, xl: 24.0, }
}

///|
fn modern_radius() -> @core.RadiusScale {
  { sm: 6.0, md: 10.0, lg: 12.0, pill: 999.0, }
}

///|
fn modern_layout(density : ModernDensity) -> @core.LayoutScale {
  match density {
    Compact =>
      {
        control_height: 28.0,
        control_padding_x: 10.0,
        row_height: 28.0,
        card_padding: 10.0,
        overlay_padding: 6.0,
        dialog_padding: 8.0,
      }
    Standard =>
      {
        control_height: 32.0,
        control_padding_x: 12.0,
        row_height: 32.0,
        card_padding: 12.0,
        overlay_padding: 8.0,
        dialog_padding: 12.0,
      }
    Comfortable =>
      {
        control_height: 36.0,
        control_padding_x: 14.0,
        row_height: 36.0,
        card_padding: 16.0,
        overlay_padding: 10.0,
        dialog_padding: 16.0,
      }
  }
}

///|
fn modern_typography() -> @core.TypographyScale {
  let label = @core.FontSpec::new(size=14.0, weight=500, line_height=20.0)
  {
    display: @core.FontSpec::new(size=42.0, weight=600, line_height=52.0),
    headline: @core.FontSpec::new(size=20.0, weight=600, line_height=28.0),
    title: @core.FontSpec::new(size=16.0, weight=600, line_height=22.0),
    subtitle: @core.FontSpec::new(size=14.0, weight=600, line_height=20.0),
    body: @core.FontSpec::new(size=14.0, weight=400, line_height=20.0),
    label,
    caption: @core.FontSpec::new(size=12.0, weight=400, line_height=16.0),
    overline: @core.FontSpec::new(size=11.0, weight=600, line_height=14.0),
    control: label,
  }
}

///|
fn modern_shadow_scale(scheme : @core.ColorScheme) -> @core.ShadowScale {
  let (sm_alpha, md_alpha, lg_alpha) = match scheme {
    Light => (0.06, 0.10, 0.12)
    Dark => (0.20, 0.24, 0.30)
  }
  {
    sm: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=sm_alpha),
      offset=@core.Point::new(x=0.0, y=1.0),
      blur_radius=3.0,
    ),
    md: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=md_alpha),
      offset=@core.Point::new(x=0.0, y=2.0),
      blur_radius=8.0,
    ),
    lg: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=lg_alpha),
      offset=@core.Point::new(x=0.0, y=6.0),
      blur_radius=20.0,
    ),
  }
}

///|
fn modern_surfaces(
  palette : @core.ColorPalette,
  scheme : @core.ColorScheme,
) -> @core.SurfaceScale {
  let overlay = popover_surface(scheme~)
  {
    base: @core.Brush::solid(palette.background),
    raised: @core.Brush::solid(palette.surface),
    overlay: @core.Brush::solid(overlay),
  }
}

///|
/// Extra neutral tokens that the resolved `ColorPalette` cannot carry without
/// overloading a semantic role. The preview and the theme tests read these
/// through named helpers so the live Astryx values stay auditable.
pub fn muted_fill(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=5, g=54, b=89, a=12.0 / 255.0)
    Dark => color_byte(r=17, g=17, b=18, a=127.0 / 255.0)
  }
}

///|
pub fn neutral_fill(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=0, g=0, b=0, a=15.0 / 255.0)
    Dark => color_byte(r=255, g=255, b=255, a=26.0 / 255.0)
  }
}

///|
pub fn accent_muted(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=0, g=130, b=251, a=51.0 / 255.0)
    Dark => color_byte(r=0, g=130, b=251, a=63.0 / 255.0)
  }
}

///|
pub fn control_border(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=135, g=141, b=149)
    Dark => color_byte(r=102, g=106, b=112)
  }
}

///|
pub fn disabled_text(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=164, g=176, b=188)
    Dark => color_byte(r=111, g=116, b=124)
  }
}

///|
pub fn emphasized_border(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=204, g=211, b=219)
    Dark => color_byte(r=73, g=77, b=83)
  }
}

///|
pub fn error_muted(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=227, g=25, b=59, a=51.0 / 255.0)
    Dark => color_byte(r=245, g=57, b=79, a=63.0 / 255.0)
  }
}

///|
pub fn popover_surface(scheme~ : @core.ColorScheme = Light) -> @core.Color {
  match scheme {
    Light => color_byte(r=255, g=255, b=255)
    Dark => color_byte(r=40, g=41, b=44)
  }
}

///|
pub fn page_radius() -> Double {
  28.0
}

///|
fn color_byte(
  r~ : Int32,
  g~ : Int32,
  b~ : Int32,
  a~ : Double = 1.0,
) -> @core.Color {
  color(
    r=r.to_double() / 255.0,
    g=g.to_double() / 255.0,
    b=b.to_double() / 255.0,
    a~,
  )
}

///|
fn color(
  r~ : Double,
  g~ : Double,
  b~ : Double,
  a~ : Double = 1.0,
) -> @core.Color {
  @core.Color::rgba(r~, g~, b~, a~)
}
