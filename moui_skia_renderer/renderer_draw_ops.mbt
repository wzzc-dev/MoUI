///|
fn SkiaRasterRenderer::record_unsupported_command(
  self : SkiaRasterRenderer,
  command : String,
  reason : String,
) -> Unit {
  self.unsupported_command_count = self.unsupported_command_count + 1
  self.unsupported_command_diagnostics.push({ command, reason, })
}

///|
fn SkiaRasterRenderer::render_command(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  command : @core.DrawCommand,
  canvas_scopes : Array[@render_common.PlanScopeKind],
) -> Unit {
  match command {
    Clear(color) => canvas.clear(skia_color(color))
    FillRect(rect, color) =>
      canvas.draw_rect(skia_rect(rect), self.skia_paint(color))
    StrokeRect(rect, color, width) =>
      canvas.draw_rect(skia_rect(rect), self.skia_stroke_paint(color, width))
    FillRoundedRect(rounded, color) =>
      canvas.draw_round_rect(
        skia_rect(rounded.rect),
        Float::from_double(rounded.radius),
        Float::from_double(rounded.radius),
        self.skia_paint(color),
      )
    StrokeRoundedRect(rounded, color, width) =>
      canvas.draw_round_rect(
        skia_rect(rounded.rect),
        Float::from_double(rounded.radius),
        Float::from_double(rounded.radius),
        self.skia_stroke_paint(color, width),
      )
    FillRoundedRectBrush(rounded, brush) =>
      self.draw_brush_rounded_rect(canvas, rounded, brush, stroke_width=None)
    StrokeRoundedRectBrush(rounded, brush, width) =>
      self.draw_brush_rounded_rect(
        canvas,
        rounded,
        brush,
        stroke_width=Some(width),
      )
    DrawShadow(shadow) => self.draw_shadow(canvas, shadow)
    DrawText(run) => self.draw_text(canvas, run)
    DrawImage(run) => self.draw_image(canvas, run)
    PushClip(rect) => {
      ignore(canvas.save())
      canvas_scopes.push(Clip)
      canvas.clip_rect(skia_rect(rect), anti_alias=true)
    }
    PopClip => self.pop_canvas_scope(canvas, canvas_scopes, Clip)
    PushRoundedClip(rounded) => {
      ignore(canvas.save())
      canvas_scopes.push(RoundedClip)
      canvas.clip_rrect(skia_rrect(rounded), anti_alias=true)
    }
    PopRoundedClip => self.pop_canvas_scope(canvas, canvas_scopes, RoundedClip)
    PushPathClip(spec) => {
      ignore(canvas.save())
      canvas_scopes.push(Clip)
      match skia_path(spec) {
        Some(path) => canvas.clip_path(path, anti_alias=true)
        None =>
          // An empty path clips everything; a zero rect matches that result
          // without depending on how Skia treats an empty path.
          canvas.clip_rect(
            skia_rect(@core.Rect::new(x=0.0, y=0.0, width=0.0, height=0.0)),
            anti_alias=true,
          )
      }
    }
    PopPathClip => self.pop_canvas_scope(canvas, canvas_scopes, Clip)
    PushTransform(transform) => {
      ignore(canvas.save())
      canvas_scopes.push(Transform)
      canvas.concat(skia_matrix(transform))
    }
    PopTransform => self.pop_canvas_scope(canvas, canvas_scopes, Transform)
    PushOpacity(opacity) => {
      ignore(canvas.save_layer(paint=self.skia_opacity_paint(opacity)))
      canvas_scopes.push(Opacity)
    }
    PopOpacity => self.pop_canvas_scope(canvas, canvas_scopes, Opacity)
    PushLayer(layer) => {
      self.push_layer(canvas, layer)
      canvas_scopes.push(Layer)
    }
    PopLayer => self.pop_canvas_scope(canvas, canvas_scopes, Layer)
    BeginRetainedLayer(spec) => {
      self.push_layer(
        canvas,
        @core.LayerSpec::new(mask=RectMask(spec.frame), offscreen=true),
      )
      canvas_scopes.push(Layer)
    }
    EndRetainedLayer(_) => self.pop_canvas_scope(canvas, canvas_scopes, Layer)
    PushFilter(filter) => {
      self.push_filter(canvas, filter)
      canvas_scopes.push(Filter)
    }
    PopFilter => self.pop_canvas_scope(canvas, canvas_scopes, Filter)
    DrawPath(path) => self.draw_path(canvas, path)
    DrawShaderEffect(spec) => self.draw_shader_effect(canvas, spec)
  }
}

