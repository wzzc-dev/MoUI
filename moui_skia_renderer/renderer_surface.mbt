///|
#derive(Eq, Debug)
pub struct SkiaPixelFrame {
  priv width : Int32
  priv height : Int32
  priv row_bytes : Int32
  priv scale_factor : Double
  priv pixels : Bytes
}

///|
pub extend SkiaPixelFrame with Debug::{to_repr}

///|
pub extend SkiaPixelFrame with Eq::{not_equal, equal}

///|
pub struct SkiaPresentTarget {
  priv description : String
  priv present : (SkiaPixelFrame) -> Bool
  priv supports_partial_present : Bool
  priv present_partial_fn : ((SkiaPixelFrame, Array[@core.Rect]) -> Bool)?
}

///|
/// Discriminator for which present path a `SkiaRasterRenderer` is wired to.
///
/// - `CpuPixelFrame`: the renderer reads pixels back via `Surface::read_pixels`
///   and hands a `SkiaPixelFrame` to the platform presenter. This is the only
///   path wired today on every platform and remains the default/test fallback
///   per ADR 0006.
/// - `HostGpuSurface`: the renderer is bound to a `HostGpuPresentTarget`. The
///   platform presenter owns a window-backed GPU surface (Metal drawable,
///   Vulkan swapchain, EGL surface, D3D12 swapchain) and Skia flushes the
///   drawable directly. `read_pixels` and the second CPU copy are skipped.
#derive(Eq, Debug, ToJson)
pub(all) enum SkiaPresentKind {
  CpuPixelFrame
  HostGpuSurface
}

///|
pub extend SkiaPresentKind with Debug::{to_repr}

///|
pub extend SkiaPresentKind with Eq::{not_equal, equal}

///|
pub extend SkiaPresentKind with ToJson::{to_json}

///|
/// Present target for the direct host-GPU-surface route. The presenter takes a
/// flushed `@skia_native.Surface` and lets the platform present its underlying
/// drawable (Metal `CAMetalDrawable`, `VkSwapchainKHR` image, `EGLSurface`
/// backbuffer, or D3D12 swapchain backbuffer). No `SkiaPixelFrame`, no `Bytes`,
/// no `CGImage`/`UIImage`/`NSImage`/`Bitmap`/`PixelMap` intermediate.
///
/// `HostGpuPresentTarget` is a sibling of `SkiaPresentTarget`; both are
/// accepted by `create_with_present_target_and_route`. A renderer is bound to
/// exactly one of them. When `gpu_target = Some(_)`, `target_kind()` returns
/// `HostGpuSurface` and the render loop bypasses `read_frame`.
///
/// `create_window_surface` is invoked lazily immediately before the first
/// render, after the native event loop can provide a drawable, and again on
/// each resize after attachment. It receives the `GpuContext` the renderer
/// created internally (via `create_gpu_context`) and the current surface
/// metrics, and returns a window-backed `Surface` (e.g. one wrapping a Metal
/// `CAMetalDrawable`'s `MTLTexture`). When it returns `None`, the renderer
/// raises `SurfaceUnavailable`. The constructor's offscreen GPU surface is a
/// typed placeholder only; no commands are recorded into it, so the first
/// rendered frame still goes directly to the host drawable with no readback.
///
/// `present_gpu` is invoked each frame after `flush_and_submit`. It receives
/// the same `GpuContext` and the flushed `Surface`. It returns the optional
/// `Surface` to use for the *next* frame. GPU backends whose Skia `Surface` is
/// bound to a per-frame drawable (Metal `CAMetalDrawable`, Vulkan swapchain
/// image) return a fresh `Surface`; backends that reuse the same `Surface`
/// (e.g. a long-lived `EGLSurface`/D3D12 swapchain backbuffer wrapped via
/// `SkSurfaces::WrapBackendSurface`) return `None` to keep the current one.
/// Returning `Some(surface)` causes the renderer to swap `self.surface` to
/// the returned value before the next frame.
pub struct HostGpuPresentTarget {
  priv description : String
  priv create_window_surface : (@skia_native.GpuContext?, @core.SurfaceMetrics) -> @skia_native.Surface?
  // Live-resize hook. Backends whose drawable is tied to the native window
  // (EGL/OHOS) must re-wrap the existing surface instead of creating a second
  // one for the same window; the default recreates via
  // `create_window_surface`, which is correct for per-drawable backends.
  priv resize_window_surface : (
    @skia_native.GpuContext?,
    @skia_native.Surface,
    @core.SurfaceMetrics,
  ) -> @skia_native.Surface?
  priv present_gpu : (@skia_native.GpuContext?, @skia_native.Surface) -> HostGpuPresentOutcome
}

