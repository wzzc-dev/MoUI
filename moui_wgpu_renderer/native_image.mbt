///|
priv struct ImageVertex {
  x : Double
  y : Double
  u : Double
  v : Double
  opacity : Double
}

///|
priv struct NativeImagePlacement {
  frame : @core.Rect
  u0 : Double
  v0 : Double
  u1 : Double
  v1 : Double
}

///|
priv struct NativeDecodedImage {
  width : Int32
  height : Int32
  data : Bytes
}

///|
priv struct NativeImageDiagnosticRecord {
  source : String
  event : @diagnostics.DiagnosticEvent
}

///|
priv struct NativeImageResource {
  width : Int32
  height : Int32
  texture : @wgpu_mbt.Texture
  view : @wgpu_mbt.TextureView
  bind_group : @wgpu_mbt.BindGroup
}

///|
fn calculate_image_placement(
  frame : @core.Rect,
  image_size : @core.Size,
  fit : @core.ImageFit,
) -> NativeImagePlacement {
  if image_size.width <= 0.0 ||
    image_size.height <= 0.0 ||
    frame.size.width <= 0.0 ||
    frame.size.height <= 0.0 {
    return { frame, u0: 0.0, v0: 0.0, u1: 1.0, v1: 1.0, }
  }
  let image_ratio = image_size.width / image_size.height
  let frame_ratio = frame.size.width / frame.size.height

  match fit {
    Stretch => { frame, u0: 0.0, v0: 0.0, u1: 1.0, v1: 1.0, }
    ScaleDown =>
      if image_size.width <= frame.size.width &&
        image_size.height <= frame.size.height {
        {
          frame: @core.Rect::new(
            x=frame.origin.x + (frame.size.width - image_size.width) / 2.0,
            y=frame.origin.y + (frame.size.height - image_size.height) / 2.0,
            width=image_size.width,
            height=image_size.height,
          ),
          u0: 0.0,
          v0: 0.0,
          u1: 1.0,
          v1: 1.0,
        }
      } else {
        contain_image_placement(frame, image_ratio, frame_ratio)
      }
    FitWidth => fit_width_image_placement(frame, image_ratio)
    FitHeight => fit_height_image_placement(frame, image_ratio)
    Contain => contain_image_placement(frame, image_ratio, frame_ratio)
    Cover =>
      if image_ratio > frame_ratio {
        let visible = frame_ratio / image_ratio
        let inset = (1.0 - visible) / 2.0
        { frame, u0: inset, v0: 0.0, u1: 1.0 - inset, v1: 1.0, }
      } else {
        let visible = image_ratio / frame_ratio
        let inset = (1.0 - visible) / 2.0
        { frame, u0: 0.0, v0: inset, u1: 1.0, v1: 1.0 - inset, }
      }
  }
}

///|
fn fit_width_image_placement(
  frame : @core.Rect,
  image_ratio : Double,
) -> NativeImagePlacement {
  let scaled_height = frame.size.width / image_ratio
  if scaled_height <= frame.size.height {
    {
      frame: @core.Rect::new(
        x=frame.origin.x,
        y=frame.origin.y + (frame.size.height - scaled_height) / 2.0,
        width=frame.size.width,
        height=scaled_height,
      ),
      u0: 0.0,
      v0: 0.0,
      u1: 1.0,
      v1: 1.0,
    }
  } else {
    let visible = frame.size.height / scaled_height
    let inset = (1.0 - visible) / 2.0
    { frame, u0: 0.0, v0: inset, u1: 1.0, v1: 1.0 - inset, }
  }
}

///|
fn fit_height_image_placement(
  frame : @core.Rect,
  image_ratio : Double,
) -> NativeImagePlacement {
  let scaled_width = frame.size.height * image_ratio
  if scaled_width <= frame.size.width {
    {
      frame: @core.Rect::new(
        x=frame.origin.x + (frame.size.width - scaled_width) / 2.0,
        y=frame.origin.y,
        width=scaled_width,
        height=frame.size.height,
      ),
      u0: 0.0,
      v0: 0.0,
      u1: 1.0,
      v1: 1.0,
    }
  } else {
    let visible = frame.size.width / scaled_width
    let inset = (1.0 - visible) / 2.0
    { frame, u0: inset, v0: 0.0, u1: 1.0 - inset, v1: 1.0, }
  }
}