///|
fn SkiaRasterRenderer::pop_canvas_scope(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  canvas_scopes : Array[@render_common.PlanScopeKind],
  expected : @render_common.PlanScopeKind,
) -> Unit {
  match canvas_scopes.pop() {
    Some(actual) =>
      if actual == expected {
        canvas.restore()
      } else {
        canvas_scopes.push(actual)
        self.record_unsupported_command(
          @render_common.plan_scope_pop_command(expected),
          "pop did not match active \{@render_common.plan_scope_name(actual)} scope",
        )
      }
    None =>
      self.record_unsupported_command(
        @render_common.plan_scope_pop_command(expected),
        "pop has no matching push scope",
      )
  }
}

///|
fn SkiaRasterRenderer::push_filter(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  filter : @core.FilterEffect,
) -> Unit {
  match filter {
    Blur(radius) =>
      match
        @skia_native.ImageFilter::blur(
          Float::from_double(radius.max(0.0)),
          Float::from_double(radius.max(0.0)),
        ) {
        Some(image_filter) =>
          ignore(canvas.save_layer(image_filter=Some(image_filter)))
        None => {
          ignore(canvas.save_layer())
          self.record_unsupported_command(
            "PushFilter", "Skia blur image filter unavailable; used unfiltered layer",
          )
        }
      }
    Saturate(amount) =>
      self.push_color_filter(
        canvas,
        @skia_native.ColorFilter::saturation(Float::from_double(amount)),
      )
    Brightness(amount) =>
      self.push_color_filter(
        canvas,
        @skia_native.ColorFilter::brightness(Float::from_double(amount)),
      )
    Contrast(amount) =>
      self.push_color_filter(
        canvas,
        @skia_native.ColorFilter::contrast(Float::from_double(amount)),
      )
    ColorMatrix(values) =>
      self.push_color_filter(canvas, skia_color_filter_matrix(values))
  }
}

///|
fn SkiaRasterRenderer::push_color_filter(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  color_filter : @skia_native.ColorFilter?,
) -> Unit {
  match color_filter {
    Some(color_filter) =>
      ignore(canvas.save_layer(color_filter=Some(color_filter)))
    None => {
      ignore(canvas.save_layer())
      self.record_unsupported_command(
        "PushFilter", "Skia color filter unavailable; used unfiltered layer",
      )
    }
  }
}

///|
fn SkiaRasterRenderer::draw_shadow(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  shadow : @core.ShadowSpec,
) -> Unit {
  let blur = shadow.blur_radius.max(0.0)
  let spread = shadow.spread.max(0.0)
  let expanded = skia_shadow_rect(shadow, grow=spread)
  let radius = (shadow.rect.radius + spread).max(0.0)
  if blur > 0.0 {
    match
      @skia_native.ImageFilter::blur(
        Float::from_double(blur),
        Float::from_double(blur),
      ) {
      Some(image_filter) => {
        let saved = canvas.save_layer(
          bounds=Some(
            skia_rect(skia_shadow_rect(shadow, grow=spread + blur * 3.0)),
          ),
          image_filter=Some(image_filter),
        )
        canvas.draw_round_rect(
          skia_rect(expanded),
          Float::from_double(radius),
          Float::from_double(radius),
          self.skia_paint(shadow.color),
        )
        canvas.restore_to_count(saved)
      }
      None => {
        canvas.draw_round_rect(
          skia_rect(expanded),
          Float::from_double(radius),
          Float::from_double(radius),
          self.skia_paint(shadow.color),
        )
        self.record_unsupported_command(
          "DrawShadow", "Skia blur image filter unavailable; drew unblurred shadow",
        )
      }
    }
    return ()
  }
  canvas.draw_round_rect(
    skia_rect(expanded),
    Float::from_double(radius),
    Float::from_double(radius),
    self.skia_paint(shadow.color),
  )
}

