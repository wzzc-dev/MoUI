///|
fn skia_test_diagnostic_count(
  result : @render.RenderFrameResult,
  code : String,
) -> Int32 {
  let mut count = 0
  for diagnostic in result.diagnostics {
    if diagnostic.code == code {
      count = count + 1
    }
  }
  count
}

///|
fn skia_test_diagnostic(
  result : @render.RenderFrameResult,
  code : String,
) -> @diagnostics.DiagnosticEvent? {
  for diagnostic in result.diagnostics {
    if diagnostic.code == code {
      return Some(diagnostic)
    }
  }
  None
}

///|
test "skia frame diagnostics report decode failure once and do not duplicate" {
  guard skia_available() else { return }
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=4.0, height=4.0),
    ),
    SkiaPresentTarget::new(description="diagnostic-test", present=_ => true),
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let source = "data:image/png;base64,bm90LWFuLWltYWdl"
  let frame = skia_test_draw_frame([
    DrawImage({
      source,
      frame: @core.Rect::new(x=0.0, y=0.0, width=4.0, height=4.0),
      opacity: 1.0,
      fit: Contain,
      src_rect: None,
    }),
  ])
  let first = renderer.render_frame(frame)
  guard skia_test_diagnostic(first, "render.image.decode_failed")
    is Some(diagnostic) else {
    fail("expected render.image.decode_failed")
  }
  assert_true(diagnostic.severity == @diagnostics.DiagnosticSeverity::Warning)
  assert_true(diagnostic.source == "skia-raster")
  assert_true(diagnostic.message.contains("not-an-image") == false)
  assert_true(diagnostic.detail is Some(_))
  inspect(
    skia_test_diagnostic_count(first, "render.image.decode_failed"),
    content="1",
  )
  let second = renderer.render_frame(frame)
  inspect(
    skia_test_diagnostic_count(second, "render.image.decode_failed"),
    content="0",
  )
}

///|
test "skia frame diagnostics distinguish missing local sources and clear after retry" {
  guard skia_available() else { return }
  let source = skia_test_temp_path("moui-skia-frame-missing-image.png")
  @fs.remove_file(source) catch {
    _ => ()
  }
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=4.0, height=4.0),
    ),
    SkiaPresentTarget::new(description="diagnostic-test", present=_ => true),
    async_image_loading=true,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let frame = skia_test_draw_frame([
    DrawImage({
      source,
      frame: @core.Rect::new(x=0.0, y=0.0, width=4.0, height=4.0),
      opacity: 1.0,
      fit: Contain,
      src_rect: None,
    }),
  ])
  let first = renderer.render_frame(frame)
  inspect(
    skia_test_diagnostic_count(first, "render.image.local_file_missing"),
    content="0",
  )
  ignore(
    renderer.apply_image_resource_load_completion(
      skia_image_load_completion(source),
    ),
  )
  let second = renderer.render_frame(frame)
  guard skia_test_diagnostic(second, "render.image.local_file_missing")
    is Some(failure) else {
    fail("expected render.image.local_file_missing")
  }
  assert_true(failure.severity == @diagnostics.DiagnosticSeverity::Info)
  assert_true(failure.source == "skia-raster")
  let third = renderer.render_frame(frame)
  inspect(
    skia_test_diagnostic_count(third, "render.image.local_file_missing"),
    content="0",
  )
  match skia_image_data_uri_bytes(skia_test_png_data_uri()) {
    Some(bytes) =>
      @fs.write_bytes_to_file(source, bytes) catch {
        _ => fail("expected retry fixture write")
      }
    None => fail("expected embedded test PNG bytes")
  }
  renderer.mark_image_loading(source)
  ignore(
    renderer.apply_image_resource_load_completion(
      skia_image_load_completion_from_bytes(
        source,
        @fs.read_file_to_bytes(source) catch {
          _ => fail("expected retry fixture read")
        },
        background_io=true,
      ),
    ),
  )
  ignore(renderer.skia_image_for_source(source))
  let after_retry = renderer.render_frame(frame)
  inspect(
    skia_test_diagnostic_count(after_retry, "render.image.local_file_missing"),
    content="0",
  )
  @fs.remove_file(source) catch {
    _ => ()
  }
}
