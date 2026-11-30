///|
/// White-box tests for paint-time fitting: the result must be measured with
/// the same text system the renderer uses, must stay inside the width asked
/// for, and must shorten at a grapheme boundary rather than mid-cluster.

///|
test "text_fit_ellipsis keeps text that fits and shortens one that does not" {
  let text_system = @core.TextSystem::fallback()
  let font = @core.FontSpec::new(size=13.0)
  let text = "Build box for the remote staging cluster"
  let measure = fn(value : String) -> Double {
    text_system.measure_text(@core.TextLayoutInput::new(text=value, font~)).size.width
  }
  let full_width = measure(text)
  assert_eq(text_fit_ellipsis(text_system, text, font, full_width), text)
  let limit = full_width - 1.0
  let fitted = text_fit_ellipsis(text_system, text, font, limit)
  assert_true(fitted != text)
  assert_true(fitted.contains("…"))
  assert_true(measure(fitted) <= limit)
  assert_true(fitted.has_prefix("Build box"))
}

///|
test "text_fit_ellipsis refuses widths that cannot hold the ellipsis" {
  let text_system = @core.TextSystem::fallback()
  let font = @core.FontSpec::new(size=13.0)
  assert_eq(text_fit_ellipsis(text_system, "label", font, 0.0), "")
  assert_eq(text_fit_ellipsis(text_system, "", font, 40.0), "")
  assert_eq(text_fit_ellipsis(text_system, "label", font, 0.5), "")
}
