///|
fn render_error_probe_view() -> @core.View[Unit] {
  runtime_wb_fixture_view(
    identity=() => @core.ViewIdentity::new(kind="RenderErrorProbe"),
    declaration=() => @core.ViewDeclaration::constant(),
    layout=context => {
      @core.ViewLayoutResult::new(
        size=context.constraints.constrain(
          @core.Size::new(width=40.0, height=20.0),
        ),
      )
    },
    paint=context => {
      @core.ViewPaintPlan::commands([
        FillRect(context.frame, @core.Color::blue()),
      ])
    },
  )
}

///|
test "layout fixpoint never-settling injection returns a typed failure" {
  let observed : Ref[RuntimeRenderError?] = Ref(None)
  let steps = Ref(0)
  try
    settle_layout_fixpoint(
      needs_work=() => true,
      layout_once=() => steps.val = steps.val + 1,
      max_passes=3,
    )
  catch {
    err => observed.val = Some(err)
  } noraise {
    _ => ()
  }
  inspect(steps.val, content="3")
  match observed.val {
    None => fail("expected a typed layout fixpoint failure")
    Some(err) => {
      inspect(err.stage(), content="layout")
      assert_true(err.recoverable())
      assert_true(err.message().contains("3 passes"))
      let diagnostic = err.diagnostic()
      inspect(diagnostic.code, content="render.layout-unstable")
      assert_true(diagnostic.domain == @diagnostics.DiagnosticDomain::Runtime)
    }
  }
}

///|
test "draw_frame degrades to the last tree and records a diagnostic" {
  let runtime = RuntimeState::new_view(
    root=render_error_probe_view(),
    size=@core.Size::new(width=40.0, height=20.0),
  )
  runtime.layout_instability_injected.val = true
  runtime.dirty.needs_layout = true
  let frame = runtime.build_draw_frame()
  assert_true(frame.commands.length() > 0)
  assert_true(runtime.dirty.needs_layout)
  assert_true(runtime.dirty.needs_paint)
  assert_true(runtime.dirty.needs_redraw)
  let diagnostics = runtime.diagnostics.drain()
  inspect(diagnostics.length(), content="2")
  inspect(diagnostics[0].code, content="render.layout-unstable")
  assert_true(diagnostics[0].severity == @diagnostics.DiagnosticSeverity::Error)
  inspect(diagnostics[1].code, content="runtime.frame.full_damage")
  assert_true(
    diagnostics[1].severity == @diagnostics.DiagnosticSeverity::Info,
  )
  // The dirty flag survives the degraded frame so the next host tick retries.
  runtime.layout_instability_injected.val = false
  ignore(runtime.build_draw_frame())
  assert_false(runtime.dirty.needs_layout)
}

///|
test "draw_frame_checked propagates the typed failure for a session boundary" {
  let runtime = RuntimeState::new_view(
    root=render_error_probe_view(),
    size=@core.Size::new(width=40.0, height=20.0),
  )
  runtime.layout_instability_injected.val = true
  runtime.dirty.needs_layout = true
  let observed : Ref[RuntimeRenderError?] = Ref(None)
  try ignore(runtime.try_build_draw_frame()) catch {
    err => observed.val = Some(err)
  } noraise {
    _ => ()
  }
  match observed.val {
    None => fail("expected draw_frame_checked to raise")
    Some(err) => {
      inspect(err.stage(), content="layout")
      assert_true(err.message().contains("64 passes"))
    }
  }
}