///|
fn skia_shadow_rect(shadow : @core.ShadowSpec, grow~ : Double) -> @core.Rect {
  let rect = shadow.rect.rect
  @core.Rect::new(
    x=rect.origin.x + shadow.offset.x - grow,
    y=rect.origin.y + shadow.offset.y - grow,
    width=rect.size.width + grow * 2.0,
    height=rect.size.height + grow * 2.0,
  )
}

///|
fn SkiaRasterRenderer::draw_brush_rounded_rect(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  rounded : @core.RoundedRect,
  brush : @core.Brush,
  stroke_width~ : Double?,
) -> Unit {
  match brush {
    Solid(color) =>
      match stroke_width {
        Some(width) =>
          canvas.draw_round_rect(
            skia_rect(rounded.rect),
            Float::from_double(rounded.radius),
            Float::from_double(rounded.radius),
            self.skia_stroke_paint(color, width),
          )
        None =>
          canvas.draw_round_rect(
            skia_rect(rounded.rect),
            Float::from_double(rounded.radius),
            Float::from_double(rounded.radius),
            self.skia_paint(color),
          )
      }
    _ =>
      match skia_brush_shader(brush) {
        Some(shader) =>
          match stroke_width {
            Some(width) =>
              canvas.draw_round_rect_shader(
                skia_rect(rounded.rect),
                Float::from_double(rounded.radius),
                Float::from_double(rounded.radius),
                shader,
                self.skia_stroke_paint(brush.fallback_color(), width),
              )
            None => {
              ignore(canvas.save())
              canvas.clip_rrect(skia_rrect(rounded), anti_alias=true)
              canvas.draw_rect_shader(
                skia_rect(rounded.rect),
                shader,
                skia_anti_alias_paint,
              )
              canvas.restore()
            }
          }
        None => {
          canvas.draw_round_rect(
            skia_rect(rounded.rect),
            Float::from_double(rounded.radius),
            Float::from_double(rounded.radius),
            self.skia_paint(brush.fallback_color()),
          )
          self.record_unsupported_command(
            "FillRoundedRectBrush", "Skia brush shader unavailable; used fallback color",
          )
        }
      }
  }
}

///|
fn SkiaRasterRenderer::push_layer(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  layer : @core.LayerSpec,
) -> Unit {
  let paint = self
    .skia_opacity_paint(layer.opacity)
    .set_blend_mode(skia_blend_mode(layer.blend_mode))
  match layer.mask {
    NoMask => ignore(canvas.save_layer(paint~))
    RectMask(rect) => {
      ignore(canvas.save_layer(bounds=Some(skia_rect(rect)), paint~))
      canvas.clip_rect(skia_rect(rect), anti_alias=true)
    }
    RoundedMask(rounded) => {
      ignore(canvas.save_layer(bounds=Some(skia_rect(rounded.rect)), paint~))
      canvas.clip_rrect(skia_rrect(rounded), anti_alias=true)
    }
  }
  if layer.offscreen {
    ignore(layer.offscreen)
  }
  let _ = self
}

///|
fn SkiaRasterRenderer::draw_path(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  spec : @core.PathSpec,
) -> Unit {
  match skia_path(spec) {
    Some(path) => {
      match spec.fill {
        Some(Solid(color)) => canvas.draw_path(path, self.skia_paint(color))
        Some(brush) =>
          self.draw_path_brush(canvas, path, brush, stroke_width=None)
        None => ()
      }
      match spec.stroke {
        Some(Solid(color)) =>
          canvas.draw_path(
            path,
            self.skia_stroke_paint_styled(
              color,
              spec.stroke_width,
              spec.stroke_cap,
              spec.stroke_join,
            ),
          )
        Some(brush) =>
          self.draw_path_brush(
            canvas,
            path,
            brush,
            stroke_width=Some(spec.stroke_width),
            stroke_cap=spec.stroke_cap,
            stroke_join=spec.stroke_join,
          )
        None => ()
      }
    }
    None =>
      self.record_unsupported_command(
        "DrawPath", "Skia path conversion unavailable; skipped path",
      )
  }
}

