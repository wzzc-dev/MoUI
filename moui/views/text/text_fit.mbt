///|
/// Shorten `text` to `width` at grapheme boundaries, appending `…` when it
/// does not already fit. Measurement uses the caller's text system, so the
/// result follows the same font metrics as the final draw instead of an
/// app-side character-width estimate.
pub fn text_fit_ellipsis(
  text_system : @core.TextSystem,
  text : String,
  font : @core.FontSpec,
  width : Double,
  direction~ : @core.LayoutDirection = LeftToRight,
) -> String {
  if text == "" || width <= 0.0 {
    return ""
  }
  let measure = fn(value : String) -> Double {
    text_system.measure_text(
      @core.TextLayoutInput::new(text=value, font~, direction~),
    ).size.width
  }
  if measure(text) <= width {
    return text
  }
  let ellipsis = "…"
  if measure(ellipsis) > width {
    return ""
  }
  let boundaries = @core.TextGraphemeBoundaries::new(text~).boundaries()
  let chars = text.to_array()
  let fitted = fn(boundary_index : Int32) -> String {
    let keep = boundaries[boundary_index]
    let head = if keep <= 0 {
      ""
    } else {
      String::from_array(chars[:keep]).trim_end().to_owned()
    }
    head + ellipsis
  }
  let mut low = 0
  let mut high = boundaries.length() - 1
  let mut best = 0
  while low <= high {
    let mid = low + (high - low) / 2
    if measure(fitted(mid)) <= width {
      best = mid
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  fitted(best)
}
