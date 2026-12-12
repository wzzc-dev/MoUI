///|
/// The normal renderer glyph-run path must forward packed features to the
/// native shaper. When the linked stub reports feature support, `liga=0` is
/// observable as two glyphs for `fi` instead of one; a prebuilt stub that
/// ignores trailing ABI arguments reports no support and must stay identical.
test "skia normal glyph run forwards FontSpec features to the shaper" {
  guard skia_available() else { return () }
  let typeface = match
    @skia_native.Typeface::from_file(
      b".mooncakes/Milky2018/moon_swash/docs/assets/NotoSans-Latin-wght.ttf",
    ) {
    Some(typeface) => typeface
    None => return ()
  }
  let font = match @skia_native.Font::from_typeface(typeface, size=48.0) {
    Some(font) => font
    None => fail("expected a font for the bundled Noto Sans fixture")
  }
  let plain_spec = @core.FontSpec::new(size=48.0)
  let liga_off_spec = plain_spec.with_feature(tag="liga", value=0)
  let plain = skia_glyph_run_for_resolution(font, "fi", SystemFontMgr)
  let liga_off = skia_glyph_run_for_resolution(
    font,
    "fi",
    SystemFontMgr,
    features=skia_font_feature_bytes(liga_off_spec),
  )
  if font.shaper_features_supported() {
    assert_eq(plain.glyphs.length(), 1)
    assert_eq(liga_off.glyphs.length(), 2)
  } else {
    assert_eq(plain.glyphs.length(), liga_off.glyphs.length())
    assert_eq(plain.width, liga_off.width)
  }
}