///|
fn SkiaRasterRenderer::draw_path_brush(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  path : @skia_native.Path,
  brush : @core.Brush,
  stroke_width~ : Double?,
  stroke_cap~ : @core.StrokeCap? = None,
  stroke_join~ : @core.StrokeJoin? = None,
) -> Unit {
  match skia_brush_shader(brush) {
    Some(shader) =>
      match stroke_width {
        Some(width) =>
          canvas.draw_path_shader(
            path,
            shader,
            self.skia_stroke_paint_styled(
              brush.fallback_color(),
              width,
              stroke_cap,
              stroke_join,
            ),
          )
        None =>
          match path.bounds() {
            Some(bounds) => {
              ignore(canvas.save())
              canvas.clip_path(path, anti_alias=true)
              canvas.draw_rect_shader(bounds, shader, skia_anti_alias_paint)
              canvas.restore()
            }
            None => ()
          }
      }
    None => {
      let paint = match stroke_width {
        Some(width) =>
          self.skia_stroke_paint_styled(
            brush.fallback_color(),
            width,
            stroke_cap,
            stroke_join,
          )
        None => self.skia_paint(brush.fallback_color())
      }
      canvas.draw_path(path, paint)
      self.record_unsupported_command(
        "DrawPath", "Skia brush shader unavailable; used fallback color",
      )
    }
  }
}

///|
fn SkiaRasterRenderer::draw_shader_effect(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  spec : @core.ShaderEffectSpec,
) -> Unit {
  match spec.name {
    "solid" => self.draw_brush_rect(canvas, spec.frame, spec.fallback)
    "checker" => self.draw_checker_effect(canvas, spec)
    "linear-gradient-debug" => self.draw_linear_gradient_debug(canvas, spec)
    "vignette" => self.draw_vignette_effect(canvas, spec)
    "backdrop-blur" => self.draw_backdrop_blur_effect(canvas, spec)
    _ => {
      self.draw_brush_rect(canvas, spec.frame, spec.fallback)
      self.record_unsupported_command(
        "DrawShaderEffect",
        "unknown shader effect '\{spec.name}' used fallback brush",
      )
    }
  }
}

///|
fn SkiaRasterRenderer::draw_backdrop_blur_effect(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  spec : @core.ShaderEffectSpec,
) -> Unit {
  let blur = spec.uniforms.get(0).unwrap_or(16.0)
  let radius = spec.uniforms.get(1).unwrap_or(0.0)
  let tint = spec.fallback.fallback_color()
  let frame = spec.frame
  let blurred = canvas.draw_backdrop_blur(
    Float::from_double(frame.origin.x),
    Float::from_double(frame.origin.y),
    Float::from_double(frame.size.width),
    Float::from_double(frame.size.height),
    radius=Float::from_double(radius),
    blur=Float::from_double(blur),
    tint=skia_color(tint),
  )
  if !blurred {
    self.record_unsupported_command(
      "DrawShaderEffect", "backdrop-blur found no readable raster backdrop; tint fallback painted",
    )
  }
  let _ = self
}

///|
fn SkiaRasterRenderer::draw_brush_rect(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  frame : @core.Rect,
  brush : @core.Brush,
) -> Unit {
  match brush {
    Solid(color) => canvas.draw_rect(skia_rect(frame), self.skia_paint(color))
    _ =>
      match skia_brush_shader(brush) {
        Some(shader) =>
          canvas.draw_rect_shader(
            skia_rect(frame),
            shader,
            skia_anti_alias_paint,
          )
        None => {
          canvas.draw_rect(
            skia_rect(frame),
            self.skia_paint(brush.fallback_color()),
          )
          self.record_unsupported_command(
            "FillRectBrush", "Skia brush shader unavailable; used fallback color",
          )
        }
      }
  }
}

