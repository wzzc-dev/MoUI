///|
test "skia renderer resize updates presented frame metrics" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=3.0, height=2.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  renderer.resize(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=8.0, height=6.0),
      scale_factor=2.0,
    ),
  ) catch {
    err => fail("expected Skia renderer resize: \{err.message()}")
  }
  renderer.render([Clear(@core.Color::white())]) catch {
    err => fail("expected Skia renderer render: \{err.message()}")
  }
  guard renderer.last_frame() is Some(frame) else {
    fail("expected Skia renderer to keep last frame after render")
  }
  inspect(frame.width, content="16")
  inspect(frame.height, content="12")
  inspect(frame.scale_factor, content="2")
  inspect(renderer.present_count(), content="1")
}

///|
test "skia renderer reports presenter failure without counting present" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="failing-presenter", present=_ => {
    false
  })
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=4.0, height=4.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  try renderer.render([Clear(@core.Color::white())]) catch {
    err =>
      match err {
        PresentFailed(description) =>
          inspect(description, content="failing-presenter")
        _ => fail("expected Skia presenter failure")
      }
  } noraise {
    _ => fail("expected Skia presenter failure")
  }
  inspect(renderer.present_count(), content="0")
  guard renderer.last_frame() is Some(frame) else {
    fail("expected failed presentation to keep rendered frame for diagnostics")
  }
  inspect(frame.width, content="4")
  inspect(frame.height, content="4")
}

///|
test "skia unmatched scope pops are ignored and counted" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=8.0, height=8.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  renderer.render([
    Clear(@core.Color::white()),
    PopClip,
    PopRoundedClip,
    PopTransform,
    PopOpacity,
    PopLayer,
    PopFilter,
    FillRect(
      @core.Rect::new(x=0.0, y=0.0, width=4.0, height=4.0),
      @core.Color::black(),
    ),
  ]) catch {
    err =>
      fail("expected Skia renderer to ignore unmatched pops: \{err.message()}")
  }
  inspect(renderer.unsupported_command_count(), content="6")
  let diagnostics = renderer.unsupported_command_diagnostics()
  inspect(diagnostics.length(), content="6")
  inspect(diagnostics[0].command, content="PopClip")
  assert_true(diagnostics[0].reason.contains("no matching push"))
  inspect(diagnostics[5].command, content="PopFilter")
  inspect(renderer.present_count(), content="1")
  guard renderer.last_frame() is Some(frame) else {
    fail("expected rendered frame")
  }
  inspect(frame.width, content="8")
  inspect(frame.height, content="8")
}

///|
test "skia mismatched scope pop preserves the active scope" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=12.0, height=8.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  renderer.render([
    Clear(@core.Color::white()),
    PushClip(@core.Rect::new(x=0.0, y=0.0, width=4.0, height=8.0)),
    PopTransform,
    FillRect(
      @core.Rect::new(x=0.0, y=0.0, width=12.0, height=8.0),
      @core.Color::black(),
    ),
    PopClip,
  ]) catch {
    err =>
      fail("expected Skia renderer to ignore mismatched pop: \{err.message()}")
  }
  inspect(renderer.unsupported_command_count(), content="1")
  let diagnostics = renderer.unsupported_command_diagnostics()
  inspect(diagnostics.length(), content="1")
  inspect(diagnostics[0].command, content="PopTransform")
  assert_true(diagnostics[0].reason.contains("active clip scope"))
  guard renderer.last_frame() is Some(frame) else {
    fail("expected rendered frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      frame,
      @core.Rect::new(x=0.0, y=0.0, width=4.0, height=8.0),
    ),
  )
  assert_false(
    skia_test_region_has_dark_pixel(
      frame,
      @core.Rect::new(x=6.0, y=0.0, width=4.0, height=8.0),
    ),
  )
}