///|
/// Outcome of a `HostGpuPresentTarget::present_gpu` call.
///
/// - `succeeded`: whether the platform presented the drawable successfully.
/// - `next_surface`: `Some(surface)` to swap the renderer's surface for the
///   next frame (per-drawable GPU backends); `None` to keep the current
///   surface (long-lived GPU backends).
pub(all) struct HostGpuPresentOutcome {
  priv succeeded : Bool
  priv next_surface : @skia_native.Surface?
}

///|
pub fn HostGpuPresentOutcome::new(
  succeeded~ : Bool,
  next_surface~ : @skia_native.Surface? = None,
) -> HostGpuPresentOutcome {
  { succeeded, next_surface, }
}

///|
pub fn HostGpuPresentOutcome::succeeded(self : HostGpuPresentOutcome) -> Bool {
  self.succeeded
}

///|
pub fn HostGpuPresentOutcome::next_surface(
  self : HostGpuPresentOutcome,
) -> @skia_native.Surface? {
  self.next_surface
}

///|
pub fn HostGpuPresentTarget::new(
  description~ : String,
  create_window_surface~ : (@skia_native.GpuContext?, @core.SurfaceMetrics) -> @skia_native.Surface?,
  present_gpu~ : (@skia_native.GpuContext?, @skia_native.Surface) -> HostGpuPresentOutcome,
) -> HostGpuPresentTarget {
  // Default live-resize behaviour: per-drawable backends (Metal, Direct3D,
  // Vulkan) rebuild the window surface at the new size.
  {
    description,
    create_window_surface,
    resize_window_surface: (context, _surface, metrics) => {
      create_window_surface(context, metrics)
    },
    present_gpu,
  }
}

///|
/// Constructor for backends whose drawable belongs to the native window and
/// therefore cannot be recreated on a live resize (EGL on HarmonyOS).
/// `resize_window_surface` receives the current surface so it can re-wrap the
/// existing native backing at the new size instead of creating a duplicate.
///
/// Package-private: only this renderer's binding factory needs the resize hook,
/// and `pkg.generated.mbti` has a line/declaration budget.
fn HostGpuPresentTarget::new_with_resize(
  description~ : String,
  create_window_surface~ : (@skia_native.GpuContext?, @core.SurfaceMetrics) -> @skia_native.Surface?,
  resize_window_surface~ : (
    @skia_native.GpuContext?,
    @skia_native.Surface,
    @core.SurfaceMetrics,
  ) -> @skia_native.Surface?,
  present_gpu~ : (@skia_native.GpuContext?, @skia_native.Surface) -> HostGpuPresentOutcome,
) -> HostGpuPresentTarget {
  { description, create_window_surface, resize_window_surface, present_gpu, }
}

///|
pub fn HostGpuPresentTarget::description(self : HostGpuPresentTarget) -> String {
  self.description
}

///|
/// `SkiaSurfaceRoute` is renderer-local because it names concrete graphics
/// APIs that must not cross the root `moui/render` boundary.

///|
priv struct SkiaRasterSurfacePreflight {
  physical_width : Int32
  physical_height : Int32
  target_ready : Bool
  frame_ready : Bool
  finalization_ready : Bool
  submission_ready : Bool
  resource_count : Int32
  cacheable_resource_count : Int32
  uncacheable_resource_count : Int32
  gpu_backed_resource_count : Int32
  surface_resource_count : Int32
  byte_size : Int64
}

