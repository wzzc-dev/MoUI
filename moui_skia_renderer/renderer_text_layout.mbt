///|
priv struct SkiaTextMetrics {
  baseline : Double
  height : Double
}

///|
priv struct SkiaTextPlacement {
  origin : @moui_skia.Point
  clip : @core.Rect
}

///|
priv struct SkiaTextRunSegment {
  text : String
  font : @skia_native.Font
  glyph_run : SkiaGlyphRun
  x_offset : Double
}

///|
/// A resolved layout is immutable once constructed: `segments` is populated
/// only by the `skia_resolved_text_*` builders before the layout is returned
/// (or stored in the shaping cache), and all consumers only read it. The
/// shaping cache therefore hands out the cached layout by reference on hits
/// instead of re-copying the segments array per draw.
priv struct SkiaResolvedTextLayout {
  segments : Array[SkiaTextRunSegment]
  width : Double
  metrics : SkiaTextMetrics
}

///|
fn skia_text_frame_can_draw(frame : @core.Rect) -> Bool {
  frame.size.width > 0.0 && frame.size.height > 0.0
}

///|
fn skia_text_placement(
  run : @core.TextRun,
  glyph_run : SkiaGlyphRun,
  metrics : SkiaTextMetrics,
) -> SkiaTextPlacement {
  skia_text_placement_for_width(run, glyph_run.width, metrics)
}

///|
fn skia_text_placement_for_layout(
  run : @core.TextRun,
  layout : SkiaResolvedTextLayout,
) -> SkiaTextPlacement {
  if layout.segments.length() == 1 {
    skia_text_placement(run, layout.segments[0].glyph_run, layout.metrics)
  } else {
    skia_text_placement_for_width(run, layout.width, layout.metrics)
  }
}

///|
fn skia_text_placement_for_width(
  run : @core.TextRun,
  text_width : Double,
  metrics : SkiaTextMetrics,
) -> SkiaTextPlacement {
  let x = match run.align {
    TextStart => run.frame.origin.x
    TextCenter => run.frame.origin.x + (run.frame.size.width - text_width) / 2.0
    TextEnd => run.frame.origin.x + run.frame.size.width - text_width
  }
  let y = skia_text_baseline_y(run.frame, metrics)
  {
    origin: @moui_skia.Point::new(Float::from_double(x), Float::from_double(y)),
    clip: run.frame,
  }
}

///|
fn skia_text_segment_origin(
  placement : SkiaTextPlacement,
  x_offset : Double,
) -> @moui_skia.Point {
  @moui_skia.Point::new(
    Float::from_double(placement.origin.x.to_double() + x_offset),
    placement.origin.y,
  )
}

///|
fn skia_text_baseline_y(
  frame : @core.Rect,
  metrics : SkiaTextMetrics,
) -> Double {
  let offset_y = if frame.size.height > metrics.height {
    (frame.size.height - metrics.height) / 2.0
  } else {
    0.0
  }
  frame.origin.y + offset_y + metrics.baseline
}

///|
fn skia_draw_text_payload_for_resolution(
  font_spec : @core.FontSpec,
  text : String,
  resolution : SkiaFontResolution,
) -> (@skia_native.Font, SkiaGlyphRun)? {
  match skia_shaped_text_payload_for_resolution(font_spec, text, resolution) {
    Some((font, glyph_run)) =>
      Some(
        (
          font,
          skia_glyph_run_with_letter_spacing(
            glyph_run,
            font_spec.letter_spacing.unwrap_or(0.0),
          ),
        ),
      )
    None => None
  }
}

///|
fn skia_shaped_text_payload_for_resolution(
  font_spec : @core.FontSpec,
  text : String,
  resolution : SkiaFontResolution,
) -> (@skia_native.Font, SkiaGlyphRun)? {
  match skia_font_with_resolution_for_text(font_spec, text, resolution) {
    Some(font) => {
      let features = skia_font_feature_bytes(font_spec)
      let glyph_run = skia_glyph_run_for_resolution(
        font,
        text,
        resolution,
        features~,
      )
      if skia_glyph_run_can_draw_text(glyph_run) &&
        skia_font_covers_text(font, text) {
        Some((font, glyph_run))
      } else {
        skia_fallback_draw_payload(
          font_spec,
          text,
          resolution,
          glyph_run,
          features~,
        )
      }
    }
    None => None
  }
}

///|
fn skia_resolved_text_layout_for_resolution(
  font_spec : @core.FontSpec,
  text : String,
  resolution : SkiaFontResolution,
) -> SkiaResolvedTextLayout? {
  if text == "" {
    match skia_draw_text_payload_for_resolution(font_spec, text, resolution) {
      Some((font, glyph_run)) =>
        Some({
          segments: [{ text, font, glyph_run, x_offset: 0.0, }],
          width: glyph_run.width,
          metrics: skia_text_metrics(
            font,
            fallback_baseline=font_spec.size,
            fallback_height=font_spec.size * 1.25,
          ),
        })
      None => None
    }
  } else {
    skia_resolved_text_segments(font_spec, text, resolution)
  }
}

///|
fn skia_resolved_text_segments(
  font_spec : @core.FontSpec,
  text : String,
  resolution : SkiaFontResolution,
) -> SkiaResolvedTextLayout? {
  let text_segments = @render_common.text_mixed_segments(text)
  if text_segments.is_empty() {
    return None
  }
  let segments : Array[SkiaTextRunSegment] = []
  let spacing = font_spec.letter_spacing.unwrap_or(0.0)
  let mut x_offset = 0.0
  let mut baseline = 0.0
  let mut height = 0.0
  for segment_text in text_segments {
    match
      skia_draw_text_payload_for_resolution(font_spec, segment_text, resolution) {
      Some((font, glyph_run)) => {
        let metrics = skia_text_metrics(
          font,
          fallback_baseline=font_spec.size,
          fallback_height=font_spec.size * 1.25,
        )
        baseline = baseline.max(metrics.baseline)
        height = height.max(metrics.height)
        segments.push({ text: segment_text, font, glyph_run, x_offset, })
        // One spacing between adjacent segments: the segments are arbitrary
        // splits of a single run, so the gap between them is the same gap the
        // run's own glyph positions carry.
        x_offset = x_offset + glyph_run.width + spacing
      }
      None => return None
    }
  }
  if segments.is_empty() {
    None
  } else {
    Some({
      segments,
      // The loop added one trailing spacing after the last segment; the run
      // width stops at the last glyph.
      width: x_offset - spacing,
      metrics: { baseline, height: height.max(baseline), },
    })
  }
}
