///|
/// MoUI renderer facade. Core value types (`RendererBackendKind`,
/// `@core.SurfaceMetrics`, `RenderFrameResult`, …) are defined in this
/// file. The package also owns opaque host-surface capabilities, image/frame
/// DTOs, capability reporting, and the provider/session plugin system (ADR
/// 0027) in `provider_contract.mbt` and `renderer_session.mbt`.
///
/// ## RendererProvider plugin system
///
/// See `provider_contract.mbt` for:
/// - `RendererProvider` — static registration and delayed surface binding
/// - `RendererSession` — complete per-window live renderer lifecycle
/// - `HostSurface` — opaque platform capability wrapper
///
/// Provider selection and registries live in `moui/render/common`. Concrete
/// providers live in sub-packages:
/// - `moui_skia_renderer`
/// - `moui_wgpu_renderer` (external `moui-mbt/moui_wgpu`)
/// - `moui_sun_renderer` (external MoUI-Sun lab)
/// - `moui_web_renderer` and `moui_web_renderer/canvas2d`
/// - `moui_tui_renderer` (external `moui-mbt/moui_tui` lab)
#derive(Eq, Debug, ToJson)
pub(all) enum RendererBackendKind {
  NativeWgpu
  WebGpuWasm
  SkiaRasterNative
  SkiaGpuNative
  SunRasterNative
  Canvas2DWasm
  TerminalAnsiNative
  NativeDirectGpu
}

///|
pub extend RendererBackendKind with Debug::{to_repr}

///|
pub extend RendererBackendKind with Eq::{not_equal, equal}

///|
pub extend RendererBackendKind with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum RendererCapabilityStatus {
  Supported
  Unavailable
}

///|
pub extend RendererCapabilityStatus with Debug::{to_repr}

///|
pub extend RendererCapabilityStatus with Eq::{not_equal, equal}

///|
pub extend RendererCapabilityStatus with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum RendererFamily {
  Wgpu
  WebGpu
  Skia
  Sun
  Canvas2D
  Terminal
  DirectGpu
}

///|
pub extend RendererFamily with Debug::{to_repr}

///|
pub extend RendererFamily with Eq::{not_equal, equal}

///|
pub extend RendererFamily with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum RendererPresentationModel {
  HostGpuSurface
  WebCanvas
  CpuPixelFrame
  ExternalSurface
}

///|
pub extend RendererPresentationModel with Debug::{to_repr}

///|
pub extend RendererPresentationModel with Eq::{not_equal, equal}

///|
pub extend RendererPresentationModel with ToJson::{to_json}

///|
/// What a renderer session is allowed to do with `DrawFrame.damage`.
///
/// `FullSurfaceOnly` is the default and preserves the frame contract: every
/// presented frame overwrites the whole surface. `SubRect` is an explicit
/// capability granted by the composition root after the renderer proves its
/// clear, clip, redraw, and present paths preserve pixels outside the damage
/// region.
#derive(Eq, Debug, ToJson)
pub(all) enum SurfaceDamageCapability {
  FullSurfaceOnly
  SubRect
}

///|
pub extend SurfaceDamageCapability with Debug::{to_repr}

///|
pub extend SurfaceDamageCapability with Eq::{not_equal, equal}

///|
pub extend SurfaceDamageCapability with ToJson::{to_json}

///|
pub fn SurfaceDamageCapability::label(self : SurfaceDamageCapability) -> String {
  match self {
    FullSurfaceOnly => "full-surface-only"
    SubRect => "sub-rect"
  }
}

///|
/// Whether a presenter can submit only the damaged rectangle. This is a
/// separate contract from `SurfaceDamageCapability`: accepting `SubRect`
/// damage can preserve pixels while the presenter still copies or composites a
/// full frame. The default is explicitly unsupported, so a composition root
/// cannot turn `SubRect` into a partial-present claim by accident.
#derive(Eq, Debug, ToJson)
pub(all) enum PartialPresentCapability {
  Unsupported(String)
  DamagedRects
}

///|
pub extend PartialPresentCapability with Debug::{to_repr}

///|
pub extend PartialPresentCapability with Eq::{not_equal, equal}

///|
pub extend PartialPresentCapability with ToJson::{to_json}

