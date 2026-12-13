///|
pub struct RendererPlatformViewCapability {
  priv draw_platform_view_pixels_fn : (
    Bytes,
    Int32,
    Int32,
    Int32,
    Double,
    Double,
    Double,
    Double,
  ) -> Unit
  priv set_platform_view_draw_fn_fn : ((() -> Unit)?) -> Unit
}

///|
pub struct RendererGpuRecoveryCapability {
  priv inject_context_loss_fn : () -> Unit
  priv gpu_recovery_count_fn : () -> Int32
  priv gpu_fallback_active_fn : () -> Bool
}

///|
/// Complete live renderer lifecycle for one host surface.
pub struct RendererSession {
  priv resize_fn : (@core.SurfaceMetrics) -> Unit
  priv render_frame_fn : (RenderFrameSubmission) -> RenderFrameResult
  priv drain_events_fn : () -> Array[RendererEvent]
  priv text_system_fn : () -> @core.TextSystem
  priv image_records_fn : () -> Array[ImageResourceRecord]
  priv apply_image_load_completion_fn : (ImageResourceLoadCompletion) -> Bool
  priv image_source : HostImageSource
  priv image_decoder : RendererImageDecoder?
  priv mut next_image_token : Int64
  priv image_pending : Map[String, RendererImageLoadToken]
  priv image_records_generation_fn : (() -> Int64)?
  priv mut image_records_generation_seen : Int64?
  priv mut image_events : Array[RendererEvent]
  priv mut image_completion_diagnostics : Array[@diagnostics.DiagnosticEvent]
  priv present_count_fn : () -> Int32
  priv reset_caches_fn : (() -> Unit)?
  priv recover_fn : (String) -> RecoveryResult
  priv dispose_fn : () -> Unit
  priv native_surface : NativeSurface?
  priv mut disposed : Bool
  priv platform_view : RendererPlatformViewCapability
  priv gpu_recovery : RendererGpuRecoveryCapability
  priv surface_damage : SurfaceDamageCapability
  priv partial_present : PartialPresentCapability
}

///|
pub fn RendererPlatformViewCapability::new(
  draw_platform_view_pixels~ : (
    Bytes,
    Int32,
    Int32,
    Int32,
    Double,
    Double,
    Double,
    Double,
  ) -> Unit = fn(_pixels, _w, _h, _s, _dx, _dy, _dw, _dh) {  },
  set_platform_view_draw_fn~ : ((() -> Unit)?) -> Unit = _fn => (),
) -> RendererPlatformViewCapability {
  {
    draw_platform_view_pixels_fn: draw_platform_view_pixels,
    set_platform_view_draw_fn_fn: set_platform_view_draw_fn,
  }
}

///|
pub fn RendererGpuRecoveryCapability::new(
  inject_context_loss~ : () -> Unit = () => (),
  gpu_recovery_count~ : () -> Int32 = () => 0,
  gpu_fallback_active~ : () -> Bool = () => false,
) -> RendererGpuRecoveryCapability {
  {
    inject_context_loss_fn: inject_context_loss,
    gpu_recovery_count_fn: gpu_recovery_count,
    gpu_fallback_active_fn: gpu_fallback_active,
  }
}