///|
fn SkiaRasterSurfacePreflight::summary(
  self : SkiaRasterSurfacePreflight,
) -> String {
  let dimensions_ready = self.physical_width > 0 && self.physical_height > 0
  let ready = dimensions_ready &&
    self.target_ready &&
    self.frame_ready &&
    self.finalization_ready &&
    self.submission_ready &&
    self.resource_count ==
    self.cacheable_resource_count + self.uncacheable_resource_count &&
    self.surface_resource_count > 0 &&
    self.gpu_backed_resource_count == 0 &&
    self.byte_size > 0L
  if ready {
    "SurfaceTargetDescriptor finalization preflight ready"
  } else {
    "SurfaceTargetDescriptor finalization preflight pending"
  }
}

///|
fn skia_gpu_context_status_label(
  status : @skia_native.SkiaGpuContextSupportStatus,
) -> String {
  match status {
    SkiaGpuContextAvailable => "available"
    SkiaGpuContextSkiaUnavailable => "skia-unavailable"
    SkiaGpuContextAnonymous => "anonymous"
    SkiaGpuContextMockUnsupported => "mock-unsupported"
    SkiaGpuContextBackendUnsupported => "backend-unsupported"
    SkiaGpuContextMetalOptInDisabled => "metal-opt-in-disabled"
    SkiaGpuContextMetalHeadersUnavailable => "metal-headers-unavailable"
    SkiaGpuContextMetalRuntimeUnavailable => "metal-runtime-unavailable"
    SkiaGpuContextDirect3DOptInDisabled => "direct3d-opt-in-disabled"
    SkiaGpuContextDirect3DHeadersUnavailable => "direct3d-headers-unavailable"
    SkiaGpuContextDirect3DRuntimeUnavailable => "direct3d-runtime-unavailable"
    SkiaGpuContextVulkanOptInDisabled => "vulkan-opt-in-disabled"
    SkiaGpuContextVulkanHeadersUnavailable => "vulkan-headers-unavailable"
    SkiaGpuContextVulkanRuntimeUnavailable => "vulkan-runtime-unavailable"
    SkiaGpuContextEglOptInDisabled => "egl-opt-in-disabled"
    SkiaGpuContextEglHeadersUnavailable => "egl-headers-unavailable"
    SkiaGpuContextEglRuntimeUnavailable => "egl-runtime-unavailable"
  }
}

///|
pub fn skia_gpu_metal_preflight_summary() -> String {
  let context = @moui_skia.GpuContextDescriptor::metal(
    b"moui-render-skia-metal-preflight",
  )
  let target = @moui_skia.SurfaceTargetDescriptor::gpu_n32_premul(
    @moui_skia.ISize::new(1, 1),
    gpu_context_key=Some(context.resource_key()),
  )
  let plan = target.resource_plan()
  let target_plan_ready = target.has_gpu_context() &&
    plan.count_kind(GpuSurfaceResource) == 1 &&
    plan.count_kind(GpuContextResource) == 1 &&
    plan.gpu_backed_count == 2
  let status = @skia_native.Surface::gpu_context_support_status(context)
  let target_label = if target_plan_ready {
    "target-plan-ready"
  } else {
    "target-plan-pending"
  }
  let surface_label = if status.is_available() {
    "explicit-offscreen-surface-api-ready"
  } else {
    "explicit-offscreen-surface-api-pending"
  }
  "Metal GPU opt-in preflight: context=\{skia_gpu_context_status_label(status)}; \{target_label}; \{surface_label}; window-present=pending"
}

///|
pub fn SkiaPresentTarget::new(
  description~ : String,
  present~ : (SkiaPixelFrame) -> Bool,
  supports_partial_present~ : Bool = false,
  present_partial~ : ((SkiaPixelFrame, Array[@core.Rect]) -> Bool)? = None,
) -> SkiaPresentTarget {
  let partial_supported = supports_partial_present && present_partial is Some(_)
  {
    description,
    present,
    supports_partial_present: partial_supported,
    present_partial_fn: present_partial,
  }
}

///|
pub fn SkiaPixelFrame::width(self : SkiaPixelFrame) -> Int32 {
  self.width
}

