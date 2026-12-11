///|
pub fn[Msg] chip(
  label : String,
  selected~ : Bool = false,
  on_click~ : Msg? = None,
  variant~ : @style.ChipVariant = Soft,
  theme? : @core.Theme,
  width? : Double,
  height~ : Double = 32.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  // Content-sized by default: a four-character tag used to paint a mostly
  // empty pill because the label box was `width - 18` of a hard-coded 112.
  // The label is measured by the layout, the pill hugs it, and an explicit
  // `width` still pins the frame for callers that want a fixed column.
  // The border rides on `container_box`, which paints fill and stroke with the
  // same `rounded` rect; `View::border` used a zero radius here, so the stroke
  // was square against a fully rounded fill.
  let surfaced = @container.container(
      @container.padding_layout(
        child=@text.text(
          label,
          role=Control,
          theme=resolved_theme,
          height=height - 8.0,
        ).foreground(chip_foreground(selected, resolved_theme)),
        insets=@core.Insets::symmetric(horizontal=12.0, vertical=4.0),
      ),
      width?,
      height~,
      background=chip_background(selected, variant, resolved_theme),
      border=chip_border(selected, variant, resolved_theme),
      corner_radius=height / 2.0,
      padding=0.0,
    )
    .semantics_role(Button)
    .semantics_selected(selected~)
  match on_click {
    Some(message) => surfaced.on_tap(message)
    None => surfaced
  }
}

///|
pub fn[Msg] tag(
  label : String,
  theme? : @core.Theme,
  width? : Double,
  height~ : Double = 28.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  chip(
    label,
    selected=false,
    variant=Outline,
    theme=resolved_theme,
    width?,
    height~,
  ).semantics_role(Text)
}

///|
pub fn[Msg] filter_chip(
  label : String,
  selected~ : Bool,
  on_change~ : (Bool) -> Msg,
  theme? : @core.Theme,
  width? : Double,
  height~ : Double = 32.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  chip(
    label,
    selected~,
    on_click=Some(on_change(!selected)),
    variant=Soft,
    theme=resolved_theme,
    width?,
    height~,
  )
}

///|
pub fn[Msg] choice_chip(
  label : String,
  selected~ : Bool,
  on_select~ : Msg,
  theme? : @core.Theme,
  width? : Double,
  height~ : Double = 32.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  chip(
    label,
    selected~,
    on_click=Some(on_select),
    variant=Filled,
    theme=resolved_theme,
    width?,
    height~,
  )
}

///|
fn chip_foreground(selected : Bool, theme : @core.Theme) -> @core.Color {
  if selected {
    theme.palette.on_primary
  } else {
    theme.palette.foreground
  }
}

///|
fn chip_background(
  selected : Bool,
  variant : @style.ChipVariant,
  theme : @core.Theme,
) -> @core.Color {
  if selected {
    theme.palette.primary
  } else {
    match variant {
      Filled => theme.palette.surface_variant
      Outline => theme.palette.surface.multiply_alpha(0.1)
      Soft => theme.palette.surface_variant.multiply_alpha(0.62)
    }
  }
}

///|
fn chip_border(
  selected : Bool,
  variant : @style.ChipVariant,
  theme : @core.Theme,
) -> @core.BorderStyle? {
  if selected || variant == Outline {
    Some(
      @core.BorderStyle::new(
        brush=@core.Brush::solid(
          if selected {
            theme.palette.primary
          } else {
            theme.palette.outline
          },
        ),
        width=1.0,
      ),
    )
  } else {
    None
  }
}
