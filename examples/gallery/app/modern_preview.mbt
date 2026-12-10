///|
/// Opt-in Modern preview scene for the gallery.
///
/// The official gallery remains the Desktop specimen. This module is a
/// separate program that lets a reviewer compare Desktop and Modern, light
/// and dark, and the Modern density variants without changing any default.
/// Astryx is used only as a visual/token/interaction reference.

///|
#derive(Eq, Debug, ToJson)
pub(all) enum PreviewPreset {
  Desktop
  Modern
}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum PreviewDensity {
  Compact
  Standard
  Comfortable
}

///|
pub extend PreviewPreset with Debug::{to_repr}

///|
pub extend PreviewPreset with Eq::{not_equal, equal}

///|
pub extend PreviewPreset with ToJson::{to_json}

///|
pub extend PreviewDensity with Debug::{to_repr}

///|
pub extend PreviewDensity with Eq::{not_equal, equal}

///|
pub extend PreviewDensity with ToJson::{to_json}

///|
pub fn PreviewPreset::label(self : PreviewPreset) -> String {
  match self {
    Desktop => "desktop"
    Modern => "modern"
  }
}

///|
pub fn PreviewDensity::label(self : PreviewDensity) -> String {
  match self {
    Compact => "compact"
    Standard => "standard"
    Comfortable => "comfortable"
  }
}

///|
pub struct PreviewModel {
  preset : PreviewPreset
  dark : Bool
  density : PreviewDensity
  selected_tab : String
  service_name : String
  notifications : Bool
  channel : String
  volume : Double
  picker_selected : String
  picker_expanded : Bool
}

///|
pub(all) enum PreviewMsg {
  SetPreset(PreviewPreset)
  SetDark(Bool)
  SetDensity(PreviewDensity)
  SetTab(String)
  SetServiceName(String)
  SetNotifications(Bool)
  SetChannel(String)
  SetVolume(Double)
  SetPicker(String)
  SetPickerExpanded(Bool)
  Noop
}

///|
pub fn PreviewModel::new() -> PreviewModel {
  {
    preset: Modern,
    dark: false,
    density: Standard,
    selected_tab: "overview",
    service_name: "gateway-prod",
    notifications: true,
    channel: "email",
    volume: 68.0,
    picker_selected: "api",
    picker_expanded: false,
  }
}

///|
pub fn preview_model(
  preset : PreviewPreset,
  dark : Bool,
  density : PreviewDensity,
) -> PreviewModel {
  { ..PreviewModel::new(), preset, dark, density, }
}

///|
pub fn PreviewModel::update(
  self : PreviewModel,
  msg : PreviewMsg,
) -> PreviewModel {
  update_preview(self, msg)
}

///|
pub fn update_preview(model : PreviewModel, msg : PreviewMsg) -> PreviewModel {
  match msg {
    SetPreset(preset) => { ..model, preset, }
    SetDark(dark) => { ..model, dark, }
    SetDensity(density) => { ..model, density, }
    SetTab(tab) => { ..model, selected_tab: tab, }
    SetServiceName(name) => { ..model, service_name: name, }
    SetNotifications(on) => { ..model, notifications: on, }
    SetChannel(channel) => { ..model, channel, }
    SetVolume(volume) => { ..model, volume, }
    SetPicker(picker) =>
      { ..model, picker_selected: picker, picker_expanded: false, }
    SetPickerExpanded(expanded) => { ..model, picker_expanded: expanded, }
    Noop => model
  }
}

///|
fn preview_set_service_name(value : String) -> PreviewMsg {
  PreviewMsg::SetServiceName(value)
}

///|
fn preview_set_notifications(value : Bool) -> PreviewMsg {
  PreviewMsg::SetNotifications(value)
}

///|
fn preview_set_volume(value : Double) -> PreviewMsg {
  PreviewMsg::SetVolume(value)
}

///|
fn preview_theme(model : PreviewModel) -> @moui.Theme {
  match model.preset {
    Desktop =>
      if model.dark {
        @views.desktop_dark_theme()
      } else {
        @views.desktop_light_theme()
      }
    Modern => {
      let density = match model.density {
        Compact => @modern.ModernDensity::Compact
        Standard => @modern.ModernDensity::Standard
        Comfortable => @modern.ModernDensity::Comfortable
      }
      if model.dark {
        @modern.dark_theme(density~)
      } else {
        @modern.light_theme(density~)
      }
    }
  }
}

///|
fn preview_page_margin() -> Double {
  30.0
}

///|
fn preview_page_width(viewport_width : Double) -> Double {
  viewport_width - preview_page_margin() * 2.0
}

///|
fn preview_content_width(viewport_width : Double) -> Double {
  preview_page_width(viewport_width) - 48.0
}

///|
priv struct PreviewCatalogMetrics {
  page_width : Double
  content_width : Double
  card_width : Double
  stage_width : Double
  card_height : Double
  table_card_height : Double
  overlay_card_height : Double
}

///|
fn preview_catalog_metrics(
  theme : @moui.Theme,
  viewport_width : Double,
) -> PreviewCatalogMetrics {
  let content_width = preview_content_width(viewport_width)
  let card_width = (content_width - 24.0) / 3.0
  let card_height = 172.0 + theme.layout_scale.control_height
  {
    page_width: preview_page_width(viewport_width),
    content_width,
    card_width,
    stage_width: card_width - theme.layout_scale.card_padding * 2.0 - 24.0,
    card_height,
    table_card_height: card_height + 36.0,
    overlay_card_height: card_height + 136.0,
  }
}

///|
fn preview_stage_fill(theme : @moui.Theme, modern : Bool) -> @graphics.Color {
  if modern {
    @modern.muted_fill(scheme=theme.scheme)
  } else {
    theme.palette.surface_variant.multiply_alpha(0.65)
  }
}

///|
fn preview_border(theme : @moui.Theme) -> @graphics.BorderStyle {
  @graphics.BorderStyle::new(
    brush=@graphics.Brush::solid(theme.palette.outline),
    width=1.0,
  )
}

