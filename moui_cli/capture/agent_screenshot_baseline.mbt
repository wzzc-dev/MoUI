///|
/// Baseline comparison for `moui agent screenshot --baseline`. Both sides are
/// decoded to RGBA8, compared pixel-by-pixel, and an optional diff PNG marks
/// changed pixels in red on white. The comparison never mutates the rendered
/// PNG or writes a project IR.

///|
pub(all) struct ScreenshotDiff {
  baseline_width : Int32
  baseline_height : Int32
  current_width : Int32
  current_height : Int32
  dimensions_match : Bool
  matched : Bool
  changed_pixels : Int64?
  total_pixels : Int64?
  changed_ratio : Double?
  max_changed_pixels : Int32
}

///|
pub(all) struct ScreenshotDiffOutcome {
  diff : ScreenshotDiff
  diff_png : Bytes?
}

///|
pub fn screenshot_diff_image(current : PngImage, baseline : PngImage) -> Bytes? {
  let row_bytes = current.width * 4
  let pixels = Array::make(row_bytes * current.height, b'\xFF')
  for y in 0..<current.height {
    for x in 0..<current.width {
      let offset = y * row_bytes + x * 4
      let different = current.pixels[offset] != baseline.pixels[offset] ||
        current.pixels[offset + 1] != baseline.pixels[offset + 1] ||
        current.pixels[offset + 2] != baseline.pixels[offset + 2] ||
        current.pixels[offset + 3] != baseline.pixels[offset + 3]
      if different {
        pixels[offset] = b'\xFF'
        pixels[offset + 1] = b'\x00'
        pixels[offset + 2] = b'\x00'
        pixels[offset + 3] = b'\xFF'
      }
    }
  }
  let encoded = try
    png_encode_rgba(
      current.width,
      current.height,
      row_bytes,
      Bytes::from_array(pixels[:]),
    )
  catch {
    _ => None
  } noraise {
    value => Some(value)
  }
  encoded
}

///|
pub fn screenshot_diff_from_images(
  current : PngImage,
  baseline : PngImage,
  max_changed_pixels : Int32,
) -> ScreenshotDiffOutcome {
  let dimensions_match = current.width == baseline.width &&
    current.height == baseline.height
  if !dimensions_match {
    return {
      diff: {
        baseline_width: baseline.width,
        baseline_height: baseline.height,
        current_width: current.width,
        current_height: current.height,
        dimensions_match: false,
        matched: false,
        changed_pixels: None,
        total_pixels: None,
        changed_ratio: None,
        max_changed_pixels,
      },
      diff_png: None,
    }
  }
  let mut changed : Int64 = 0
  for y in 0..<current.height {
    for x in 0..<current.width {
      let offset = (y * current.width + x) * 4
      if current.pixels[offset] != baseline.pixels[offset] ||
        current.pixels[offset + 1] != baseline.pixels[offset + 1] ||
        current.pixels[offset + 2] != baseline.pixels[offset + 2] ||
        current.pixels[offset + 3] != baseline.pixels[offset + 3] {
        changed += 1
      }
    }
  }
  let total = current.width.to_int64() * current.height.to_int64()
  let ratio = if total == 0 {
    0.0
  } else {
    changed.to_double() / total.to_double()
  }
  let diff_png = if changed > 0 {
    screenshot_diff_image(current, baseline)
  } else {
    None
  }
  {
    diff: {
      baseline_width: baseline.width,
      baseline_height: baseline.height,
      current_width: current.width,
      current_height: current.height,
      dimensions_match: true,
      matched: changed <= max_changed_pixels.to_int64(),
      changed_pixels: Some(changed),
      total_pixels: Some(total),
      changed_ratio: Some(ratio),
      max_changed_pixels,
    },
    diff_png,
  }
}

///|
pub fn screenshot_optional_int_json(value : Int64?) -> Json {
  match value {
    Some(number) => Json::number(number.to_double())
    None => Json::null()
  }
}

///|
pub fn screenshot_optional_double_json(value : Double?) -> Json {
  match value {
    Some(number) => Json::number(number)
    None => Json::null()
  }
}

///|
pub fn screenshot_diff_json(
  value : ScreenshotDiff,
  baseline_path : String,
  current_path : String,
  diff_path : String?,
) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["baselinePath"] = Json::string(baseline_path)
  fields["currentPath"] = Json::string(current_path)
  fields["baselineWidth"] = Json::number(value.baseline_width.to_double())
  fields["baselineHeight"] = Json::number(value.baseline_height.to_double())
  fields["currentWidth"] = Json::number(value.current_width.to_double())
  fields["currentHeight"] = Json::number(value.current_height.to_double())
  fields["dimensionsMatch"] = Json::boolean(value.dimensions_match)
  fields["match"] = Json::boolean(value.matched)
  fields["changedPixels"] = screenshot_optional_int_json(value.changed_pixels)
  fields["totalPixels"] = screenshot_optional_int_json(value.total_pixels)
  fields["changedRatio"] = screenshot_optional_double_json(value.changed_ratio)
  fields["maxChangedPixels"] = Json::number(
    value.max_changed_pixels.to_double(),
  )
  fields["diffPath"] = match diff_path {
    Some(path) => Json::string(path)
    None => Json::null()
  }
  Json::object(fields)
}

///|
pub fn screenshot_diff_path(out : String) -> String {
  if out.has_suffix(".png") {
    out[:out.length() - 4].to_owned() + ".diff.png"
  } else {
    out + ".diff.png"
  }
}

///|
pub fn screenshot_diff_message(value : ScreenshotDiff) -> String {
  if !value.dimensions_match {
    "screenshot dimensions differ from baseline: current " +
    value.current_width.to_string() +
    "x" +
    value.current_height.to_string() +
    ", baseline " +
    value.baseline_width.to_string() +
    "x" +
    value.baseline_height.to_string()
  } else {
    let changed = value.changed_pixels.unwrap_or(0)
    let ratio = value.changed_ratio.unwrap_or(0.0)
    "screenshot differs from baseline: " +
    changed.to_string() +
    " changed pixels (ratio " +
    ratio.to_string() +
    " > max " +
    value.max_changed_pixels.to_string() +
    ")"
  }
}