///|
pub fn SkiaPixelFrame::height(self : SkiaPixelFrame) -> Int32 {
  self.height
}

///|
pub fn SkiaPixelFrame::row_bytes(self : SkiaPixelFrame) -> Int32 {
  self.row_bytes
}

///|
pub fn SkiaPixelFrame::scale_factor(self : SkiaPixelFrame) -> Double {
  self.scale_factor
}

///|
pub fn SkiaPixelFrame::pixels(self : SkiaPixelFrame) -> Bytes {
  self.pixels
}

///|
fn SkiaPresentTarget::supports_partial_present(
  self : SkiaPresentTarget,
) -> Bool {
  self.supports_partial_present
}

///|
fn SkiaPresentTarget::present_partial(
  self : SkiaPresentTarget,
  frame : SkiaPixelFrame,
  rects : Array[@core.Rect],
) -> Bool {
  if !self.supports_partial_present {
    return false
  }
  if rects.is_empty() {
    return true
  }
  match self.present_partial_fn {
    Some(present) => present(frame, rects)
    None => false
  }
}

///|
/// Adapt a live Skia renderer to the renderer-neutral host lifecycle.
pub fn SkiaRasterRenderer::to_renderer_session(
  self : SkiaRasterRenderer,
  image_source~ : @render.HostImageSource = @render.HostImageSource::unavailable(),
  image_decoder~ : @render.RendererImageDecoder? = None,
  native_surface~ : @render.NativeSurface? = None,
) -> @render.RendererSession {
  self.to_renderer_session_with_presented_hook(
    image_source~,
    image_decoder~,
    native_surface~,
  )
}

///|
fn SkiaRasterRenderer::to_renderer_session_with_presented_hook(
  self : SkiaRasterRenderer,
  image_source~ : @render.HostImageSource = @render.HostImageSource::unavailable(),
  image_decoder~ : @render.RendererImageDecoder? = None,
  native_surface~ : @render.NativeSurface? = None,
  on_presented~ : (SkiaRasterRenderer) -> Unit = _renderer => (),
) -> @render.RendererSession {
  let partial_present = self.partial_present_capability()
  let surface_damage = if partial_present is @render.DamagedRects {
    self.surface_damage
  } else {
    @render.FullSurfaceOnly
  }
  @render.RendererSession::new(
    resize=metrics => {
      match native_surface {
        Some(surface) => surface.resize(metrics)
        None => ()
      }
      self.resize(metrics) catch {
        err => println("error resizing Skia renderer: \{err.message()}")
      }
    },
    render_frame=submission => {
      let result = self.render_frame(submission.frame())
      if result.presented {
        on_presented(self)
      }
      result
    },
    text_system=() => self.text_system(),
    present_count=() => self.present_count(),
    reset_caches=Some(() => self.reset_host_caches()),
    recover=_reason => FallbackToCpu,
    dispose=() => self.dispose(),
    image_records=() => self.image_resources(),
    image_records_generation=Some(() => self.image_lifecycle.generation()),
    apply_image_load_completion=completion => {
      self.apply_image_resource_load_completion(completion)
    },
    image_source~,
    image_decoder~,
    surface_damage~,
    partial_present~,
    platform_view=@render.RendererPlatformViewCapability::new(
      draw_platform_view_pixels=fn(
        pixels,
        src_width,
        src_height,
        src_stride,
        dst_x,
        dst_y,
        dst_width,
        dst_height,
      ) {
        self.draw_platform_view_pixels(
          pixels, src_width, src_height, src_stride, dst_x, dst_y, dst_width, dst_height,
        )
      },
      set_platform_view_draw_fn=draw_fn => {
        self.set_platform_view_draw_fn(draw_fn)
      },
    ),
    native_surface~,
  )
}

