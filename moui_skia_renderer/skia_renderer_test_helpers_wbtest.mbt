///|
fn skia_test_temp_env(name : String) -> String? {
  match @env.get_env_var(name) {
    Some(value) => {
      let clean = value.trim().to_owned()
      if clean == "" {
        None
      } else {
        Some(clean)
      }
    }
    None => None
  }
}

///|
fn skia_test_temp_dir() -> String {
  let names = ["MOUI_TEST_TMPDIR", "TMPDIR", "TEMP", "TMP"]
  for name in names {
    match skia_test_temp_env(name) {
      Some(value) => return value
      None => ()
    }
  }
  "/tmp"
}

///|
fn skia_test_temp_path(filename : String) -> String {
  let dir = skia_test_temp_dir()
  let chars = dir.to_array()
  if chars.length() == 0 {
    filename
  } else if chars[chars.length() - 1] == '/' ||
    chars[chars.length() - 1] == '\\' {
    dir + filename
  } else {
    dir + "/" + filename
  }
}

///|
fn skia_test_native_text_available() -> Bool {
  match skia_test_font(@core.FontSpec::new(size=18.0, weight=400)) {
    Some(font) => skia_test_font_has_visible_text(font, "Slim")
    None => false
  }
}

///|
/// Fail closed when the real Skia provider is not linked.
///
/// The stub build used by the generic check profiles
/// (`MOUI_SKIA_DISABLE_PREBUILD_SKIA=1`) reports `skia_available() == false`
/// and every render assertion behind the old `guard ... else { return }`
/// pattern passed without asserting anything. Tests that need a real Skia
/// raster/GPU provider must call this instead of returning early, so a stub
/// run fails loudly and the assertions only count when a real-Skia job
/// (test matrix, `scripts/run-real-skia-tests.mjs`) actually executes them.
fn require_skia_available() -> Unit raise {
  if !skia_available() {
    fail(
      "Skia provider is unavailable: this test requires the real Skia build, not the MOUI_SKIA_DISABLE_PREBUILD_SKIA stub. Run it through scripts/run-real-skia-tests.mjs or the Skia test matrix.",
    )
  }
}

///|
/// Fail closed when native text shaping is unavailable. Same contract as
/// `require_skia_available`, for tests whose prerequisite is a font with
/// visible glyphs rather than the provider link alone.
fn require_skia_native_text_available() -> Unit raise {
  if !skia_test_native_text_available() {
    fail(
      "native text shaping is unavailable: this test requires a real Skia build with a usable system font. Run it through scripts/run-real-skia-tests.mjs or the Skia test matrix.",
    )
  }
}

///|
fn skia_test_font_has_visible_text(
  font : @skia_native.Font,
  text : String,
) -> Bool {
  skia_measure_text_width(font, text) > 0.0 &&
  skia_glyph_run_has_visible_glyphs(
    skia_glyph_run_with_shaper(font, text, use_shaper=true),
  )
}

///|
fn skia_test_region_has_dark_pixel(
  frame : SkiaPixelFrame,
  rect : @core.Rect,
) -> Bool {
  skia_test_region_has_matching_pixel(frame, rect, (r, g, b, a) => {
    a > 0 && r < 210 && g < 210 && b < 210
  })
}

///|
fn skia_test_region_has_matching_pixel(
  frame : SkiaPixelFrame,
  rect : @core.Rect,
  matches : (Int32, Int32, Int32, Int32) -> Bool,
) -> Bool {
  let min_x = rect.origin.x.floor().to_int().max(0)
  let min_y = rect.origin.y.floor().to_int().max(0)
  let max_x = (rect.origin.x + rect.size.width).ceil().to_int().min(frame.width)
  let max_y = (rect.origin.y + rect.size.height)
    .ceil()
    .to_int()
    .min(frame.height)
  for y in min_y..<max_y {
    for x in min_x..<max_x {
      let offset = y * frame.row_bytes + x * 4
      if offset + 3 < frame.pixels.length() {
        let actual_r = frame.pixels[offset].to_int()
        let actual_g = frame.pixels[offset + 1].to_int()
        let actual_b = frame.pixels[offset + 2].to_int()
        let actual_a = frame.pixels[offset + 3].to_int()
        if matches(actual_r, actual_g, actual_b, actual_a) {
          return true
        }
      }
    }
  }
  false
}

