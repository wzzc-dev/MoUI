///|
fn shadow_probe_luma(frame : SkiaPixelFrame, x : Int32, y : Int32) -> Int32 {
  let offset = y * frame.row_bytes + x * 4
  frame.pixels[offset].to_int()
}

///|
test "skia renderer draws a soft shadow falloff outside the source rect" {
  guard skia_available() else { return () }
  let captured : Ref[SkiaPixelFrame?] = Ref(None)
  let target = SkiaPresentTarget::new(description="shadow-falloff", present=frame => {
    captured.val = Some(frame)
    true
  })
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=64.0, height=64.0),
      scale_factor=1.0,
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  renderer.render([
    Clear(@core.Color::white()),
    DrawShadow(
      @core.ShadowSpec::new(
        rect=@core.RoundedRect::new(
          rect=@core.Rect::new(x=16.0, y=16.0, width=32.0, height=16.0),
          radius=4.0,
        ),
        color=@core.Color::rgba(r=0.0, g=0.0, b=0.0, a=0.35),
        offset=@core.Point::new(x=0.0, y=0.0),
        blur_radius=8.0,
        spread=0.0,
      ),
    ),
  ]) catch {
    err => fail("expected Skia shadow render: \{err.message()}")
  }
  guard captured.val is Some(frame) else {
    fail("expected rendered frame")
  }
  let far = shadow_probe_luma(frame, 32, 1)
  let near = shadow_probe_luma(frame, 32, 12)
  let edge = shadow_probe_luma(frame, 32, 16)
  let center = shadow_probe_luma(frame, 32, 24)
  assert_true(far > near)
  assert_true(near > edge)
  assert_true(edge > center)
  assert_true(near < 250)
  assert_true(far > 250)
}