///|
fn contain_image_placement(
  frame : @core.Rect,
  image_ratio : Double,
  frame_ratio : Double,
) -> NativeImagePlacement {
  if image_ratio > frame_ratio {
    let scaled_height = frame.size.width / image_ratio
    let offset_y = (frame.size.height - scaled_height) / 2.0
    {
      frame: @core.Rect::new(
        x=frame.origin.x,
        y=frame.origin.y + offset_y,
        width=frame.size.width,
        height=scaled_height,
      ),
      u0: 0.0,
      v0: 0.0,
      u1: 1.0,
      v1: 1.0,
    }
  } else {
    let scaled_width = frame.size.height * image_ratio
    let offset_x = (frame.size.width - scaled_width) / 2.0
    {
      frame: @core.Rect::new(
        x=frame.origin.x + offset_x,
        y=frame.origin.y,
        width=scaled_width,
        height=frame.size.height,
      ),
      u0: 0.0,
      v0: 0.0,
      u1: 1.0,
      v1: 1.0,
    }
  }
}

///|
fn generate_image_vertices(
  frame : @core.Rect,
  transform : @core.Transform2D,
  u0 : Double,
  v0 : Double,
  u1 : Double,
  v1 : Double,
  opacity : Double,
  screen_size : @core.Size,
) -> Array[ImageVertex] {
  let x0 = frame.origin.x
  let y0 = frame.origin.y
  let x1 = frame.origin.x + frame.size.width
  let y1 = frame.origin.y + frame.size.height

  let vertices : Array[ImageVertex] = []

  push_image_vertex(vertices, transform, x0, y0, u0, v0, opacity, screen_size)
  push_image_vertex(vertices, transform, x0, y1, u0, v1, opacity, screen_size)
  push_image_vertex(vertices, transform, x1, y1, u1, v1, opacity, screen_size)
  push_image_vertex(vertices, transform, x0, y0, u0, v0, opacity, screen_size)
  push_image_vertex(vertices, transform, x1, y1, u1, v1, opacity, screen_size)
  push_image_vertex(vertices, transform, x1, y0, u1, v0, opacity, screen_size)

  vertices
}

///|
fn push_image_vertex(
  vertices : Array[ImageVertex],
  transform : @core.Transform2D,
  x : Double,
  y : Double,
  u : Double,
  v : Double,
  opacity : Double,
  screen_size : @core.Size,
) -> Unit {
  let point = transform_point(transform, x, y)
  vertices.push({
    x: visual_pixel_x_to_ndc(point.x, screen_size.width),
    y: visual_pixel_y_to_ndc(point.y, screen_size.height),
    u,
    v,
    opacity,
  })
}

///|
fn load_native_image_data(source : String) -> NativeDecodedImage? {
  match native_image_source_bytes(source) {
    Some(bytes) => decode_native_image_bytes(bytes)
    None => None
  }
}

///|
pub fn native_image_load_completion(
  source : String,
) -> @render.ImageResourceLoadCompletion {
  match load_native_image_data(source) {
    Some(decoded) => native_image_completion_from_decoded(source, decoded)
    None =>
      @render.ImageResourceLoadCompletion::failed(
        source,
        diagnostic="native image decode failed",
      )
  }
}

///|
pub fn native_image_load_completion_from_bytes(
  source : String,
  bytes : Bytes,
  background_io~ : Bool = false,
) -> @render.ImageResourceLoadCompletion {
  match decode_native_image_bytes(bytes) {
    Some(decoded) =>
      native_image_completion_from_decoded(source, decoded, background_io~)
    None =>
      @render.ImageResourceLoadCompletion::failed(
        source,
        diagnostic="native image decode failed",
        background_io~,
      )
  }
}

///|
fn native_image_completion_from_decoded(
  source : String,
  decoded : NativeDecodedImage,
  background_io~ : Bool = false,
) -> @render.ImageResourceLoadCompletion {
  @render.ImageResourceLoadCompletion::ready_decoded_rgba(
    source,
    width=decoded.width,
    height=decoded.height,
    row_bytes=decoded.width * 4,
    decoded.data,
    background_io~,
  )
}

///|
fn native_image_source_bytes(source : String) -> Bytes? {
  if source.has_prefix("data:") {
    native_image_data_uri_bytes(source)
  } else {
    None
  }
}