///|
fn preview_card(
  title : String,
  description : String,
  stage : @moui.View[PreviewMsg],
  width : Double,
  height : Double,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let card_padding = theme.layout_scale.card_padding
  let inner_width = width - card_padding * 2.0
  let caption_height = 34.0
  let stage_gap = 10.0
  let stage_height = height - card_padding * 2.0 - caption_height - stage_gap
  let specimen = @views.container(
    @views.center(stage),
    width=inner_width,
    height=stage_height,
    background=preview_stage_fill(theme, modern),
    corner_radius=theme.radius_scale.sm,
    padding=12.0,
    theme~,
  )
  let caption = @views.column(
    [
      @views.text(
        title,
        role=@views.TextRole::Caption,
        theme~,
        height=16.0,
        align=TextStart,
        ellipsis=true,
      ).foreground(theme.palette.foreground),
      @views.text(
        description,
        role=@views.TextRole::Caption,
        theme~,
        height=16.0,
        align=TextStart,
        ellipsis=true,
      ).foreground(theme.palette.muted),
    ],
    spacing=2.0,
    align=@views.CrossAlign::Start,
  )
  @views.container(
    @views.column(
      [specimen, caption],
      spacing=stage_gap,
      align=@views.CrossAlign::Start,
    ),
    width~,
    height~,
    background=theme.palette.surface,
    corner_radius=theme.radius_scale.lg,
    border=Some(preview_border(theme)),
    padding=card_padding,
    theme~,
  )
}

///|
fn preview_section(
  title : String,
  cards : Array[@moui.View[PreviewMsg]],
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  @views.column(
    [
      @views.text(title, role=@views.TextRole::Headline, theme~),
      @views.responsive_grid(
        cards,
        width=metrics.content_width,
        min_column_width=300.0,
        row_spacing=12.0,
        column_spacing=12.0,
      ),
    ],
    spacing=12.0,
    align=@views.CrossAlign::Start,
  ).frame(width=metrics.content_width)
}

///|
fn preview_secondary_fill(
  theme : @moui.Theme,
  modern : Bool,
) -> @graphics.Color {
  if modern {
    @modern.neutral_fill(scheme=theme.scheme)
  } else {
    theme.palette.surface_variant.multiply_alpha(0.72)
  }
}

///|
fn preview_secondary_style(
  theme : @moui.Theme,
  modern : Bool,
) -> @views.ButtonStyle {
  let fill = preview_secondary_fill(theme, modern)
  let disabled_foreground = if modern {
    @modern.disabled_text(scheme=theme.scheme)
  } else {
    theme.palette.muted
  }
  let normal = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(fill),
    radius=theme.radius_scale.md,
  )
  let hovered = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(fill.multiply_alpha(1.35)),
    radius=theme.radius_scale.md,
  )
  let pressed = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(fill.multiply_alpha(1.7)),
    radius=theme.radius_scale.md,
  )
  let disabled = @views.new_control_state_style(
    foreground=disabled_foreground,
    background=@graphics.Brush::solid(fill.multiply_alpha(0.4)),
    radius=theme.radius_scale.md,
  )
  @views.ButtonStyle::new(normal~, hovered~, pressed~, disabled~)
}

///|
fn preview_ghost_style(theme : @moui.Theme) -> @views.ButtonStyle {
  let transparent = @graphics.Color::transparent()
  let hover = theme.palette.foreground.multiply_alpha(0.06)
  let pressed = theme.palette.foreground.multiply_alpha(0.1)
  let normal = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(transparent),
    radius=theme.radius_scale.md,
  )
  let hovered = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(hover),
    radius=theme.radius_scale.md,
  )
  let pressed_state = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(pressed),
    radius=theme.radius_scale.md,
  )
  let disabled = @views.new_control_state_style(
    foreground=theme.palette.muted,
    background=@graphics.Brush::solid(transparent),
    radius=theme.radius_scale.md,
  )
  @views.ButtonStyle::new(normal~, hovered~, pressed=pressed_state, disabled~)
}

///|
fn preview_destructive_style(
  theme : @moui.Theme,
  modern : Bool,
) -> @views.ButtonStyle {
  let fill = if modern {
    @modern.error_muted(scheme=theme.scheme)
  } else {
    theme.palette.error.multiply_alpha(0.12)
  }
  let disabled_foreground = if modern {
    @modern.disabled_text(scheme=theme.scheme)
  } else {
    theme.palette.muted
  }
  let normal = @views.new_control_state_style(
    foreground=theme.palette.error,
    background=@graphics.Brush::solid(fill),
    radius=theme.radius_scale.md,
  )
  let hovered = @views.new_control_state_style(
    foreground=theme.palette.error,
    background=@graphics.Brush::solid(fill.multiply_alpha(1.35)),
    radius=theme.radius_scale.md,
  )
  let pressed = @views.new_control_state_style(
    foreground=theme.palette.error,
    background=@graphics.Brush::solid(fill.multiply_alpha(1.6)),
    radius=theme.radius_scale.md,
  )
  let disabled = @views.new_control_state_style(
    foreground=disabled_foreground,
    background=@graphics.Brush::solid(fill.multiply_alpha(0.35)),
    radius=theme.radius_scale.md,
  )
  @views.ButtonStyle::new(normal~, hovered~, pressed~, disabled~)
}

///|
fn preview_primary_button(
  label : String,
  theme : @moui.Theme,
  height? : Double,
) -> @moui.View[PreviewMsg] {
  @views.button(
    label,
    on_click=Noop,
    variant=@views.ButtonVariant::Primary,
    theme~,
    height?,
  )
}

///|
fn preview_secondary_button(
  label : String,
  theme : @moui.Theme,
  modern : Bool,
  height? : Double,
) -> @moui.View[PreviewMsg] {
  @views.button(
    label,
    on_click=Noop,
    style=preview_secondary_style(theme, modern),
    theme~,
    height?,
  )
}

///|
fn preview_ghost_button(
  label : String,
  theme : @moui.Theme,
  width? : Double,
  height? : Double,
) -> @moui.View[PreviewMsg] {
  @views.button(
    label,
    on_click=Noop,
    style=preview_ghost_style(theme),
    theme~,
    width?,
    height?,
  )
}

///|
fn preview_destructive_button(
  label : String,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  @views.button(
    label,
    on_click=Noop,
    style=preview_destructive_style(theme, modern),
    theme~,
  )
}

