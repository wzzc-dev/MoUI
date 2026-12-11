///|
fn[Msg] feedback_panel(
  message : String,
  tone~ : @style.FeedbackTone,
  action~ : @controls.StateViewAction[Msg]?,
  theme~ : @core.Theme,
  style~ : @style.FeedbackStyle,
  width~ : Double,
  title~ : String,
  height~ : Double,
) -> @core.View[Msg] {
  let text_width = match action {
    Some(_) => width - 128.0
    None => width - 28.0
  }
  let rows : Array[@core.View[Msg]] = []
  if title != "" {
    rows.push(
      @text.text(
        title,
        role=Control,
        theme~,
        width=text_width,
        height=24.0,
        wrap=true,
      ),
    )
  }
  // A feedback message is prose, not a label: it must wrap at the panel's inner
  // width. Single-line layout widened the stretched column that hosts a callout
  // whenever the message did not fit (Showcase Patterns overview overflowed its
  // detail pane and pushed right-aligned controls off the window).
  rows.push(
    @text.text(
      message,
      role=Caption,
      theme~,
      width=text_width,
      height=28.0,
      wrap=true,
    ),
  )
  let body = @layout.column(rows, spacing=theme.spacing_scale.xs, align=Start)
  let content : @core.View[Msg] = match action {
    Some(action) =>
      @layout.row(
        [
          body.expanded(),
          @button.button(
            action.label,
            on_click=action.message,
            variant=Tonal,
            theme~,
            width=92.0,
            height=36.0,
          ),
        ],
        spacing=theme.spacing_scale.sm,
        align=Center,
      )
    None => body
  }
  @container.container(
    content,
    width~,
    height~,
    background=@controls.feedback_background(tone, style),
    corner_radius=style.radius,
    theme~,
    padding=style.padding,
  )
  // Toasts and snackbars float above content; use the large elevation shadow
  // (the only non-zero tier in the minimal theme) so they lift off content.
  .shadow(theme.shadow_scale.lg, radius=style.radius)
  .border(
    @core.BorderStyle::new(
      brush=@core.Brush::solid(@controls.feedback_border(tone, style)),
      width=1.0,
    ),
    radius=style.radius,
  )
}

// feedback_accent, feedback_background, feedback_border, feedback_tone_style
// moved to controls/ sub-package. Use @controls.feedback_* from here.