///|
fn native_image_data_uri_bytes(source : String) -> Bytes? {
  let parts = source.split(",").to_array()
  if parts.length() < 2 {
    return None
  }
  let meta = parts[0]
  if !meta.has_prefix("data:") || !meta.contains(";base64") {
    return None
  }
  Some(@base64.decode(parts[1], ignore_whitespace=true)) catch {
    _ => None
  }
}

///|
fn decode_native_image_bytes(bytes : Bytes) -> NativeDecodedImage? {
  let decoded = if native_bytes_are_png(bytes) {
    Some(@image.decode_png(bytes)) catch {
      _ => None
    }
  } else if native_bytes_are_jpeg(bytes) {
    Some(@image.decode_jpeg(bytes)) catch {
      _ => None
    }
  } else if native_bytes_are_bmp(bytes) {
    Some(@image.decode_bmp(bytes)) catch {
      _ => None
    }
  } else {
    None
  }
  match decoded {
    Some(image) =>
      Some({ width: image.width, height: image.height, data: image.data, })
    None => None
  }
}

///|
fn native_bytes_are_png(bytes : Bytes) -> Bool {
  bytes.length() >= 8 &&
  bytes[0] == b'\x89' &&
  bytes[1] == b'\x50' &&
  bytes[2] == b'\x4E' &&
  bytes[3] == b'\x47' &&
  bytes[4] == b'\x0D' &&
  bytes[5] == b'\x0A' &&
  bytes[6] == b'\x1A' &&
  bytes[7] == b'\x0A'
}

///|
fn native_bytes_are_jpeg(bytes : Bytes) -> Bool {
  bytes.length() >= 3 &&
  bytes[0] == b'\xFF' &&
  bytes[1] == b'\xD8' &&
  bytes[2] == b'\xFF'
}

///|
fn native_bytes_are_bmp(bytes : Bytes) -> Bool {
  bytes.length() >= 2 && bytes[0] == b'\x42' && bytes[1] == b'\x4D'
}

///|
fn RendererHandle::ensure_native_image_resource(
  self : RendererHandle,
  source : String,
  device : @wgpu_mbt.Device,
  queue : @wgpu_mbt.Queue,
) -> NativeImageResource? {
  match self.image_cache.get(source) {
    Some(resource) => {
      self.mark_native_image_ready(
        source,
        width=resource.width,
        height=resource.height,
      )
      return Some(resource)
    }
    None => ()
  }
  if self.failed_images.get(source).unwrap_or(false) {
    self.mark_native_image_failed(
      source,
      diagnostic="native image decode failed",
    )
    return None
  }
  let decoded = match self.decoded_image_cache.get(source) {
    Some(image) => Some(image)
    None => load_native_image_data(source)
  }
  guard decoded is Some(image) else {
    if native_image_source_is_pending(source) {
      self.mark_native_image_loading(source)
      return None
    }
    self.mark_native_image_failed(
      source,
      diagnostic="native image decode failed",
    )
    self.cache_native_failed_image(source)
    return None
  }
  match (self.image_bind_group_layout, self.image_sampler) {
    (Some(layout), Some(sampler)) => {
      let usage = @wgpu_mbt.TextureUsage::from_u64(
        @wgpu_mbt.TEXTURE_USAGE_TEXTURE_BINDING |
        @wgpu_mbt.TEXTURE_USAGE_COPY_DST,
      )
      let texture = device.create_texture_rgba8_2d_with_usage(
        image.width.reinterpret_as_uint(),
        image.height.reinterpret_as_uint(),
        usage,
      )
      queue.write_texture_rgba8_2d(
        texture,
        image.width.reinterpret_as_uint(),
        image.height.reinterpret_as_uint(),
        image.data,
      )
      let view = texture.create_view()
      let bind_group = device.create_bind_group_sampler_texture_2d(
        layout, sampler, view,
      )
      let resource = {
        width: image.width,
        height: image.height,
        texture,
        view,
        bind_group,
      }
      ignore(self.decoded_image_cache.remove(source))
      self.cache_native_image_resource(source, resource)
      self.mark_native_image_ready(
        source,
        width=resource.width,
        height=resource.height,
      )
      Some(resource)
    }
    _ => {
      if self.image_lifecycle.mark_failed(
          source,
          diagnostic="native image pipeline is not configured",
        ) {
        self.queue_gpu_fallback(
          "native image pipeline is not configured; image drawn as placeholder",
        )
      }
      None
    }
  }
}

