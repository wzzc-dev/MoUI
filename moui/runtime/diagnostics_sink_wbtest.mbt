///|
test "runtime diagnostics sink keeps and drains render events" {
  let root : @core.View[Unit] = @views.text("diag")
  let runtime = AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=120.0, height=40.0),
  )
  runtime.push_diagnostics([
    @diagnostics.DiagnosticEvent::new(
      code="render.test",
      severity=@diagnostics.DiagnosticSeverity::Warning,
      domain=@diagnostics.DiagnosticDomain::Render,
      message="unsupported command",
    ),
  ])
  inspect(runtime.diagnostics_sink().length(), content="1")
  let drained = runtime.drain_diagnostics()
  inspect(drained.length(), content="1")
  inspect(drained[0].code, content="render.test")
  inspect(runtime.diagnostics_sink().length(), content="0")
}

///|
test "runtime producers share the one caller-owned diagnostics sink" {
  let root : @core.View[Unit] = @views.text("diag")
  let runtime = AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=120.0, height=40.0),
  )
  runtime.push_diagnostics([
    @diagnostics.DiagnosticEvent::new(
      code="render.test",
      severity=@diagnostics.DiagnosticSeverity::Warning,
      domain=@diagnostics.DiagnosticDomain::Render,
      message="unsupported command",
    ),
  ])
  match
    runtime.perform_semantics_action({
      target: BySemanticId(@core.SemanticId::new("diagnostics.missing")),
      action: Activate,
      precondition: Latest,
    }) {
    Err(TargetNotFound(_)) => ()
    _ => fail("expected missing target rejection")
  }
  inspect(runtime.diagnostics_sink().length(), content="2")
  let drained = runtime.drain_diagnostics()
  inspect(drained.length(), content="2")
  assert_true(drained.any(event => event.code == "render.test"))
  assert_true(
    drained.any(event => event.code == "runtime.semantics.action_failed"),
  )
  inspect(runtime.diagnostics_sink().length(), content="0")
}