///|
pub fn RendererSession::new(
  resize~ : (@core.SurfaceMetrics) -> Unit,
  render_frame~ : (RenderFrameSubmission) -> RenderFrameResult,
  drain_events~ : (() -> Array[RendererEvent])? = None,
  text_system~ : () -> @core.TextSystem,
  present_count~ : () -> Int32 = () => 0,
  // Renderer-owned caches keyed by source path or font identity outlive a
  // dev-hot plugin swap. A session that can drop them exposes this so the
  // host can refresh same-path assets without rebuilding the renderer.
  reset_caches~ : (() -> Unit)? = None,
  // Not handed a recovery path is not the same as recovering: the old
  // `RecoverySucceeded` default reported a rebuild no renderer had performed.
  recover~ : (String) -> RecoveryResult = _ => {
    RecoveryFailed("renderer session was built without a recovery path")
  },
  dispose~ : () -> Unit = () => (),
  image_records~ : () -> Array[ImageResourceRecord] = () => [],
  // Optional generation callback over the records provider's state (an
  // `ImageResourceLifecycle::generation`, for example). While it returns
  // the same value frame over frame, `render_frame`/`drain_events` skip
  // the records pull and the pending dedup entirely. Unwired sessions
  // keep the always-scan behavior with a map-indexed dedup.
  image_records_generation~ : (() -> Int64)? = None,
  apply_image_load_completion~ : (ImageResourceLoadCompletion) -> Bool = _ => {
    false
  },
  image_source~ : HostImageSource = HostImageSource::unavailable(),
  image_decoder~ : RendererImageDecoder? = None,
  native_surface~ : NativeSurface? = None,
  platform_view~ : RendererPlatformViewCapability = RendererPlatformViewCapability::new(),
  gpu_recovery~ : RendererGpuRecoveryCapability = RendererGpuRecoveryCapability::new(),
  surface_damage~ : SurfaceDamageCapability = FullSurfaceOnly,
  // `SubRect` damage describes redraw retention, not presentation. A presenter
  // must declare damaged-rect presentation explicitly; the default refuses it.
  partial_present~ : PartialPresentCapability = Unsupported(
    "renderer session did not declare damaged-rect presentation",
  ),
) -> RendererSession {
  let drain_events_fn = match drain_events {
    Some(drain) => drain
    None => () => []
  }
  {
    resize_fn: resize,
    render_frame_fn: render_frame,
    drain_events_fn,
    text_system_fn: text_system,
    image_records_fn: image_records,
    apply_image_load_completion_fn: apply_image_load_completion,
    image_source,
    image_decoder,
    next_image_token: 1L,
    image_pending: Map([]),
    image_records_generation_fn: image_records_generation,
    image_records_generation_seen: None,
    image_events: [],
    image_completion_diagnostics: [],
    present_count_fn: present_count,
    reset_caches_fn: reset_caches,
    recover_fn: recover,
    dispose_fn: dispose,
    native_surface,
    disposed: false,
    platform_view,
    gpu_recovery,
    surface_damage,
    partial_present,
  }
}

///|
pub fn RendererSession::resize(
  self : RendererSession,
  metrics : @core.SurfaceMetrics,
) -> Unit {
  if !self.disposed {
    (self.resize_fn)(metrics)
  }
}

///|
pub fn RendererSession::render_frame(
  self : RendererSession,
  submission : RenderFrameSubmission,
) -> RenderFrameResult {
  if self.disposed {
    let diagnostics = self.take_image_completion_diagnostics()
    return RenderFrameResult::new(presented=false, diagnostics~)
  }
  let result = (self.render_frame_fn)(submission)
  self.queue_image_requests()
  let diagnostics = self.take_image_completion_diagnostics()
  render_frame_result_with_diagnostics(result, diagnostics)
}

///|
pub fn RendererSession::surface_damage_capability(
  self : RendererSession,
) -> SurfaceDamageCapability {
  self.surface_damage
}

///|
pub fn RendererSession::partial_present_capability(
  self : RendererSession,
) -> PartialPresentCapability {
  self.partial_present
}

///|
pub fn RendererSession::supports_partial_present(
  self : RendererSession,
) -> Bool {
  self.partial_present is DamagedRects
}

///|
pub fn RendererSession::drain_events(
  self : RendererSession,
) -> Array[RendererEvent] {
  if self.disposed {
    return []
  }
  self.queue_image_requests()
  let events = (self.drain_events_fn)()
  events.append(self.image_events)
  self.image_events = []
  events
}

///|
pub fn render_present_completion_is_presented(
  completion : RenderPresentCompletion,
) -> Bool {
  completion.status() is Presented
}

///|
pub fn render_present_completions_have_presented(
  completions : Array[RenderPresentCompletion],
) -> Bool {
  completions.any(render_present_completion_is_presented)
}

