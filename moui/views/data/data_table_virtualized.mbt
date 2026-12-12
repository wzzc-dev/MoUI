///|
/// Additive fixed-row-height windowed table entrypoint.
///
/// `table_virtualized` shares `table`'s header, row, column-width, and data
/// grid semantics helpers. It keeps the header outside a controlled
/// `scroll_view` and builds only the data rows intersecting
/// `viewport_height` plus `overscan`; before/after spacers preserve the full
/// scroll extent. `row_height` is the fixed stride; variable row heights are
/// not supported. Callbacks and selection always receive the original data
/// row index, while semantics account for the fixed header row.
pub fn[Msg] table_virtualized(
  columns : Array[TableColumn],
  rows : Array[Array[String]],
  selected_row~ : Int32? = None,
  on_row_select~ : ((Int32) -> Msg)? = None,
  sort_column~ : String = "",
  sort_ascending~ : Bool = true,
  on_sort~ : ((String) -> Msg)? = None,
  sortable_columns~ : Array[String] = [],
  cell~ : ((Int32, TableColumn, String) -> @core.View[Msg])? = None,
  empty~ : @core.View[Msg]? = None,
  theme? : @core.Theme,
  viewport_height~ : Double,
  row_height~ : Double,
  offset~ : @core.Point,
  on_scroll~ : (@core.Point) -> Msg,
  overscan~ : Int32 = 1,
  request? : @core.ScrollRequest,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  if rows.length() == 0 {
    match empty {
      Some(view) => view
      None =>
        empty_state(
          "No rows",
          "There is no table data yet.",
          theme=resolved_theme,
        )
    }
  } else {
    let table_width = table_columns_width(columns)
    let row_count = rows.length() + 1
    let header = table_header(
      columns,
      sort_column~,
      sort_ascending~,
      on_sort~,
      sortable_columns~,
      theme=resolved_theme,
      row_height~,
      row_count~,
    ).key("table-virtualized-header")
    let body = @controls.scroll_view(
      @layout.list(
        table_virtualized_rows(
          columns,
          rows,
          selected_row~,
          on_row_select~,
          cell~,
          theme=resolved_theme,
          row_height~,
          viewport_height~,
          offset~,
          overscan~,
          row_count~,
        ),
        spacing=0.0,
      ),
      width=table_width,
      height=viewport_height,
      offset~,
      on_scroll=Some(on_scroll),
      request?,
    )
    let shell = @container.container(
      @layout.column([header, body], spacing=0.0, align=Start),
      width=table_width,
      height=row_height + viewport_height,
      variant=Base,
      theme=resolved_theme,
      padding=0.0,
    )
    data_grid_semantics(shell, row_count~, column_count=columns.length())
  }
}

///|
/// Builds the keyed windowed data rows for the virtualized table. The fixed
/// header is not part of this list, so data row indices remain the original
/// `rows` indices; only semantics add the header offset.
fn[Msg] table_virtualized_rows(
  columns : Array[TableColumn],
  rows : Array[Array[String]],
  selected_row~ : Int32?,
  on_row_select~ : ((Int32) -> Msg)?,
  cell~ : ((Int32, TableColumn, String) -> @core.View[Msg])?,
  theme~ : @core.Theme,
  row_height~ : Double,
  viewport_height~ : Double,
  offset~ : @core.Point,
  overscan~ : Int32,
  row_count~ : Int32,
) -> Array[@core.View[Msg]] {
  let rendered : Array[@core.View[Msg]] = []
  let range = @common.visible_row_window(
    row_count=rows.length(),
    scroll_y=offset.y,
    viewport_extent=viewport_height,
    row_extent=row_height,
    row_spacing=0.0,
    overscan~,
  )
  match range {
    None => ()
    Some({ first_row, last_row, }) => {
      if first_row > 0 {
        rendered.push(
          @container.spacer(
            min_length=first_row.to_double() * row_height,
            weight=0.0,
          ).key("table-virtualized-before"),
        )
      }
      for row_index in first_row..<=last_row {
        rendered.push(
          table_row(
            row_index,
            rows[row_index],
            columns,
            selected=selected_row == Some(row_index),
            on_row_select~,
            cell~,
            theme~,
            row_height~,
            row_count~,
          ).key("table-virtualized-row-\{row_index}"),
        )
      }
      let hidden_after = rows.length() - 1 - last_row
      if hidden_after > 0 {
        rendered.push(
          @container.spacer(
            min_length=hidden_after.to_double() * row_height,
            weight=0.0,
          ).key("table-virtualized-after"),
        )
      }
    }
  }
  rendered
}
