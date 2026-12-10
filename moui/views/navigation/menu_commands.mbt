///|
pub fn[Msg] menu_bar(
  menus : Array[MenuItem[Msg]],
  active~ : String = "",
  theme? : @core.Theme,
  width~ : Double = 520.0,
  height~ : Double = 42.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let items : Array[@core.View[Msg]] = []
  for item in menus {
    let selected = item.id == active
    items.push(
      @button.button(
        item.label,
        on_click=item.message,
        variant=if selected { Tonal } else { Ghost },
        theme=resolved_theme,
        width=menu_command_item_width(item.label),
        height=34.0,
      )
      .disabled(disabled=!item.enabled)
      .semantics_role(Menu)
      .semantics_selected(selected~),
    )
  }
  @container.container(
    @layout.row(items, spacing=resolved_theme.spacing_scale.xs, align=Center),
    width~,
    height~,
    variant=Base,
    theme=resolved_theme,
    padding=resolved_theme.spacing_scale.xs,
  )
  .semantics_role(Menu)
  .accessibility_label("Menu bar")
}

///|
/// `on_select_command?` hands the row's **whole command** to the caller
/// instead of only its `intent`. Command dispatch compares the full
/// `ActionCommand` (`label`, `enabled`, … included), and one intent can back
/// several rows — two "Activate" entries labelled "New Document" and "Open
/// Document" are the ordinary case — so a caller that must reproduce the exact
/// command (the host's view-level context menu) needs the command, not the
/// intent. Omitted, rows keep reporting `on_select(command.intent)`.
pub fn[Msg] command_menu(
  sections : Array[CommandMenuSection],
  on_select~ : (@core.CommandIntent) -> Msg,
  theme? : @core.Theme,
  width~ : Double = 320.0,
  max_height~ : Double = 280.0,
  active~ : Int32 = -1,
  on_hover~ : ((Int32, Bool) -> Msg)? = None,
  on_select_command~ : ((@core.ActionCommand) -> Msg)? = None,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let rows : Array[@core.View[Msg]] = []
  let mut index = 0
  for section in sections {
    if section.title != "" {
      rows.push(
        @text.text(
          section.title,
          role=Caption,
          theme=resolved_theme,
          width=width - resolved_theme.spacing_scale.md * 2.0,
          height=22.0,
        ),
      )
    }
    for command in section.commands {
      rows.push(
        command_menu_row(
          command,
          index~,
          active=index == active,
          on_select~,
          on_select_command~,
          on_hover~,
          theme=resolved_theme,
          width=width - resolved_theme.spacing_scale.md * 2.0,
        ),
      )
      index = index + 1
    }
  }
  if rows.length() == 0 {
    rows.push(
      @text.text(
        "No commands",
        role=Caption,
        theme=resolved_theme,
        width=width - resolved_theme.spacing_scale.md * 2.0,
        height=28.0,
      ),
    )
  }
  @container.container(
    @controls.scroll_view(
      @layout.column(rows, spacing=resolved_theme.spacing_scale.xs, align=Start),
      width=width - resolved_theme.spacing_scale.md * 2.0,
      height=max_height - resolved_theme.spacing_scale.md * 2.0,
    ),
    width~,
    height=max_height,
    variant=Overlay,
    theme=resolved_theme,
    padding=resolved_theme.spacing_scale.md,
  )
  // Floating menus lift with the component-theme overlay shadow when the
  // design system supplies one (Fluent flyout = shadow16), falling back to the
  // neutral large elevation shadow.
  .shadow(
    @style.views_ambient_control_theme(resolved_theme).surface.overlay_shadow.unwrap_or(
      resolved_theme.shadow_scale.lg,
    ),
    radius=resolved_theme.radius_scale.lg,
  )
  .semantics_role(Menu)
  .accessibility_label("Command menu")
}