///|
fn create_gpu_context(
  surface_route : SkiaSurfaceRoute,
) -> @skia_native.GpuContext? raise SkiaRendererError {
  match surface_route {
    RasterSurfaceRoute => None
    MetalGpuSurfaceRoute => {
      let descriptor = @moui_skia.GpuContextDescriptor::metal(
        b"moui-render-skia-metal-gpu",
      )
      match @skia_native.GpuContext::metal(descriptor) {
        Some(context) => Some(context)
        None => {
          let status = @skia_native.Surface::gpu_context_support_status(
            descriptor,
          )
          raise GpuContextUnavailable(skia_gpu_context_status_label(status))
        }
      }
    }
    Direct3DGpuSurfaceRoute => {
      let descriptor = @moui_skia.GpuContextDescriptor::direct3d12(
        b"moui-render-skia-direct3d-gpu",
      )
      match @skia_native.GpuContext::direct3d12(descriptor) {
        Some(context) => Some(context)
        None => {
          let status = @skia_native.Surface::gpu_context_support_status(
            descriptor,
          )
          raise GpuContextUnavailable(skia_gpu_context_status_label(status))
        }
      }
    }
    VulkanGpuSurfaceRoute => {
      let descriptor = @moui_skia.GpuContextDescriptor::vulkan(
        b"moui-render-skia-vulkan-gpu",
      )
      match @skia_native.GpuContext::vulkan(descriptor) {
        Some(context) => Some(context)
        None => {
          let status = @skia_native.Surface::gpu_context_support_status(
            descriptor,
          )
          raise GpuContextUnavailable(skia_gpu_context_status_label(status))
        }
      }
    }
    EglGpuSurfaceRoute => {
      let descriptor = @moui_skia.GpuContextDescriptor::opengl(
        b"moui-render-skia-egl-gpu",
      )
      match @skia_native.GpuContext::egl(descriptor) {
        Some(context) => Some(context)
        None => {
          let status = @skia_native.Surface::gpu_context_support_status(
            descriptor,
          )
          raise GpuContextUnavailable(skia_gpu_context_status_label(status))
        }
      }
    }
  }
}

///|
fn create_surface(
  metrics : @core.SurfaceMetrics,
  surface_route : SkiaSurfaceRoute,
  gpu_context : @skia_native.GpuContext?,
) -> @skia_native.Surface raise SkiaRendererError {
  let target = skia_surface_target(metrics, surface_route, gpu_context)
  match surface_route {
    RasterSurfaceRoute =>
      match @skia_native.Surface::for_target(target) {
        Some(surface) => surface
        None => raise SurfaceUnavailable
      }
    MetalGpuSurfaceRoute =>
      match gpu_context {
        None => raise GpuContextUnavailable("missing-metal-gpu-context")
        Some(gpu_context) =>
          match
            @skia_native.Surface::for_target_with_gpu_context(
              target, gpu_context,
            ) {
            Some(surface) => surface
            None => raise SurfaceUnavailable
          }
      }
    Direct3DGpuSurfaceRoute =>
      match gpu_context {
        None => raise GpuContextUnavailable("missing-direct3d-gpu-context")
        Some(gpu_context) =>
          match
            @skia_native.Surface::for_target_with_gpu_context(
              target, gpu_context,
            ) {
            Some(surface) => surface
            None => raise SurfaceUnavailable
          }
      }
    VulkanGpuSurfaceRoute =>
      match gpu_context {
        None => raise GpuContextUnavailable("missing-vulkan-gpu-context")
        Some(gpu_context) =>
          match
            @skia_native.Surface::for_target_with_gpu_context(
              target, gpu_context,
            ) {
            Some(surface) => surface
            None => raise SurfaceUnavailable
          }
      }
    EglGpuSurfaceRoute =>
      match gpu_context {
        None => raise GpuContextUnavailable("missing-egl-gpu-context")
        Some(gpu_context) =>
          match
            @skia_native.Surface::for_target_with_gpu_context(
              target, gpu_context,
            ) {
            Some(surface) => surface
            None => raise SurfaceUnavailable
          }
      }
  }
}

///|
fn skia_surface_target(
  metrics : @core.SurfaceMetrics,
  surface_route : SkiaSurfaceRoute,
  gpu_context : @skia_native.GpuContext?,
) -> @moui_skia.SurfaceTargetDescriptor {
  let size = @moui_skia.ISize::new(
    skia_dim_to_int(metrics.physical_size.width),
    skia_dim_to_int(metrics.physical_size.height),
  )
  skia_surface_target_for_physical_size(size, surface_route, gpu_context)
}

