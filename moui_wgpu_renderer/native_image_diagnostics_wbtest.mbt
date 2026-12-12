///|
fn wgpu_test_frame(source : String) -> @core.DrawFrame {
  @core.DrawFrame::new(
    commands=[
      DrawImage({
        source,
        frame: @core.Rect::new(x=0.0, y=0.0, width=20.0, height=20.0),
        opacity: 1.0,
        fit: Contain,
        src_rect: None,
      }),
    ],
    damage=@core.DamageRegion::full("wgpu diagnostics test"),
  )
}

///|
fn wgpu_test_submission(
  frame : @core.DrawFrame,
) -> @render.RenderFrameSubmission {
  @render.RenderFrameSubmission::new(
    token=@render.FrameToken::new(surface_generation=1, sequence=1),
    frame~,
  )
}

///|
fn wgpu_test_has_diagnostic(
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
test "native wgpu frame diagnostics report a failed image once" {
  let renderer : WgpuRenderer = { backend: new_test_renderer_handle(), }
  let source = "data:image/png;base64,not-a-valid-image"
  ignore(renderer.backend.image_lifecycle.mark_loading(source))
  assert_true(
    renderer.apply_image_resource_load_completion(
      @render.ImageResourceLoadCompletion::failed(
        source,
        diagnostic="native decode failed",
      ),
    ),
  )
  let session = renderer.to_renderer_session()
  let frame = wgpu_test_frame(source)
  let first = session.render_frame(wgpu_test_submission(frame))
  assert_true(wgpu_test_has_diagnostic(first, "render.image.decode_failed"))
  let second = session.render_frame(wgpu_test_submission(frame))
  assert_false(wgpu_test_has_diagnostic(second, "render.image.decode_failed"))
}

///|
test "native wgpu frame diagnostics distinguish a missing local image" {
  let renderer : WgpuRenderer = { backend: new_test_renderer_handle(), }
  let source = "moui-wgpu-missing-local-image.png"
  @fs.remove_file(source) catch {
    _ => ()
  }
  ignore(renderer.backend.image_lifecycle.mark_loading(source))
  assert_true(
    renderer.apply_image_resource_load_completion(
      @render.ImageResourceLoadCompletion::failed(
        source,
        diagnostic="native image source bytes are unavailable",
      ),
    ),
  )
  let session = renderer.to_renderer_session()
  let result = session.render_frame(
    wgpu_test_submission(wgpu_test_frame(source)),
  )
  assert_true(
    wgpu_test_has_diagnostic(result, "render.image.local_file_missing"),
  )
}

///|
test "native wgpu reports worker fallback and does not repeat it" {
  let renderer : WgpuRenderer = { backend: new_test_renderer_handle(), }
  let session = renderer.to_renderer_session()
  ignore(session.recover("test gpu context loss"))
  let frame = wgpu_test_frame("fallback.png")
  let first = session.render_frame(wgpu_test_submission(frame))
  assert_true(wgpu_test_has_diagnostic(first, "render.gpu.worker_fallback"))
  ignore(session.recover("second context loss"))
  let second = session.render_frame(wgpu_test_submission(frame))
  assert_false(wgpu_test_has_diagnostic(second, "render.gpu.worker_fallback"))
}

///|
fn wgpu_diagnostic_test_decoder() -> @render.RendererImageDecoder {
  @render.RendererImageDecoder::new(decode=(source, _bytes) => {
    @render.ImageResourceLoadCompletion::ready(source, width=1, height=1)
  })
}

///|
fn wgpu_diagnostic_test_completion(
  request : @render.RendererImageLoadRequest,
) -> @render.RendererImageLoadCompletion {
  @render.RendererImageLoadCompletion::new(
    token=request.token(),
    result=@render.ImageResourceLoadCompletion::ready(
      request.source(),
      width=1,
      height=1,
    ),
  )
}

///|
test "native wgpu stale and disposed completions emit no duplicate events" {
  let renderer : WgpuRenderer = { backend: new_test_renderer_handle(), }
  ignore(renderer.backend.image_lifecycle.mark_loading("stale.png"))
  let session = renderer.to_renderer_session(
    image_decoder=Some(wgpu_diagnostic_test_decoder()),
  )
  let events = session.drain_events()
  guard events.length() == 1 else { fail("expected one image load request") }
  guard events[0] is ImageLoadRequested(request) else {
    fail("expected an image load request")
  }
  let completion = wgpu_diagnostic_test_completion(request)
  guard session.apply_image_load_completion(completion) is Applied(_) else {
    fail("expected the first completion to apply")
  }
  guard session.apply_image_load_completion(completion) is Stale else {
    fail("expected the repeated completion to be stale")
  }
  let first = session.render_frame(
    wgpu_test_submission(wgpu_test_frame("stale.png")),
  )
  assert_true(wgpu_test_has_diagnostic(first, "render.image.stale_completion"))
  let second = session.render_frame(
    wgpu_test_submission(wgpu_test_frame("stale.png")),
  )
  assert_false(
    wgpu_test_has_diagnostic(second, "render.image.stale_completion"),
  )

  let disposed_renderer : WgpuRenderer = {
    backend: new_test_renderer_handle(),
  }
  ignore(disposed_renderer.backend.image_lifecycle.mark_loading("disposed.png"))
  let disposed_session = disposed_renderer.to_renderer_session(
    image_decoder=Some(wgpu_diagnostic_test_decoder()),
  )
  let disposed_events = disposed_session.drain_events()
  guard disposed_events.length() == 1 else {
    fail("expected one image load request before disposal")
  }
  guard disposed_events[0] is ImageLoadRequested(disposed_request) else {
    fail("expected an image load request before disposal")
  }
  let disposed_completion = wgpu_diagnostic_test_completion(disposed_request)
  disposed_session.dispose()
  guard disposed_session.apply_image_load_completion(disposed_completion)
    is Disposed else {
    fail("expected a disposed completion")
  }
  let disposed = disposed_session.render_frame(
    wgpu_test_submission(wgpu_test_frame("disposed.png")),
  )
  assert_true(
    wgpu_test_has_diagnostic(disposed, "render.image.disposed_completion"),
  )
  let drained = disposed_session.render_frame(
    wgpu_test_submission(wgpu_test_frame("disposed.png")),
  )
  assert_false(
    wgpu_test_has_diagnostic(drained, "render.image.disposed_completion"),
  )
}
