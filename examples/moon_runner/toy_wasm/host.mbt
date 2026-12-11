///|
/// A tiny Canvas2D surface for the Toy. It deliberately owns no game logic:
/// every call is a direct host primitive, so the Toy package does not depend on
/// the full MoUI web renderer or a WebGPU stack.
extern "wasm" fn host_begin_frame(width : Double, height : Double) = "moon_runner_canvas" "begin_frame"

///|
extern "wasm" fn host_end_frame() = "moon_runner_canvas" "end_frame"

///|
extern "wasm" fn host_set_transform(
  a : Double,
  b : Double,
  c : Double,
  d : Double,
  tx : Double,
  ty : Double,
) = "moon_runner_canvas" "set_transform"

///|
extern "wasm" fn host_save() = "moon_runner_canvas" "save"

///|
extern "wasm" fn host_restore() = "moon_runner_canvas" "restore"

///|
extern "wasm" fn host_fill_rect(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) = "moon_runner_canvas" "fill_rect"

///|
extern "wasm" fn host_fill_rounded_rect(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
  radius : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) = "moon_runner_canvas" "fill_rounded_rect"

///|
extern "wasm" fn host_stroke_rounded_rect(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
  radius : Double,
  stroke_width : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) = "moon_runner_canvas" "stroke_rounded_rect"

///|
extern "wasm" fn host_clear_rect(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) = "moon_runner_canvas" "clear_rect"

///|
extern "wasm" fn host_begin_path() = "moon_runner_canvas" "begin_path"

///|
extern "wasm" fn host_path_move_to(x : Double, y : Double) = "moon_runner_canvas" "path_move_to"

///|
extern "wasm" fn host_path_line_to(x : Double, y : Double) = "moon_runner_canvas" "path_line_to"

///|
extern "wasm" fn host_path_quad_to(
  cx : Double,
  cy : Double,
  x : Double,
  y : Double,
) = "moon_runner_canvas" "path_quad_to"

///|
extern "wasm" fn host_path_cubic_to(
  c1x : Double,
  c1y : Double,
  c2x : Double,
  c2y : Double,
  x : Double,
  y : Double,
) = "moon_runner_canvas" "path_cubic_to"

///|
extern "wasm" fn host_path_close() = "moon_runner_canvas" "path_close"

///|
extern "wasm" fn host_fill_path(r : Double, g : Double, b : Double, a : Double) = "moon_runner_canvas" "fill_path"

///|
extern "wasm" fn host_stroke_path(
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  width : Double,
  cap : Int32,
  join : Int32,
) = "moon_runner_canvas" "stroke_path"

///|
extern "wasm" fn host_clip_path() = "moon_runner_canvas" "clip_path"

///|
extern "wasm" fn host_clip_end() = "moon_runner_canvas" "clip_end"

///|
extern "wasm" fn host_begin_text() -> Int32 = "moon_runner_canvas" "begin_text"

///|
extern "wasm" fn host_text_append(handle : Int32, code_point : Int32) = "moon_runner_canvas" "text_append"

///|
extern "wasm" fn host_fill_text(
  handle : Int32,
  x : Double,
  y : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  font_size : Double,
  font_weight : Int32,
  italic : Int32,
  align_h : Int32,
  align_v : Int32,
  has_stroke : Int32,
  sr : Double,
  sg : Double,
  sb : Double,
  sa : Double,
  stroke_width : Double,
) = "moon_runner_canvas" "fill_text"

///|
extern "wasm" fn host_set_blend_mode(mode : Int32) = "moon_runner_canvas" "set_blend_mode"

///|
extern "wasm" fn host_set_smoothing(enabled : Int32) = "moon_runner_canvas" "set_smoothing"

///|
#derive(Eq, Debug)
pub(all) struct ToyCanvasSurface {
  marker : Bool
}

///|
pub fn ToyCanvasSurface::new() -> ToyCanvasSurface {
  { marker: true, }
}

///|
pub fn ToyCanvasSurface::begin_frame(self : ToyCanvasSurface) -> Unit {
  let _ = self
  host_begin_frame(960.0, 540.0)
}

///|
pub fn ToyCanvasSurface::end_frame(self : ToyCanvasSurface) -> Unit {
  let _ = self
  host_end_frame()
}

///|
fn emit_path(path : @p5.Path) -> Unit {
  host_begin_path()
  for command in path.commands {
    match command {
      @p5.MoveTo(x, y) => host_path_move_to(x, y)
      @p5.LineTo(x, y) => host_path_line_to(x, y)
      @p5.QuadTo(cx, cy, x, y) => host_path_quad_to(cx, cy, x, y)
      @p5.CubicTo(c1x, c1y, c2x, c2y, x, y) =>
        host_path_cubic_to(c1x, c1y, c2x, c2y, x, y)
      @p5.Close => host_path_close()
    }
  }
}

///|
fn align_h_code(value : @p5.HAlign) -> Int32 {
  match value {
    @p5.HAlign::Left => 0
    @p5.HAlign::HCenter => 1
    @p5.HAlign::Right => 2
  }
}