///|
test "skia unclosed scopes are counted and restored at frame boundary" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=12.0, height=8.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  renderer.render([
    Clear(@core.Color::white()),
    PushClip(@core.Rect::new(x=0.0, y=0.0, width=4.0, height=8.0)),
    FillRect(
      @core.Rect::new(x=0.0, y=0.0, width=12.0, height=8.0),
      @core.Color::black(),
    ),
  ]) catch {
    err =>
      fail("expected Skia renderer to restore unclosed clip: \{err.message()}")
  }
  inspect(renderer.unsupported_command_count(), content="1")
  let diagnostics = renderer.unsupported_command_diagnostics()
  inspect(diagnostics.length(), content="1")
  inspect(diagnostics[0].command, content="PushClip")
  assert_true(diagnostics[0].reason.contains("open clip scope"))
  guard renderer.last_frame() is Some(clipped_frame) else {
    fail("expected clipped rendered frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      clipped_frame,
      @core.Rect::new(x=0.0, y=0.0, width=4.0, height=8.0),
    ),
  )
  assert_false(
    skia_test_region_has_dark_pixel(
      clipped_frame,
      @core.Rect::new(x=6.0, y=0.0, width=4.0, height=8.0),
    ),
  )

  renderer.render([
    Clear(@core.Color::white()),
    FillRect(
      @core.Rect::new(x=0.0, y=0.0, width=12.0, height=8.0),
      @core.Color::black(),
    ),
  ]) catch {
    err =>
      fail("expected next Skia frame after unclosed clip: \{err.message()}")
  }
  inspect(renderer.unsupported_command_count(), content="0")
  inspect(renderer.unsupported_command_diagnostics().length(), content="0")
  inspect(renderer.present_count(), content="2")
  guard renderer.last_frame() is Some(restored_frame) else {
    fail("expected restored rendered frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      restored_frame,
      @core.Rect::new(x=6.0, y=0.0, width=4.0, height=8.0),
    ),
  )
}

///|
test "skia unsupported command diagnostics reset per frame" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=8.0, height=8.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  renderer.render([
    DrawShaderEffect(
      @core.ShaderEffectSpec::new(
        name="missing-shader",
        frame=@core.Rect::new(x=0.0, y=0.0, width=8.0, height=8.0),
        fallback=@core.Brush::solid(@core.Color::blue()),
      ),
    ),
  ]) catch {
    err => fail("expected Skia fallback render: \{err.message()}")
  }
  inspect(renderer.unsupported_command_count(), content="1")
  let diagnostics = renderer.unsupported_command_diagnostics()
  inspect(diagnostics.length(), content="1")
  inspect(diagnostics[0].command, content="DrawShaderEffect")
  assert_true(diagnostics[0].reason.contains("missing-shader"))
  assert_true(diagnostics[0].reason.contains("fallback brush"))
  inspect(renderer.present_count(), content="1")
  renderer.render([Clear(@core.Color::white())]) catch {
    err => fail("expected Skia supported render: \{err.message()}")
  }
  inspect(renderer.unsupported_command_count(), content="0")
  inspect(renderer.unsupported_command_diagnostics().length(), content="0")
  inspect(renderer.present_count(), content="2")
}

///|
test "skia color matrix normalizes short and long payloads" {
  let identity = skia_color_filter_matrix_values([])
  inspect(identity.length(), content="20")
  inspect(identity[0], content="1")
  inspect(identity[6], content="1")
  inspect(identity[12], content="1")
  inspect(identity[18], content="1")
  inspect(identity[1], content="0")
  inspect(identity[19], content="0")

  let short = skia_color_filter_matrix_values([0.25, 0.5])
  inspect(short.length(), content="20")
  inspect(short[0], content="0.25")
  inspect(short[1], content="0.5")
  inspect(short[6], content="1")
  inspect(short[12], content="1")
  inspect(short[18], content="1")

  let long = skia_color_filter_matrix_values([
    0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0, 11.0, 12.0, 13.0, 14.0,
    15.0, 16.0, 17.0, 18.0, 19.0, 20.0, 21.0,
  ])
  inspect(long.length(), content="20")
  inspect(long[0], content="0")
  inspect(long[18], content="18")
  inspect(long[19], content="19")
}