///|
fn skia_brush_shader(brush : @core.Brush) -> @skia_native.Shader? {
  match brush {
    Solid(_) => None
    LinearGradient(gradient) =>
      @skia_native.Shader::linear_gradient(
        skia_point(gradient.start),
        skia_point(gradient.end),
        skia_color(gradient.start_color),
        skia_color(gradient.end_color),
      )
    RadialGradient(gradient) =>
      @skia_native.Shader::radial_gradient(
        skia_point(gradient.center),
        Float::from_double(gradient.radius),
        skia_color(gradient.center_color),
        skia_color(gradient.edge_color),
      )
    StopsGradient(spec) => skia_stops_gradient_shader(spec)
  }
}

///|
fn skia_stops_gradient_shader(
  spec : @core.StopsGradientSpec,
) -> @skia_native.Shader? {
  // Skia interpolates Oklab natively; pass the raw stops and the flag.
  let stops = spec.stops
  if stops.length() < 2 {
    return None
  }
  let (colors, positions) = skia_gradient_stop_payload(stops)
  let count = stops.length()
  match spec.axis {
    @core.LinearAxis(start, end) =>
      @skia_native.Shader::linear_gradient_stops(
        skia_point(start),
        skia_point(end),
        colors,
        positions,
        count,
        oklab=spec.oklab,
      )
    @core.RadialAxis(center, radius) =>
      @skia_native.Shader::radial_gradient_stops(
        skia_point(center),
        Float::from_double(radius),
        colors,
        positions,
        count,
        oklab=spec.oklab,
      )
    @core.ConicAxis(center, angle_degrees) => {
      // Skia's sweep runs 0..360 degrees from +x; feed it a rotated, evenly
      // sampled stop ring so the CSS "12 o'clock, clockwise" angle lands on the
      // same seam on every Skia version.
      let conic_stops = skia_conic_stops(spec, angle_degrees~)
      let (conic_colors, conic_positions) = skia_gradient_stop_payload(
        conic_stops,
      )
      @skia_native.Shader::sweep_gradient_stops(
        skia_point(center),
        Float::from_double(0.0),
        Float::from_double(360.0),
        conic_colors,
        conic_positions,
        conic_stops.length(),
      )
    }
  }
}

///|
/// Rotate a conic stop list into Skia's +x, clockwise sweep space. Sampling
/// (rather than shifting positions) keeps Oklab interpolation correct at the
/// wrap seam.
fn skia_conic_stops(
  spec : @core.StopsGradientSpec,
  angle_degrees~ : Double,
  resolution~ : Int32 = 90,
) -> Array[@core.GradientStop] {
  let steps = resolution.max(8)
  let shift = (90.0 - angle_degrees) / 360.0
  let stops : Array[@core.GradientStop] = []
  for index in 0..<=steps {
    let p = index.to_double() / steps.to_double()
    let mut css = p + shift
    while css >= 1.0 {
      css = css - 1.0
    }
    while css < 0.0 {
      css = css + 1.0
    }
    stops.push(@core.GradientStop::new(color=spec.color_at(css), at=p))
  }
  stops
}

///|
/// Encode stops for the native shader: little-endian ARGB `UInt32` colors and
/// little-endian `f64` positions.
fn skia_gradient_stop_payload(
  stops : Array[@core.GradientStop],
) -> (Bytes, Bytes) {
  let colors : Array[Byte] = []
  let positions : Array[Byte] = []
  for stop in stops {
    let argb = skia_color(stop.color).argb().reinterpret_as_int()
    colors.push((argb & 0xFF).to_byte())
    colors.push(((argb >> 8) & 0xFF).to_byte())
    colors.push(((argb >> 16) & 0xFF).to_byte())
    colors.push(((argb >> 24) & 0xFF).to_byte())
    for byte in stop.at.reinterpret_as_uint64().to_le_bytes() {
      positions.push(byte)
    }
  }
  (Bytes::from_array(colors), Bytes::from_array(positions))
}

