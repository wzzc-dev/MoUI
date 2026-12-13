///|
/// Controlled tree rendering from expanded/selected ids.
///
/// `tree_view` keeps its original signature and caller-owned scrolling path:
/// every visible row is built and the caller wraps the tree in its own scroll
/// view. Large trees use the additive `tree_view_virtualized` entrypoint, which
/// shares this row/navigation/semantics implementation while instantiating
/// only the rows intersecting a fixed-height viewport.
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
    row_height=26.0,
  )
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