///|
fn preview_badge_style(theme : @moui.Theme, modern : Bool) -> @views.BadgeStyle {
  let neutral_fill = if modern {
    @modern.neutral_fill(scheme=theme.scheme)
  } else {
    theme.palette.surface_variant.multiply_alpha(0.78)
  }
  let accent_fill = if modern {
    @modern.accent_muted(scheme=theme.scheme)
  } else {
    theme.palette.primary.multiply_alpha(0.14)
  }
  let success_fill = theme.palette.success.multiply_alpha(0.14)
  let warning_fill = theme.palette.warning.multiply_alpha(0.16)
  let danger_fill = if modern {
    @modern.error_muted(scheme=theme.scheme)
  } else {
    theme.palette.error.multiply_alpha(0.14)
  }
  @views.BadgeStyle::new(
    neutral=@views.ToneStyle::new(
      foreground=theme.palette.muted,
      background=neutral_fill,
      border=theme.palette.outline,
    ),
    accent=@views.ToneStyle::new(
      foreground=theme.palette.primary,
      background=accent_fill,
      border=theme.palette.primary.multiply_alpha(0.22),
    ),
    success=@views.ToneStyle::new(
      foreground=theme.palette.success,
      background=success_fill,
      border=theme.palette.success.multiply_alpha(0.32),
    ),
    warning=@views.ToneStyle::new(
      foreground=theme.palette.foreground,
      background=warning_fill,
      border=theme.palette.warning.multiply_alpha(0.42),
    ),
    danger=@views.ToneStyle::new(
      foreground=theme.palette.error,
      background=danger_fill,
      border=theme.palette.error.multiply_alpha(0.32),
    ),
    radius=theme.radius_scale.sm,
    padding=4.0,
  )
}

///|
fn preview_segmented(
  items : Array[@views.ChoiceItem],
  selected : String,
  on_select : (String) -> PreviewMsg,
  width : Double,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let height = theme.layout_scale.control_height
  let segment_height = height - 4.0
  let segment_width = if items.length() == 0 {
    width
  } else {
    (width - 4.0) / items.length().to_double()
  }
  let track_fill = if modern {
    @modern.muted_fill(scheme=theme.scheme)
  } else {
    theme.palette.surface_variant.multiply_alpha(0.65)
  }
  let selected_fill = if modern {
    @modern.popover_surface(scheme=theme.scheme)
  } else {
    theme.palette.surface
  }
  let transparent = @graphics.Color::transparent()
  let segments : Array[@moui.View[PreviewMsg]] = []
  for item in items {
    let active = item.id == selected
    let label = @views.text(
      item.label,
      role=if active {
        @views.TextRole::Subtitle
      } else {
        @views.TextRole::Control
      },
      theme~,
    ).foreground(
      if active {
        theme.palette.foreground
      } else {
        theme.palette.muted
      },
    )
    let content = @views.center(
      label,
      width=segment_width,
      height=segment_height,
    )
    let segment = @views.container(
      content,
      width=segment_width,
      height=segment_height,
      background=if active { selected_fill } else { transparent },
      corner_radius=theme.radius_scale.sm,
      padding=0.0,
      theme~,
    )
    let segment = if active {
      segment.shadow(theme.shadow_scale.sm)
    } else {
      segment
    }
    segments.push(segment.on_tap(on_select(item.id)))
  }
  @views.container(
    @views.row(segments, spacing=0.0, align=@views.CrossAlign::Center),
    width~,
    height~,
    background=track_fill,
    corner_radius=theme.radius_scale.md,
    padding=2.0,
    theme~,
  )
}

///|
fn preview_header_group(
  label : String,
  control : @moui.View[PreviewMsg],
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  @views.column(
    [
      @views.text(label, role=@views.TextRole::Caption, theme~).foreground(
        theme.palette.muted,
      ),
      control,
    ],
    spacing=2.0,
    align=@views.CrossAlign::Start,
  )
}

///|
fn preview_nav_item(
  label : String,
  active : Bool,
  width : Double,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  let indicator = if active {
    theme.palette.primary
  } else {
    @graphics.Color::transparent()
  }
  @views.column(
    [
      @views.text(label, role=@views.TextRole::Control, theme~).foreground(
        if active {
          theme.palette.foreground
        } else {
          theme.palette.muted
        },
      ),
      @views.divider(thickness=2.0, color=indicator, theme~),
    ],
    spacing=4.0,
    justify=@views.MainAlign::Center,
    align=@views.CrossAlign::Center,
  ).frame(width~, height=48.0)
}

///|
fn preview_header(
  model : PreviewModel,
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  let modern = model.preset == Modern
  let brand = @views.row(
    [
      @views.container(
        @views.center(
          @views.text("M", role=@views.TextRole::Subtitle, theme~).foreground(
            @graphics.Color::white(),
          ),
          width=26.0,
          height=26.0,
        ),
        width=26.0,
        height=26.0,
        background=theme.palette.primary,
        corner_radius=theme.radius_scale.sm,
        padding=0.0,
        theme~,
      ),
      @views.column(
        [
          @views.text("MoUI", role=@views.TextRole::Title, theme~),
          @views.text("Library", role=@views.TextRole::Caption, theme~).foreground(
            theme.palette.muted,
          ),
        ],
        spacing=0.0,
        align=@views.CrossAlign::Start,
      ),
    ],
    spacing=8.0,
    align=@views.CrossAlign::Center,
  )
  let preset = preview_header_group(
    "Preset",
    preview_segmented(
      [
        @views.choice_item("desktop", "Desktop"),
        @views.choice_item("modern", "Modern"),
      ],
      model.preset.label(),
      id => SetPreset(if id == "modern" { Modern } else { Desktop }),
      140.0,
      theme,
      modern,
    ),
    theme,
  )
  let navigation = @views.row(
    [
      preview_nav_item("Docs", false, 44.0, theme),
      preview_nav_item("Components", true, 84.0, theme),
      preview_nav_item("Themes", false, 56.0, theme),
    ],
    spacing=12.0,
    align=@views.CrossAlign::Center,
  )
  let scheme = preview_header_group(
    "Scheme",
    preview_segmented(
      [@views.choice_item("light", "Light"), @views.choice_item("dark", "Dark")],
      if model.dark {
        "dark"
      } else {
        "light"
      },
      id => SetDark(id == "dark"),
      112.0,
      theme,
      modern,
    ),
    theme,
  )
  let groups : Array[@moui.View[PreviewMsg]] = [preset, scheme]
  if modern {
    groups.push(
      preview_header_group(
        "Density",
        preview_segmented(
          [
            @views.choice_item("compact", "Compact"),
            @views.choice_item("standard", "Standard"),
            @views.choice_item("comfortable", "Comfort"),
          ],
          model.density.label(),
          id => {
            SetDensity(
              if id == "compact" {
                Compact
              } else if id == "comfortable" {
                Comfortable
              } else {
                Standard
              },
            )
          },
          204.0,
          theme,
          modern,
        ),
        theme,
      ),
    )
  }
  let row = @views.row(
    [brand, navigation, @views.spacer(weight=1.0)] + groups,
    spacing=14.0,
    align=@views.CrossAlign::Center,
  ).frame(width=metrics.content_width, height=48.0)
  @views.center(
    row,
    width=metrics.page_width,
    height=56.0,
    background=theme.palette.surface,
    theme~,
  )
}