///|
test "skia renderer composites masked opacity layer pixels" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=24.0, height=24.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  renderer.render([
    Clear(@core.Color::white()),
    PushLayer(
      @core.LayerSpec::new(
        opacity=0.5,
        mask=RectMask(@core.Rect::new(x=4.0, y=4.0, width=12.0, height=12.0)),
      ),
    ),
    FillRect(
      @core.Rect::new(x=0.0, y=0.0, width=24.0, height=24.0),
      @core.Color::black(),
    ),
    PopLayer,
  ]) catch {
    err => fail("expected Skia masked layer render: \{err.message()}")
  }
  inspect(renderer.unsupported_command_count(), content="0")
  inspect(renderer.present_count(), content="1")
  guard renderer.last_frame() is Some(frame) else {
    fail("expected rendered frame")
  }
  assert_true(
    skia_test_region_has_matching_pixel(
      frame,
      @core.Rect::new(x=8.0, y=8.0, width=4.0, height=4.0),
      (r, g, b, a) => {
        a > 0 && r > 80 && r < 220 && g > 80 && g < 220 && b > 80 && b < 220
      },
    ),
  )
  assert_false(
    skia_test_region_has_dark_pixel(
      frame,
      @core.Rect::new(x=0.0, y=0.0, width=3.0, height=3.0),
    ),
  )
}

///|
test "skia render_frame updates and reuses renderer-local cached layers" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let spec = @core.RetainedLayerSpec::new(
    key="skia-layer-a",
    frame=@core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
    content_revision=1,
  )
  let first = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(spec),
      FillRect(
        @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(spec.key),
    ]),
  )
  inspect(first.presented, content="true")
  inspect(first.cache_update_count, content="1")
  inspect(first.cache_hit_count, content="0")
  inspect(first.cache_miss_count, content="1")
  inspect(renderer.unsupported_command_count(), content="0")
  guard renderer.last_frame() is Some(first_frame) else {
    fail("expected first cached-layer frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      first_frame,
      @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
    ),
  )
  let second = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(spec),
      FillRect(
        @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(spec.key),
    ]),
  )
  inspect(second.presented, content="true")
  inspect(second.cache_hit_count, content="1")
  inspect(second.cache_update_count, content="0")
  inspect(second.cache_miss_count, content="0")
  inspect(renderer.present_count(), content="2")
  guard renderer.last_frame() is Some(second_frame) else {
    fail("expected second cached-layer frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      second_frame,
      @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
    ),
  )
}

///|
test "skia render_frame reuses cached layer when only origin changes" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let initial = @core.RetainedLayerSpec::new(
    key="moving-layer",
    frame=@core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
    content_revision=1,
  )
  let moved = @core.RetainedLayerSpec::new(
    key="moving-layer",
    frame=@core.Rect::new(x=2.0, y=6.0, width=8.0, height=8.0),
    content_revision=1,
  )
  let first = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(initial),
      FillRect(
        @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(initial.key),
    ]),
  )
  inspect(first.presented, content="true")
  inspect(first.cache_update_count, content="1")
  let second = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(moved),
      FillRect(
        @core.Rect::new(x=4.0, y=8.0, width=4.0, height=4.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(moved.key),
    ]),
  )
  inspect(second.presented, content="true")
  inspect(second.cache_hit_count, content="1")
  inspect(second.cache_miss_count, content="0")
  inspect(second.cache_update_count, content="0")
  guard renderer.last_frame() is Some(second_frame) else {
    fail("expected moved cached-layer frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      second_frame,
      @core.Rect::new(x=4.0, y=8.0, width=4.0, height=4.0),
    ),
  )
  assert_false(
    skia_test_region_has_dark_pixel(
      second_frame,
      @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
    ),
  )
}

