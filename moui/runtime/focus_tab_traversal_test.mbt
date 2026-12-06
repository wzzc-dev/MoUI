///|
fn focus_tab_traversal_runtime(
  first : @core.View[Unit],
  second : @core.View[Unit],
) -> @runtime.AppRuntime {
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([first, second], spacing=8.0) : @core.View[Unit]),
    size=@core.Size::new(width=320.0, height=240.0),
  )
  ignore(runtime.draw_frame())
  runtime
}

///|
fn focus_tab_traversal_focused_identifier(
  runtime : @runtime.AppRuntime,
) -> @core.SemanticId? {
  let snapshot = runtime_expect_full_semantics(runtime)
  match snapshot.focused() {
    Some(node_id) => {
      let mut focused = None
      for node in snapshot.nodes() {
        if node.node_id == node_id {
          focused = node.semantic_id
        }
      }
      focused
    }
    None => None
  }
}

///|
test "Tab leaves a single-line field and advances to the next focus target" {
  let search = @views.text_field(
      "query",
      on_input=_ => (),
      width=240.0,
      height=40.0,
    )
    .key("search")
    .semantic_id("search")
  let after = @views.button("After").semantic_id("after")
  let runtime = focus_tab_traversal_runtime(search, after)
  assert_true(runtime.focus_key("search"))
  assert_eq(
    focus_tab_traversal_focused_identifier(runtime),
    Some(runtime_test_semantic_id("search")),
  )
  ignore(
    runtime.dispatch_event(@core.Keyboard(@core.KeyboardEvent::new(key="Tab"))),
  )
  assert_eq(
    focus_tab_traversal_focused_identifier(runtime),
    Some(runtime_test_semantic_id("after")),
  )
}

///|
test "Tab stays in a multiline text area for text entry" {
  let editor = @views.text_area("draft", on_input=_ => (), width=240.0)
    .key("editor")
    .semantic_id("editor")
  let after = @views.button("After").semantic_id("after")
  let runtime = focus_tab_traversal_runtime(editor, after)
  assert_true(runtime.focus_key("editor"))
  assert_eq(
    focus_tab_traversal_focused_identifier(runtime),
    Some(runtime_test_semantic_id("editor")),
  )
  ignore(
    runtime.dispatch_event(@core.Keyboard(@core.KeyboardEvent::new(key="Tab"))),
  )
  assert_eq(
    focus_tab_traversal_focused_identifier(runtime),
    Some(runtime_test_semantic_id("editor")),
  )
}