///|
fn SkiaRasterRenderer::draw_checker_effect(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  spec : @core.ShaderEffectSpec,
) -> Unit {
  let amount = match spec.uniforms.get(0) {
    Some(value) => value.max(1.0)
    None => 8.0
  }
  let (color_a, color_b) = skia_shader_effect_colors(spec.fallback)
  let cell = (spec.frame.size.width.min(spec.frame.size.height) / amount).max(
    1.0,
  )
  let columns = (spec.frame.size.width / cell).ceil().to_int().max(1)
  let rows = (spec.frame.size.height / cell).ceil().to_int().max(1)
  for row in 0..<rows {
    for column in 0..<columns {
      let color = if (row + column) % 2 == 0 { color_a } else { color_b }
      let x = spec.frame.origin.x + column.to_double() * cell
      let y = spec.frame.origin.y + row.to_double() * cell
      canvas.draw_rect(
        skia_rect(
          @core.Rect::new(
            x~,
            y~,
            width=cell.min(spec.frame.origin.x + spec.frame.size.width - x),
            height=cell.min(spec.frame.origin.y + spec.frame.size.height - y),
          ),
        ),
        self.skia_paint(color),
      )
    }
  }
  let _ = self
}

///|
fn SkiaRasterRenderer::draw_linear_gradient_debug(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  spec : @core.ShaderEffectSpec,
) -> Unit {
  let (start_color, end_color) = skia_shader_effect_colors(spec.fallback)
  let gradient = @core.LinearGradientSpec::new(
    start=spec.frame.origin,
    end=@core.Point::new(
      x=spec.frame.origin.x + spec.frame.size.width,
      y=spec.frame.origin.y,
    ),
    start_color~,
    end_color~,
  )
  self.draw_brush_rect(canvas, spec.frame, LinearGradient(gradient))
}

///|
fn SkiaRasterRenderer::draw_vignette_effect(
  self : SkiaRasterRenderer,
  canvas : @skia_native.Canvas,
  spec : @core.ShaderEffectSpec,
) -> Unit {
  let (color, _) = skia_shader_effect_colors(spec.fallback)
  let center = @core.Point::new(
    x=spec.frame.origin.x + spec.frame.size.width / 2.0,
    y=spec.frame.origin.y + spec.frame.size.height / 2.0,
  )
  let radius = spec.frame.size.width.max(spec.frame.size.height) /
    2.0 *
    skia_vignette_radius_scale(spec)
  let outer_color = @core.Color::rgba(r=0.0, g=0.0, b=0.0, a=color.a)
  match
    @skia_native.Shader::radial_gradient(
      skia_point(center),
      Float::from_double(radius),
      skia_color(color),
      skia_color(outer_color),
    ) {
    Some(shader) =>
      canvas.draw_rect_shader(
        skia_rect(spec.frame),
        shader,
        skia_anti_alias_paint,
      )
    None => {
      self.draw_brush_rect(canvas, spec.frame, spec.fallback)
      self.record_unsupported_command(
        "DrawShaderEffect", "Skia radial shader unavailable for vignette; used fallback brush",
      )
    }
  }
}

///|
fn skia_vignette_radius_scale(spec : @core.ShaderEffectSpec) -> Double {
  match spec.uniforms.get(0) {
    Some(amount) => amount.max(0.8)
    None => 0.8
  }
}

///|
fn skia_dim_to_int(value : Double) -> Int32 {
  value.ceil().max(1.0).to_int()
}

///|
fn skia_color(color : @core.Color) -> @moui_skia.Color {
  @moui_skia.Color::from_argb(
    color_component_byte(color.a),
    color_component_byte(color.r),
    color_component_byte(color.g),
    color_component_byte(color.b),
  )
}

///|
fn color_component_byte(value : Double) -> Byte {
  (value.max(0.0).min(1.0) * 255.0).round().to_int().to_byte()
}

