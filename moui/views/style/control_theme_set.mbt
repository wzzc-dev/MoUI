///|
/// First-class component theme aggregate owned by `moui/views`. Each field is a
/// per-control token set; controls resolve variant/state at paint time. An app
/// that wants a branded design system sets this once on the root environment
/// (via the ambient resolver) and every control inherits it.
#derive(Eq, Debug, ToJson)
pub(all) struct ControlThemeSet {
  button : ButtonTheme
  text_field : TextFieldTheme
  surface : SurfaceTheme
  choice_control : ChoiceControlTheme
  progress : ProgressTheme
  slider : SliderTheme
  picker : PickerTheme
  feedback : FeedbackTheme
  badge : BadgeTheme
  form_validation : FormValidationTheme
}

///|
pub extend ControlThemeSet with Debug::{to_repr}

///|
pub extend ControlThemeSet with Eq::{not_equal, equal}

///|
pub extend ControlThemeSet with ToJson::{to_json}

///|
/// Derive the default neutral `ControlThemeSet` for the Minimal preset from a
/// resolved neutral `core.Theme`. This mirrors the neutral control styles the
/// legacy `@views.ButtonStyle::filled/tonal/outline/ghost` helpers produced,
/// but expressed as token sets so controls can resolve variant/state at paint
/// time without a `style?` argument. Branded addons call this for the base and
/// then overlay their own tokens.
pub fn minimal_control_theme_set(theme : @core.Theme) -> ControlThemeSet {
  let palette = theme.palette
  let scheme = theme.scheme
  let spacing = theme.spacing_scale
  let radius = theme.radius_scale
  let typography = theme.typography
  let transparent = @core.Color::rgba(r=0.0, g=0.0, b=0.0, a=0.0)
  let state_layer = minimal_state_layer(palette)
  let button = {
    primary: ControlStateTokens::new(
      foreground=palette.on_primary,
      background=palette.primary,
      border=palette.primary,
      border_width=0.0,
      radius=radius.md,
    ),
    tonal: ControlStateTokens::new(
      // Light deepens the accent label and the tint so Tonal cannot be
      // mistaken for the neutral Disabled swatch; dark keeps the accent
      // legible on its own dark tint.
      foreground=match scheme {
        Light => palette.primary.darken(0.14)
        Dark => palette.primary
      },
      background=match scheme {
        Light => palette.surface.lerp(palette.primary, 0.16)
        Dark => palette.surface.lerp(palette.primary, 0.12)
      },
      border=palette.surface_variant,
      border_width=0.0,
      radius=radius.md,
    ),
    outline: ControlStateTokens::new(
      foreground=palette.foreground,
      background=transparent,
      // Full-strength `outline`: an 0.8 alpha on top of the 0.580 stroke lands
      // at 2.5:1 against white, under the 3:1 non-text target.
      border=palette.outline,
      border_width=1.0,
      radius=radius.md,
    ),
    ghost: ControlStateTokens::new(
      foreground=palette.foreground,
      background=transparent,
      border=transparent,
      border_width=0.0,
      radius=radius.md,
    ),
    subtle: ControlStateTokens::new(
      // `subtle` carries a resting neutral fill (shadcn "secondary"); `ghost`
      // stays transparent until hover. Byte-identical tokens made the two
      // declared variants paint as one control.
      foreground=palette.foreground,
      background=palette.surface_variant,
      border=transparent,
      border_width=0.0,
      radius=radius.md,
    ),
    subtle_brand: ControlStateTokens::new(
      foreground=palette.primary,
      background=transparent,
      border=transparent,
      border_width=0.0,
      radius=radius.md,
    ),
    state_layer,
  }
  let text_field = {
    normal: ControlStateTokens::new(
      foreground=palette.foreground,
      background=palette.surface,
      // Full-strength `outline`; the former 0.85 alpha pushed the hairline to
      // 2.5:1 against white.
      border=palette.outline,
      border_width=1.0,
      radius=radius.md,
    ),
    focused: ControlStateTokens::new(
      foreground=palette.foreground,
      background=palette.surface,
      border=palette.focus,
      border_width=2.0,
      radius=radius.md,
    ),
    disabled: ControlStateTokens::new(
      foreground=palette.muted,
      background=palette.surface_variant,
      border=palette.outline_variant,
      border_width=1.0,
      radius=radius.md,
    ),
    placeholder: palette.muted,
    cursor: palette.focus,
    font: typography.body,
    appearance: Outline,
  }
  let layout = theme.layout_scale
  let surface = {
    base_padding: spacing.md,
    raised_padding: layout.card_padding,
    overlay_padding: layout.overlay_padding,
    base_radius: radius.md,
    raised_radius: radius.lg,
    overlay_radius: radius.lg,
    // Elevation flows from the theme's shadow scale so a preset can lift
    // cards/popovers without overriding control tokens. Minimal's `sm` is a
    // near-invisible hairline and `md` a soft mid shadow; Desktop's are the
    // tuned card/popover pair.
    base_shadow: None,
    raised_shadow: Some(theme.shadow_scale.sm),
    overlay_shadow: Some(theme.shadow_scale.md),
  }
  let choice_control = {
    foreground: palette.foreground,
    selected_color: palette.primary,
    disabled_foreground: palette.muted,
    disabled_selected_color: palette.primary.multiply_alpha(0.42),
    control_size: 20.0,
    box_shape: Square,
    check_style: Checkmark,
  }
  let progress : ProgressTheme = {
    foreground: palette.primary,
    background: palette.surface_variant,
    radius: radius.pill,
  }
  let slider = {
    foreground: palette.primary,
    // Matches the legacy `SliderStyle::default` track fill so unifying the two
    // sources does not shift the rendered track opacity.
    background: palette.surface_variant.multiply_alpha(0.7),
    thumb_color: palette.primary,
    track_height: 4.0,
    thumb_size: 18.0,
    radius: radius.pill,
    thumb_shape: Circle,
  }
  let picker : PickerTheme = {
    font: typography.control,
    foreground: palette.foreground,
    background: @core.Brush::solid(palette.surface),
    radius: radius.md,
    popup_max_height: 200.0,
  }
  let feedback_background_alpha = match scheme {
    Light => 0.14
    Dark => 0.24
  }
  let feedback : FeedbackTheme = {
    neutral: tone_tokens(palette.muted, feedback_background_alpha, 0.78),
    info: tone_tokens(palette.info, feedback_background_alpha, 0.78),
    success: tone_tokens(palette.success, feedback_background_alpha, 0.78),
    warning: tone_tokens(palette.warning, feedback_background_alpha, 0.78),
    danger: tone_tokens(palette.danger, feedback_background_alpha, 0.78),
    radius: radius.md,
    padding: spacing.sm,
  }
  let badge_neutral : ToneTokens = {
    foreground: palette.foreground,
    background: palette.surface_variant,
    border: palette.outline.multiply_alpha(0.42),
  }
  // Badge tones follow the palette's container rule instead of filling with the
  // raw semantic hue: a saturated success/warning pill beside a neutral gray
  // ramp is what made the badges read as web tags. The fill is the tone lerped
  // toward the surface; the label is the tone pushed away from it, so the hue
  // stays legible at caption size (light scheme: 6.5:1 success, 5.2:1 warning)
  // without shouting. `ColorPalette` derives containers for
  // primary/secondary/tertiary/error only — there is no `success_container` —
  // so the rule is mirrored here; keep it in step with `ColorPalette::from_seed`.
  fn badge_tone(tone : @core.Color) -> ToneTokens {
    {
      foreground: match scheme {
        Light => tone.darken(0.30)
        Dark => tone.lighten(0.35)
      },
      background: tone.lerp(palette.surface, 0.84),
      border: tone.lerp(palette.surface, 0.55),
    }
  }
  let badge : BadgeTheme = {
    neutral: badge_neutral,
    accent: badge_tone(palette.info),
    success: badge_tone(palette.success),
    warning: badge_tone(palette.warning),
    danger: badge_tone(palette.danger),
    radius: radius.pill,
    padding: 3.0,
    padding_x: 8.0,
  }
  let form_validation : FormValidationTheme = {
    foreground: palette.danger,
    background: palette.danger.multiply_alpha(0.12),
    border: palette.danger.multiply_alpha(0.72),
    radius: radius.md,
    padding: spacing.md,
  }
  {
    button,
    text_field,
    surface,
    choice_control,
    progress,
    slider,
    picker,
    feedback,
    badge,
    form_validation,
  }
}