///|
/// How the presenter must consume a frame after the capability and per-frame
/// state gates are applied. `PresentDamagedRects` is only valid when all gates
/// pass; every other case carries the full-surface fallback reason.
#derive(Eq, Debug, ToJson)
pub(all) enum PartialPresentFrameDecision {
  PresentDamagedRects
  PresentFull(String)
}

///|
pub extend PartialPresentFrameDecision with Debug::{to_repr}

///|
pub extend PartialPresentFrameDecision with Eq::{not_equal, equal}

///|
pub extend PartialPresentFrameDecision with ToJson::{to_json}

///|
/// Resolve the partial-present contract for one frame. A presenter that
/// declares `DamagedRects` must still present a full frame until the surface
/// has been initialized at its current size, the frame carries a non-empty
/// sub-rect damage region, no scope command forced a full fallback, and the
/// presenter retains pixels from the previous frame. `Unsupported` always
/// reports a full frame with its readable reason.
pub fn PartialPresentCapability::resolve_frame(
  self : PartialPresentCapability,
  damage : @core.DamageRegion,
  initialized~ : Bool,
  size_changed~ : Bool,
  scope_fallback~ : String? = None,
  retained_pixels~ : Bool,
) -> PartialPresentFrameDecision {
  match self {
    Unsupported(reason) => PresentFull("partial present unsupported: " + reason)
    DamagedRects =>
      if !initialized {
        PresentFull("surface is not initialized")
      } else if size_changed {
        PresentFull("surface size changed")
      } else if !retained_pixels {
        PresentFull("presenter has no retained pixels")
      } else {
        match scope_fallback {
          Some(reason) => PresentFull("scope fallback: " + reason)
          None =>
            match damage {
              Empty => PresentFull("damage is empty")
              FullSurface(reason) => PresentFull("damage is full: " + reason)
              Rects(rects) =>
                if rects.is_empty() {
                  PresentFull("damage is empty")
                } else {
                  PresentDamagedRects
                }
            }
        }
      }
  }
}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum RendererTarget {
  Native
  WasmGc
  Web
}

///|
pub extend RendererTarget with Debug::{to_repr}

///|
pub extend RendererTarget with Eq::{not_equal, equal}

///|
pub extend RendererTarget with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum RendererSelection {
  Default
  Backend(RendererBackendKind)
  Family(RendererFamily)
}

///|
pub extend RendererSelection with Debug::{to_repr}

///|
pub extend RendererSelection with Eq::{not_equal, equal}

///|
pub extend RendererSelection with ToJson::{to_json}

///|
/// Renderer-level window identifier. Mirror of `WindowId` in the host
/// package — the host converts between the two at the API boundary so that
/// `moui/render` never imports `moui/backend`.
#derive(Eq, Debug, ToJson)
pub(all) struct RenderWindowId {
  value : Int32
}

///|
pub extend RenderWindowId with Debug::{to_repr}

///|
pub extend RenderWindowId with Eq::{not_equal, equal}

///|
pub extend RenderWindowId with ToJson::{to_json}

