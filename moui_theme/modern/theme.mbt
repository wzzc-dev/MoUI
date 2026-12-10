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
  let foreground = color_byte(r=21, g=17, b=12)
  let muted = color_byte(r=68, g=85, b=100)
  let outline = color_byte(r=226, g=223, b=217)
  {
    ..@core.ColorPalette::from_seed(
      primary=color_byte(r=27, g=27, b=27),
      Light,
      foreground~,
      background=color_byte(r=248, g=244, b=237),
      surface=color_byte(r=255, g=255, b=255),
      surface_variant=color_byte(r=240, g=237, b=231),
      outline~,
      muted~,
    ),
    secondary: muted,
    primary_container: color_byte(r=238, g=234, b=227),
    on_primary_container: foreground,
    on_surface: foreground,
    on_surface_variant: muted,
    tertiary: muted,
    outline_variant: color_byte(r=239, g=235, b=229),
    focus: foreground,
    scrim: color(r=0.0, g=0.0, b=0.0, a=0.34),
  }
}

///|
fn modern_dark_palette() -> @core.ColorPalette {
  let foreground = color_byte(r=223, g=226, b=229)
  let muted = color_byte(r=176, g=181, b=187)
  let outline = color_byte(r=58, g=59, b=61)
  {
    ..@core.ColorPalette::from_seed(
      primary=foreground,
      Dark,
      foreground~,
      background=color_byte(r=17, g=17, b=18),
      surface=color_byte(r=31, g=31, b=34),
      surface_variant=color_byte(r=40, g=41, b=44),
      outline~,
      muted~,
    ),
    secondary: muted,
    primary_container: color_byte(r=43, g=44, b=47),
    on_primary_container: foreground,
    on_surface: foreground,
    on_surface_variant: muted,
    tertiary: muted,
    outline_variant: color_byte(r=51, g=52, b=54),
    focus: foreground,
    scrim: color(r=0.0, g=0.0, b=0.0, a=0.62),
  }
}

///|
fn modern_spacing() -> @core.SpacingScale {
  { xs: 4.0, sm: 8.0, md: 12.0, lg: 16.0, xl: 24.0, }
}

///|
fn modern_radius() -> @core.RadiusScale {
  { sm: 8.0, md: 10.0, lg: 12.0, pill: 999.0, }
}

///|
fn modern_layout(density : ModernDensity) -> @core.LayoutScale {
  match density {
    Compact =>
      {
        control_height: 28.0,
        control_padding_x: 10.0,
        row_height: 28.0,
        card_padding: 12.0,
        overlay_padding: 6.0,
        dialog_padding: 16.0,
      }
    Standard =>
      {
        control_height: 32.0,
        control_padding_x: 12.0,
        row_height: 32.0,
        card_padding: 16.0,
        overlay_padding: 8.0,
        dialog_padding: 20.0,
      }
    Comfortable =>
      {
        control_height: 36.0,
        control_padding_x: 14.0,
        row_height: 36.0,
        card_padding: 20.0,
        overlay_padding: 10.0,
        dialog_padding: 24.0,
      }
  }
}

///|
fn modern_typography() -> @core.TypographyScale {
  let label = @core.FontSpec::new(size=14.0, weight=500, line_height=20.0)
  {
    display: @core.FontSpec::new(size=28.0, weight=600, line_height=32.0),
    headline: @core.FontSpec::new(size=20.0, weight=600, line_height=26.0),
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
    Light => (0.05, 0.10, 0.10)
    Dark => (0.16, 0.22, 0.28)
  }
  {
    sm: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=sm_alpha),
      offset=@core.Point::new(x=0.0, y=1.0),
      blur_radius=4.0,
    ),
    md: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=md_alpha),
      offset=@core.Point::new(x=0.0, y=2.0),
      blur_radius=12.0,
    ),
    lg: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=lg_alpha),
      offset=@core.Point::new(x=0.0, y=8.0),
      blur_radius=24.0,
    ),
  }
}

///|
fn modern_surfaces(
  palette : @core.ColorPalette,
  scheme : @core.ColorScheme,
) -> @core.SurfaceScale {
  let overlay = match scheme {
    Light => palette.surface
    Dark => palette.surface_variant
  }
  {
    base: @core.Brush::solid(palette.background),
    raised: @core.Brush::solid(palette.surface),
    overlay: @core.Brush::solid(overlay),
  }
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
