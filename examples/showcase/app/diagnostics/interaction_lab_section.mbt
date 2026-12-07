///|
fn ShowcaseModel::interaction_lab_section(
  self : ShowcaseModel,
  theme : @moui.Theme,
  metrics : ShowcaseMetrics,
) -> @moui.View[ShowcaseMsg] {
  let card_width = if metrics.compact { metrics.body_width } else { 300.0 }
  self.section_panel(
    theme,
    "Interaction Lab",
    "Tooltip, file drop, focus, shortcuts, text selection, variants, and image lifecycle states.",
    grid(
      [
        self.tooltip_demo_card(theme, card_width),
        self.file_drop_card(theme, card_width, self.last_drop_label),
        self.focus_shortcut_card(theme, card_width),
        self.gesture_card(theme, card_width, self.gesture_label),
        self.trackpad_gesture_card(theme, card_width),
        self.text_selection_card(theme, card_width, self.selection_text),
        self.popover_dropdown_card(theme, card_width),
        self.variant_gallery_card(theme, card_width),
        self.image_lifecycle_card(theme, card_width),
        self.dialog_demo_card(theme, card_width),
        self.sheet_demo_card(theme, card_width),
      ],
      columns=if metrics.compact { 1 } else { 2 },
      row_spacing=theme.spacing_scale.md,
      column_spacing=theme.spacing_scale.md,
    ),
    metrics~,
    eyebrow=showcase_route_eyebrow("interaction-lab"),
  )
}