///|
fn skia_surface_target_for_physical_size(
  size : @moui_skia.ISize,
  surface_route : SkiaSurfaceRoute,
  gpu_context : @skia_native.GpuContext?,
) -> @moui_skia.SurfaceTargetDescriptor {
  match surface_route {
    RasterSurfaceRoute =>
      @moui_skia.SurfaceTargetDescriptor::raster_n32_premul(size)
    MetalGpuSurfaceRoute =>
      @moui_skia.SurfaceTargetDescriptor::gpu_n32_premul(
        size,
        gpu_context_key=match gpu_context {
          Some(gpu_context) => Some(gpu_context.resource_key())
          None => None
        },
      )
    Direct3DGpuSurfaceRoute =>
      @moui_skia.SurfaceTargetDescriptor::gpu_n32_premul(
        size,
        gpu_context_key=match gpu_context {
          Some(gpu_context) => Some(gpu_context.resource_key())
          None => None
        },
      )
    VulkanGpuSurfaceRoute =>
      @moui_skia.SurfaceTargetDescriptor::gpu_n32_premul(
        size,
        gpu_context_key=match gpu_context {
          Some(gpu_context) => Some(gpu_context.resource_key())
          None => None
        },
      )
    EglGpuSurfaceRoute =>
      @moui_skia.SurfaceTargetDescriptor::gpu_n32_premul(
        size,
        gpu_context_key=match gpu_context {
          Some(gpu_context) => Some(gpu_context.resource_key())
          None => None
        },
      )
  }
}

///|
fn skia_raster_surface_target(
  metrics : @core.SurfaceMetrics,
) -> @moui_skia.SurfaceTargetDescriptor {
  @moui_skia.SurfaceTargetDescriptor::raster_n32_premul(
    @moui_skia.ISize::new(
      skia_dim_to_int(metrics.physical_size.width),
      skia_dim_to_int(metrics.physical_size.height),
    ),
  )
}

///|
fn raster_surface_preflight(
  metrics : @core.SurfaceMetrics,
) -> SkiaRasterSurfacePreflight {
  let target = skia_raster_surface_target(metrics)
  let command_list = @moui_skia.RenderCommandList::for_target(target).clear(
    @moui_skia.Color::transparent(),
  )
  let frame = command_list.frame_descriptor(target)
  let finalization = frame.finalization_descriptor()
  let submission = frame.submission_descriptor()
  let resource_plan = finalization.resource_plan
  {
    physical_width: target.dimensions().width,
    physical_height: target.dimensions().height,
    target_ready: !target.resource_key().is_empty(),
    frame_ready: frame.is_ready(),
    finalization_ready: finalization.is_ready(),
    submission_ready: submission.is_ready(),
    resource_count: resource_plan.length(),
    cacheable_resource_count: resource_plan.cacheable_count,
    uncacheable_resource_count: resource_plan.uncacheable_count,
    gpu_backed_resource_count: resource_plan.gpu_backed_count,
    surface_resource_count: resource_plan.count_kind(SurfaceResource),
    byte_size: resource_plan.byte_size,
  }
}

