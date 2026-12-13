///|
test "devtools publisher builds a versioned document from a live runtime" {
  let root : @core.View[Unit] = @views.text("hello")
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=160.0, height=40.0),
  )
  ignore(runtime.layout())
  let publisher = @publish.DevtoolsPublisher::new(
    path="/tmp/moui-devtools-document-test.json",
    snapshot=() => Some(runtime.inspector_snapshot()),
    trace=() => None,
    diagnostics=() => [],
  )
  let document = match publisher.document() {
    Some(value) => value
    None => fail("expected a DevTools document")
  }
  inspect(document.schema_version, content="1")
  assert_true(document.report_text.length() > 0)
  let text = document.to_json_string()
  assert_true(text.contains("\"schema_version\": 1"))
  assert_true(text.contains("\"report_text\""))
}

///|
test "devtools publisher writes the document and skips missing snapshots" {
  let path = "/tmp/moui-devtools-publish-test.json"
  let root : @core.View[Unit] = @views.text("hello")
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=160.0, height=40.0),
  )
  ignore(runtime.layout())
  let publisher = @publish.DevtoolsPublisher::new(
    path~,
    snapshot=() => Some(runtime.inspector_snapshot()),
    trace=() => None,
    diagnostics=() => [],
  )
  publisher.publish()
  assert_true(@fs.path_exists(path))
  let text = @fs.read_file_to_string(path) catch { _ => "" }
  assert_true(text.contains("\"schema_version\": 1"))
  let empty = @publish.DevtoolsPublisher::new(
    path="/tmp/moui-devtools-empty-test.json",
    snapshot=() => None,
    trace=() => None,
    diagnostics=() => [],
  )
  empty.publish()
  assert_true(!@fs.path_exists("/tmp/moui-devtools-empty-test.json"))
}

///|
test "devtools publisher includes runtime diagnostics" {
  let root : @core.View[Unit] = @views.text("hello")
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=160.0, height=40.0),
  )
  ignore(runtime.layout())
  runtime.push_diagnostics([
    @diagnostics.DiagnosticEvent::new(
      code="render.unsupported",
      severity=@diagnostics.DiagnosticSeverity::Warning,
      domain=@diagnostics.DiagnosticDomain::Render,
      message="unsupported command",
    ),
  ])
  let publisher = @publish.DevtoolsPublisher::new(
    path="",
    snapshot=() => Some(runtime.inspector_snapshot()),
    trace=() => None,
    diagnostics=() => runtime.diagnostics_sink().snapshot(),
  )
  let document = match publisher.document() {
    Some(value) => value
    None => fail("expected a DevTools document")
  }
  inspect(document.diagnostics.length(), content="1")
  let response = publisher.respond("{\"method\":\"diagnostics\"}")
  assert_true(response.contains("render.unsupported"))
}

///|
test "frame-produced diagnostics reach the runtime sink and DevTools document" {
  let root : @core.View[Unit] = @views.text("frame diagnostics")
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=160.0, height=40.0),
  )
  ignore(runtime.layout())
  let event = @diagnostics.DiagnosticEvent::new(
    code="render.image.decode_failed",
    severity=@diagnostics.DiagnosticSeverity::Warning,
    domain=@diagnostics.DiagnosticDomain::Render,
    message="image decode failed: missing.png",
    source="skia-raster",
  )
  let renderer = @render.RendererSession::new(
    resize=_ => (),
    render_frame=_ => {
      @render.RenderFrameResult::new(presented=true, diagnostics=[event])
    },
    text_system=() => @core.TextSystem::fallback(),
  )
  let state = @frame.WindowFrameState::new(
    renderer~,
    hooks=@frame.WindowFrameHooks::new(record_diagnostics=events => {
      runtime.push_diagnostics(events)
    }),
  )
  let frame = @core.DrawFrame::new(
    commands=[],
    damage=@core.DamageRegion::full("devtools frame diagnostics"),
  )
  guard state.prepare_submission(frame) is Some(submission) else {
    fail("expected a frame submission")
  }
  let result = renderer.render_frame(submission)
  assert_true(state.finish_submission(result, []))
  inspect(runtime.diagnostics_sink().length(), content="1")
  let publisher = @publish.DevtoolsPublisher::new(
    path="",
    snapshot=() => Some(runtime.inspector_snapshot()),
    trace=() => None,
    diagnostics=() => runtime.diagnostics_sink().snapshot(),
  )
  let document = match publisher.document() {
    Some(value) => value
    None => fail("expected a DevTools document")
  }
  inspect(document.diagnostics.length(), content="1")
  inspect(document.diagnostics[0].code, content="render.image.decode_failed")
  assert_true(
    publisher
    .respond("{\"method\":\"diagnostics\"}")
    .contains("render.image.decode_failed"),
  )
  let drained = runtime.drain_diagnostics()
  inspect(drained.length(), content="1")
  inspect(drained[0].code, content="render.image.decode_failed")
}

///|
test "devtools publisher exposes a runtime semantics failure" {
  let root : @core.View[Unit] = @views.text("hello")
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=160.0, height=40.0),
  )
  ignore(runtime.layout())
  match
    runtime.perform_semantics_action({
      target: @core.SemanticsTarget::BySemanticId(
        @core.SemanticId::new("devtools.missing"),
      ),
      action: @core.SemanticsAction::Activate,
      precondition: @runtime.SemanticsGenerationPrecondition::Latest,
    }) {
    Err(@runtime.SemanticsActionDispatchError::TargetNotFound(_)) => ()
    _ => fail("expected missing target rejection")
  }
  let path = "/tmp/moui-devtools-runtime-diagnostics-test.json"
  let publisher = @publish.DevtoolsPublisher::new(
    path~,
    snapshot=() => Some(runtime.inspector_snapshot()),
    trace=() => None,
    diagnostics=() => runtime.diagnostics_sink().snapshot(),
  )
  publisher.publish()
  let text = @fs.read_file_to_string(path) catch { _ => "" }
  assert_true(text.contains("runtime.semantics.action_failed"))
  assert_true(text.contains("target=semantic_id:devtools.missing"))
  let document = match publisher.document() {
    Some(value) => value
    None => fail("expected a DevTools document")
  }
  inspect(document.diagnostics.length(), content="1")
  let response = publisher.respond("{\"method\":\"diagnostics\"}")
  assert_true(response.contains("runtime.semantics.action_failed"))
}

///|
test "devtools responder answers ping without a snapshot" {
  let publisher = @publish.DevtoolsPublisher::new(
    path="",
    snapshot=() => None,
    trace=() => None,
    diagnostics=() => [],
  )
  let response = publisher.respond("{\"method\":\"ping\"}")
  assert_true(response.contains("\"protocolVersion\":1"))
  let unknown = publisher.respond("{\"method\":\"dispatch\"}")
  assert_true(unknown.contains("unknown-method"))
}