///|
pub fn render_present_completions_have_terminal(
  completions : Array[RenderPresentCompletion],
) -> Bool {
  completions.any(completion => {
    match completion.status() {
      Presented | Dropped | FallbackToRaster => true
      Recorded => false
    }
  })
}

///|
pub fn RendererSession::text_system(self : RendererSession) -> @core.TextSystem {
  (self.text_system_fn)()
}

///|
pub fn RendererSession::apply_image_load_completion(
  self : RendererSession,
  completion : RendererImageLoadCompletion,
) -> RendererImageCompletionResult {
  if self.disposed {
    self.queue_image_completion_diagnostic(
      source=completion.result().source,
      code="render.image.disposed_completion",
      message="renderer session disposed before the image completion was applied",
    )
    return Disposed
  }
  guard self.take_image_request(completion.token()) is Some(source) else {
    self.queue_image_completion_diagnostic(
      source=completion.result().source,
      code="render.image.stale_completion",
      message="image completion token is no longer pending",
    )
    return Stale
  }
  if source != completion.result().source {
    self.queue_image_completion_diagnostic(
      source=completion.result().source,
      code="render.image.stale_completion",
      message="image completion source does not match the pending request",
    )
    return Stale
  }
  Applied((self.apply_image_load_completion_fn)(completion.result()))
}

///|
pub fn RendererSession::image_diagnostics(
  self : RendererSession,
) -> RendererImageDiagnostics {
  RendererImageDiagnostics::new(
    records=(self.image_records_fn)(),
    pending_request_count=self.image_pending.length(),
  )
}

///|
pub fn RendererSession::present_count(self : RendererSession) -> Int32 {
  (self.present_count_fn)()
}

///|
/// Drop renderer caches that may still describe the previous plugin image.
/// The session also forgets in-flight image requests first, so a completion
/// from the old generation cannot repopulate a just-cleared image cache.
/// Returns whether the renderer supplied a reset path; clearing the session's
/// pending requests is still safe when it did not.
pub fn RendererSession::reset_caches(self : RendererSession) -> Bool {
  if self.disposed {
    return false
  }
  self.image_pending.clear()
  self.image_records_generation_seen = None
  self.image_events = []
  self.image_completion_diagnostics = []
  match self.reset_caches_fn {
    Some(reset) => {
      reset()
      true
    }
    None => false
  }
}

///|
pub fn RendererSession::recover(
  self : RendererSession,
  reason : String,
) -> RecoveryResult {
  if self.disposed {
    RecoveryFailed("renderer session is disposed")
  } else {
    (self.recover_fn)(reason)
  }
}

///|
pub fn RendererSession::inject_context_loss(self : RendererSession) -> Unit {
  if !self.disposed {
    (self.gpu_recovery.inject_context_loss_fn)()
  }
}

///|
pub fn RendererSession::gpu_recovery_count(self : RendererSession) -> Int32 {
  (self.gpu_recovery.gpu_recovery_count_fn)()
}

///|
pub fn RendererSession::gpu_fallback_active(self : RendererSession) -> Bool {
  (self.gpu_recovery.gpu_fallback_active_fn)()
}

///|
pub fn RendererSession::dispose(self : RendererSession) -> Unit {
  if !self.disposed {
    self.disposed = true
    self.image_pending.clear()
    self.image_records_generation_seen = None
    self.image_events = []
    self.image_completion_diagnostics = []
    (self.dispose_fn)()
    match self.native_surface {
      Some(surface) => surface.dispose()
      None => ()
    }
  }
}

///|
fn RendererSession::queue_image_completion_diagnostic(
  self : RendererSession,
  source~ : String,
  code~ : String,
  message~ : String,
) -> Unit {
  let image_source = image_completion_source_label(source)
  self.image_completion_diagnostics.push(
    @diagnostics.DiagnosticEvent::new(
      code~,
      severity=@diagnostics.DiagnosticSeverity::Info,
      domain=@diagnostics.DiagnosticDomain::Render,
      message=message + "; image_source=" + image_source,
      source="renderer-session",
      detail=Some("image_source=" + image_source),
    ),
  )
}

