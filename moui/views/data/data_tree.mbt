///|
/// Controlled tree rendering from expanded/selected ids.
///
/// The default path is unchanged: every visible row is built and the caller
/// wraps the tree in its own scroll view. Pass `viewport_height` (plus a
/// controlled `offset` and `on_scroll`) to opt into the fixed-height windowed
/// path. That path owns its scroll view, instantiates only rows intersecting
/// the viewport plus `overscan`, and keeps the full scroll extent with
/// before/after spacers. `row_height` is the fixed stride; variable row
/// heights are not supported.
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
  row_height~ : Double = 26.0,
  viewport_height? : Double,
  offset? : @core.Point,
  overscan~ : Int32 = 2,
  on_scroll~ : ((@core.Point) -> Msg)? = None,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let spacing = resolved_theme.spacing_scale.xs
  let content = match viewport_height {
    Some(viewport_height) => {
      let scroll_offset = offset.unwrap_or(@core.Point::new(x=0.0, y=0.0))
      let rows = tree_virtual_rows(
        items,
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
        row_height~,
        spacing~,
        viewport_height~,
        offset=scroll_offset,
        overscan~,
      )
      let list = @layout.list(rows, spacing~)
      let with_semantics = tree_semantics(
        list,
        items,
        expanded~,
        selected~,
        on_select~,
        on_toggle~,
      )
      @controls.scroll_view(
        with_semantics,
        width~,
        height=viewport_height,
        offset=scroll_offset,
        on_scroll~,
      )
    }
    None => {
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
          row_height~,
        )
      }
      let column = @layout.column(rows, spacing~, align=Start)
      tree_semantics(
        column,
        items,
        expanded~,
        selected~,
        on_select~,
        on_toggle~,
      )
    }
  }
  content
}

///|
fn[Msg] tree_semantics(
  content : @core.View[Msg],
  items : Array[TreeItem],
  expanded~ : Array[String],
  selected~ : String,
  on_select~ : ((String) -> Msg)?,
  on_toggle~ : ((String) -> Msg)?,
) -> @core.View[Msg] {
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
    content.semantics_role(Tree)
  } else {
    @controls.semantic_action_group_control(content, role=Tree, handlers~)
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