///|
pub fn SkiaRasterRenderer::resize(
  self : SkiaRasterRenderer,
  metrics : @core.SurfaceMetrics,
) -> Unit raise SkiaRendererError {
  // Skip no-op resizes that the host emits redundantly during layout
  // (e.g. duplicate SurfaceResized from viewFrameDidChange + windowDidResize).
  if self.metrics == metrics {
    return
  }
  let previous = self.metrics
  self.metrics = metrics
  // A resized raster surface starts with no valid pixels. The next frame must
  // fully initialize it even if the runtime only reports a small dirty rect.
  self.surface_initialized = false
  // A backing surface is tied to the physical drawable dimensions and scale.
  // Never carry pixels across a resize; the next frame must rebuild it.
  self.invalidate_gpu_backing_surface()
  self.surface = match self.gpu_target {
    Some(gpu_target) =>
      if self.gpu_surface_attached {
        let resized = (gpu_target.resize_window_surface)(
          self.gpu_context,
          self.surface,
          metrics,
        )
        match resized {
          Some(surface) => surface
          // Keep the current surface when the host cannot produce a resized
          // window surface. Mark the attachment stale so the next frame retries
          // acquisition instead of rendering into the old-size drawable.
          None => {
            self.gpu_surface_attached = false
            self.surface
          }
        }
      } else {
        self.gpu_surface_attached = false
        create_surface(metrics, self.surface_route, self.gpu_context)
      }
    None => create_surface(metrics, self.surface_route, self.gpu_context)
  }
  // Preserve cached layers during live resize. Clearing the entire cache on
  // every intermediate pixel forces a full raster of even static content
  // (e.g. floating button) each frame. Only flush when the surface grows
  // substantially or the scale factor changes – the cache key already
  // invalidates entries whose physical size no longer matches.
  let delta_w = (metrics.physical_size.width - previous.physical_size.width).abs()
  let delta_h = (metrics.physical_size.height - previous.physical_size.height).abs()
  let scale_changed = metrics.scale_factor != previous.scale_factor
  let large_resize = delta_w > 64.0 || delta_h > 64.0
  if scale_changed || large_resize {
    self.clear_layer_cache()
  }
}

///|
fn SkiaRasterRenderer::ensure_gpu_window_surface(
  self : SkiaRasterRenderer,
) -> Unit raise SkiaRendererError {
  if self.gpu_surface_attached {
    return
  }
  match self.gpu_target {
    Some(gpu_target) =>
      match (gpu_target.create_window_surface)(self.gpu_context, self.metrics) {
        Some(surface) => {
          self.surface = surface
          self.gpu_surface_attached = true
        }
        None => raise SurfaceUnavailable
      }
    None => self.gpu_surface_attached = true
  }
}

///|
pub fn SkiaRasterRenderer::surface_route(
  self : SkiaRasterRenderer,
) -> SkiaSurfaceRoute {
  self.surface_route
}

///|
pub fn SkiaRasterRenderer::surface_is_gpu(self : SkiaRasterRenderer) -> Bool {
  self.surface.descriptor().is_gpu()
}

///|
/// Returns which present path the renderer is bound to. `CpuPixelFrame` reads
/// pixels back via `Surface::read_pixels` and hands a `SkiaPixelFrame` to the
/// platform presenter; `HostGpuSurface` lets the platform present a
/// window-backed GPU drawable directly with no CPU readback.
pub fn SkiaRasterRenderer::target_kind(
  self : SkiaRasterRenderer,
) -> SkiaPresentKind {
  match self.gpu_target {
    Some(_) => HostGpuSurface
    None => CpuPixelFrame
  }
}

///|
/// Returns the bound `HostGpuPresentTarget` when the renderer is on the direct
/// GPU present path. Returns `None` for the legacy CPU pixel-frame route.
pub fn SkiaRasterRenderer::gpu_target(
  self : SkiaRasterRenderer,
) -> HostGpuPresentTarget? {
  self.gpu_target
}

///|
pub fn SkiaRasterRenderer::surface_diagnostic_summary(
  self : SkiaRasterRenderer,
) -> String {
  let context = match self.gpu_context {
    Some(gpu_context) =>
      skia_gpu_context_status_label(gpu_context.support_status())
    None => "none"
  }
  let gpu_surface = if self.surface_is_gpu() { "true" } else { "false" }
  let present_kind = match self.target_kind() {
    CpuPixelFrame => "cpu-pixel-frame"
    HostGpuSurface => "host-gpu-surface"
  }
  "surface_route=\{self.surface_route.label()}; surface_gpu=\{gpu_surface}; gpu_context=\{context}; present_kind=\{present_kind}; dimensions=\{self.surface.width()}x\{self.surface.height()}"
}

///|
fn SkiaRasterRenderer::read_frame(
  self : SkiaRasterRenderer,
) -> SkiaPixelFrame raise SkiaRendererError {
  match self.surface.read_pixels() {
    Some(pixmap) =>
      {
        width: pixmap.width(),
        height: pixmap.height(),
        row_bytes: pixmap.row_bytes(),
        scale_factor: self.metrics.scale_factor,
        pixels: pixmap.pixels,
      }
    None => raise ReadPixelsUnavailable
  }
}