///|
pub fn RenderWindowId::new(value : Int32) -> RenderWindowId {
  { value, }
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct RendererBackendInfo {
  backend : RendererBackendKind
  status : RendererCapabilityStatus
  can_render : Bool
  can_resize : Bool
  owns_surface : Bool
  description : String
}

///|
pub extend RendererBackendInfo with Debug::{to_repr}

///|
pub extend RendererBackendInfo with Eq::{not_equal, equal}

///|
pub extend RendererBackendInfo with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct RendererDescriptor {
  backend : RendererBackendKind
  family : RendererFamily
  presentation : RendererPresentationModel
  supported_targets : Array[RendererTarget]
  capabilities : Array[RendererBackendFeatureCapability]
  description : String
}

///|
pub extend RendererDescriptor with Debug::{to_repr}

///|
pub extend RendererDescriptor with Eq::{not_equal, equal}

///|
pub extend RendererDescriptor with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct RenderFrameInput {
  metrics : @core.SurfaceMetrics
  commands : Array[@core.DrawCommand]
  damage : @core.DamageRegion
  clear_color : @core.Color?
}

///|
pub extend RenderFrameInput with Debug::{to_repr}

///|
pub extend RenderFrameInput with Eq::{not_equal, equal}

///|
pub extend RenderFrameInput with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct RenderFrameResult {
  presented : Bool
  queued : Bool
  cache_hit_count : Int32
  cache_miss_count : Int32
  cache_update_count : Int32
  cache_evict_count : Int32
  /// Per-frame degradation facts. Renderers report unsupported commands,
  /// fallbacks, and image failures here; hosts drain them into DevTools,
  /// embedded wire updates, or the Agent diagnostics surface.
  diagnostics : Array[@diagnostics.DiagnosticEvent]
}

///|
pub extend RenderFrameResult with Debug::{to_repr}

///|
pub extend RenderFrameResult with Eq::{not_equal, equal}

///|
pub extend RenderFrameResult with ToJson::{to_json}

///|
/// Completion emitted by an asynchronous renderer worker. A queued frame is
/// not considered presented until the host drains this record.
#derive(Eq, Debug, ToJson)
pub(all) enum RenderPresentStatus {
  Recorded
  Presented
  Dropped
  FallbackToRaster
}

///|
pub extend RenderPresentStatus with Debug::{to_repr}

///|
pub extend RenderPresentStatus with Eq::{not_equal, equal}

///|
pub extend RenderPresentStatus with ToJson::{to_json}

///|
/// Renderer-worker completion metadata. The frame token is the only identity
/// used by backend frame owners to accept or reject an asynchronous result.
#derive(Eq, Debug, ToJson)
pub(all) struct RenderPresentCompletion {
  token : FrameToken
  submitted_at_ms : Double
  completed_at_ms : Double
  presented_at_ms : Double
  status : RenderPresentStatus
  gpu_context_generation : Int32
}

///|
pub extend RenderPresentCompletion with Debug::{to_repr}

///|
pub extend RenderPresentCompletion with Eq::{not_equal, equal}

///|
pub extend RenderPresentCompletion with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum WgpuSurfaceSourceKind {
  NativeHostSurface
  WebCanvasSurface
}

///|
pub extend WgpuSurfaceSourceKind with Debug::{to_repr}

///|
pub extend WgpuSurfaceSourceKind with Eq::{not_equal, equal}

///|
pub extend WgpuSurfaceSourceKind with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct WgpuSurfaceContract {
  source : WgpuSurfaceSourceKind
  backend : RendererBackendKind
  ready : Bool
  description : String
}

///|
pub extend WgpuSurfaceContract with Debug::{to_repr}

///|
pub extend WgpuSurfaceContract with Eq::{not_equal, equal}

///|
pub extend WgpuSurfaceContract with ToJson::{to_json}

///|
pub fn RendererBackendInfo::new(
  backend~ : RendererBackendKind,
  status~ : RendererCapabilityStatus,
  can_render~ : Bool,
  can_resize~ : Bool,
  owns_surface~ : Bool,
  description~ : String = "",
) -> RendererBackendInfo {
  { backend, status, can_render, can_resize, owns_surface, description, }
}

///|
pub fn RendererBackendKind::label(self : RendererBackendKind) -> String {
  match self {
    NativeWgpu => "native-wgpu"
    WebGpuWasm => "webgpu-wasm"
    SkiaRasterNative => "skia-raster-native"
    SkiaGpuNative => "skia-gpu-native"
    SunRasterNative => "sun-raster-native"
    Canvas2DWasm => "canvas2d-wasm"
    TerminalAnsiNative => "terminal-ansi-native"
    NativeDirectGpu => "native-direct-gpu"
  }
}

///|
pub fn RendererBackendKind::short_label(self : RendererBackendKind) -> String {
  match self {
    NativeWgpu => "wgpu"
    WebGpuWasm => "webgpu"
    SkiaRasterNative => "skia"
    SkiaGpuNative => "skia-gpu"
    SunRasterNative => "sun"
    Canvas2DWasm => "canvas2d"
    TerminalAnsiNative => "tui"
    NativeDirectGpu => "direct-gpu"
  }
}

///|
pub fn RendererFamily::label(self : RendererFamily) -> String {
  match self {
    Wgpu => "wgpu"
    WebGpu => "webgpu"
    Skia => "skia"
    Sun => "sun"
    Canvas2D => "canvas2d"
    Terminal => "terminal"
    DirectGpu => "direct-gpu"
  }
}

///|
pub fn RendererPresentationModel::label(
  self : RendererPresentationModel,
) -> String {
  match self {
    HostGpuSurface => "host-gpu-surface"
    WebCanvas => "web-canvas"
    CpuPixelFrame => "cpu-pixel-frame"
    ExternalSurface => "external-surface"
  }
}

///|
pub fn RendererSelection::native_default() -> RendererSelection {
  Backend(SkiaRasterNative)
}

///|
pub fn RendererSelection::web_default() -> RendererSelection {
  Backend(WebGpuWasm)
}

///|
pub fn RendererSelection::matches_backend(
  self : RendererSelection,
  backend : RendererBackendKind,
) -> Bool {
  match self {
    Default => false
    Backend(selected) => selected == backend
    Family(family) => backend.family() == family
  }
}

///|
pub fn RendererBackendKind::family(
  self : RendererBackendKind,
) -> RendererFamily {
  match self {
    NativeWgpu => Wgpu
    WebGpuWasm => WebGpu
    SkiaRasterNative | SkiaGpuNative => Skia
    SunRasterNative => Sun
    Canvas2DWasm => Canvas2D
    TerminalAnsiNative => Terminal
    NativeDirectGpu => DirectGpu
  }
}

///|
pub fn RendererDescriptor::new(
  backend~ : RendererBackendKind,
  family~ : RendererFamily,
  presentation~ : RendererPresentationModel,
  supported_targets~ : Array[RendererTarget],
  capabilities~ : Array[RendererBackendFeatureCapability],
  description~ : String = "",
) -> RendererDescriptor {
  {
    backend,
    family,
    presentation,
    supported_targets,
    capabilities,
    description,
  }
}

///|
pub fn RenderFrameInput::new(
  metrics~ : @core.SurfaceMetrics,
  commands~ : Array[@core.DrawCommand],
  damage~ : @core.DamageRegion = @core.DamageRegion::full(
    "legacy render frame input",
  ),
  clear_color~ : @core.Color? = None,
) -> RenderFrameInput {
  { metrics, commands, damage, clear_color, }
}

///|
pub fn RenderFrameResult::new(
  presented~ : Bool = true,
  queued~ : Bool = false,
  cache_hit_count~ : Int32 = 0,
  cache_miss_count~ : Int32 = 0,
  cache_update_count~ : Int32 = 0,
  cache_evict_count~ : Int32 = 0,
  diagnostics~ : Array[@diagnostics.DiagnosticEvent] = [],
) -> RenderFrameResult {
  {
    presented,
    queued,
    cache_hit_count,
    cache_miss_count,
    cache_update_count,
    cache_evict_count,
    diagnostics,
  }
}

///|
pub fn RenderPresentCompletion::new(
  token~ : FrameToken,
  submitted_at_ms~ : Double,
  completed_at_ms~ : Double,
  presented_at_ms~ : Double,
  status~ : RenderPresentStatus,
  gpu_context_generation~ : Int32,
) -> RenderPresentCompletion {
  {
    token,
    submitted_at_ms,
    completed_at_ms,
    presented_at_ms,
    status,
    gpu_context_generation,
  }
}

///|
pub fn RenderPresentCompletion::token(
  self : RenderPresentCompletion,
) -> FrameToken {
  self.token
}

///|
pub fn RenderPresentCompletion::submitted_at_ms(
  self : RenderPresentCompletion,
) -> Double {
  self.submitted_at_ms
}

///|
pub fn RenderPresentCompletion::completed_at_ms(
  self : RenderPresentCompletion,
) -> Double {
  self.completed_at_ms
}

///|
pub fn RenderPresentCompletion::presented_at_ms(
  self : RenderPresentCompletion,
) -> Double {
  self.presented_at_ms
}

///|
pub fn RenderPresentCompletion::status(
  self : RenderPresentCompletion,
) -> RenderPresentStatus {
  self.status
}

///|
pub fn RenderPresentCompletion::gpu_context_generation(
  self : RenderPresentCompletion,
) -> Int32 {
  self.gpu_context_generation
}

///|
pub fn WgpuSurfaceContract::new(
  source~ : WgpuSurfaceSourceKind,
  backend~ : RendererBackendKind,
  ready~ : Bool,
  description~ : String = "",
) -> WgpuSurfaceContract {
  { source, backend, ready, description, }
}

///|
#derive(Eq, Debug, ToJson)
pub struct RectBatch {
  priv rect : @core.Rect
  priv color : @core.Color
}

///|
pub extend RectBatch with Debug::{to_repr}

///|
pub extend RectBatch with Eq::{not_equal, equal}

///|
pub extend RectBatch with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub struct RectVertex {
  priv x : Double
  priv y : Double
  priv r : Double
  priv g : Double
  priv b : Double
  priv a : Double
}

///|
pub extend RectVertex with Debug::{to_repr}

///|
pub extend RectVertex with Eq::{not_equal, equal}

///|
pub extend RectVertex with ToJson::{to_json}

///|
pub fn RectBatch::new(rect~ : @core.Rect, color~ : @core.Color) -> RectBatch {
  { rect, color, }
}

///|
pub fn RectBatch::rect(self : RectBatch) -> @core.Rect {
  self.rect
}

///|
pub fn RectBatch::color(self : RectBatch) -> @core.Color {
  self.color
}

///|
pub fn RectVertex::x(self : RectVertex) -> Double {
  self.x
}

///|
pub fn RectVertex::y(self : RectVertex) -> Double {
  self.y
}

///|
pub fn RectVertex::r(self : RectVertex) -> Double {
  self.r
}

///|
pub fn RectVertex::g(self : RectVertex) -> Double {
  self.g
}

///|
pub fn RectVertex::b(self : RectVertex) -> Double {
  self.b
}

///|
pub fn RectVertex::a(self : RectVertex) -> Double {
  self.a
}

///|
pub fn collect_rect_batches(
  commands : Array[@core.DrawCommand],
) -> Array[RectBatch] {
  let batches : Array[RectBatch] = []
  for command in commands {
    match command {
      FillRect(rect, color) => batches.push({ rect, color, })
      FillRoundedRect(rounded, color) =>
        batches.push({ rect: rounded.rect, color, })
      StrokeRect(rect, color, width) =>
        append_stroke_rect_batches(batches, rect, color, width)
      StrokeRoundedRect(rounded, color, width) =>
        append_stroke_rect_batches(batches, rounded.rect, color, width)
      FillRoundedRectBrush(rounded, brush) =>
        batches.push({ rect: rounded.rect, color: brush_fallback_color(brush), })
      StrokeRoundedRectBrush(rounded, brush, width) =>
        append_stroke_rect_batches(
          batches,
          rounded.rect,
          brush_fallback_color(brush),
          width,
        )
      DrawShadow(shadow) => append_shadow_batches(batches, shadow)
      Clear(_)
      | DrawText(_)
      | DrawImage(_)
      | PushClip(_)
      | PopClip
      | PushRoundedClip(_)
      | PopRoundedClip
      | PushPathClip(_)
      | PopPathClip
      | PushTransform(_)
      | PopTransform
      | PushOpacity(_)
      | PopOpacity
      | PushLayer(_)
      | PopLayer
      | BeginRetainedLayer(_)
      | EndRetainedLayer(_)
      | PushFilter(_)
      | PopFilter
      | DrawPath(_)
      | DrawShaderEffect(_) => ()
    }
  }
  batches
}

///|
fn brush_fallback_color(brush : @core.Brush) -> @core.Color {
  match brush {
    Solid(color) => color
    LinearGradient(gradient) => gradient.start_color
    RadialGradient(gradient) => gradient.center_color
    StopsGradient(spec) => spec.edge_colors().0
  }
}

///|
fn append_shadow_batches(
  batches : Array[RectBatch],
  shadow : @core.ShadowSpec,
) -> Unit {
  let layers = 3
  for index in 0..<layers {
    let grow = shadow.spread +
      (index + 1).to_double() * shadow.blur_radius / 3.0
    let alpha = shadow.color.a / (index + 2).to_double()
    batches.push({
      rect: @core.Rect::new(
        x=shadow.rect.rect.origin.x + shadow.offset.x - grow,
        y=shadow.rect.rect.origin.y + shadow.offset.y - grow,
        width=shadow.rect.rect.size.width + grow * 2.0,
        height=shadow.rect.rect.size.height + grow * 2.0,
      ),
      color: @core.Color::rgba(
        r=shadow.color.r,
        g=shadow.color.g,
        b=shadow.color.b,
        a=alpha,
      ),
    })
  }
}

///|
fn append_stroke_rect_batches(
  batches : Array[RectBatch],
  rect : @core.Rect,
  color : @core.Color,
  width : Double,
) -> Unit {
  if width <= 0.0 || rect.size.width <= 0.0 || rect.size.height <= 0.0 {
    return
  }
  let stroke_width = clamp_stroke_width(width, rect)
  let x = rect.origin.x
  let y = rect.origin.y
  let w = rect.size.width
  let h = rect.size.height
  batches.push({
    rect: @core.Rect::new(x~, y~, width=w, height=stroke_width),
    color,
  })
  batches.push({
    rect: @core.Rect::new(
      x~,
      y=y + h - stroke_width,
      width=w,
      height=stroke_width,
    ),
    color,
  })
  if h > stroke_width * 2.0 {
    batches.push({
      rect: @core.Rect::new(
        x~,
        y=y + stroke_width,
        width=stroke_width,
        height=h - stroke_width * 2.0,
      ),
      color,
    })
    batches.push({
      rect: @core.Rect::new(
        x=x + w - stroke_width,
        y=y + stroke_width,
        width=stroke_width,
        height=h - stroke_width * 2.0,
      ),
      color,
    })
  }
}

///|
fn clamp_stroke_width(width : Double, rect : @core.Rect) -> Double {
  let max_width = rect.size.width.min(rect.size.height) / 2.0
  if width > max_width {
    max_width
  } else {
    width
  }
}

///|
pub fn rect_batches_to_vertices(
  batches : Array[RectBatch],
  size : @core.Size,
) -> Array[RectVertex] {
  let vertices : Array[RectVertex] = []
  for batch in batches {
    append_rect_vertices(vertices, batch, size)
  }
  vertices
}

///|
pub fn rect_vertices_to_bytes(vertices : Array[RectVertex]) -> Bytes {
  let out : Array[Byte] = []
  for vertex in vertices {
    push_f32le(out, vertex.x)
    push_f32le(out, vertex.y)
    push_f32le(out, vertex.r)
    push_f32le(out, vertex.g)
    push_f32le(out, vertex.b)
    push_f32le(out, vertex.a)
  }
  Bytes::from_array(out)
}

///|
pub fn first_clear_color(commands : Array[@core.DrawCommand]) -> @core.Color {
  let mut clear = @core.Color::white()
  let mut found = false
  for command in commands {
    if !found {
      match command {
        Clear(color) => {
          clear = color
          found = true
        }
        _ => ()
      }
    }
  }
  clear
}

///|
fn append_rect_vertices(
  vertices : Array[RectVertex],
  batch : RectBatch,
  size : @core.Size,
) -> Unit {
  let rect = batch.rect
  let color = batch.color
  let x0 = pixel_x_to_ndc(rect.origin.x, size.width)
  let x1 = pixel_x_to_ndc(rect.origin.x + rect.size.width, size.width)
  let y0 = pixel_y_to_ndc(rect.origin.y, size.height)
  let y1 = pixel_y_to_ndc(rect.origin.y + rect.size.height, size.height)
  push_vertex(vertices, x0, y0, color)
  push_vertex(vertices, x0, y1, color)
  push_vertex(vertices, x1, y1, color)
  push_vertex(vertices, x0, y0, color)
  push_vertex(vertices, x1, y1, color)
  push_vertex(vertices, x1, y0, color)
}

///|
fn push_vertex(
  vertices : Array[RectVertex],
  x : Double,
  y : Double,
  color : @core.Color,
) -> Unit {
  vertices.push({ x, y, r: color.r, g: color.g, b: color.b, a: color.a, })
}

///|
fn pixel_x_to_ndc(x : Double, width : Double) -> Double {
  if width <= 0.0 {
    -1.0
  } else {
    x / width * 2.0 - 1.0
  }
}

///|
fn pixel_y_to_ndc(y : Double, height : Double) -> Double {
  if height <= 0.0 {
    1.0
  } else {
    1.0 - y / height * 2.0
  }
}

///|
fn push_f32le(out : Array[Byte], value : Double) -> Unit {
  let bits : UInt32 = Float::from_double(value)
    .reinterpret_as_int()
    .reinterpret_as_uint()
  out.push((bits & 0xFF).to_byte())
  out.push(((bits >> 8) & 0xFF).to_byte())
  out.push(((bits >> 16) & 0xFF).to_byte())
  out.push(((bits >> 24) & 0xFF).to_byte())
}

///|
pub fn grow_capacity(required : UInt64) -> UInt64 {
  let mut capacity = 256UL
  while capacity < required {
    capacity = capacity * 2UL
  }
  capacity
}

///|
pub fn size_dim_to_uint(value : Double) -> UInt32 {
  if value < 1.0 {
    1U
  } else {
    value.to_int().reinterpret_as_uint()
  }
}
