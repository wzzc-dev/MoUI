///|
/// Linux-only fontconfig FreeType regression, split out of
/// `moui_tests/text_conformance/native` because the fontconfig provider
/// only builds its real C path on Linux (non-Linux hosts compile a no-op
/// stub whose `layout_run` returns None) and this test needs
/// `fonts-dejavu-core`. The package imports the fontconfig provider, so
/// the workspace sweep tags it `linux` and never selects it on macOS or
/// Windows. The `None` branch fails closed: a Linux host without DejaVu
/// must report the missing font instead of passing without asserting.

test "diagnostic native fontconfig shaped layout is safe with Skia FreeType linked" {
  // This package links `moui_skia_renderer`/`moui_skia/native`, so the process
  // contains Skia's bundled FreeType. The fontconfig provider must shape with
  // HarfBuzz-owned font data instead of `hb_ft_font_create`, which would
  // dereference mismatched FreeType structs from the system libfreetype.
  let font = @core.FontSpec::new(
    families=@core.FontFamilyStack::named("DejaVu Sans"),
    size=24.0,
    weight=400,
  )
  let text = "AVATAR office"
  let run = @core.TextRun::new(
    text~,
    frame=@core.Rect::new(x=0.0, y=0.0, width=1000.0, height=100.0),
    font~,
    color=@core.Color::black(),
    align=@core.TextAlign::TextStart,
  )
  let cache = @native_text.NativeTextCache::new_with_engine(
    @fontconfig_provider.fontconfig_text_engine(),
  )
  let layout = match cache.layout_run(run, 1.0) {
    Some(layout) => layout
    None =>
      fail(
        "DejaVu Sans unavailable: the fontconfig layout regression requires fonts-dejavu-core on the host. Install fonts-dejavu-core instead of letting this test pass without asserting anything.",
      )
  }
  assert_true(layout.size().width > 0.0)
  assert_true(layout.glyphs().length() > 0)
  let first_glyph = layout.glyphs()[0]
  match cache.raster_glyph(first_glyph.key()) {
    Some(raster) => {
      assert_true(raster.width() > 0)
      assert_true(raster.height() > 0)
      assert_true(raster.pixels().length() > 0)
    }
    None => fail("expected the shaped fontconfig glyph to rasterize")
  }
  let measured = cache.measure(@core.TextLayoutInput::new(text~, font~))
  let delta = (measured.size.width - layout.size().width).abs()
  println(
    "fontconfig Skia-linked layout: measure=\{measured.size.width} layout=\{layout.size().width} delta=\{delta}",
  )
  assert_true(delta <= 0.01)
}