///|
priv struct SkiaPartialReadRect {
  bounds : @moui_skia.IRect
}

///|
/// Map one logical damage rect to a conservative physical-pixel rectangle.
/// The left/top edges round outward with floor and the right/bottom edges with
/// ceil, so fractional HiDPI damage never misses a touched pixel. Rectangles
/// fully outside the surface are dropped.
fn skia_partial_physical_rect(
  rect : @core.Rect,
  width~ : Int32,
  height~ : Int32,
  scale_factor~ : Double,
) -> SkiaPartialReadRect? {
  if width <= 0 || height <= 0 || !(scale_factor > 0.0) {
    return None
  }
  let left = (rect.origin.x * scale_factor)
    .floor()
    .to_int()
    .clamp(min=0, max=width)
  let top = (rect.origin.y * scale_factor)
    .floor()
    .to_int()
    .clamp(min=0, max=height)
  let right = (rect.max_x() * scale_factor)
    .ceil()
    .to_int()
    .clamp(min=0, max=width)
  let bottom = (rect.max_y() * scale_factor)
    .ceil()
    .to_int()
    .clamp(min=0, max=height)
  if right <= left || bottom <= top {
    None
  } else {
    Some({ bounds: @moui_skia.IRect::new(left, top, right, bottom), })
  }
}

///|
fn SkiaRasterRenderer::partial_physical_rects(
  self : SkiaRasterRenderer,
  rects : Array[@core.Rect],
) -> Array[SkiaPartialReadRect] {
  let width = self.surface.width()
  let height = self.surface.height()
  let result : Array[SkiaPartialReadRect] = []
  for rect in rects {
    match
      skia_partial_physical_rect(
        rect,
        width~,
        height~,
        scale_factor=self.metrics.scale_factor,
      ) {
      Some(mapped) => result.push(mapped)
      None => ()
    }
  }
  result
}

///|
/// Read only the damaged physical rectangles and concatenate their tightly
/// packed rows in input order. `row_bytes` is zero because the shared partial
/// present contract defines the stride from each rectangle's width.
fn SkiaRasterRenderer::read_partial_frame(
  self : SkiaRasterRenderer,
  damage_rects : Array[@core.Rect],
) -> (SkiaPixelFrame, Array[@core.Rect])? {
  let mapped = self.partial_physical_rects(damage_rects)
  if mapped.is_empty() {
    return None
  }
  let mut total_bytes : Int64 = 0L
  for rect in mapped {
    let row_bytes = rect.bounds.width_64() * 4L
    let rect_bytes = row_bytes * rect.bounds.height_64()
    if rect_bytes <= 0L {
      return None
    }
    total_bytes = total_bytes + rect_bytes
  }
  if total_bytes > 2_147_483_647L {
    return None
  }
  let packed : FixedArray[Byte] = FixedArray::make(total_bytes.to_int(), 0)
  let physical_rects : Array[@core.Rect] = []
  let mut offset = 0
  for rect in mapped {
    let bounds = rect.bounds
    let row_bytes = bounds.width() * 4
    match self.surface.read_pixels(bounds~) {
      Some(pixmap) =>
        for row in 0..<bounds.height() {
          packed.blit_from_bytes(
            offset + row * row_bytes,
            pixmap.pixels,
            row * pixmap.row_bytes(),
            row_bytes,
          )
        }
      None => return None
    }
    physical_rects.push(
      @core.Rect::new(
        x=bounds.left().to_double(),
        y=bounds.top().to_double(),
        width=bounds.width().to_double(),
        height=bounds.height().to_double(),
      ),
    )
    offset = offset + row_bytes * bounds.height()
  }
  let frame = {
    width: self.surface.width(),
    height: self.surface.height(),
    row_bytes: 0,
    scale_factor: self.metrics.scale_factor,
    pixels: packed.unsafe_reinterpret_as_bytes(),
  }
  Some((frame, physical_rects))
}