///|
/// 上下文菜单宿主。
///
/// `anchor?`：`None` = `HostBase`（锚宿主）；`Some(point)` = 锚**视口坐标
/// 的某一点**（右键点）——菜单是「在哪儿点的就在哪儿弹」，右键菜单几乎总
/// 要传它。
///
/// `dismiss?` 是**关闭信号**：菜单要「点别处消失」，但 `visible` 由调用方
/// 持有，框架无法自己清掉——必须回一条消息。不传则只能靠点菜单项关闭，
/// **点空白处永远不消失**（实测缺陷）。
///
/// 本函数用 `popup_host`（`BaseSized`），屏障只盖住宿主那一块，窗口别处的
/// 点击**到不了屏障**；要全局生效须挂到 viewport 大小的宿主上。
pub fn[Msg] context_menu_region(
  child~ : @core.View[Msg],
  menu~ : @core.View[Msg],
  visible~ : Bool,
  anchor~ : @core.Point? = None,
  dismiss~ : Msg? = None,
  theme? : @core.Theme,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  // Context menus float above their host: lift with the component overlay
  // shadow (Fluent flyout) or the neutral large elevation shadow.
  let panel = @container.container(
    menu,
    variant=Overlay,
    theme=resolved_theme,
    padding=0.0,
  ).shadow(
    @style.views_ambient_control_theme(resolved_theme).surface.overlay_shadow.unwrap_or(
      resolved_theme.shadow_scale.lg,
    ),
    radius=resolved_theme.radius_scale.lg,
  )
  let popups : Array[@presentation.PresentationSpec[Msg]] = if visible {
    [
      @presentation.PresentationSpec::new(
        id="context-menu",
        kind=ContextMenu,
        anchor=match anchor {
          Some(point) => @presentation.PresentationAnchor::Viewport(point)
          None => HostBase
        },
        placement=Some(
          @presentation.PresentationPlacement::new(
            candidates=[AboveEnd, BelowEnd, AboveStart, BelowStart],
            viewport_insets=@core.Insets::all(8.0),
          ),
        ),
        // 点空白 / 按 Esc 都回同一条 `dismiss` 消息（调用方映射成清
        // `visible`）。
        dismiss=@presentation.PresentationDismissPolicy::new(
          outside_tap=dismiss is Some(_),
          escape=dismiss is Some(_),
          message=dismiss,
        ),
        content=panel,
      ),
    ]
  } else {
    []
  }
  @presentation.popup_host(child, popups)
  .semantics_role(Group)
  .accessibility_label("Context menu region")
  .semantics_description("Context menu region")
  .semantics_expanded(expanded=visible)
}

///|
fn[Msg] command_menu_row(
  command : @core.ActionCommand,
  index~ : Int32,
  active~ : Bool,
  on_select~ : (@core.CommandIntent) -> Msg,
  on_select_command~ : ((@core.ActionCommand) -> Msg)?,
  on_hover~ : ((Int32, Bool) -> Msg)?,
  theme~ : @core.Theme,
  width~ : Double,
) -> @core.View[Msg] {
  let shortcut = command.shortcut_label()
  // The whole-command channel wins when the caller supplied one: dispatching
  // on the intent alone cannot tell two rows that share an intent apart.
  let select_message = match on_select_command {
    Some(handler) => handler(command)
    None => on_select(command.intent)
  }
  let label_width = @common.view_max_double(110.0, width - 96.0)
  let row_view = @layout.row(
    [
      @text.text(
        command.display_label(),
        role=Control,
        theme~,
        width=label_width,
        height=24.0,
      ),
      @text.text(shortcut, role=Mono, theme~, width=88.0, height=24.0),
    ],
    spacing=theme.spacing_scale.xs,
    align=Center,
  )
  let row = @layout.stack([
      @button.button(
        "",
        on_click=select_message,
        variant=Ghost,
        theme~,
        width~,
        height=34.0,
      ),
      row_view,
    ])
    .disabled(disabled=!command.enabled)
    .accessibility_label(command.display_label())
  // The highlight paints behind the row's own label/shortcut text, so the
  // control theme still decides their colors; the 1pt border is what keeps
  // the keyboard walk visible even on themes whose container fill is flat.
  let row = if active {
    row
    .background(theme.palette.primary_container)
    .border(
      @core.BorderStyle::new(
        brush=@core.Brush::solid(theme.palette.primary),
        width=1.0,
      ),
    )
  } else {
    row
  }
  match on_hover {
    Some(handler) => row.on_hover(entered => handler(index, entered))
    None => row
  }
}

///|
fn menu_command_item_width(label : String) -> Double {
  @common.view_max_double(
    58.0,
    label.to_array().length().to_double() * 8.0 + 24.0,
  )
}