///|
fn ShowcaseModel::tooltip_demo_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  showcase_soft_card(
    theme,
    column(
      [
        text("Tooltip", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        tooltip(
          button("Hover target", variant=Tonal, width=140.0).on_hover(hovered => {
            TooltipHovered(hovered)
          }),
          "Tooltip: Meta+K",
          visible=self.tooltip_hovered,
        ),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.tooltip",
  )
}

///|
fn ShowcaseModel::file_drop_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
  drop_label : String,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  showcase_soft_card(
    theme,
    file_import_panel(
      selection=@views.FileSelection::new(paths=[]),
      on_drop=paths => RecordFileDrop(paths),
      on_browse=Some(RecordFileDrop([])),
      title="File Drop",
      drop_title="Drop files here",
      empty_message=drop_label,
      width=width - 32.0,
    ),
    width~,
    padding=theme.spacing_scale.sm,
    key="showcase.interaction-lab.file-drop",
  )
}

///|
fn ShowcaseModel::gesture_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
  gesture_label : String,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  showcase_soft_card(
    theme,
    column(
      [
        text("Gestures", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        container(
          text("Press, double tap, or drag", width=width - 64.0, height=24.0)
          .font(theme.typography.body)
          .foreground(theme.palette.foreground),
          width=width - 32.0,
          height=46.0,
          background=theme.palette.surface_variant.multiply_alpha(0.44),
          corner_radius=theme.radius_scale.sm,
          padding=8.0,
        )
        .on_long_press(RecordGesture("Long press"))
        .on_double_tap(RecordGesture("Double tap"))
        .on_drag(event => RecordGesture(event.phase.label())),
        text(gesture_label, width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.gestures",
  )
}

///|
/// OS-recognized gesture evidence (pointer-input-parity §7): the surface
/// receives `AppEvent::Gesture` samples through `View::on_gesture`, the
/// marker visual applies the accumulated totals, and the captions carry the
/// exact numbers the app-level test asserts. The closure captures the model
/// totals at build time — every update rebuilds the card, so the visual and
/// the readout track the stream one frame behind the events, which is the
/// honest TEA shape.
fn ShowcaseModel::trackpad_gesture_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  let surface_width = width - 64.0
  let surface_height = 72.0
  let pinch = self.pinch_total
  let rotation = self.rotation_total
  let pan = self.pan_total
  let marker = @views.canvas(
    measure=_ => @core.Size::new(width=surface_width, height=surface_height),
    draw=(ctx, frame) => {
      let center_x = frame.origin.x + frame.size.width / 2.0 + pan.x
      let center_y = frame.origin.y + frame.size.height / 2.0 + pan.y
      let scale = clamp_double(1.0 + pinch, 0.25, 4.0)
      let half = 18.0 * scale
      let cos = @math.cos(rotation)
      let sin = @math.sin(rotation)
      fn corner(dx : Double, dy : Double) -> @core.Point {
        @core.Point::new(
          x=center_x + dx * cos - dy * sin,
          y=center_y + dx * sin + dy * cos,
        )
      }

      @views.draw_path(ctx, {
        verbs: [
          @core.PathVerb::MoveTo(corner(0.0 - half, 0.0 - half)),
          @core.PathVerb::LineTo(corner(half, 0.0 - half)),
          @core.PathVerb::LineTo(corner(half, half)),
          @core.PathVerb::LineTo(corner(0.0 - half, half)),
          @core.PathVerb::Close,
        ],
        fill: Some(@core.Brush::Solid(theme.palette.primary)),
        stroke: None,
        stroke_width: 0.0,
        stroke_cap: None,
        stroke_join: None,
      })
    },
    semantics_label="trackpad gesture marker",
  )
  let surface = container(
      marker,
      width=surface_width,
      height=surface_height,
      background=theme.palette.surface_variant.multiply_alpha(0.44),
      corner_radius=theme.radius_scale.sm,
    )
    .on_gesture(event => RecordTrackpadGesture(event))
    .semantic_id("showcase.trackpad-gesture-surface")
  showcase_soft_card(
    theme,
    column(
      [
        text("Trackpad gestures", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        surface,
        text(
          "pinch \{showcase_signed_percent(self.pinch_total)} · rotate \{showcase_signed_radians(self.rotation_total)} rad",
          width=width - 32.0,
          height=22.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        text(
          "pan (\{showcase_signed_radians(self.pan_total.x)}, \{showcase_signed_radians(self.pan_total.y)}) · double taps \{self.double_tap_count} · \{self.last_gesture_phase}",
          width=width - 32.0,
          height=22.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.trackpad-gestures",
  )
}

///|
fn showcase_signed_percent(value : Double) -> String {
  "\{(value * 100.0).round()}"
}

///|
fn showcase_signed_radians(value : Double) -> String {
  "\{((value * 100.0).round() / 100.0)}"
}

///|
/// A fixed passage, so the Interaction Lab test can name the exact word and
/// line a gesture must select, and so the lower lines only become readable
/// once a gesture makes the scrolling ancestor reveal the caret.
fn showcase_selection_passage_lines() -> Array[String] {
  [
    "Pointer parity starts with honest input.", "Scroll reveals what selection moves.",
    "Double-click picks the word under you.", "Triple-click picks the whole line here.",
    "Drag past the edge and the view follows.", "Every line above stays where it was.",
    "Touch-era selection has no excuses.", "Fields must tell the truth about state.",
  ]
}

///|
fn showcase_selection_passage() -> String {
  showcase_selection_passage_lines().join("\n")
}

///|
fn ShowcaseModel::text_selection_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
  value : String,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  let inner_width = width - 32.0
  showcase_soft_card(
    theme,
    column(
      [
        text("Text Selection", width=inner_width, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        text(
          "Double-click a word, triple-click a line, drag to extend. The field is scrolled to keep the caret visible.",
          width=inner_width,
          height=40.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        scroll_view(
          text_area(
            value,
            on_input=text => SelectionTextChanged(text),
            lines=8,
            line_height=22.0,
            width=inner_width,
          ).semantic_id("showcase.text-selection"),
          width=inner_width,
          height=96.0,
        ).semantic_id("showcase.text-selection-viewport"),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.text-selection",
  )
}

///|
fn ShowcaseModel::focus_shortcut_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  let focus_scope = @state.FocusScope::new(
    current=Some("name"),
    default_action="save",
    dismiss_action="cancel",
    items=[
      @state.FocusScopeItem::new(id="name"),
      @state.FocusScopeItem::new(id="archived", enabled=false),
      @state.FocusScopeItem::new(id="email"),
      @state.FocusScopeItem::new(id="save", focusable=false),
    ],
  )
  let validation_summary = @views.FormValidationSummary::from_errors([
    @views.FormFieldError::new(name="email", message="Email required"),
  ])
  showcase_soft_card(
    theme,
    column(
      [
        text("Focus + Shortcut", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        shortcut_button(
          "Focusable action",
          on_click=ToggleActive,
          shortcut=@views.KeyboardShortcut::new(
            key="k",
            modifiers=@views.KeyModifiers::new(meta=true),
          ),
          variant=Outline,
          width=260.0,
        ).focusable(),
        text("Keyboard shortcut: Meta+K", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        row(
          [
            focus_ring(
              text("Name field", width=82.0, height=22.0)
              .font(theme.typography.caption)
              .foreground(theme.palette.foreground),
              focused=true,
              label="Focus target: name",
              width=126.0,
              height=38.0,
            ),
            focus_ring(
              text("Email field", width=82.0, height=22.0)
              .font(theme.typography.caption)
              .foreground(theme.palette.foreground),
              focused=false,
              label="Focus target: email",
              width=126.0,
              height=38.0,
            ),
          ],
          spacing=theme.spacing_scale.xs,
          align=Center,
        ),
        text("Focus ring: name", width=width - 32.0, height=22.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        row(
          [
            button("Pressed", variant=Tonal, width=78.0, height=32.0).semantics_pressed(),
            button("Selected", variant=Outline, width=82.0, height=32.0).semantics_selected(),
            button("Disabled", variant=Ghost, width=82.0, height=32.0).disabled(),
          ],
          spacing=6.0,
          align=Center,
        ),
        text(
          "Semantic states: pressed selected disabled",
          width=width - 32.0,
          height=22.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        text("Focus order: name -> email", width=width - 32.0, height=22.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        row(
          [
            button("Trap A", variant=Outline, width=82.0, height=32.0).focusable(),
            button("Trap B", variant=Outline, width=82.0, height=32.0).focusable(),
          ],
          spacing=6.0,
          align=Center,
        ).focus_trap(),
        text("Runtime trap: active", width=width - 32.0, height=22.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        text(
          "Tab next: " + focus_scope.next().unwrap_or("none"),
          width=width - 32.0,
          height=22.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        text(
          "First invalid: " +
          focus_scope
          .focus_target_or_first(validation_summary.first_invalid_id)
          .unwrap_or("none"),
          width=width - 32.0,
          height=22.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        text(
          "Enter target: " +
          focus_scope.command_target(Submit).unwrap_or("none"),
          width=width - 32.0,
          height=22.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        text(
          "Escape target: " +
          focus_scope.command_target(Cancel).unwrap_or("none"),
          width=width - 32.0,
          height=22.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.focus-shortcut",
  )
  .semantics_role(Group)
  .accessibility_label("Focus scope keyboard rules")
}

///|
fn ShowcaseModel::popover_dropdown_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  let items = [
    menu_item(id="native", label="Native", message=PickerSelected("native")),
    menu_item(id="web", label="Web", message=PickerSelected("web")),
    menu_item(
      id="test",
      label="Test",
      message=PickerSelected("test"),
      enabled=false,
    ),
  ]
  showcase_soft_card(
    theme,
    column(
      [
        text("Popover + Dropdown", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        text(
          "Expanded semantics: selected + disabled options",
          width=width - 32.0,
          height=24.0,
        )
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        dropdown(
          "Renderer",
          items,
          state=@views.DropdownState::new(
            expanded=self.picker_expanded_id == "renderer",
            selected=self.picker_value,
          ),
          on_toggle=PickerToggled("renderer"),
          width=width - 32.0,
          max_height=92.0,
        ),
        combobox(
          self.draft,
          on_input=value => DraftChanged(value),
          items,
          expanded=self.picker_expanded_id == "combobox",
          on_toggle=PickerToggled("combobox"),
          placeholder="Combobox",
          width=width - 32.0,
          max_height=82.0,
        ),
        autocomplete(
          self.filter,
          on_input=value => FilterChanged(value),
          items,
          expanded=self.filter != "",
          placeholder="Autocomplete",
          width=width - 32.0,
          max_height=82.0,
        ),
        popup_host(
          button(
            "Inline popover",
            on_click=ToggleActive,
            variant=Tonal,
            width=160.0,
          ),
          [
            PresentationSpec::new(
              id="interaction-popover",
              kind=Popover,
              content=text("Popover content", width=160.0, height=24.0),
              anchor=HostBase,
              presented=self.active,
            ),
          ],
        ),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.popover-dropdown",
  )
}

///|
fn ShowcaseModel::variant_gallery_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  showcase_soft_card(
    theme,
    column(
      [
        text("Variants", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        row(
          [
            button("Primary", variant=Primary, width=82.0, height=34.0),
            button("Tonal", variant=Tonal, width=76.0, height=34.0),
            button("Ghost", variant=Ghost, width=76.0, height=34.0),
          ],
          spacing=6.0,
          align=Center,
        ),
        text_field(
          self.draft,
          on_input=value => DraftChanged(value),
          placeholder="Outline",
          variant=Outline,
          width=width - 32.0,
          height=36.0,
        ),
        text("Outline", width=width - 32.0, height=18.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        text_field(
          self.draft,
          on_input=value => DraftChanged(value),
          placeholder="Plain",
          variant=Plain,
          width=width - 32.0,
          height=32.0,
        ),
        text("Plain", width=width - 32.0, height=18.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.muted),
        row(
          [
            container_variant_tile(theme, "Base", Base),
            container_variant_tile(theme, "Overlay", Overlay),
          ],
          spacing=6.0,
          align=Start,
        ),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.variants",
  )
}

///|
fn container_variant_tile(
  theme : @moui.Theme,
  label : String,
  variant : @views.ContainerVariant,
) -> @moui.View[ShowcaseMsg] {
  container(
    text(label, width=80.0, height=22.0)
    .font(theme.typography.caption)
    .foreground(theme.palette.foreground),
    width=92.0,
    height=34.0,
    variant~,
    padding=6.0,
  )
}

///|
fn ShowcaseModel::image_lifecycle_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  showcase_soft_card(
    theme,
    column(
      [
        text("Image Lifecycle", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        row(
          [
            image_lifecycle_tile(theme, "Ready", showcase_image_source()),
            image_lifecycle_tile(theme, "Loading", ""),
            image_lifecycle_tile(theme, "Failed", "missing://showcase-image"),
          ],
          spacing=6.0,
          align=Start,
        ),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.image-lifecycle",
  )
}

///|
fn image_lifecycle_tile(
  theme : @moui.Theme,
  label : String,
  source : String,
) -> @moui.View[ShowcaseMsg] {
  column(
    [
      image(
        source,
        width=72.0,
        height=44.0,
        opacity=if label == "Loading" { 0.36 } else { 1.0 },
        corner_radius=theme.radius_scale.sm,
        fit=Cover,
      )
      .background(theme.palette.surface_variant.multiply_alpha(0.5))
      .clip(),
      text(label, width=72.0, height=20.0)
      .font(theme.typography.caption)
      .foreground(theme.palette.muted),
    ],
    spacing=4.0,
    align=Start,
  )
}

///|
fn ShowcaseModel::dialog_demo_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  showcase_soft_card(
    theme,
    column(
      [
        text("Dialog", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        @views.dialog(
          "Showcase dialog",
          content=text("Custom modal content here", width=300.0, height=48.0),
          primary_action=Some(
            @views.StateViewAction::new(label="Close", message=HideDialog),
          ),
          width=440.0,
          height=240.0,
        ),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.dialog",
  )
}

///|
fn ShowcaseModel::sheet_demo_card(
  self : ShowcaseModel,
  theme : @moui.Theme,
  width : Double,
) -> @moui.View[ShowcaseMsg] {
  ignore(self)
  showcase_soft_card(
    theme,
    column(
      [
        text("Bottom Sheet", width=width - 32.0, height=24.0)
        .font(theme.typography.caption)
        .foreground(theme.palette.foreground),
        sheet(
          content=text("Sheet content", width=240.0, height=30.0),
          presentation_mode=BottomSheet,
          background=theme.palette.surface,
          corner_radius=theme.radius_scale.lg,
          shadow=Some(theme.shadow_scale.lg),
        ),
      ],
      spacing=theme.spacing_scale.sm,
      align=Start,
    ),
    width~,
    padding=theme.spacing_scale.md,
    key="showcase.interaction-lab.sheet",
  )
}