///|
test "skia render_frame snapshots nested cached layers into parent cache" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=20.0, height=20.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let outer = @core.RetainedLayerSpec::new(
    key="outer-layer",
    frame=@core.Rect::new(x=2.0, y=2.0, width=14.0, height=14.0),
    content_revision=1,
  )
  let inner = @core.RetainedLayerSpec::new(
    key="inner-layer",
    frame=@core.Rect::new(x=6.0, y=6.0, width=6.0, height=6.0),
    content_revision=1,
  )
  let first = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(outer),
      FillRect(
        @core.Rect::new(x=2.0, y=2.0, width=14.0, height=14.0),
        @core.Color::gray(),
      ),
      BeginRetainedLayer(inner),
      FillRect(
        @core.Rect::new(x=6.0, y=6.0, width=6.0, height=6.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(inner.key),
      EndRetainedLayer(outer.key),
    ]),
  )
  inspect(first.presented, content="true")
  inspect(first.cache_update_count, content="2")
  guard renderer.last_frame() is Some(first_frame) else {
    fail("expected nested cached-layer frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      first_frame,
      @core.Rect::new(x=7.0, y=7.0, width=4.0, height=4.0),
    ),
  )
  let second = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(outer),
      FillRect(outer.frame, @core.Color::gray()),
      BeginRetainedLayer(inner),
      FillRect(inner.frame, @core.Color::black()),
      EndRetainedLayer(inner.key),
      EndRetainedLayer(outer.key),
    ]),
  )
  inspect(second.presented, content="true")
  inspect(second.cache_hit_count, content="1")
  inspect(second.cache_miss_count, content="0")
  guard renderer.last_frame() is Some(second_frame) else {
    fail("expected nested cached-layer hit frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      second_frame,
      @core.Rect::new(x=7.0, y=7.0, width=4.0, height=4.0),
    ),
  )
}

///|
test "skia picture producer caches nested layers as pictures without surfaces" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=20.0, height=20.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let outer = @core.RetainedLayerSpec::new(
    key="picture-outer",
    frame=@core.Rect::new(x=2.0, y=2.0, width=14.0, height=14.0),
    content_revision=1,
  )
  let inner = @core.RetainedLayerSpec::new(
    key="picture-inner",
    frame=@core.Rect::new(x=6.0, y=6.0, width=6.0, height=6.0),
    content_revision=1,
  )
  let first = renderer.record_frame_picture(
    skia_test_draw_frame([
      BeginRetainedLayer(outer),
      FillRect(outer.frame, @core.Color::gray()),
      BeginRetainedLayer(inner),
      FillRect(inner.frame, @core.Color::black()),
      EndRetainedLayer(inner.key),
      EndRetainedLayer(outer.key),
    ]),
  )
  assert_true(first is Some(_))
  inspect(renderer.picture_layer_cache.length(), content="2")
  inspect(renderer.layer_cache.length(), content="0")
  let second = renderer.record_frame_picture(
    skia_test_draw_frame([
      BeginRetainedLayer(outer),
      FillRect(outer.frame, @core.Color::gray()),
      BeginRetainedLayer(inner),
      FillRect(inner.frame, @core.Color::black()),
      EndRetainedLayer(inner.key),
      EndRetainedLayer(outer.key),
    ]),
  )
  assert_true(second is Some(_))
  inspect(renderer.picture_layer_cache.length(), content="2")
  inspect(renderer.layer_cache.length(), content="0")
  guard renderer.picture_layer_cache.get(
      renderer.skia_layer_cache_key(
        outer,
        skia_cached_layer_physical_size(
          outer.frame,
          renderer.metrics.scale_factor,
        ),
      ),
    )
    is Some(entry) else {
    fail("expected outer picture cache entry")
  }
  assert_true(entry.hit_count >= 1)
  renderer.dispose()
}

///|
test "skia raster fallback replays cached layers recorded by GPU producer" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let spec = @core.RetainedLayerSpec::new(
    key="gpu-picture-to-raster",
    frame=@core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
    content_revision=1,
  )
  let recorded = renderer.record_frame_picture(
    skia_test_draw_frame([
      BeginRetainedLayer(spec),
      FillRect(
        @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(spec.key),
    ]),
  )
  assert_true(recorded is Some(_))
  inspect(renderer.picture_layer_cache.length(), content="1")
  inspect(renderer.layer_cache.length(), content="0")
  let fallback = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(spec),
      FillRect(
        @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(spec.key),
    ]),
  )
  inspect(fallback.presented, content="true")
  inspect(fallback.cache_hit_count, content="1")
  inspect(fallback.cache_miss_count, content="0")
  guard renderer.last_frame() is Some(frame) else {
    fail("expected raster fallback frame")
  }
  assert_true(
    skia_test_region_has_dark_pixel(
      frame,
      @core.Rect::new(x=4.0, y=4.0, width=4.0, height=4.0),
    ),
  )
  renderer.dispose()
}