///|
fn preview_hero(
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let intro = @views.column(
    [
      @views.text("Browse the library", role=@views.TextRole::Display, theme~),
      @views.text(
        "Live MoUI specimens for native desktop surfaces, rendered by the same runtime.",
        role=@views.TextRole::Body,
        theme~,
        width=720.0,
        height=20.0,
      ).foreground(theme.palette.muted),
    ],
    spacing=8.0,
    align=@views.CrossAlign::Center,
  )
  let actions = @views.row(
    [
      preview_primary_button("Install core library", theme, height=36.0),
      preview_secondary_button("View examples", theme, modern, height=36.0),
    ],
    spacing=8.0,
    justify=@views.MainAlign::Center,
    align=@views.CrossAlign::Center,
  )
  @views.column([intro, actions], spacing=16.0, align=@views.CrossAlign::Center).frame(
    width=metrics.content_width,
  )
}

///|
fn preview_buttons_stage(
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  @views.column(
    [
      @views.row(
        [
          preview_primary_button("Primary", theme),
          preview_secondary_button("Secondary", theme, modern),
        ],
        spacing=8.0,
        justify=@views.MainAlign::Center,
        align=@views.CrossAlign::Center,
      ),
      @views.row(
        [
          preview_ghost_button("Ghost", theme),
          preview_destructive_button("Destructive", theme, modern),
        ],
        spacing=8.0,
        justify=@views.MainAlign::Center,
        align=@views.CrossAlign::Center,
      ),
      preview_secondary_button("Disabled", theme, modern).disabled(),
    ],
    spacing=4.0,
    align=@views.CrossAlign::Center,
  )
}

///|
fn preview_button_group_stage(
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let fill = preview_secondary_fill(theme, modern)
  let button_height = theme.layout_scale.control_height - 4.0
  let group = @views.column(
    [
      @views.row(
        [
          preview_ghost_button(
            "Duplicate",
            theme,
            width=88.0,
            height=button_height,
          ),
          preview_ghost_button("Move", theme, width=88.0, height=button_height),
        ],
        spacing=2.0,
        align=@views.CrossAlign::Center,
      ),
      @views.row(
        [
          preview_ghost_button(
            "Archive",
            theme,
            width=88.0,
            height=button_height,
          ),
          preview_ghost_button("Share", theme, width=88.0, height=button_height),
        ],
        spacing=2.0,
        align=@views.CrossAlign::Center,
      ),
    ],
    spacing=2.0,
    align=@views.CrossAlign::Center,
  )
  @views.container(
    group,
    background=fill,
    corner_radius=theme.radius_scale.md,
    padding=2.0,
    theme~,
  )
}