///|
fn skia_test_draw_frame(commands : Array[@core.DrawCommand]) -> @core.DrawFrame {
  @core.DrawFrame::new(
    commands~,
    damage=@core.DamageRegion::full("skia renderer test"),
  )
}

///|
/// Raster-route layer identity for cache tests that address admission
/// records or cache keys directly.
fn skia_test_layer_identity(runtime_key : String) -> SkiaLayerIdentity {
  {
    runtime_key,
    route: RasterSurfaceRoute,
    scale_factor: 1.0,
    physical_width: 16,
    physical_height: 16,
  }
}

///|
fn skia_test_draw_frame_with_damage(
  commands : Array[@core.DrawCommand],
  damage : @core.DamageRegion,
) -> @core.DrawFrame {
  @core.DrawFrame::new(commands~, damage~)
}

///|
fn skia_test_font(font : @core.FontSpec) -> @skia_native.Font? {
  skia_font_with_resolution_for_text(font, "", SystemFontMgr)
}

///|
/// The darkest channel value found in `rect`, or `255` when the region holds
/// no pixel. Lets a test ask "is there ink here?" without pinning an exact
/// anti-aliased shade, which varies with the Skia build.
fn skia_test_region_darkest_channel(
  frame : SkiaPixelFrame,
  rect : @core.Rect,
) -> Int32 {
  let min_x = rect.origin.x.floor().to_int().max(0)
  let min_y = rect.origin.y.floor().to_int().max(0)
  let max_x = (rect.origin.x + rect.size.width).ceil().to_int().min(frame.width)
  let max_y = (rect.origin.y + rect.size.height)
    .ceil()
    .to_int()
    .min(frame.height)
  let mut darkest = 255
  for y in min_y..<max_y {
    for x in min_x..<max_x {
      let offset = y * frame.row_bytes + x * 4
      if offset + 3 < frame.pixels.length() {
        for channel in 0..<3 {
          let value = frame.pixels[offset + channel].to_int()
          if value < darkest {
            darkest = value
          }
        }
      }
    }
  }
  darkest
}

///|
/// True when every pixel in `rect` is fully opaque and its channel spread is
/// within `tolerance` — the test-side definition of "a neutral surface of this
/// lightness". A full-frame gradient scores far outside both bounds, which is
/// exactly the regression the placeholder redesign has to keep out.
fn skia_test_region_is_flat_neutral(
  frame : SkiaPixelFrame,
  rect : @core.Rect,
  min_channel~ : Int32,
  tolerance~ : Int32,
) -> Bool {
  let min_x = rect.origin.x.floor().to_int().max(0)
  let min_y = rect.origin.y.floor().to_int().max(0)
  let max_x = (rect.origin.x + rect.size.width).ceil().to_int().min(frame.width)
  let max_y = (rect.origin.y + rect.size.height)
    .ceil()
    .to_int()
    .min(frame.height)
  for y in min_y..<max_y {
    for x in min_x..<max_x {
      let offset = y * frame.row_bytes + x * 4
      if offset + 3 >= frame.pixels.length() {
        return false
      }
      let r = frame.pixels[offset].to_int()
      let g = frame.pixels[offset + 1].to_int()
      let b = frame.pixels[offset + 2].to_int()
      let a = frame.pixels[offset + 3].to_int()
      let high = r.max(g).max(b)
      let low = r.min(g).min(b)
      if a < 250 || low < min_channel || high - low > tolerance {
        return false
      }
    }
  }
  true
}