///|
test "skia render_frame cache miss rebuilds from the current frame" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=8.0, height=8.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let baseline = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      FillRect(
        @core.Rect::new(x=1.0, y=1.0, width=2.0, height=2.0),
        @core.Color::black(),
      ),
    ]),
  )
  inspect(baseline.presented, content="true")
  guard renderer.last_frame() is Some(before_miss) else {
    fail("expected baseline frame")
  }
  let missing = @core.RetainedLayerSpec::new(
    key="missing-layer",
    frame=@core.Rect::new(x=0.0, y=0.0, width=4.0, height=4.0),
    content_revision=1,
  )
  let miss = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(missing),
      FillRect(missing.frame, @core.Color::blue()),
      EndRetainedLayer(missing.key),
    ]),
  )
  inspect(miss.presented, content="true")
  inspect(miss.cache_miss_count, content="1")
  inspect(miss.cache_update_count, content="1")
  inspect(renderer.present_count(), content="2")
  assert_true(renderer.last_frame() != Some(before_miss))
}

///|
test "skia render_frame resize clears renderer-local cached layers" {
  guard skia_available() else { return () }
  let metrics = @core.SurfaceMetrics::from_logical(
    size=@core.Size::new(width=12.0, height=12.0),
  )
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(metrics, target) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let spec = @core.RetainedLayerSpec::new(
    key="resize-layer",
    frame=@core.Rect::new(x=2.0, y=2.0, width=6.0, height=6.0),
    content_revision=1,
  )
  let update = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(spec),
      FillRect(
        @core.Rect::new(x=2.0, y=2.0, width=6.0, height=6.0),
        @core.Color::black(),
      ),
      EndRetainedLayer(spec.key),
    ]),
  )
  inspect(update.cache_update_count, content="1")
  // Resize to a substantially larger surface to verify cache invalidation.
  // Small incremental resizes during live drag preserve the cache for
  // performance, so use a large delta that exceeds the live-resize threshold.
  let large = @core.SurfaceMetrics::from_logical(
    size=@core.Size::new(width=100.0, height=100.0),
  )
  renderer.resize(large) catch {
    err => fail("expected Skia renderer resize: \{err.message()}")
  }
  let miss = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(spec),
      FillRect(spec.frame, @core.Color::black()),
      EndRetainedLayer(spec.key),
    ]),
  )
  inspect(miss.presented, content="true")
  inspect(miss.cache_miss_count, content="1")
  inspect(miss.cache_update_count, content="1")
}

///|
test "skia render_frame treats empty cached layer draws as no-op" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=8.0, height=8.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let spec = @core.RetainedLayerSpec::new(
    key="empty-layer",
    frame=@core.Rect::new(x=2.0, y=2.0, width=0.0, height=4.0),
    content_revision=1,
  )
  let result = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(spec),
      EndRetainedLayer(spec.key),
    ]),
  )
  inspect(result.presented, content="true")
  inspect(result.cache_miss_count, content="0")
  inspect(result.cache_hit_count, content="0")
}

///|
test "skia render_frame evicts cached layers by surface budget" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=4.0, height=4.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let commands : Array[@core.DrawCommand] = [Clear(@core.Color::white())]
  for index in 0..<4 {
    let spec = @core.RetainedLayerSpec::new(
      key="evict-layer-\{index}",
      frame=@core.Rect::new(x=0.0, y=0.0, width=4.0, height=4.0),
      content_revision=1,
    )
    commands.push(BeginRetainedLayer(spec))
    commands.push(
      FillRect(
        @core.Rect::new(x=0.0, y=0.0, width=4.0, height=4.0),
        @core.Color::black(),
      ),
    )
    commands.push(EndRetainedLayer(spec.key))
  }
  let result = renderer.render_frame(skia_test_draw_frame(commands))
  inspect(result.presented, content="true")
  inspect(result.cache_update_count, content="4")
  inspect(result.cache_evict_count, content="1")
}

