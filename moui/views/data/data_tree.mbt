///|
pub fn[Msg] tree_view(
  items : Array[TreeItem],
  expanded~ : Array[String],
  selected~ : String = "",
  on_select~ : ((String) -> Msg)? = None,
  on_toggle~ : ((String) -> Msg)? = None,
  on_secondary_tap~ : ((String) -> Msg)? = None,
  active~ : String = "",
  on_activate~ : ((String) -> Msg)? = None,
  on_secondary_tap_with_frame~ : ((String, @core.Point, @core.Rect) -> Msg)? = None,
  hovered~ : String = "",
  on_hover~ : ((String, Bool) -> Msg)? = None,
  indent_guides~ : Bool = false,
  theme? : @core.Theme,
  width~ : Double = 280.0,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let rows : Array[@core.View[Msg]] = []
  for item in items {
    append_tree_rows(
      rows,
      item,
      depth=0,
      expanded~,
      selected~,
      on_select~,
      on_toggle~,
      on_secondary_tap~,
      active~,
      on_activate~,
      on_secondary_tap_with_frame~,
      hovered~,
      on_hover~,
      indent_guides~,
      theme=resolved_theme,
      width~,
    )
  }
  let column = @layout.column(
    rows,
    spacing=resolved_theme.spacing_scale.xs,
    align=Start,
  )
  let handlers : Array[@core.ViewSemanticsActionHandler[Msg]] = []
  let first_id = if items.length() > 0 { items[0].id } else { "" }
  let action_target = if selected != "" { selected } else { first_id }
  let toggle_target = if expanded.length() > 0 { expanded[0] } else { first_id }
  match on_select {
    Some(handler) if action_target != "" =>
      handlers.push(
        @core.ViewSemanticsActionHandler::select(_ctx => {
          @core.ViewSemanticsActionResult::message(handler(action_target))
        }),
      )
    _ => ()
  }
  match on_toggle {
    Some(handler) if toggle_target != "" => {
      handlers.push(
        @core.ViewSemanticsActionHandler::expand(_ctx => {
          @core.ViewSemanticsActionResult::message(handler(toggle_target))
        }),
      )
      handlers.push(
        @core.ViewSemanticsActionHandler::collapse(_ctx => {
          @core.ViewSemanticsActionResult::message(handler(toggle_target))
        }),
      )
    }
    _ => ()
  }
  if handlers.length() == 0 {
    column.semantics_role(Tree)
  } else {
    @controls.semantic_action_group_control(column, role=Tree, handlers~)
  }
}

///|
pub fn tree_item(
  id~ : String,
  label~ : String,
  children~ : Array[TreeItem] = [],
  icon~ : @style.IconName? = None,
  icon_color~ : @core.Color? = None,
  dimmed~ : Bool = false,
) -> TreeItem {
  { id, label, children, icon, icon_color, dimmed, }
}

///|
fn[Msg] append_tree_rows(
  rows : Array[@core.View[Msg]],
  item : TreeItem,
  depth~ : Int32,
  expanded~ : Array[String],
  selected~ : String,
  on_select~ : ((String) -> Msg)?,
  on_toggle~ : ((String) -> Msg)?,
  on_secondary_tap~ : ((String) -> Msg)?,
  active~ : String,
  on_activate~ : ((String) -> Msg)?,
  on_secondary_tap_with_frame~ : ((String, @core.Point, @core.Rect) -> Msg)?,
  hovered~ : String,
  on_hover~ : ((String, Bool) -> Msg)?,
  indent_guides~ : Bool,
  theme~ : @core.Theme,
  width~ : Double,
) -> Unit {
  let is_expanded = @controls.string_array_contains(expanded, item.id)
  let is_selected = selected == item.id
  rows.push(
    tree_row(
      item,
      depth~,
      expanded=is_expanded,
      selected=is_selected,
      active=active == item.id,
      hovered=hovered == item.id,
      on_select~,
      on_toggle~,
      on_secondary_tap~,
      on_activate~,
      on_secondary_tap_with_frame~,
      on_hover~,
      indent_guides~,
      theme~,
      width~,
    ),
  )
  if is_expanded {
    for child in item.children {
      append_tree_rows(
        rows,
        child,
        depth=depth + 1,
        expanded~,
        selected~,
        on_select~,
        on_toggle~,
        on_secondary_tap~,
        active~,
        on_activate~,
        on_secondary_tap_with_frame~,
        hovered~,
        on_hover~,
        indent_guides~,
        theme~,
        width~,
      )
    }
  }
}