///|
/// The fixed `Paint::new(anti_alias=true)` parameter object shared by every
/// shader-filled rect/path and every cached-layer blit. `Paint` is an
/// immutable value struct (`moui_skia/paint.mbt`), so one shared value is
/// safe across draws, canvases, and renderer sessions.
let skia_anti_alias_paint : @moui_skia.Paint = @moui_skia.Paint::new(
  anti_alias=true,
)

///|
/// One renderer-session paint memo entry. Paints are immutable value structs,
/// so a (color, style, width) hit hands the same paint to every draw instead
/// of re-running the four color-component conversions and reallocating a
/// fresh paint per op. A hit compares two scalars and four doubles; a miss
/// builds the paint once and remembers it.
priv struct SkiaPaintMemoEntry {
  color : @core.Color
  stroke : Bool
  stroke_width : Double
  paint : @moui_skia.Paint
}

///|
/// Distinct (color, style, width) combinations per session are the app
/// palette crossed with stroke widths — small — so a bounded FIFO absorbs
/// real UIs and caps adversarial churn without LRU bookkeeping. Overflow
/// only costs rebuilding a paint later.
let skia_paint_memo_capacity = 256

///|
fn SkiaRasterRenderer::cached_paint(
  self : SkiaRasterRenderer,
  color : @core.Color,
  stroke~ : Bool,
  stroke_width~ : Double,
  build~ : () -> @moui_skia.Paint,
) -> @moui_skia.Paint {
  for entry in self.paint_memo {
    if entry.stroke == stroke &&
      entry.stroke_width == stroke_width &&
      entry.color == color {
      return entry.paint
    }
  }
  let paint = build()
  if self.paint_memo.length() >= skia_paint_memo_capacity {
    ignore(self.paint_memo.remove(0))
  }
  self.paint_memo.push({ color, stroke, stroke_width, paint, })
  paint
}

///|
fn SkiaRasterRenderer::skia_paint(
  self : SkiaRasterRenderer,
  color : @core.Color,
) -> @moui_skia.Paint {
  self.cached_paint(color, stroke=false, stroke_width=0.0, build=() => {
    @moui_skia.Paint::new(color=skia_color(color), anti_alias=true)
  })
}

///|
fn SkiaRasterRenderer::skia_opacity_paint(
  self : SkiaRasterRenderer,
  opacity : Double,
) -> @moui_skia.Paint {
  // Keyed on the logical color so only the alpha byte distinguishes entries.
  self.cached_paint(
    @core.Color::rgba(r=1.0, g=1.0, b=1.0, a=opacity),
    stroke=false,
    stroke_width=0.0,
    build=() => {
      @moui_skia.Paint::new(
        color=@moui_skia.Color::white().with_alpha(
          color_component_byte(opacity),
        ),
        anti_alias=true,
      )
    },
  )
}

///|
fn SkiaRasterRenderer::skia_stroke_paint(
  self : SkiaRasterRenderer,
  color : @core.Color,
  width : Double,
) -> @moui_skia.Paint {
  self.cached_paint(color, stroke=true, stroke_width=width, build=() => {
    @moui_skia.Paint::new(color=skia_color(color), anti_alias=true)
    .set_stroke(true)
    .set_stroke_width(Float::from_double(width.max(0.0)))
  })
}

///|
fn skia_stroke_cap(cap : @core.StrokeCap) -> @moui_skia.StrokeCap {
  match cap {
    @core.Butt => @moui_skia.Butt
    @core.Round => @moui_skia.Round
    @core.Square => @moui_skia.Square
  }
}

///|
fn skia_stroke_join(join : @core.StrokeJoin) -> @moui_skia.StrokeJoin {
  match join {
    @core.Miter => @moui_skia.Miter
    @core.Round => @moui_skia.Round
    @core.Bevel => @moui_skia.Bevel
  }
}

