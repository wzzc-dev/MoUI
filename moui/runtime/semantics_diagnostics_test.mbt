///|
test "runtime diagnostics: semantics failure warns and success stays silent" {
  let semantic_id = runtime_test_semantic_id("diagnostics.semantics")
  let runtime = @runtime.AppRuntime::new_view(
    root=runtime_semantic_container([
      runtime_semantic_test_view(semantic_id~, label="diagnostics", handlers=[
        @core.ViewSemanticsActionHandler::activate(_context => {
          @core.ViewSemanticsActionResult::accepted(messages=[()])
        }),
      ]),
    ]),
    size=@core.Size::new(width=200.0, height=120.0),
  )
  let initial = runtime_expect_full_semantics(runtime)
  let receipt = runtime_expect_semantics_action(
    runtime,
    BySemanticId(semantic_id),
    Activate,
    initial.generation(),
  )
  inspect(runtime.diagnostics_sink().length(), content="0")
  let missing = runtime_test_semantic_id("diagnostics.missing")
  match
    runtime.perform_semantics_action({
      target: BySemanticId(missing),
      action: Activate,
      precondition: Latest,
    }) {
    Err(TargetNotFound(_)) => ()
    _ => fail("expected missing target rejection")
  }
  let events = runtime.diagnostics_sink().snapshot()
  inspect(events.length(), content="1")
  let event = events[0]
  inspect(event.code, content="runtime.semantics.action_failed")
  assert_eq(event.severity, @diagnostics.DiagnosticSeverity::Warning)
  assert_eq(event.domain, @diagnostics.DiagnosticDomain::Runtime)
  inspect(event.source, content="runtime")
  match event.generation {
    Some(generation) => assert_eq(generation, receipt.after.value())
    None => fail("expected the committed semantics generation")
  }
  match event.detail {
    Some(detail) => {
      assert_true(detail.contains("kind=target_not_found"))
      assert_true(detail.contains("target=semantic_id:diagnostics.missing"))
      assert_true(detail.contains("action=Activate"))
      assert_true(detail.contains("precondition=latest"))
    }
    None => fail("expected semantics failure detail")
  }
}