///|
fn native_image_source_is_pending(source : String) -> Bool {
  !source.has_prefix("data:")
}

///|
fn native_image_source_label(source : String) -> String {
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
fn native_image_source_missing_local(source : String) -> Bool {
  !source.has_prefix("data:") && !@fs.path_exists(source)
}

///|
fn RendererHandle::queue_native_image_failure(
  self : RendererHandle,
  source : String,
  diagnostic : String,
) -> Unit {
  let image_source = native_image_source_label(source)
  let missing_local = native_image_source_missing_local(source)
  let code = if missing_local {
    "render.image.local_file_missing"
  } else {
    "render.image.decode_failed"
  }
  let severity = if missing_local {
    @diagnostics.DiagnosticSeverity::Info
  } else {
    @diagnostics.DiagnosticSeverity::Warning
  }
  let message = if missing_local {
    "local image source is missing: " + image_source
  } else {
    "image decode failed: " + image_source + ": " + diagnostic
  }
  self.image_diagnostics.push({
    source,
    event: @diagnostics.DiagnosticEvent::new(
      code~,
      severity~,
      domain=@diagnostics.DiagnosticDomain::Render,
      message~,
      source="wgpu",
      generation=Some(self.image_lifecycle.generation().reinterpret_as_uint64()),
      detail=Some("image_source=" + image_source),
    ),
  })
}

///|
fn RendererHandle::clear_pending_native_image_failure(
  self : RendererHandle,
  source : String,
) -> Unit {
  self.image_diagnostics = self.image_diagnostics.filter(record => {
    record.source != source
  })
}

///|
fn RendererHandle::mark_native_image_loading(
  self : RendererHandle,
  source : String,
) -> Unit {
  if self.image_lifecycle.mark_loading(source) {
    self.clear_pending_native_image_failure(source)
  }
}

///|
fn RendererHandle::mark_native_image_ready(
  self : RendererHandle,
  source : String,
  width~ : Int32,
  height~ : Int32,
) -> Unit {
  if self.image_lifecycle.mark_ready(source, width~, height~) {
    self.clear_pending_native_image_failure(source)
  }
}

///|
fn RendererHandle::mark_native_image_failed(
  self : RendererHandle,
  source : String,
  diagnostic~ : String,
) -> Unit {
  if self.image_lifecycle.mark_failed(source, diagnostic~) {
    self.queue_native_image_failure(source, diagnostic)
  }
}

///|
fn RendererHandle::queue_gpu_fallback(
  self : RendererHandle,
  message : String,
) -> Unit {
  self.gpu_diagnostics.push(
    @diagnostics.DiagnosticEvent::new(
      code="render.gpu.worker_fallback",
      severity=@diagnostics.DiagnosticSeverity::Warning,
      domain=@diagnostics.DiagnosticDomain::Render,
      message~,
      source="wgpu",
    ),
  )
}

///|
fn RendererHandle::report_gpu_fallback(
  self : RendererHandle,
  message : String,
) -> Unit {
  if !self.gpu_fallback_reported {
    self.gpu_fallback_reported = true
    self.queue_gpu_fallback(message)
  }
}

///|
fn RendererHandle::take_frame_diagnostics(
  self : RendererHandle,
) -> Array[@diagnostics.DiagnosticEvent] {
  let diagnostics = self.image_diagnostics.map(record => record.event)
  self.image_diagnostics = []
  diagnostics.append(self.gpu_diagnostics)
  self.gpu_diagnostics = []
  diagnostics
}

///|
/// The one per-frame observation pass over the command stream: image lifecycle
/// records plus the scope-balance diagnostic count, folded into a single loop.
/// The scope count was formerly a second dedicated full-stream scan per frame
/// (`plan_renderer_command_fallbacks`); folding it here removes that pass.
/// Residual per-kind depths at the end of the stream count as unclosed scopes.
fn RendererHandle::record_frame_commands(
  self : RendererHandle,
  commands : Array[@core.DrawCommand],
) -> Unit {
  let balance : NativeScopeBalance = {
    unsupported: 0,
    clip_depth: 0,
    rounded_clip_depth: 0,
    transform_depth: 0,
    opacity_depth: 0,
    layer_depth: 0,
    filter_depth: 0,
  }
  for command in commands {
    match command {
      DrawImage(run) =>
        match self.image_cache.get(run.source) {
          Some(resource) =>
            self.mark_native_image_ready(
              run.source,
              width=resource.width,
              height=resource.height,
            )
          None =>
            if self.failed_images.get(run.source).unwrap_or(false) {
              self.mark_native_image_failed(
                run.source,
                diagnostic="native image decode failed",
              )
            } else {
              self.mark_native_image_loading(run.source)
            }
        }
      _ => ()
    }
    self.count_frame_scope_imbalance(command, balance)
  }
  if balance.clip_depth > 0 {
    balance.unsupported += 1
  }
  if balance.rounded_clip_depth > 0 {
    balance.unsupported += 1
  }
  if balance.transform_depth > 0 {
    balance.unsupported += 1
  }
  if balance.opacity_depth > 0 {
    balance.unsupported += 1
  }
  if balance.layer_depth > 0 {
    balance.unsupported += 1
  }
  if balance.filter_depth > 0 {
    balance.unsupported += 1
  }
  self.unsupported_command_count = balance.unsupported
}

///|
fn RendererHandle::prepare_native_image_items(
  self : RendererHandle,
  device : @wgpu_mbt.Device,
  queue : @wgpu_mbt.Queue,
) -> Unit {
  let items : Array[NativeDrawItem] = []
  self.image_vertices = []
  for item in self.draw_items {
    match item {
      NativeImage(_, _, scissor, run) =>
        match self.ensure_native_image_resource(run.source, device, queue) {
          Some(resource) => {
            let start = self.image_vertices.length()
            append_prepared_image_vertices(
              self.image_vertices,
              run,
              resource,
              self.size,
            )
            items.push(
              NativeImage(
                start,
                self.image_vertices.length() - start,
                scissor,
                run,
              ),
            )
          }
          None => {
            let start = self.visual_vertices.length()
            append_native_image_placeholder(
              self.visual_vertices,
              run,
              self.native_image_placeholder_failed(run.source),
              self.size,
            )
            items.push(
              NativeVisual(
                start,
                self.visual_vertices.length() - start,
                scissor,
              ),
            )
          }
        }
      NativeLayer(layer) => {
        self.prepare_native_image_plan(layer.plan, device, queue)
        items.push(NativeLayer(layer))
      }
      NativeShaderEffect(_) => items.push(item)
      _ => items.push(item)
    }
  }
  self.draw_items = items
}

///|
fn RendererHandle::prepare_native_image_plan(
  self : RendererHandle,
  plan : NativeDrawPlan,
  device : @wgpu_mbt.Device,
  queue : @wgpu_mbt.Queue,
) -> Unit {
  let items : Array[NativeDrawItem] = []
  plan.image_vertices.clear()
  for item in plan.items {
    match item {
      NativeImage(_, _, scissor, run) =>
        match self.ensure_native_image_resource(run.source, device, queue) {
          Some(resource) => {
            let start = plan.image_vertices.length()
            append_prepared_image_vertices(
              plan.image_vertices,
              run,
              resource,
              self.size,
            )
            items.push(
              NativeImage(
                start,
                plan.image_vertices.length() - start,
                scissor,
                run,
              ),
            )
          }
          None => {
            let start = plan.visual_vertices.length()
            append_native_image_placeholder(
              plan.visual_vertices,
              run,
              self.native_image_placeholder_failed(run.source),
              self.size,
            )
            items.push(
              NativeVisual(
                start,
                plan.visual_vertices.length() - start,
                scissor,
              ),
            )
          }
        }
      NativeLayer(layer) => {
        self.prepare_native_image_plan(layer.plan, device, queue)
        items.push(NativeLayer(layer))
      }
      _ => items.push(item)
    }
  }
  plan.items.clear()
  for item in items {
    plan.items.push(item)
  }
}

///|
/// An explicit source window — one cell of a sprite or tile atlas — wins over
/// `fit`, which only describes how the full image maps into the frame. The
/// window is already in image pixels, so it maps straight onto `frame` as uv
/// fractions of the decoded texture. `None` means the window samples nothing
/// and the run must not be drawn.
fn calculate_native_run_placement(
  run : NativeImageRun,
  image_size : @core.Size,
) -> NativeImagePlacement? {
  match run.src_rect {
    Some(src_rect) =>
      match @render_common.image_src_window(src_rect, image_size) {
        Some(window) =>
          Some({
            frame: run.frame,
            u0: window.origin.x / image_size.width,
            v0: window.origin.y / image_size.height,
            u1: window.max_x() / image_size.width,
            v1: window.max_y() / image_size.height,
          })
        None => None
      }
    None => Some(calculate_image_placement(run.frame, image_size, run.fit))
  }
}

///|
fn append_prepared_image_vertices(
  vertices : Array[ImageVertex],
  run : NativeImageRun,
  resource : NativeImageResource,
  screen_size : @core.Size,
) -> Unit {
  let placement = match
    calculate_native_run_placement(
      run,
      @core.Size::new(
        width=resource.width.to_double(),
        height=resource.height.to_double(),
      ),
    ) {
    Some(placement) => placement
    None => return
  }
  for
    vertex in generate_image_vertices(
      placement.frame,
      run.transform,
      placement.u0,
      placement.v0,
      placement.u1,
      placement.v1,
      run.opacity,
      screen_size,
    ) {
    vertices.push(vertex)
  }
}

///|
fn NativeImageResource::release(self : NativeImageResource) -> Unit {
  self.bind_group.release()
  self.view.release()
  self.texture.destroy()
  self.texture.release()
}

///|
/// Admit a decoded RGBA payload into the owner-local byte-budgeted cache.
fn RendererHandle::cache_decoded_native_image(
  self : RendererHandle,
  source : String,
  image : NativeDecodedImage,
) -> Unit {
  ignore(
    self.decoded_image_cache.store(
      source,
      image,
      native_image_entry_bytes(image.width, image.height),
    ),
  )
}

///|
/// Admit an uploaded texture into its byte-budgeted cache. Any value leaving
/// the cache is released here, including an older value for the same source.
fn RendererHandle::cache_native_image_resource(
  self : RendererHandle,
  source : String,
  resource : NativeImageResource,
) -> Unit {
  for
    evicted in self.image_cache.store(
      source,
      resource,
      native_image_entry_bytes(resource.width, resource.height),
    ) {
    evicted.release()
  }
}

///|
/// Retire a failed lifecycle record that is leaving the bounded negative cache
/// so its source can be retried and the lifecycle map stays bounded too.
fn RendererHandle::forget_evicted_failed_image_lifecycle(
  self : RendererHandle,
  source : String,
) -> Unit {
  match self.image_lifecycle.lookup(source) {
    Some({ status: ImageFailed, .. }) => {
      ignore(self.image_lifecycle.dispose(source))
      ignore(self.image_lifecycle.evict_disposed())
    }
    _ => ()
  }
}

///|
fn RendererHandle::cache_native_failed_image(
  self : RendererHandle,
  source : String,
) -> Unit {
  for evicted in self.failed_images.set(source) {
    self.forget_evicted_failed_image_lifecycle(evicted)
  }
}

///|
fn RendererHandle::remove_native_failed_image(
  self : RendererHandle,
  source : String,
) -> Unit {
  self.failed_images.remove(source)
}

///|
/// Drop every image cache and its LRU/failure bookkeeping. Uploaded textures
/// are released before their maps are cleared; lifecycle records are reset as
/// well so dispose leaves no source-level state behind.
fn RendererHandle::reset_native_image_caches(self : RendererHandle) -> Unit {
  for resource in self.image_cache.take_all() {
    resource.release()
  }
  ignore(self.decoded_image_cache.take_all())
  self.failed_images.clear()
  self.image_lifecycle.reset()
}

///|
/// Placeholder for an image that is not on screen yet. Same card as the Skia
/// and Sun renderers (see `moui_skia_renderer/renderer_image.mbt`): a
/// near-transparent neutral rounded rect with a hairline border, instead of a
/// full-frame opaque gradient. The visual-quad stream already carries
/// `radius`/`mode`/`stroke_width`, so the card is two quads and no new
/// primitive is needed; the centered "picture" glyph the raster renderers draw
/// is omitted here because the quad stream has no curve/line primitive for it.
fn append_native_image_placeholder(
  vertices : Array[VisualVertex],
  run : NativeImageRun,
  failed : Bool,
  size : @core.Size,
) -> Unit {
  let radius = native_image_placeholder_radius(run.frame)
  let state : NativePaintState = {
    opacity: 1.0,
    transform: run.transform,
    clip: None,
    clip_radius: 0.0,
    clip_empty: false,
  }
  append_visual_quad(
    vertices,
    run.frame,
    radius~,
    brush=native_image_placeholder_fill(run),
    mode=visual_mode_fill,
    stroke_width=0.0,
    blur_radius=0.0,
    state~,
    size~,
  )
  append_visual_quad(
    vertices,
    run.frame,
    radius~,
    brush=native_image_placeholder_border(run, failed),
    mode=visual_mode_stroke,
    stroke_width=native_image_placeholder_border_width,
    blur_radius=0.0,
    state~,
    size~,
  )
}

///|
/// True when this source is known to have failed, read from the same two
/// records the decode path writes.
fn RendererHandle::native_image_placeholder_failed(
  self : RendererHandle,
  source : String,
) -> Bool {
  if self.failed_images.get(source).unwrap_or(false) {
    return true
  }
  match self.image_lifecycle.lookup(source) {
    Some({ status: ImageFailed, .. }) => true
    _ => false
  }
}

///|
/// Card corner radius, clamped so a box shorter than the radius still gets a
/// sensible quarter-round instead of an over-rounded pill.
let native_image_placeholder_radius_max : Double = 8.0

///|
fn native_image_placeholder_radius(frame : @core.Rect) -> Double {
  let short = if frame.size.width < frame.size.height {
    frame.size.width
  } else {
    frame.size.height
  }
  let half = short / 2.0
  if half < native_image_placeholder_radius_max {
    half
  } else {
    native_image_placeholder_radius_max
  }
}

///|
let native_image_placeholder_border_width : Double = 1.0

///|
fn native_image_placeholder_fill(run : NativeImageRun) -> @core.Brush {
  @core.Brush::solid(
    @core.Color::rgba(r=0.42, g=0.47, b=0.55, a=0.07 * run.opacity),
  )
}

///|
/// A failed load is drawn firmer than a pending one — "still coming" and "will
/// never come" should not look identical.
fn native_image_placeholder_border(
  run : NativeImageRun,
  failed : Bool,
) -> @core.Brush {
  let alpha = if failed { 0.34 } else { 0.18 }
  @core.Brush::solid(
    @core.Color::rgba(r=0.42, g=0.47, b=0.55, a=alpha * run.opacity),
  )
}

///|
fn image_vertices_to_bytes(vertices : Array[ImageVertex]) -> Bytes {
  let out : Array[Byte] = []
  for vertex in vertices {
    push_visual_f32le(out, vertex.x)
    push_visual_f32le(out, vertex.y)
    push_visual_f32le(out, vertex.u)
    push_visual_f32le(out, vertex.v)
    push_visual_f32le(out, vertex.opacity)
  }
  Bytes::from_array(out)
}

///|
fn image_shader_wgsl() -> String {
  let shader =
    #|struct VSOut {
    #|  @builtin(position) pos: vec4<f32>,
    #|  @location(0) uv: vec2<f32>,
    #|  @location(1) opacity: f32,
    #|};
    #|
    #|@vertex
    #|fn vs_main(
    #|  @location(0) pos: vec2<f32>,
    #|  @location(1) uv: vec2<f32>,
    #|  @location(2) opacity: f32,
    #|) -> VSOut {
    #|  var out: VSOut;
    #|  out.pos = vec4<f32>(pos, 0.0, 1.0);
    #|  out.uv = uv;
    #|  out.opacity = opacity;
    #|  return out;
    #|}
    #|
    #|@group(0) @binding(0) var image_sampler : sampler;
    #|@group(0) @binding(1) var image_texture : texture_2d<f32>;
    #|
    #|@fragment
    #|fn fs_main(in: VSOut) -> @location(0) vec4<f32> {
    #|  let sample = textureSample(image_texture, image_sampler, in.uv);
    #|  return vec4<f32>(sample.rgb, sample.a * in.opacity);
    #|}
    #|
  shader
}

///|
let image_vertex_stride : UInt64 = 20UL