///|
fn SkiaRasterRenderer::skia_stroke_paint_styled(
  self : SkiaRasterRenderer,
  color : @core.Color,
  width : Double,
  cap : @core.StrokeCap?,
  join : @core.StrokeJoin?,
) -> @moui_skia.Paint {
  if cap is None && join is None {
    return self.skia_stroke_paint(color, width)
  }
  let mut paint = @moui_skia.Paint::new(
      color=skia_color(color),
      anti_alias=true,
    )
    .set_stroke(true)
    .set_stroke_width(Float::from_double(width.max(0.0)))
  match cap {
    Some(cap) => paint = paint.set_stroke_cap(skia_stroke_cap(cap))
    None => ()
  }
  match join {
    Some(join) => paint = paint.set_stroke_join(skia_stroke_join(join))
    None => ()
  }
  paint
}

///|
fn skia_blend_mode(mode : @core.BlendMode) -> @moui_skia.BlendMode {
  match mode {
    SourceOver => SrcOver
    Multiply => Multiply
    Screen => Screen
    Overlay => Overlay
    Darken => Darken
    Lighten => Lighten
    Add => Plus
    Difference => Difference
    Exclusion => Exclusion
    HardLight => HardLight
    SoftLight => SoftLight
    ColorDodge => ColorDodge
    ColorBurn => ColorBurn
    Source => Src
  }
}

///|
fn skia_shader_effect_colors(
  fallback : @core.Brush,
) -> (@core.Color, @core.Color) {
  match fallback {
    Solid(color) => (color, color)
    LinearGradient(gradient) => (gradient.start_color, gradient.end_color)
    RadialGradient(gradient) => (gradient.center_color, gradient.edge_color)
    StopsGradient(spec) => spec.edge_colors()
  }
}

///|
fn skia_color_filter_matrix(
  values : Array[Double],
) -> @skia_native.ColorFilter? {
  @skia_native.ColorFilter::matrix(skia_color_filter_matrix_values(values))
}

///|
fn skia_color_filter_matrix_values(values : Array[Double]) -> Array[Float] {
  let matrix = skia_identity_color_matrix_values()
  let count = values.length().min(20)
  for index in 0..<count {
    matrix[index] = Float::from_double(values[index])
  }
  matrix
}

///|
fn skia_identity_color_matrix_values() -> Array[Float] {
  let matrix : Array[Float] = []
  for index in 0..<20 {
    matrix.push(
      if index == 0 || index == 6 || index == 12 || index == 18 {
        1.0
      } else {
        0.0
      },
    )
  }
  matrix
}

///|
fn skia_rect(rect : @core.Rect) -> @moui_skia.Rect {
  @moui_skia.Rect::from_xywh(
    Float::from_double(rect.origin.x),
    Float::from_double(rect.origin.y),
    Float::from_double(rect.size.width),
    Float::from_double(rect.size.height),
  )
}

///|
fn skia_point(point : @core.Point) -> @moui_skia.Point {
  @moui_skia.Point::new(
    Float::from_double(point.x),
    Float::from_double(point.y),
  )
}

///|
fn skia_rrect(rounded : @core.RoundedRect) -> @moui_skia.RRect {
  @moui_skia.RRect::from_rect_xy(
    skia_rect(rounded.rect),
    Float::from_double(rounded.radius),
    Float::from_double(rounded.radius),
  )
}

///|
fn skia_matrix(transform : @core.Transform2D) -> @moui_skia.Matrix {
  @moui_skia.Matrix::from_affine([
    Float::from_double(transform.a),
    Float::from_double(transform.c),
    Float::from_double(transform.tx),
    Float::from_double(transform.b),
    Float::from_double(transform.d),
    Float::from_double(transform.ty),
  ]).unwrap_or(@moui_skia.Matrix::identity())
}

///|
fn skia_path(spec : @core.PathSpec) -> @skia_native.Path? {
  match @skia_native.Path::new() {
    Some(path) => {
      for verb in spec.verbs {
        match verb {
          MoveTo(point) => path.move_to(skia_point(point))
          LineTo(point) => path.line_to(skia_point(point))
          QuadTo(control, end) =>
            path.quad_to(skia_point(control), skia_point(end))
          CubicTo(c1, c2, end) =>
            path.cubic_to(skia_point(c1), skia_point(c2), skia_point(end))
          Close => path.close()
        }
      }
      Some(path)
    }
    None => None
  }
}