///|
fn minimal_state_layer(palette : @core.ColorPalette) -> StateLayerTokens {
  // State layers overlay the *foreground* tone, not the brand color: a hover
  // on a ghost button or a list row must read as a neutral tint, otherwise
  // every hover in a branded theme turns brand-colored. Selected rows still
  // read as selected through the heavier alpha and the control's own token.
  {
    color: palette.foreground,
    hover_alpha: 0.06,
    focus_alpha: 0.10,
    pressed_alpha: 0.10,
    dragged_alpha: 0.14,
    selected_alpha: 0.10,
    disabled_alpha: 0.38,
    // A disabled control reads as "off": neutral surface, muted-to-foreground
    // label. The former "brand fill at 0.38 alpha" is what made Disabled and
    // Tonal indistinguishable. The foreground stays at full strength here
    // because `.disabled(true)` already wraps the subtree in `PushOpacity(0.42)`
    // (`moui/core/modifier_env.mbt`); fading the token as well put the label at
    // 1.5:1 against its own pill, which is unreadable rather than disabled.
    disabled_foreground: Some(palette.foreground),
    disabled_background: Some(palette.surface_variant),
  }
}

///|
fn tone_tokens(
  foreground : @core.Color,
  background_alpha : Double,
  border_alpha : Double,
) -> ToneTokens {
  {
    foreground,
    background: foreground.multiply_alpha(background_alpha),
    border: foreground.multiply_alpha(border_alpha),
  }
}

///|
/// Resolve the views-owned `ControlThemeSet` for a neutral `core.Theme`,
/// falling back to the neutral theme when none is supplied. Composite
/// views use this for construction-time reads; leaf children resolve
/// variant/state at paint time against the ambient `ControlThemeSet`.
pub fn views_ambient_control_theme(theme : @core.Theme) -> ControlThemeSet {
  minimal_control_theme_set(theme)
}