///|
test "skia cached layer admission records stay bounded" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  for index in 0..<(skia_layer_cache_admission_limit() + 48) {
    let record = renderer.layer_cache_admission_record(
      skia_test_layer_identity("admission-layer-\{index}"),
    )
    record.last_admitted_frame = index + 1
  }
  inspect(
    renderer.layer_cache_admissions.length(),
    content=skia_layer_cache_admission_limit().to_string(),
  )
}

///|
test "skia render_frame skips churny cached layer admission" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  for revision in 1..<=3 {
    let spec = @core.RetainedLayerSpec::new(
      key="churn-layer",
      frame=@core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
      content_revision=revision,
    )
    let result = renderer.render_frame(
      skia_test_draw_frame([
        Clear(@core.Color::white()),
        BeginRetainedLayer(spec),
        FillRect(
          @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
          @core.Color::black(),
        ),
        EndRetainedLayer(spec.key),
      ]),
    )
    inspect(result.presented, content="true")
    if revision < 3 {
      inspect(result.cache_update_count, content="1")
      inspect(renderer.layer_cache.length(), content="1")
    } else {
      inspect(result.cache_update_count, content="0")
      inspect(renderer.layer_cache.length(), content="0")
      let mut churn_skip_reason = ""
      for _, record in renderer.layer_cache_admissions {
        churn_skip_reason = record.skip_reason
      }
      inspect(churn_skip_reason, content="churn-without-hit")
    }
  }
  inspect(renderer.unsupported_command_count(), content="0")
}

///|
test "skia empty layer cache has no eviction candidate" {
  guard skia_available() else { return }
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    SkiaPresentTarget::new(description="test", present=_ => true),
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  assert_true(renderer.cached_layer_eviction_entry(1L) is None)
  assert_true(renderer.oldest_cached_layer_entry() is None)
  inspect(renderer.evict_cached_layers_if_needed(), content="0")
}

///|
test "skia render_frame keeps hot cached layer admitted across revisions" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let first_spec = @core.RetainedLayerSpec::new(
    key="hot-layer",
    frame=@core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
    content_revision=1,
  )
  ignore(
    renderer.render_frame(
      skia_test_draw_frame([
        Clear(@core.Color::white()),
        BeginRetainedLayer(first_spec),
        FillRect(
          @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
          @core.Color::black(),
        ),
        EndRetainedLayer(first_spec.key),
      ]),
    ),
  )
  let hit = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(first_spec),
      FillRect(first_spec.frame, @core.Color::black()),
      EndRetainedLayer(first_spec.key),
    ]),
  )
  inspect(hit.cache_hit_count, content="1")
  for revision in 2..<=4 {
    let spec = @core.RetainedLayerSpec::new(
      key="hot-layer",
      frame=@core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
      content_revision=revision,
    )
    let update = renderer.render_frame(
      skia_test_draw_frame([
        Clear(@core.Color::white()),
        BeginRetainedLayer(spec),
        FillRect(
          @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0),
          @core.Color::black(),
        ),
        EndRetainedLayer(spec.key),
      ]),
    )
    inspect(update.cache_update_count, content="1")
  }
  inspect(renderer.layer_cache.length(), content="1")
  let mut hot_hit_count = 0
  for _, record in renderer.layer_cache_admissions {
    hot_hit_count = record.hit_count
  }
  inspect(hot_hit_count, content="1")
}