///|
fn preview_action_section(
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  preview_section(
    "Action",
    [
      preview_card(
        "Button",
        "Solid primary, muted secondary, ghost",
        preview_buttons_stage(theme, modern),
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Button group",
        "Compact actions share a neutral track",
        preview_button_group_stage(theme, modern),
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Segmented control",
        "Raised selection on an inset track",
        preview_segmented(
          [
            @views.choice_item("list", "List"),
            @views.choice_item("grid", "Grid"),
            @views.choice_item("board", "Board"),
          ],
          "grid",
          _id => Noop,
          250.0,
          theme,
          modern,
        ),
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_text_field_style(theme : @moui.Theme) -> @views.TextFieldStyle {
  let normal = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(theme.palette.surface),
    border=@graphics.BorderStyle::new(
      brush=@graphics.Brush::solid(@modern.control_border(scheme=theme.scheme)),
      width=1.0,
    ),
    radius=theme.radius_scale.md,
  )
  let focused = @views.new_control_state_style(
    foreground=theme.palette.foreground,
    background=@graphics.Brush::solid(theme.palette.surface),
    border=@graphics.BorderStyle::new(
      brush=@graphics.Brush::solid(@modern.control_border(scheme=theme.scheme)),
      width=1.0,
    ),
    radius=theme.radius_scale.md,
    inner_focus_border=Some(@modern.accent_muted(scheme=theme.scheme)),
  )
  let disabled = @views.new_control_state_style(
    foreground=@modern.disabled_text(scheme=theme.scheme),
    background=@graphics.Brush::solid(theme.palette.surface_variant),
    border=@graphics.BorderStyle::new(
      brush=@graphics.Brush::solid(theme.palette.outline),
      width=1.0,
    ),
    radius=theme.radius_scale.md,
  )
  @views.TextFieldStyle::new(
    normal~,
    focused~,
    disabled~,
    placeholder_color=theme.palette.muted,
    cursor_color=theme.palette.primary,
    font=theme.typography.body,
  )
}

///|
fn preview_labeled_control(
  label : String,
  control : @moui.View[PreviewMsg],
  width : Double,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  @views.column(
    [
      @views.text(label, role=@views.TextRole::Caption, theme~).foreground(
        theme.palette.muted,
      ),
      control,
    ],
    spacing=6.0,
    align=@views.CrossAlign::Start,
  ).frame(width~)
}

///|
fn preview_form_section(
  model : PreviewModel,
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let field = if modern {
    @views.text_field(
      model.service_name,
      on_input=preview_set_service_name,
      placeholder="service-name",
      height=theme.layout_scale.control_height,
      style=preview_text_field_style(theme),
      theme~,
      width=248.0,
    )
  } else {
    @views.text_field(
      model.service_name,
      on_input=preview_set_service_name,
      placeholder="service-name",
      height=theme.layout_scale.control_height,
      theme~,
      width=248.0,
    )
  }
  let field_stage = preview_labeled_control("Service name", field, 248.0, theme)
  let picker = @views.picker(
    [
      @views.picker_item("api", "api-gateway"),
      @views.picker_item("worker", "worker-pool"),
      @views.picker_item("cron", "scheduler"),
    ],
    selected=model.picker_selected,
    on_select=id => SetPicker(id),
    expanded=model.picker_expanded,
    on_expanded_change=expanded => SetPickerExpanded(expanded),
    placeholder="Environment",
    max_height=140.0,
    theme~,
  )
  let picker_stage = preview_labeled_control(
    "Environment", picker, 248.0, theme,
  )
  let choice_stage = @views.column(
    [
      @views.row(
        [
          @views.checkbox(
            "Auto-publish",
            checked=model.notifications,
            on_change=preview_set_notifications,
            height=theme.layout_scale.control_height,
            theme~,
          ),
          @views.toggle(
            "Notifications",
            model.notifications,
            on_change=preview_set_notifications,
            theme~,
          ),
        ],
        spacing=14.0,
        align=@views.CrossAlign::Center,
      ),
      @views.row(
        [
          @views.radio(
            "Email",
            model.channel == "email",
            on_change=_value => SetChannel("email"),
            theme~,
          ),
          @views.radio(
            "Push",
            model.channel == "push",
            on_change=_value => SetChannel("push"),
            theme~,
          ),
          @views.radio(
            "Digest",
            model.channel == "digest",
            on_change=_value => SetChannel("digest"),
            theme~,
          ),
        ],
        spacing=12.0,
        align=@views.CrossAlign::Center,
      ),
    ],
    spacing=8.0,
    align=@views.CrossAlign::Start,
  ).frame(width=260.0)
  preview_section(
    "Form Controls",
    [
      preview_card(
        "Text field",
        "Surface fill and a 1 px border",
        field_stage,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Picker",
        "Selected value above a compact menu",
        picker_stage,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Choice controls",
        "Checkbox, switch, and radio rhythm",
        choice_stage,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_progress_style(
  theme : @moui.Theme,
  modern : Bool,
) -> @views.ProgressStyle {
  @views.ProgressStyle::new(
    foreground=theme.palette.primary,
    background=if modern {
      @modern.neutral_fill(scheme=theme.scheme)
    } else {
      theme.palette.surface_variant.multiply_alpha(0.7)
    },
    radius=theme.radius_scale.pill,
  )
}

///|
fn preview_slider_style(
  theme : @moui.Theme,
  modern : Bool,
) -> @views.SliderStyle {
  @views.SliderStyle::new(
    foreground=theme.palette.primary,
    background=if modern {
      @modern.neutral_fill(scheme=theme.scheme)
    } else {
      theme.palette.surface_variant.multiply_alpha(0.7)
    },
    thumb_color=theme.palette.primary,
    track_height=4.0,
    thumb_size=18.0,
    radius=theme.radius_scale.pill,
  )
}

///|
fn preview_feedback_section(
  model : PreviewModel,
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let progress_stage = @views.column(
    [
      @views.row(
        [
          @views.text("Bundle size", role=@views.TextRole::Control, theme~),
          @views.spacer(weight=1.0),
          @views.text("68%", role=@views.TextRole::Caption, theme~).foreground(
            theme.palette.muted,
          ),
        ],
        spacing=8.0,
        align=@views.CrossAlign::Center,
      ).frame(width=250.0),
      @views.progress(
        0.68,
        label="Bundle size",
        value_text="68%",
        width=250.0,
        height=6.0,
        style=preview_progress_style(theme, modern),
        theme~,
      ),
      @views.row(
        [
          @views.text("Coverage", role=@views.TextRole::Control, theme~),
          @views.spacer(weight=1.0),
          @views.text("92%", role=@views.TextRole::Caption, theme~).foreground(
            theme.palette.muted,
          ),
        ],
        spacing=8.0,
        align=@views.CrossAlign::Center,
      ).frame(width=250.0),
      @views.progress(
        0.92,
        label="Coverage",
        value_text="92%",
        width=250.0,
        height=6.0,
        style=preview_progress_style(theme, modern),
        theme~,
      ),
    ],
    spacing=8.0,
    align=@views.CrossAlign::Center,
  )
  let volume_text = "\{model.volume.to_int()}%"
  let slider_stage = @views.column(
    [
      @views.row(
        [
          @views.text("Volume", role=@views.TextRole::Control, theme~),
          @views.spacer(weight=1.0),
          @views.text(volume_text, role=@views.TextRole::Caption, theme~).foreground(
            theme.palette.muted,
          ),
        ],
        spacing=8.0,
        align=@views.CrossAlign::Center,
      ).frame(width=250.0),
      @views.slider(
        model.volume,
        min=0.0,
        max=100.0,
        step=1.0,
        label="Volume",
        value_text=volume_text,
        width=250.0,
        height=28.0,
        style=preview_slider_style(theme, modern),
        on_change=Some(preview_set_volume),
        theme~,
      ),
    ],
    spacing=10.0,
    align=@views.CrossAlign::Center,
  )
  let badge_style = preview_badge_style(theme, modern)
  let status_stage = @views.column(
    [
      @views.row(
        [
          @views.badge(
            "Stable",
            tone=@views.BadgeTone::Success,
            style=badge_style,
            theme~,
          ),
          @views.badge(
            "Beta",
            tone=@views.BadgeTone::Accent,
            style=badge_style,
            theme~,
          ),
          @views.badge(
            "Paused",
            tone=@views.BadgeTone::Neutral,
            style=badge_style,
            theme~,
          ),
        ],
        spacing=6.0,
        justify=@views.MainAlign::Center,
        align=@views.CrossAlign::Center,
      ),
      @views.row(
        [
          @views.badge(
            "Error",
            tone=@views.BadgeTone::Danger,
            style=badge_style,
            theme~,
          ),
          @views.text(
            "Token validation failed",
            role=@views.TextRole::Caption,
            theme~,
          ).foreground(theme.palette.error),
        ],
        spacing=8.0,
        justify=@views.MainAlign::Center,
        align=@views.CrossAlign::Center,
      ),
    ],
    spacing=10.0,
    align=@views.CrossAlign::Center,
  )
  preview_section(
    "Feedback & Status",
    [
      preview_card(
        "Progress",
        "Low, flat tracks with accent fill",
        progress_stage,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Slider",
        "A compact control with a quiet track",
        slider_stage,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Status badges",
        "Pale semantic fills, no heavy borders",
        status_stage,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_tab(
  route : String,
  label : String,
  selected : Bool,
  width : Double,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  let active_color = theme.palette.primary
  let transparent = active_color.multiply_alpha(0.0)
  let tab = @views.column(
    [
      @views.text(
        label,
        role=if selected {
          @views.TextRole::Subtitle
        } else {
          @views.TextRole::Control
        },
        theme~,
        width~,
        height=28.0,
      ).foreground(
        if selected {
          theme.palette.foreground
        } else {
          theme.palette.muted
        },
      ),
      @views.divider(
        thickness=2.0,
        color=if selected { active_color } else { transparent },
        theme~,
      ),
    ],
    spacing=4.0,
    align=@views.CrossAlign::Center,
  ).frame(width~)
  tab.on_tap(SetTab(route))
}

///|
fn preview_navigation_section(
  model : PreviewModel,
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let tab_width = (metrics.stage_width - 32.0) / 3.0
  let tabs = @views.row(
    [
      preview_tab(
        "overview",
        "Overview",
        model.selected_tab == "overview",
        tab_width,
        theme,
      ),
      preview_tab(
        "activity",
        "Activity",
        model.selected_tab == "activity",
        tab_width,
        theme,
      ),
      preview_tab(
        "settings",
        "Settings",
        model.selected_tab == "settings",
        tab_width,
        theme,
      ),
    ],
    spacing=16.0,
    justify=@views.MainAlign::Center,
    align=@views.CrossAlign::End,
  )
  let breadcrumb = @views.breadcrumb(
    [
      @views.breadcrumb_item(
        id="components",
        label="Components",
        message=Some(Noop),
      ),
      @views.breadcrumb_item(id="action", label="Action", message=Some(Noop)),
      @views.breadcrumb_item(id="button", label="Button"),
    ],
    theme~,
  )
  let menu = @views.menu_bar(
    [
      @views.menu_item(id="file", label="File", message=Noop),
      @views.menu_item(id="edit", label="Edit", message=Noop),
      @views.menu_item(id="view", label="View", message=Noop),
    ],
    active="file",
    width=250.0,
    height=42.0,
    theme~,
  )
  preview_section(
    "Navigation",
    [
      preview_card(
        "Tabs",
        "A 2 px accent route indicator",
        tabs,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Breadcrumb",
        "A compact trail back to the library",
        breadcrumb,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Menu bar",
        "Quiet text menus with an active route",
        menu,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_overlay_section(
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let dialog = @views.dialog(
    "Publish component",
    content=@views.text(
      "Publish this specimen?",
      role=@views.TextRole::Body,
      theme~,
      width=220.0,
      height=20.0,
    ),
    subtitle="MoUI / library",
    primary_action=Some(
      @views.StateViewAction::new(label="Publish", message=Noop),
    ),
    secondary_action=Some(
      @views.StateViewAction::new(label="Cancel", message=Noop),
    ),
    width=280.0,
    height=220.0,
    theme~,
  )
  let menu = @views.command_menu(
    [
      @views.CommandMenuSection::new(title="Quick actions", commands=[
        @views.ActionCommand::new(
          intent=@views.CommandIntent::Copy,
          label="Copy install command",
        ),
        @views.ActionCommand::new(
          intent=@views.CommandIntent::Activate,
          label="Open documentation",
        ),
        @views.ActionCommand::new(
          intent=@views.CommandIntent::Activate,
          label="View changelog",
        ),
      ]),
    ],
    on_select=_intent => Noop,
    width=280.0,
    max_height=190.0,
    active=0,
    theme~,
  )
  let tooltip_bubble = @views.container(
    @views.padding_xy(
      @views.text("Copied to clipboard", role=@views.TextRole::Caption, theme~).foreground(
        theme.palette.foreground,
      ),
      horizontal=6.0,
      vertical=2.0,
    ),
    background=if modern {
      @modern.popover_surface(scheme=theme.scheme)
    } else {
      theme.palette.surface_variant
    },
    corner_radius=theme.radius_scale.sm,
    border=Some(preview_border(theme)),
    padding=0.0,
    theme~,
  ).shadow(theme.shadow_scale.sm)
  let tooltip = @views.column(
    [tooltip_bubble, preview_ghost_button("Copy path", theme)],
    spacing=6.0,
    align=@views.CrossAlign::Center,
  )
  preview_section(
    "Overlay",
    [
      preview_card(
        "Dialog",
        "Popover surface, restrained actions",
        dialog,
        metrics.card_width,
        metrics.overlay_card_height,
        theme,
        modern,
      ),
      preview_card(
        "Command menu",
        "32 px rows in a low-elevation panel",
        menu,
        metrics.card_width,
        metrics.overlay_card_height,
        theme,
        modern,
      ),
      preview_card(
        "Tooltip",
        "A single quiet label near its anchor",
        tooltip,
        metrics.card_width,
        metrics.overlay_card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_metadata_row(
  label : String,
  value : String,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  let row = @views.row(
    [
      @views.text(label, role=@views.TextRole::Control, theme~),
      @views.spacer(weight=1.0),
      @views.text(value, role=@views.TextRole::Caption, theme~).foreground(
        theme.palette.muted,
      ),
    ],
    spacing=8.0,
    align=@views.CrossAlign::Center,
  ).frame(height=theme.layout_scale.row_height)
  @views.padding_xy(row, horizontal=12.0, vertical=0.0)
}

///|
fn preview_table_list_section(
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let first_column = metrics.stage_width * 0.62
  let second_column = metrics.stage_width - first_column
  let table = @views.table(
    [
      @views.table_column(id="component", label="Component", width=first_column),
      @views.table_column(id="status", label="Status", width=second_column),
    ],
    [["Button", "Stable"], ["Dialog", "Beta"]],
    row_height=theme.layout_scale.row_height,
    theme~,
  )
  let list = @views.selectable_list(
    [
      @views.selectable_list_item(
        id="tokens",
        title="Tokens",
        message=Noop,
        detail="24",
      ),
      @views.selectable_list_item(
        id="patterns",
        title="Patterns",
        message=Noop,
        detail="12",
      ),
      @views.selectable_list_item(
        id="examples",
        title="Examples",
        message=Noop,
        detail="08",
      ),
    ],
    selected="tokens",
    width=metrics.stage_width,
    row_height=theme.layout_scale.row_height,
    theme~,
  )
  let metadata = @views.container(
    @views.column(
      [
        preview_metadata_row("Radius", "28 / 12 px", theme),
        preview_metadata_row("Border", "1 px", theme),
        preview_metadata_row("Padding", "12 px", theme),
      ],
      spacing=0.0,
      align=@views.CrossAlign::Stretch,
    ),
    width=metrics.stage_width,
    height=theme.layout_scale.row_height * 3.0,
    background=theme.palette.surface,
    corner_radius=theme.radius_scale.md,
    border=Some(preview_border(theme)),
    padding=0.0,
    theme~,
  )
  preview_section(
    "Table & List",
    [
      preview_card(
        "Table",
        "A compact 32 px row rhythm",
        table,
        metrics.card_width,
        metrics.table_card_height,
        theme,
        modern,
      ),
      preview_card(
        "Selectable list",
        "Rows keep identity and selection",
        list,
        metrics.card_width,
        metrics.table_card_height,
        theme,
        modern,
      ),
      preview_card(
        "Metadata list",
        "Label and value rows share one surface",
        metadata,
        metrics.card_width,
        metrics.table_card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_nested_card(theme : @moui.Theme) -> @moui.View[PreviewMsg] {
  @views.container(
    @views.column(
      [
        @views.row(
          [
            @views.text("Release notes", role=@views.TextRole::Title, theme~),
            @views.badge(
              "Stable",
              tone=@views.BadgeTone::Success,
              style=preview_badge_style(theme, true),
              theme~,
            ),
          ],
          spacing=8.0,
          justify=@views.MainAlign::Between,
          align=@views.CrossAlign::Center,
        ),
        @views.text(
          "A quiet bordered surface",
          role=@views.TextRole::Caption,
          theme~,
        ).foreground(theme.palette.muted),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=250.0,
    height=104.0,
    background=theme.palette.surface,
    corner_radius=theme.radius_scale.lg,
    border=Some(preview_border(theme)),
    padding=12.0,
    theme~,
  )
}

///|
fn preview_surface_stage(theme : @moui.Theme) -> @moui.View[PreviewMsg] {
  @views.container(
    @views.column(
      [
        @views.text("Surfaces", role=@views.TextRole::Control, theme~),
        @views.divider(theme~),
        @views.text("Popover", role=@views.TextRole::Control, theme~),
        @views.text("Dialog", role=@views.TextRole::Control, theme~),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=250.0,
    height=104.0,
    background=theme.palette.surface,
    corner_radius=theme.radius_scale.lg,
    border=Some(preview_border(theme)),
    padding=12.0,
    theme~,
  )
}

///|
fn preview_page_shell_stage(
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let radius = if modern {
    @modern.page_radius()
  } else {
    theme.radius_scale.lg
  }
  @views.container(
    @views.column(
      [
        @views.row(
          [
            @views.text("MoUI", role=@views.TextRole::Title, theme~),
            @views.spacer(weight=1.0),
            @views.text("28 px", role=@views.TextRole::Caption, theme~).foreground(
              theme.palette.muted,
            ),
          ],
          spacing=8.0,
          align=@views.CrossAlign::Center,
        ),
        @views.divider(theme~),
        @views.text(
          "A restrained app shell",
          role=@views.TextRole::Caption,
          theme~,
        ).foreground(theme.palette.muted),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=250.0,
    height=104.0,
    background=theme.palette.surface,
    corner_radius=radius,
    border=Some(preview_border(theme)),
    padding=12.0,
    theme~,
  )
}

///|
fn preview_container_section(
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  preview_section(
    "Container",
    [
      preview_card(
        "Card",
        "A 12 px corner and 1 px border",
        preview_nested_card(theme),
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Surface",
        "One calm popover surface",
        preview_surface_stage(theme),
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Page shell",
        "A library inside a 28 px page",
        preview_page_shell_stage(theme, modern),
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_content_section(
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let typography = @views.column(
    [
      @views.text("A calm hierarchy", role=@views.TextRole::Headline, theme~),
      @views.text(
        "Body copy reads at 14 / 20.",
        role=@views.TextRole::Body,
        theme~,
      ),
      @views.text("Caption 12 / 16", role=@views.TextRole::Caption, theme~).foreground(
        theme.palette.muted,
      ),
    ],
    spacing=6.0,
    align=@views.CrossAlign::Start,
  )
  let helper = @views.column(
    [
      @views.text("Helper copy", role=@views.TextRole::Control, theme~),
      @views.text(
        "One sentence explains the next step.",
        role=@views.TextRole::Caption,
        theme~,
      ).foreground(theme.palette.muted),
      @views.text(
        "Focus uses the accent-muted ring.",
        role=@views.TextRole::Caption,
        theme~,
      ).foreground(theme.palette.primary),
    ],
    spacing=6.0,
    align=@views.CrossAlign::Start,
  )
  let icons = @views.row(
    [
      @views.lucide_icon("check", size=18.0, color=theme.palette.success),
      @views.text("Synced", role=@views.TextRole::Control, theme~),
      @views.lucide_icon("copy", size=18.0, color=theme.palette.primary),
      @views.text("Copy path", role=@views.TextRole::Control, theme~),
    ],
    spacing=8.0,
    justify=@views.MainAlign::Center,
    align=@views.CrossAlign::Center,
  )
  preview_section(
    "Content",
    [
      preview_card(
        "Typography",
        "Headline, body, and caption roles",
        typography,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Helper text",
        "Guidance stays near the control",
        helper,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Icons",
        "A 16 px glyph beside its label",
        icons,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_layout_section(
  metrics : PreviewCatalogMetrics,
  theme : @moui.Theme,
  modern : Bool,
) -> @moui.View[PreviewMsg] {
  let block = @views.container(
    @views.empty(),
    width=76.0,
    height=44.0,
    background=theme.palette.surface,
    corner_radius=theme.radius_scale.sm,
    border=Some(preview_border(theme)),
    padding=0.0,
    theme~,
  )
  let grid = @views.row(
    [block, block, block],
    spacing=8.0,
    align=@views.CrossAlign::Center,
  )
  let spacing = @views.row(
    [
      @views.container(
        @views.empty(),
        width=8.0,
        height=32.0,
        background=theme.palette.primary,
        corner_radius=theme.radius_scale.sm,
        padding=0.0,
        theme~,
      ),
      @views.container(
        @views.empty(),
        width=12.0,
        height=40.0,
        background=theme.palette.primary.multiply_alpha(0.8),
        corner_radius=theme.radius_scale.sm,
        padding=0.0,
        theme~,
      ),
      @views.container(
        @views.empty(),
        width=16.0,
        height=48.0,
        background=theme.palette.primary.multiply_alpha(0.65),
        corner_radius=theme.radius_scale.sm,
        padding=0.0,
        theme~,
      ),
      @views.container(
        @views.empty(),
        width=24.0,
        height=56.0,
        background=theme.palette.primary.multiply_alpha(0.5),
        corner_radius=theme.radius_scale.sm,
        padding=0.0,
        theme~,
      ),
    ],
    spacing=8.0,
    justify=@views.MainAlign::Center,
    align=@views.CrossAlign::End,
  )
  let divider = @views.column(
    [
      @views.text("Section heading", role=@views.TextRole::Control, theme~),
      @views.divider(theme~),
      @views.text(
        "A one-pixel rule separates content.",
        role=@views.TextRole::Caption,
        theme~,
      ).foreground(theme.palette.muted),
    ],
    spacing=8.0,
    align=@views.CrossAlign::Stretch,
  ).frame(width=250.0)
  preview_section(
    "Layout",
    [
      preview_card(
        "Responsive grid",
        "A 300 px minimum column",
        grid,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Spacing scale",
        "4 / 8 / 12 / 16 / 24",
        spacing,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
      preview_card(
        "Divider",
        "A quiet boundary between groups",
        divider,
        metrics.card_width,
        metrics.card_height,
        theme,
        modern,
      ),
    ],
    metrics,
    theme,
  )
}

///|
fn preview_catalog(
  model : PreviewModel,
  viewport_width : Double,
  viewport_height : Double,
) -> @moui.View[PreviewMsg] {
  let theme = preview_theme(model)
  let modern = model.preset == Modern
  let metrics = preview_catalog_metrics(theme, viewport_width)
  let page_height = viewport_height - preview_page_margin() * 2.0
  let scroll_height = page_height - 56.0
  let hero = @views.column(
    [
      preview_hero(metrics, theme, modern),
      @views.divider(theme~).frame(width=metrics.content_width, height=1.0),
    ],
    spacing=16.0,
    align=@views.CrossAlign::Center,
  )
  let catalog = @views.padding(
    @views.column(
      [
        hero,
        preview_action_section(metrics, theme, modern),
        preview_container_section(metrics, theme, modern),
        preview_content_section(metrics, theme, modern),
        preview_feedback_section(model, metrics, theme, modern),
        preview_form_section(model, metrics, theme, modern),
        preview_layout_section(metrics, theme, modern),
        preview_navigation_section(model, metrics, theme, modern),
        preview_overlay_section(metrics, theme, modern),
        preview_table_list_section(metrics, theme, modern),
      ],
      spacing=32.0,
      align=@views.CrossAlign::Center,
    ).frame(width=metrics.content_width),
    24.0,
  )
  let page_radius = if modern {
    @modern.page_radius()
  } else {
    theme.radius_scale.lg
  }
  let page = @views.container(
    @views.rounded_clip(
      @views.column(
        [
          @views.column(
            [
              preview_header(model, metrics, theme),
              @views.divider(theme~).frame(width=metrics.page_width, height=1.0),
            ],
            spacing=0.0,
            align=@views.CrossAlign::Stretch,
          ),
          @views.scroll_view(
            catalog,
            width=metrics.page_width,
            height=scroll_height,
          ),
        ],
        spacing=0.0,
        align=@views.CrossAlign::Stretch,
      ),
      radius=page_radius,
    ),
    width=metrics.page_width,
    height=page_height,
    background=theme.palette.background,
    corner_radius=page_radius,
    border=Some(preview_border(theme)),
    padding=0.0,
    theme~,
  )
  @views.center(
    page,
    width=viewport_width,
    height=viewport_height,
    background=theme.palette.background,
    theme~,
  ).theme(theme)
}

///|
pub fn preview_view(model : PreviewModel) -> @moui.View[PreviewMsg] {
  preview_catalog(model, 1080.0, 820.0)
}

///|
pub fn preview_view_for_size(
  model : PreviewModel,
  width : Double,
  height : Double,
) -> @moui.View[PreviewMsg] {
  preview_catalog(model, width, height)
}

///|
pub fn preview_program_with_model(
  model : PreviewModel,
) -> @moui.Program[PreviewModel, PreviewMsg] {
  @moui.Program::simple(init=model, update=update_preview, view=preview_view)
}

///|
pub fn preview_program_with_size(
  model : PreviewModel,
  width : Double,
  height : Double,
) -> @moui.Program[PreviewModel, PreviewMsg] {
  @moui.Program::simple(init=model, update=update_preview, view=current => {
    preview_view_for_size(current, width, height)
  })
}

///|
pub fn preview_program() -> @moui.Program[PreviewModel, PreviewMsg] {
  preview_program_with_model(PreviewModel::new())
}
