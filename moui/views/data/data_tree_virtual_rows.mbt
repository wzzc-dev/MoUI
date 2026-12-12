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