///|
fn RendererSession::take_image_completion_diagnostics(
  self : RendererSession,
) -> Array[@diagnostics.DiagnosticEvent] {
  let diagnostics = self.image_completion_diagnostics.copy()
  self.image_completion_diagnostics = []
  diagnostics
}

///|
fn image_completion_source_label(source : String) -> String {
  if source.has_prefix("data:") {
    let parts = source.split(",").to_array()
    if parts.length() > 0 {
      parts[0].to_owned() + " (inline payload omitted)"
    } else {
      "inline image payload omitted"
    }
  } else {
    source
  }
}

///|
fn render_frame_result_with_diagnostics(
  result : RenderFrameResult,
  diagnostics : Array[@diagnostics.DiagnosticEvent],
) -> RenderFrameResult {
  if diagnostics.is_empty() {
    return result
  }
  let merged = result.diagnostics.copy()
  merged.append(diagnostics)
  RenderFrameResult::new(
    presented=result.presented,
    queued=result.queued,
    cache_hit_count=result.cache_hit_count,
    cache_miss_count=result.cache_miss_count,
    cache_update_count=result.cache_update_count,
    cache_evict_count=result.cache_evict_count,
    diagnostics=merged,
  )
}

///|
pub fn RendererSession::draw_platform_view_pixels(
  self : RendererSession,
  pixels : Bytes,
  src_width : Int32,
  src_height : Int32,
  src_stride : Int32,
  dst_x : Double,
  dst_y : Double,
  dst_width : Double,
  dst_height : Double,
) -> Unit {
  (self.platform_view.draw_platform_view_pixels_fn)(
    pixels, src_width, src_height, src_stride, dst_x, dst_y, dst_width, dst_height,
  )
}

///|
pub fn RendererSession::set_platform_view_draw_fn(
  self : RendererSession,
  draw_fn : (() -> Unit)?,
) -> Unit {
  (self.platform_view.set_platform_view_draw_fn_fn)(draw_fn)
}

///|
fn RendererSession::queue_image_requests(self : RendererSession) -> Unit {
  guard self.image_decoder is Some(decoder) else { return }
  // Generation diff: when the records provider exposes a generation and
  // it has not advanced since the last scan, no record can have changed,
  // so the snapshot pull and the dedup scan are skipped entirely.
  match self.image_records_generation_fn {
    Some(generation_fn) => {
      let generation = generation_fn()
      if self.image_records_generation_seen == Some(generation) {
        return
      }
      self.scan_image_records(decoder)
      self.image_records_generation_seen = Some(generation)
    }
    None => self.scan_image_records(decoder)
  }
}

///|
/// One full pass over the records provider. The pending map makes the
/// dedup a constant-time lookup per record instead of a linear scan of
/// the pending requests.
fn RendererSession::scan_image_records(
  self : RendererSession,
  decoder : RendererImageDecoder,
) -> Unit {
  for record in (self.image_records_fn)() {
    if record.status == ImageLoading &&
      !self.image_pending.contains(record.source) {
      let token = RendererImageLoadToken::new(self.next_image_token)
      self.next_image_token = self.next_image_token + 1L
      self.image_pending[record.source] = token
      self.image_events.push(
        ImageLoadRequested(
          RendererImageLoadRequest::new(
            token~,
            source=record.source,
            image_source=self.image_source,
            decoder~,
          ),
        ),
      )
    }
  }
}

///|
fn RendererSession::take_image_request(
  self : RendererSession,
  token : RendererImageLoadToken,
) -> String? {
  let mut source : String? = None
  for candidate, pending_token in self.image_pending {
    if pending_token == token {
      source = Some(candidate)
      break
    }
  }
  match source {
    Some(source) => {
      ignore(self.image_pending.remove(source))
      // The record behind this token is leaving the pending set; drop
      // the cached generation so the next scan re-reads the provider
      // even if the renderer's apply path does not touch it.
      self.image_records_generation_seen = None
    }
    None => ()
  }
  source
}
