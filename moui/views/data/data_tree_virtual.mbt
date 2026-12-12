///|
/// Additive fixed-row-height windowed tree entrypoint.
///
/// `tree_view_virtualized` shares `tree_view`'s row rendering, flattened row
/// list, keyboard navigation, and Tree semantics. It owns a controlled
/// `scroll_view` and builds only the rows intersecting `viewport_height` plus
/// `overscan`. Before/after spacers preserve the full scroll extent.
/// `row_height` is the fixed stride; variable row heights are not supported.
pub fn[Msg] tree_view_virtualized(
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
  viewport_height~ : Double,
  offset? : @core.Point,
  overscan~ : Int32 = 2,
  on_scroll~ : ((@core.Point) -> Msg)? = None,
) -> @core.View[Msg] {
  tree_view_impl(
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
    theme?,
    width~,
    row_height~,
    viewport_height~,
    offset?,
    overscan~,
    on_scroll~,
  )
}

///|
/// Shared tree implementation. `viewport_height=None` keeps the original
/// caller-owned scrolling path; `Some` uses the fixed-height windowed path.
fn[Msg] tree_view_impl(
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
  theme? : @core.Theme,
  width~ : Double,
  row_height~ : Double,
  viewport_height? : Double,
  offset? : @core.Point,
  overscan~ : Int32 = 2,
  on_scroll~ : ((@core.Point) -> Msg)? = None,
) -> @core.View[Msg] {
  let resolved_theme = @common.views_ambient_theme(theme)
  let spacing = resolved_theme.spacing_scale.xs
  match viewport_height {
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
}