///|
test "skia render_frame reuses cached raster across sample opacity changes" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  // Same structural revision, different per-frame sample opacity: the raster
  // must be reused (hit, no update) and the sample applied at draw time.
  let frame = @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0)
  let full_spec = @core.RetainedLayerSpec::new(
    key="sample-opacity-layer",
    frame~,
    content_revision=1,
  )
  let first = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(full_spec),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(full_spec.key),
    ]),
  )
  inspect(first.cache_update_count, content="1")
  inspect(first.cache_hit_count, content="0")
  guard renderer.last_frame() is Some(first_frame) else {
    fail("expected first sample-opacity frame")
  }
  assert_true(skia_test_region_has_dark_pixel(first_frame, frame))
  let faded = @core.RetainedLayerSpec::new(
    key="sample-opacity-layer",
    frame~,
    content_revision=1,
    sample_opacity=0.25,
  )
  let second = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(faded),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(faded.key),
    ]),
  )
  inspect(second.cache_hit_count, content="1")
  inspect(second.cache_update_count, content="0")
  inspect(second.cache_miss_count, content="0")
  guard renderer.last_frame() is Some(second_frame) else {
    fail("expected second sample-opacity frame")
  }
  // The same cached raster at 0.25 opacity over white reads as light gray
  // (~191), not black: the sample was applied at draw time, not baked in.
  // `skia_test_region_has_dark_pixel` uses a <210 threshold, so it would
  // still match 191 gray; pin the explicit light-gray range instead.
  assert_true(
    skia_test_region_has_matching_pixel(second_frame, frame, (r, _g, _b, a) => {
      a > 0 && r > 150 && r < 240
    }),
  )
  renderer.dispose()
}

///|
test "skia picture producer reuses cached picture across sample opacity" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let frame = @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0)
  let full_spec = @core.RetainedLayerSpec::new(
    key="sample-opacity-picture",
    frame~,
    content_revision=1,
  )
  let first = renderer.record_frame_picture(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(full_spec),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(full_spec.key),
    ]),
  )
  assert_true(first is Some(_))
  inspect(renderer.picture_layer_cache.length(), content="1")
  guard renderer.picture_layer_cache.get(
      renderer.skia_layer_cache_key(
        full_spec,
        skia_cached_layer_physical_size(frame, renderer.metrics.scale_factor),
      ),
    )
    is Some(first_entry) else {
    fail("expected first picture cache entry")
  }
  assert_eq(first_entry.hit_count, 0)
  let faded = @core.RetainedLayerSpec::new(
    key="sample-opacity-picture",
    frame~,
    content_revision=1,
    sample_opacity=0.25,
  )
  let second = renderer.record_frame_picture(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(faded),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(faded.key),
    ]),
  )
  assert_true(second is Some(_))
  inspect(renderer.picture_layer_cache.length(), content="1")
  guard renderer.picture_layer_cache.get(
      renderer.skia_layer_cache_key(
        faded,
        skia_cached_layer_physical_size(frame, renderer.metrics.scale_factor),
      ),
    )
    is Some(second_entry) else {
    fail("expected picture cache entry after sample change")
  }
  assert_true(second_entry.hit_count >= 1)
  renderer.dispose()
}

///|
test "skia render_frame reuses cached raster across sample transform changes" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  // Layer at (2,2) 8x8; the sample transform moves the cached raster by
  // (+4, +2) at draw time without re-rasterizing it.
  let frame = @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0)
  let full_spec = @core.RetainedLayerSpec::new(
    key="sample-transform-layer",
    frame~,
    content_revision=1,
  )
  let first = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(full_spec),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(full_spec.key),
    ]),
  )
  inspect(first.cache_update_count, content="1")
  inspect(first.cache_hit_count, content="0")
  guard renderer.last_frame() is Some(first_frame) else {
    fail("expected first sample-transform frame")
  }
  assert_true(skia_test_region_has_dark_pixel(first_frame, frame))
  let moved = @core.RetainedLayerSpec::new(
    key="sample-transform-layer",
    frame~,
    content_revision=1,
    sample_transform=@core.Transform2D::translation(dx=4.0, dy=2.0),
  )
  let second = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(moved),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(moved.key),
    ]),
  )
  inspect(second.cache_hit_count, content="1")
  inspect(second.cache_update_count, content="0")
  inspect(second.cache_miss_count, content="0")
  guard renderer.last_frame() is Some(second_frame) else {
    fail("expected second sample-transform frame")
  }
  let moved_frame = @core.Rect::new(x=6.0, y=4.0, width=8.0, height=8.0)
  assert_true(skia_test_region_has_dark_pixel(second_frame, moved_frame))
  // The moved placement starts at (6, 4), so only the top-left corner of
  // the old frame is free of the moved layer; scan just that subrect.
  let old_only = @core.Rect::new(x=2.0, y=2.0, width=2.0, height=2.0)
  assert_false(skia_test_region_has_dark_pixel(second_frame, old_only))
  renderer.dispose()
}