///|
fn align_v_code(value : @p5.VAlign) -> Int32 {
  match value {
    @p5.VAlign::Top => 0
    @p5.VAlign::VCenter => 1
    @p5.VAlign::Bottom => 2
    @p5.VAlign::Baseline => 3
  }
}

///|
fn cap_code(value : @p5.StrokeCap) -> Int32 {
  match value {
    @p5.StrokeCap::Round => 0
    @p5.StrokeCap::Square => 1
    @p5.StrokeCap::Project => 2
  }
}

///|
fn join_code(value : @p5.StrokeJoin) -> Int32 {
  match value {
    @p5.StrokeJoin::Miter => 0
    @p5.StrokeJoin::Bevel => 1
    @p5.StrokeJoin::RoundJoin => 2
  }
}

///|
fn blend_code(value : @p5.BlendMode) -> Int32 {
  match value {
    @p5.BlendMode::Blend => 0
    @p5.BlendMode::Multiply => 1
    @p5.BlendMode::Screen => 2
    @p5.BlendMode::Overlay => 3
    @p5.BlendMode::Darken => 4
    @p5.BlendMode::Lighten => 5
    @p5.BlendMode::Add => 6
    @p5.BlendMode::Difference => 7
    @p5.BlendMode::Exclusion => 8
    @p5.BlendMode::HardLight => 9
    @p5.BlendMode::SoftLight => 10
    @p5.BlendMode::Dodge => 11
    @p5.BlendMode::Burn => 12
  }
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn set_transform(self, matrix) {
  let _ = self
  host_set_transform(
    matrix.a,
    matrix.b,
    matrix.c,
    matrix.d,
    matrix.tx,
    matrix.ty,
  )
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn save(self) {
  let _ = self
  host_save()
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn restore(self) {
  let _ = self
  host_restore()
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn fill_path(self, path, color) {
  let _ = self
  emit_path(path)
  host_fill_path(color.r, color.g, color.b, color.a)
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn stroke_path(
  self,
  path,
  color,
  width,
  cap,
  join,
) {
  let _ = self
  emit_path(path)
  host_stroke_path(
    color.r,
    color.g,
    color.b,
    color.a,
    width,
    cap_code(cap),
    join_code(join),
  )
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn fill_rect(
  self,
  x,
  y,
  width,
  height,
  color,
) {
  let _ = self
  host_fill_rect(x, y, width, height, color.r, color.g, color.b, color.a)
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn fill_rounded_rect(
  self,
  x,
  y,
  width,
  height,
  radius,
  color,
) {
  let _ = self
  host_fill_rounded_rect(
    x,
    y,
    width,
    height,
    radius,
    color.r,
    color.g,
    color.b,
    color.a,
  )
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn stroke_rounded_rect(
  self,
  x,
  y,
  width,
  height,
  radius,
  color,
  stroke_width,
) {
  let _ = self
  host_stroke_rounded_rect(
    x,
    y,
    width,
    height,
    radius,
    stroke_width,
    color.r,
    color.g,
    color.b,
    color.a,
  )
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn clear_rect(
  self,
  x,
  y,
  width,
  height,
) {
  let _ = self
  host_clear_rect(x, y, width, height)
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn draw_image(
  self,
  image,
  x,
  y,
  width,
  height,
  opacity,
  tint,
) {
  let _ = self
  let _ = image
  let _ = x
  let _ = y
  let _ = width
  let _ = height
  let _ = opacity
  let _ = tint
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn clip_path(self, path) {
  let _ = self
  emit_path(path)
  host_clip_path()
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn clip_end(self) {
  let _ = self
  host_clip_end()
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn fill_text(
  self,
  text,
  x,
  y,
  color,
  stroke,
  stroke_width,
  font,
  align_h,
  align_v,
) {
  let _ = self
  let handle = host_begin_text()
  for ch in text {
    host_text_append(handle, ch.to_int())
  }
  let (has_stroke, sr, sg, sb, sa) = match stroke {
    Some(stroke) => (1, stroke.r, stroke.g, stroke.b, stroke.a)
    None => (0, 0.0, 0.0, 0.0, 0.0)
  }
  host_fill_text(
    handle,
    x,
    y,
    color.r,
    color.g,
    color.b,
    color.a,
    font.size,
    font.weight,
    if font.italic {
      1
    } else {
      0
    },
    align_h_code(align_h),
    align_v_code(align_v),
    has_stroke,
    sr,
    sg,
    sb,
    sa,
    stroke_width,
  )
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn measure_width(_, text, font) {
  text.length().to_double() * font.size * 0.52
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn text_metrics(_, font) {
  @p5.TextMetrics::new(
    width=0.0,
    height=font.size * 1.2,
    ascent=font.size * 0.8,
    descent=font.size * 0.2,
  )
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn set_blend_mode(self, mode) {
  let _ = self
  host_set_blend_mode(blend_code(mode))
}

///|
pub impl @p5.Surface for ToyCanvasSurface with fn set_smoothing(self, enabled) {
  let _ = self
  host_set_smoothing(if enabled { 1 } else { 0 })
}
