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
  width~ : Double = 180.0,
  height~ : Double = 116.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let style = style.unwrap_or_else(() => {
    @style.FeedbackStyle::default(theme=resolved_theme)
  })
  let rows : Array[@core.View[Msg]] = [
    @text.text(
      label,
      role=Caption,
      theme=resolved_theme,
      width=width - 24.0,
      height=22.0,
    ),
    @text.text(
      value,
      role=Title,
      theme=resolved_theme,
      width=width - 24.0,
      height=34.0,
    ).foreground(@controls.feedback_accent(tone, style)),
  ]
  if caption != "" {
    rows.push(
      @text.text(
        caption,
        role=Caption,
        theme=resolved_theme,
        width=width - 24.0,
        height=22.0,
      ),
    )
  }
  @container.container(
    @layout.column(rows, spacing=resolved_theme.spacing_scale.xs, align=Start),
    width~,
    height~,
    variant=Raised,
    theme=resolved_theme,
    padding=resolved_theme.spacing_scale.md,
  )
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
