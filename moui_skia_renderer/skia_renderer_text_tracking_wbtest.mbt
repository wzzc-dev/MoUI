///|
test "skia letter spacing widens a glyph run between glyphs" {
  let run = SkiaGlyphRun::{
    glyphs: [
      @skia_native.GlyphId::new(1),
      @skia_native.GlyphId::new(2),
      @skia_native.GlyphId::new(3),
    ],
    positions: [
      @moui_skia.Point::zero(),
      @moui_skia.Point::new(4.0, 0.0),
      @moui_skia.Point::new(9.0, 0.0),
    ],
    clusters: [0, 1, 2],
    width: 12.0,
  }
  let tracked = skia_glyph_run_with_letter_spacing(run, 2.0)
  // Three glyphs carry two gaps: the run stops at the last glyph, so the width
  // grows by `spacing * (count - 1)` and never by `spacing * count`.
  inspect(tracked.width, content="16")
  inspect(tracked.positions[0].x.to_double(), content="0")
  inspect(tracked.positions[1].x.to_double(), content="6")
  inspect(tracked.positions[2].x.to_double(), content="13")
  let untouched = skia_glyph_run_with_letter_spacing(run, 0.0)
  assert_true(untouched.width == run.width)
  assert_true(untouched.positions == run.positions)
  // Negative tracking tightens the run without collapsing it.
  let tightened = skia_glyph_run_with_letter_spacing(run, -2.0)
  inspect(tightened.width, content="8")
  inspect(tightened.positions[1].x.to_double(), content="2")
  inspect(tightened.positions[2].x.to_double(), content="5")
}

///|
test "skia letter spacing leaves a single-glyph run alone" {
  let run = SkiaGlyphRun::{
    glyphs: [@skia_native.GlyphId::new(1)],
    positions: [@moui_skia.Point::zero()],
    clusters: [0],
    width: 7.0,
  }
  let tracked = skia_glyph_run_with_letter_spacing(run, -0.5)
  inspect(tracked.width, content="7")
  assert_true(tracked.positions == run.positions)
}

///|
test "skia text system adds tracking to the measured width" {
  guard skia_test_native_text_available() else { return () }
  let text = "Slim"
  let plain = @core.FontSpec::new(size=18.0, weight=400)
  let tracked = @core.FontSpec::new(size=18.0, weight=400, letter_spacing=2.0)
  match
    (
      skia_resolved_text_layout_for_resolution(plain, text, SystemFontMgr),
      skia_resolved_text_layout_for_resolution(tracked, text, SystemFontMgr),
    ) {
    (Some(plain_layout), Some(tracked_layout)) => {
      let glyph_count = tracked_layout.segments[0].glyph_run.positions.length()
      assert_true(glyph_count > 1)
      let expected = plain_layout.width + 2.0 * (glyph_count - 1).to_double()
      assert_true(tracked_layout.width == expected)
      assert_true(tracked_layout.segments[0].x_offset == 0.0)
    }
    _ => assert_true(false)
  }
}
