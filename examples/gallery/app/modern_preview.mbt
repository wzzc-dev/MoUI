///|
/// Opt-in Modern preview scene for the gallery.
///
/// The official gallery remains the Desktop specimen. This module is a
/// separate program that lets a reviewer compare Desktop and Modern, light
/// and dark, and the Modern density variants without changing any default.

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
fn preview_subtitle(model : PreviewModel) -> String {
  match model.preset {
    Desktop => "Desktop preset · neutral baseline"
    Modern =>
      "Modern preview · 1 px borders · 2 px focus · " +
      model.density.label() +
      " density"
  }
}

///|
fn preview_card_inner_width(
  theme : @moui.Theme,
  outer_width : Double,
) -> Double {
  outer_width - theme.layout_scale.card_padding * 2.0
}

///|
fn preview_row_card_height(theme : @moui.Theme) -> Double {
  theme.layout_scale.card_padding * 2.0 +
  theme.typography.title.line_height.unwrap_or(
    theme.typography.title.size * 1.375,
  ) +
  theme.layout_scale.row_height * 3.0 +
  theme.spacing_scale.sm +
  2.0
}

///|
fn preview_actions_card_height(theme : @moui.Theme) -> Double {
  theme.layout_scale.card_padding * 2.0 +
  theme.typography.title.line_height.unwrap_or(
    theme.typography.title.size * 1.375,
  ).max(28.0) +
  theme.typography.caption.line_height.unwrap_or(
    theme.typography.caption.size * 1.375,
  ) +
  theme.layout_scale.row_height * 2.0 +
  theme.spacing_scale.sm * 3.0
}

