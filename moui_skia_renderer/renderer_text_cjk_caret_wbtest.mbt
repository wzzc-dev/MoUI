///|
/// SkParagraph rect ranges are UTF-16 code units while the paragraph is built
/// from UTF-8 bytes. Passing byte offsets made every range after the first CJK
/// character empty, so a CJK caret stayed pinned to the line origin.
test "skia paragraph caret rects advance through CJK text" {
  if !@skia_native.skia_paragraph_available() {
    return
  }
  let system = skia_text_system()
  let text = "你好"
  let font = @core.FontSpec::new(size=18.0, weight=500)
  let paragraph = system.layout_paragraph(
    @core.TextLayoutInput::new(text~, font~),
  )
  assert_true(paragraph.metadata.native_paragraph_ready)
  let c0 = paragraph.caret_rects[0].origin.x
  let c1 = paragraph.caret_rects[1].origin.x
  let c2 = paragraph.caret_rects[2].origin.x
  if !(c0 < c1 && c1 < c2) {
    fail("CJK caret rects did not advance: \{c0}, \{c1}, \{c2}")
  }
  if !(c2 <= paragraph.size.width + 0.1 && c2 + 0.1 >= paragraph.size.width) {
    fail(
      "the trailing CJK caret must sit at the line end: " +
      c2.to_string() +
      " != " +
      paragraph.size.width.to_string(),
    )
  }
}

///|
/// The same UTF-16 boundary rule must hold inside a mixed Latin + CJK run and
/// for a surrogate-pair emoji, where the UTF-8 and UTF-16 lengths differ most.
test "skia paragraph caret rects advance through mixed text" {
  if !@skia_native.skia_paragraph_available() {
    return
  }
  let system = skia_text_system()
  let text = "a你👩b"
  let font = @core.FontSpec::new(size=18.0, weight=500)
  let paragraph = system.layout_paragraph(
    @core.TextLayoutInput::new(text~, font~),
  )
  assert_true(paragraph.metadata.native_paragraph_ready)
  assert_eq(paragraph.caret_rects.length(), text.to_array().length() + 1)
  for index in 0..<(paragraph.caret_rects.length() - 1) {
    if paragraph.caret_rects[index].origin.x >=
      paragraph.caret_rects[index + 1].origin.x {
      fail("caret rect \{index} did not advance before \{index + 1}")
    }
  }
  let trailing = paragraph.caret_rects[paragraph.caret_rects.length() - 1].origin.x
  if !(trailing <= paragraph.size.width + 0.1 &&
    trailing + 0.1 >= paragraph.size.width) {
    fail(
      "the trailing caret must sit at the line end: " +
      trailing.to_string() +
      " != " +
      paragraph.size.width.to_string(),
    )
  }
}
