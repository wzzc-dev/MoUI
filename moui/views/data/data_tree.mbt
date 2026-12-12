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

///|
/// Builds the keyed windowed children for the fixed-height tree path. The
/// flattened row list is computed from expanded ids, then only the rows in the
/// visible range (plus overscan) are turned into views. Spacers keep the scroll
/// extent equal to the full visible-row list, exactly like `virtual_list`.
fn[Msg] tree_virtual_rows(
  items : Array[TreeItem],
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
  row_height~ : Double,
  spacing~ : Double,
  viewport_height~ : Double,
  offset~ : @core.Point,
  overscan~ : Int32,
) -> Array[@core.View[Msg]] {
  let rows : Array[@core.View[Msg]] = []
  let visible = tree_visible_rows(items, expanded~)
  let range = @common.visible_row_window(
    row_count=visible.length(),
    scroll_y=offset.y,
    viewport_extent=viewport_height,
    row_extent=row_height,
    row_spacing=spacing,
    overscan~,
  )
  match range {
    None => ()
    Some({ first_row, last_row, }) => {
      let stride = row_height + spacing
      if first_row > 0 {
        rows.push(
          @container.spacer(
            min_length=first_row.to_double() * stride - spacing,
            weight=0.0,
          ).key("tree-window-before"),
        )
      }
      for index in first_row..<=last_row {
        let visible_row = visible[index]
        let item = visible_row.item
        rows.push(
          tree_row(
            item,
            depth=visible_row.depth,
            expanded=visible_row.expanded,
            selected=selected == item.id,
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
            row_height~,
          ),
        )
      }
      let hidden_after = visible.length() - 1 - last_row
      if hidden_after > 0 {
        rows.push(
          @container.spacer(
            min_length=hidden_after.to_double() * stride - spacing,
            weight=0.0,
          ).key("tree-window-after"),
        )
      }
    }
  }
  rows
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
  row_height~ : Double,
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
      row_height~,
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
        row_height~,
      )
    }
  }
}