///|
test "skia render_frame applies sample opacity and transform together on a hit" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let frame = @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0)
  let full_spec = @core.RetainedLayerSpec::new(
    key="sample-both-layer",
    frame~,
    content_revision=1,
  )
  let first = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(full_spec),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(full_spec.key),
    ]),
  )
  inspect(first.cache_update_count, content="1")
  let sampled = @core.RetainedLayerSpec::new(
    key="sample-both-layer",
    frame~,
    content_revision=1,
    sample_opacity=0.25,
    sample_transform=@core.Transform2D::translation(dx=4.0, dy=2.0),
  )
  let second = renderer.render_frame(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(sampled),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(sampled.key),
    ]),
  )
  inspect(second.cache_hit_count, content="1")
  inspect(second.cache_update_count, content="0")
  guard renderer.last_frame() is Some(second_frame) else {
    fail("expected sampled frame")
  }
  let moved_frame = @core.Rect::new(x=6.0, y=4.0, width=8.0, height=8.0)
  // Moved AND faded: light gray at the new position, nothing at the old.
  // The dark-pixel helper's <210 threshold counts the ~191 gray as dark,
  // so pin the explicit light-gray range on the moved placement instead.
  assert_true(
    skia_test_region_has_matching_pixel(second_frame, moved_frame, (
      r,
      _g,
      _b,
      a,
    ) => a > 0 && r > 150 && r < 240),
  )
  // The moved placement starts at (6, 4); only the top-left corner of
  // the old frame is free of it, and that corner stays white.
  let old_only = @core.Rect::new(x=2.0, y=2.0, width=2.0, height=2.0)
  assert_false(skia_test_region_has_dark_pixel(second_frame, old_only))
  renderer.dispose()
}

///|
test "skia picture producer reuses cached picture across sample transform" {
  guard skia_available() else { return () }
  let target = SkiaPresentTarget::new(description="test", present=_ => true)
  let renderer = create_with_present_target(
    @core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=16.0, height=16.0),
    ),
    target,
  ) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let frame = @core.Rect::new(x=2.0, y=2.0, width=8.0, height=8.0)
  let full_spec = @core.RetainedLayerSpec::new(
    key="sample-transform-picture",
    frame~,
    content_revision=1,
  )
  let first = renderer.record_frame_picture(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(full_spec),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(full_spec.key),
    ]),
  )
  assert_true(first is Some(_))
  inspect(renderer.picture_layer_cache.length(), content="1")
  guard renderer.picture_layer_cache.get(
      renderer.skia_layer_cache_key(
        full_spec,
        skia_cached_layer_physical_size(frame, renderer.metrics.scale_factor),
      ),
    )
    is Some(first_entry) else {
    fail("expected first picture cache entry")
  }
  assert_eq(first_entry.hit_count, 0)
  let moved = @core.RetainedLayerSpec::new(
    key="sample-transform-picture",
    frame~,
    content_revision=1,
    sample_transform=@core.Transform2D::translation(dx=4.0, dy=2.0),
  )
  let second = renderer.record_frame_picture(
    skia_test_draw_frame([
      Clear(@core.Color::white()),
      BeginRetainedLayer(moved),
      FillRect(frame, @core.Color::black()),
      EndRetainedLayer(moved.key),
    ]),
  )
  assert_true(second is Some(_))
  inspect(renderer.picture_layer_cache.length(), content="1")
  guard renderer.picture_layer_cache.get(
      renderer.skia_layer_cache_key(
        moved,
        skia_cached_layer_physical_size(frame, renderer.metrics.scale_factor),
      ),
    )
    is Some(second_entry) else {
    fail("expected picture cache entry after transform sample change")
  }
  assert_true(second_entry.hit_count >= 1)
  renderer.dispose()
}
