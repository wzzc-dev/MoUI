///|
pub fn[Msg] badge(
  label : String,
  tone~ : @style.BadgeTone = Neutral,
  theme? : @core.Theme,
  style? : @style.BadgeStyle,
  width? : Double,
  height~ : Double = 24.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let style = style.unwrap_or_else(() => {
    @style.BadgeStyle::default(theme=resolved_theme)
  })
  // The label hugs its text: horizontal padding lives in a padding layout
  // rather than being subtracted from a fixed width, so the pill grows with the
  // label instead of stretching an empty 72pt box.
  let label_view = @text.text(
    label,
    role=Caption,
    theme=resolved_theme,
    height=height - style.padding * 2.0,
  ).foreground(badge_foreground(tone, style))
  @container.container(
    @container.padding_layout(
      child=label_view,
      insets=@core.Insets::symmetric(
        horizontal=style.padding_x,
        vertical=style.padding,
      ),
    ),
    width?,
    height~,
    background=badge_background(tone, style),
    border=badge_border(tone, style),
    corner_radius=@common.view_min_double(height / 2.0, style.radius),
    padding=0.0,
  ).semantics_role(Text)
}

///|
pub fn[Msg] status_badge(
  label : String,
  tone~ : @style.BadgeTone = Neutral,
  detail~ : String = "",
  theme? : @core.Theme,
  style? : @style.BadgeStyle,
  width? : Double,
  height~ : Double = 24.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let base = badge(label, tone~, theme=resolved_theme, style?, width?, height~).accessibility_label(
    "Status: " + label,
  )
  if detail == "" {
    base
  } else {
    base.semantics_description(detail)
  }
}

///|
pub fn[Msg] stat_card(
  label : String,
  value : String,
  caption~ : String = "",
  tone~ : @style.FeedbackTone = Neutral,
  theme? : @core.Theme,
  style? : @style.FeedbackStyle,
  width? : Double,
  height? : Double,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let style = style.unwrap_or_else(() => {
    @style.FeedbackStyle::default(theme=resolved_theme)
  })
  // Content-sized rows: the old 180 × 116 box pinned each line to
  // `width - 24` and 22/34/22, so a longer metric was clipped by the run frame
  // instead of growing the tile. `Center` keeps the metric-tile look — every
  // row centers on the widest one — without a fixed box.
  let rows : Array[@core.View[Msg]] = [
    @text.text(label, role=Caption, theme=resolved_theme),
    @text.text(value, role=Title, theme=resolved_theme).foreground(
      stat_value_color(tone, style, resolved_theme),
    ),
  ]
  if caption != "" {
    rows.push(@text.text(caption, role=Caption, theme=resolved_theme))
  }
  @container.container(
    @layout.column(rows, spacing=resolved_theme.spacing_scale.xs, align=Center),
    width?,
    height?,
    variant=Raised,
    theme=resolved_theme,
    padding=resolved_theme.spacing_scale.md,
  )
}

///|
/// Neutral metrics use the body foreground; a tone's accent is only for cards
/// that carry a semantic reading (success / warning / error).
fn stat_value_color(
  tone : @style.FeedbackTone,
  style : @style.FeedbackStyle,
  theme : @core.Theme,
) -> @core.Color {
  match tone {
    Neutral => theme.palette.foreground
    _ => @controls.feedback_accent(tone, style)
  }
}

///|
fn badge_background(
  tone : @style.BadgeTone,
  style : @style.BadgeStyle,
) -> @core.Color {
  badge_tone_style(tone, style).background
}

///|
fn badge_foreground(
  tone : @style.BadgeTone,
  style : @style.BadgeStyle,
) -> @core.Color {
  badge_tone_style(tone, style).foreground
}

///|
fn badge_border(
  tone : @style.BadgeTone,
  style : @style.BadgeStyle,
) -> @core.BorderStyle? {
  Some(
    @core.BorderStyle::new(
      brush=@core.Brush::solid(badge_tone_style(tone, style).border),
      width=1.0,
    ),
  )
}

///|
fn badge_tone_style(
  tone : @style.BadgeTone,
  style : @style.BadgeStyle,
) -> @style.ToneStyle {
  match tone {
    Neutral => style.neutral
    Accent => style.accent
    Success => style.success
    Warning => style.warning
    Danger => style.danger
  }
}