///|
fn preview_header(
  model : PreviewModel,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  let density_control = if model.preset == Modern {
    [
      @views.segmented_control(
        [
          @views.choice_item("compact", "Compact"),
          @views.choice_item("standard", "Standard"),
          @views.choice_item("comfortable", "Comfort"),
        ],
        selected=model.density.label(),
        on_select=id => {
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
        size=@views.SegmentedControlSize::Compact,
        width=240.0,
        theme~,
      ),
    ]
  } else {
    []
  }
  @views.row(
    [
      @views.row(
        [
          @views.lucide_icon(
            "panel-left",
            size=22.0,
            color=theme.palette.primary,
          ),
          @views.column(
            [
              @views.text("Nimbus Console", role=@views.TextRole::Title, theme~),
              @views.text(
                preview_subtitle(model),
                role=@views.TextRole::Caption,
                theme~,
              ),
            ],
            spacing=2.0,
            align=@views.CrossAlign::Start,
          ),
        ],
        spacing=8.0,
        align=@views.CrossAlign::Center,
      ),
      @views.spacer(weight=1.0),
      @views.segmented_control(
        [
          @views.choice_item("desktop", "Desktop"),
          @views.choice_item("modern", "Modern"),
        ],
        selected=model.preset.label(),
        on_select=id => SetPreset(if id == "modern" { Modern } else { Desktop }),
        size=@views.SegmentedControlSize::Compact,
        width=176.0,
        theme~,
      ),
      @views.segmented_control(
        [
          @views.choice_item("light", "Light"),
          @views.choice_item("dark", "Dark"),
        ],
        selected=if model.dark { "dark" } else { "light" },
        on_select=id => SetDark(id == "dark"),
        size=@views.SegmentedControlSize::Compact,
        width=120.0,
        theme~,
      ),
    ] +
    density_control,
    spacing=12.0,
    align=@views.CrossAlign::Center,
  )
}

///|
fn preview_tabs(model : PreviewModel) -> @moui.View[PreviewMsg] {
  @views.tab_view(
    model.selected_tab,
    [
      @views.tab_item(route="overview", label="Overview", view=@views.empty()),
      @views.tab_item(route="activity", label="Activity", view=@views.empty()),
      @views.tab_item(
        route="settings",
        label="Settings",
        view=@views.empty(),
        closable=false,
      ),
    ],
    on_select=id => SetTab(id),
    spacing=8.0,
  )
}

///|
fn preview_sidebar(
  model : PreviewModel,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  @views.sidebar(
    "Workspace",
    [
      @views.sidebar_item(
        id="overview",
        label="Overview",
        message=SetTab("overview"),
      ),
      @views.sidebar_item(
        id="activity",
        label="Activity",
        message=SetTab("activity"),
      ),
      @views.sidebar_item(
        id="settings",
        label="Settings",
        message=SetTab("settings"),
      ),
    ],
    selected=model.selected_tab,
    width=208.0,
    height=620.0,
    theme~,
  )
}

///|
fn preview_actions_card(theme : @moui.Theme) -> @moui.View[PreviewMsg] {
  @views.card(
    @views.frame(
      @views.column(
        [
          @views.frame(
            @views.row(
              [
                @views.text("Actions", role=@views.TextRole::Title, theme~),
                @views.tag("v1.4", theme~),
              ],
              justify=@views.MainAlign::Between,
              align=@views.CrossAlign::Center,
            ),
            width=preview_card_inner_width(theme, 376.0),
          ),
          @views.text(
            "Buttons and badges share semantic variants.",
            role=@views.TextRole::Caption,
            theme~,
          ),
          @views.row(
            [
              @views.button(
                "Primary",
                on_click=Noop,
                variant=@views.ButtonVariant::Primary,
                theme~,
              ),
              @views.button(
                "Tonal",
                on_click=Noop,
                variant=@views.ButtonVariant::Tonal,
                theme~,
              ),
              @views.button(
                "Outline",
                on_click=Noop,
                variant=@views.ButtonVariant::Outline,
                theme~,
              ),
            ],
            spacing=8.0,
            align=@views.CrossAlign::Center,
          ),
          @views.row(
            [
              @views.button(
                "Ghost",
                on_click=Noop,
                variant=@views.ButtonVariant::Ghost,
                theme~,
              ),
              @views.button(
                "Disabled",
                on_click=Noop,
                variant=@views.ButtonVariant::Primary,
                theme~,
              ).disabled(disabled=true),
              @views.badge("Stable", tone=@views.BadgeTone::Success, theme~),
              @views.badge("Beta", tone=@views.BadgeTone::Accent, theme~),
            ],
            spacing=8.0,
            align=@views.CrossAlign::Center,
          ),
        ],
        spacing=8.0,
        align=@views.CrossAlign::Start,
      ),
      width=preview_card_inner_width(theme, 376.0),
    ),
    width=376.0,
    height=preview_actions_card_height(theme),
    padding=theme.layout_scale.card_padding,
    theme~,
  )
}

///|
fn preview_fields_card(
  model : PreviewModel,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  @views.card(
    @views.column(
      [
        @views.text("Fields", role=@views.TextRole::Title, theme~),
        @views.text_field(
          model.service_name,
          on_input=preview_set_service_name,
          placeholder="Service name",
          theme~,
          width=216.0,
        ),
        @views.picker(
          [
            @views.picker_item("api", "api-gateway"),
            @views.picker_item("worker", "worker-pool"),
            @views.picker_item("cron", "scheduler"),
          ],
          selected=model.picker_selected,
          on_select=id => SetPicker(id),
          expanded=model.picker_expanded,
          on_expanded_change=expanded => SetPickerExpanded(expanded),
          placeholder="Region",
          max_height=140.0,
          theme~,
        ),
        @views.text(
          "1 px borders · 2 px focused border",
          role=@views.TextRole::Caption,
          theme~,
        ),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=376.0,
    height=preview_row_card_height(theme),
    padding=theme.layout_scale.card_padding,
    theme~,
  )
}

///|
fn preview_choice_card(
  model : PreviewModel,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  @views.card(
    @views.column(
      [
        @views.text("Selection", role=@views.TextRole::Title, theme~),
        @views.row(
          [
            @views.checkbox(
              "Telemetry",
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
          spacing=16.0,
          align=@views.CrossAlign::Center,
        ),
        @views.radio_group(
          [
            @views.choice_item("email", "Email"),
            @views.choice_item("push", "Push"),
            @views.choice_item("digest", "Digest"),
          ],
          selected=model.channel,
          on_select=id => SetChannel(id),
          spacing=12.0,
          theme~,
        ),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=376.0,
    height=preview_row_card_height(theme),
    padding=theme.layout_scale.card_padding,
    theme~,
  )
}

///|
fn preview_table_card(theme : @moui.Theme) -> @moui.View[PreviewMsg] {
  let inner_width = preview_card_inner_width(theme, 376.0)
  let service_width = inner_width * 3.0 / 5.0
  @views.card(
    @views.column(
      [
        @views.text("Deployments", role=@views.TextRole::Title, theme~),
        @views.table(
          [
            @views.table_column(
              id="service",
              label="Service",
              width=service_width,
            ),
            @views.table_column(
              id="status",
              label="Status",
              width=inner_width - service_width,
            ),
          ],
          [["gateway", "Healthy"], ["worker", "Queued"]],
          row_height=theme.layout_scale.row_height,
          theme~,
        ),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=376.0,
    height=preview_row_card_height(theme),
    padding=theme.layout_scale.card_padding,
    theme~,
  )
}

///|
fn preview_dialog_card(theme : @moui.Theme) -> @moui.View[PreviewMsg] {
  let inner_width = preview_card_inner_width(theme, 248.0)
  let inner_height = 264.0 - theme.layout_scale.card_padding * 2.0
  @views.card(
    @views.dialog(
      "Publish changes",
      content=@views.column(
        [
          @views.text(
            "Review the deployment summary before publishing.",
            role=@views.TextRole::Body,
            theme~,
          ),
          @views.row(
            [
              @views.badge("Ready", tone=@views.BadgeTone::Success, theme~),
              @views.text(
                "3 checks passed",
                role=@views.TextRole::Caption,
                theme~,
              ),
            ],
            spacing=8.0,
            align=@views.CrossAlign::Center,
          ),
        ],
        spacing=8.0,
        align=@views.CrossAlign::Start,
      ),
      subtitle="Deployments / production",
      primary_action=Some(
        @views.StateViewAction::new(label="Publish", message=Noop),
      ),
      secondary_action=Some(
        @views.StateViewAction::new(label="Cancel", message=Noop),
      ),
      width=inner_width,
      height=inner_height,
      theme~,
    ),
    width=248.0,
    height=264.0,
    padding=theme.layout_scale.card_padding,
    theme~,
  )
}

///|
fn preview_menu_card(theme : @moui.Theme) -> @moui.View[PreviewMsg] {
  let inner_width = preview_card_inner_width(theme, 248.0)
  @views.card(
    @views.column(
      [
        @views.text("Menu & popover", role=@views.TextRole::Title, theme~),
        @views.menu_bar(
          [
            @views.menu_item(id="file", label="File", message=Noop),
            @views.menu_item(id="edit", label="Edit", message=Noop),
            @views.menu_item(id="view", label="View", message=Noop),
          ],
          active="file",
          width=inner_width,
          height=42.0,
          theme~,
        ),
        @views.command_menu(
          [
            @views.CommandMenuSection::new(title="Quick actions", commands=[
              @views.ActionCommand::new(
                intent=@views.CommandIntent::Activate,
                label="Open deployment",
              ),
              @views.ActionCommand::new(
                intent=@views.CommandIntent::Copy,
                label="Copy command",
              ),
            ]),
          ],
          on_select=_intent => Noop,
          width=inner_width,
          max_height=104.0,
          active=0,
          theme~,
        ),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=248.0,
    height=264.0,
    padding=theme.layout_scale.card_padding,
    theme~,
  )
}

///|
fn preview_feedback_card(
  model : PreviewModel,
  theme : @moui.Theme,
) -> @moui.View[PreviewMsg] {
  let inner_width = preview_card_inner_width(theme, 248.0)
  @views.card(
    @views.column(
      [
        @views.text("Progress & focus", role=@views.TextRole::Title, theme~),
        @views.row(
          [
            @views.text("Rollout", role=@views.TextRole::Label, theme~),
            @views.spacer(weight=1.0),
            @views.text("72%", role=@views.TextRole::Caption, theme~),
          ],
          spacing=8.0,
          align=@views.CrossAlign::Center,
        ),
        @views.progress(
          0.72,
          label="Rollout",
          value_text="72%",
          width=inner_width,
          theme~,
        ),
        @views.row(
          [
            @views.text("Opacity", role=@views.TextRole::Label, theme~),
            @views.spacer(weight=1.0),
            @views.text(
              "\{model.volume.to_int()}%",
              role=@views.TextRole::Caption,
              theme~,
            ),
          ],
          spacing=8.0,
          align=@views.CrossAlign::Center,
        ),
        @views.slider(
          model.volume,
          label="Opacity",
          value_text="\{model.volume.to_int()}%",
          width=inner_width,
          on_change=Some(preview_set_volume),
          theme~,
        ),
        @views.tooltip(
          @views.focus_ring(
            @views.button(
              "Focused sample",
              on_click=Noop,
              variant=@views.ButtonVariant::Outline,
              theme~,
            ),
            focused=true,
            label="Focused sample",
            focus_visible=true,
            radius=theme.radius_scale.md,
            padding=2.0,
            theme~,
          ),
          "2 px focus ring",
          visible=true,
          theme~,
        ),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=248.0,
    height=264.0,
    padding=theme.layout_scale.card_padding,
    theme~,
  )
}

///|
pub fn preview_view(model : PreviewModel) -> @moui.View[PreviewMsg] {
  let theme = preview_theme(model)
  let page = @views.column(
    [
      preview_header(model, theme),
      preview_tabs(model),
      @views.divider(theme~),
      @views.row(
        [
          preview_sidebar(model, theme),
          @views.column(
            [
              @views.row(
                [preview_actions_card(theme), preview_fields_card(model, theme)],
                spacing=16.0,
                align=@views.CrossAlign::Start,
              ),
              @views.row(
                [preview_choice_card(model, theme), preview_table_card(theme)],
                spacing=16.0,
                align=@views.CrossAlign::Start,
              ),
              @views.row(
                [
                  preview_dialog_card(theme),
                  preview_menu_card(theme),
                  preview_feedback_card(model, theme),
                ],
                spacing=12.0,
                align=@views.CrossAlign::Start,
              ),
            ],
            spacing=16.0,
            align=@views.CrossAlign::Start,
          ),
        ],
        spacing=16.0,
        align=@views.CrossAlign::Start,
      ),
    ],
    spacing=16.0,
    align=@views.CrossAlign::Start,
  )
  @views.scroll_view(@views.padding(page, 24.0), width=1040.0, height=780.0).theme(
    theme,
  )
}

///|
pub fn preview_program_with_model(
  model : PreviewModel,
) -> @moui.Program[PreviewModel, PreviewMsg] {
  @moui.Program::simple(init=model, update=update_preview, view=preview_view)
}

///|
pub fn preview_program() -> @moui.Program[PreviewModel, PreviewMsg] {
  preview_program_with_model(PreviewModel::new())
}
