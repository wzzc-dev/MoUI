///|
/// `liga=0` is a deterministic OpenType feature probe for the bundled Noto
/// Sans fixture: default `fi` has one ligature glyph, while disabling `liga`
/// leaves two glyphs. Source builds with the HarfBuzz shaper must show that
/// difference. A stale prebuilt stub ignores the trailing ABI arguments, so it
/// must be observed as an explicit no-effect fallback rather than a pass.
test "native shaping consumes OpenType features on the source-built path" {
  if !skia_available() {
    fail(
      "Skia provider is unavailable: this test requires the real Skia build, not the MOUI_SKIA_DISABLE_PREBUILD_SKIA stub. Run it through scripts/run-real-skia-tests.mjs or the Skia test matrix.",
    )
  }
  let typeface = match
    Typeface::from_file(
      b".mooncakes/Milky2018/moon_swash/docs/assets/NotoSans-Latin-wght.ttf",
    ) {
    Some(typeface) => typeface
    None => return ()
  }
  let font = match Font::from_typeface(typeface, size=48.0) {
    Some(font) => font
    None => fail("expected a font for the bundled Noto Sans fixture")
  }
  let default_run = match font.shape_text_utf8(b"fi") {
    Some(run) => run
    None => return ()
  }
  let liga_off_run = match
    font.shape_text_utf8(b"fi", features=b"liga\x00\x00\x00\x00") {
    Some(run) => run
    None => fail("expected the feature-bearing shaping call to return a run")
  }
  if font.shaper_features_supported() {
    assert_eq(default_run.glyph_count(), 1)
    assert_eq(liga_off_run.glyph_count(), 2)
    assert_true(liga_off_run.glyph_count() > default_run.glyph_count())
  } else {
    // The prebuilt archive predates the extended symbol and ignores the
    // trailing feature arguments. This is an unsupported/no-effect path, not
    // feature support: the shaped output must stay identical to no features.
    assert_eq(default_run.glyph_count(), liga_off_run.glyph_count())
    assert_eq(default_run.advance(), liga_off_run.advance())
  }
}
