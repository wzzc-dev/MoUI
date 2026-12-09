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
    fast_ms: 100.0,
    normal_ms: 160.0,
    slow_ms: 240.0,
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
  let foreground = color_byte(r=30, g=37, b=48)
  let muted = color_byte(r=92, g=103, b=116)
  let outline = color_byte(r=216, g=221, b=227)
  {
    ..@core.ColorPalette::from_seed(
      primary=color_byte(r=79, g=70, b=229),
      Light,
      foreground~,
      background=color_byte(r=247, g=248, b=250),
      surface=color_byte(r=255, g=255, b=255),
      surface_variant=color_byte(r=241, g=243, b=245),
      outline~,
      muted~,
    ),
    secondary: color_byte(r=91, g=107, b=140),
    primary_container: color_byte(r=238, g=240, b=255),
    on_primary_container: color_byte(r=55, g=48, b=163),
    on_surface: foreground,
    on_surface_variant: muted,
    outline_variant: color_byte(r=230, g=233, b=237),
    focus: color_byte(r=79, g=70, b=229),
    scrim: color(r=0.0, g=0.0, b=0.0, a=0.34),
  }
}

///|
fn modern_dark_palette() -> @core.ColorPalette {
  let foreground = color_byte(r=232, g=237, b=242)
  let muted = color_byte(r=165, g=177, b=189)
  let outline = color_byte(r=50, g=58, b=68)
  {
    ..@core.ColorPalette::from_seed(
      primary=color_byte(r=168, g=183, b=255),
      Dark,
      foreground~,
      background=color_byte(r=15, g=18, b=22),
      surface=color_byte(r=23, g=27, b=32),
      surface_variant=color_byte(r=32, g=38, b=45),
      outline~,
      muted~,
    ),
    secondary: color_byte(r=157, g=180, b=208),
    primary_container: color_byte(r=37, g=43, b=74),
    on_primary_container: color_byte(r=221, g=226, b=255),
    on_surface: foreground,
    on_surface_variant: muted,
    outline_variant: color_byte(r=42, g=48, b=56),
    focus: color_byte(r=168, g=183, b=255),
    scrim: color(r=0.0, g=0.0, b=0.0, a=0.62),
  }
}

///|
fn modern_spacing() -> @core.SpacingScale {
  { xs: 4.0, sm: 8.0, md: 12.0, lg: 16.0, xl: 24.0, }
}

///|
fn modern_radius() -> @core.RadiusScale {
  { sm: 6.0, md: 8.0, lg: 12.0, pill: 999.0, }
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
  let label = @core.FontSpec::new(size=13.0, weight=550, line_height=17.0)
  {
    display: @core.FontSpec::new(size=28.0, weight=600, line_height=32.0),
    headline: @core.FontSpec::new(size=20.0, weight=600, line_height=26.0),
    title: @core.FontSpec::new(size=16.0, weight=600, line_height=22.0),
    subtitle: @core.FontSpec::new(size=14.0, weight=600, line_height=20.3),
    body: @core.FontSpec::new(size=14.0, weight=400, line_height=20.3),
    label,
    caption: @core.FontSpec::new(size=12.0, weight=400, line_height=16.0),
    overline: @core.FontSpec::new(size=11.0, weight=600, line_height=14.0),
    control: label,
  }
}

///|
fn modern_shadow_scale(scheme : @core.ColorScheme) -> @core.ShadowScale {
  let (sm_alpha, md_alpha, lg_alpha) = match scheme {
    Light => (0.04, 0.08, 0.12)
    Dark => (0.24, 0.34, 0.46)
  }
  {
    sm: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=sm_alpha),
      offset=@core.Point::new(x=0.0, y=1.0),
      blur_radius=2.0,
    ),
    md: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=md_alpha),
      offset=@core.Point::new(x=0.0, y=4.0),
      blur_radius=12.0,
      spread=-2.0,
    ),
    lg: @core.ShadowStyle::new(
      color=color(r=0.0, g=0.0, b=0.0, a=lg_alpha),
      offset=@core.Point::new(x=0.0, y=8.0),
      blur_radius=24.0,
      spread=-4.0,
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
