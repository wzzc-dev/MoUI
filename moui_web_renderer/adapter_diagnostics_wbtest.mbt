///|
fn web_diagnostics_test_port(
  on_image_resource~ : (String) -> @render.ImageResourceRecord? = _ => None,
) -> WebGpuHostRendererPort {
  WebGpuHostRendererPort::new(
    capabilities=() => required_capabilities(),
    create_surface=(canvas_id, metrics) => {
      WebGpuHostSurface::new(canvas_id~, metrics~)
    },
    create_renderer=_surface => (),
    resize=_metrics => (),
    measure_text=input => @core.TextSystem::fallback().measure_text(input),
    register_font_data=(_family, _data) => (),
    image_resource=on_image_resource,
    submit=_calls => (),
    dispose=() => (),
  )
}

///|
fn web_test_has_diagnostic(
  result : @render.RenderFrameResult,
  code : String,
) -> Bool {
  for diagnostic in result.diagnostics {
    if diagnostic.code == code {
      return true
    }
  }
  false
}

///|
test "wgpu web frame diagnostics carry browser image failures once" {
  let renderer = create_renderer(
    canvas_id="moui-web-diagnostics",
    logical_size=@core.Size::new(width=100.0, height=50.0),
    port=web_diagnostics_test_port(on_image_resource=source => {
      Some(
        @render.ImageResourceRecord::failed(
          source,
          diagnostic="browser image load failed",
        ),
      )
    }),
  )
  let frame = @core.DrawFrame::new(
    commands=[
      DrawImage({
        source: "missing.png",
        frame: @core.Rect::new(x=0.0, y=0.0, width=20.0, height=20.0),
        opacity: 1.0,
        fit: Contain,
        src_rect: None,
      }),
    ],
    damage=@core.DamageRegion::full("web image diagnostics"),
  )
  let first = renderer.render_frame(frame)
  assert_true(web_test_has_diagnostic(first, "render.image.decode_failed"))
  for diagnostic in first.diagnostics {
    if diagnostic.code == "render.image.decode_failed" {
      assert_true(diagnostic.source == "webgpu-wasm")
      assert_true(
        diagnostic.severity == @diagnostics.DiagnosticSeverity::Warning,
      )
      assert_true(diagnostic.message.contains("missing.png"))
    }
  }
  let second = renderer.render_frame(frame)
  assert_false(web_test_has_diagnostic(second, "render.image.decode_failed"))
}

///|
test "wgpu web frame diagnostics expose a gpu submission fallback marker" {
  let renderer = create_renderer(
    canvas_id="moui-web-gpu-fallback",
    logical_size=@core.Size::new(width=100.0, height=50.0),
    port=web_diagnostics_test_port(),
  )
  renderer.report_web_submission_failure()
  let frame = @core.DrawFrame::new(
    commands=[],
    damage=@core.DamageRegion::full("web gpu fallback"),
  )
  let first = renderer.render_frame(frame)
  assert_true(web_test_has_diagnostic(first, "render.gpu.worker_fallback"))
  let second = renderer.render_frame(frame)
  assert_false(web_test_has_diagnostic(second, "render.gpu.worker_fallback"))
}
