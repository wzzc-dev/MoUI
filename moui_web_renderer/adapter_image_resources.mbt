///|
pub fn WebGpuWasmRenderer::apply_image_resource_load_completion(
  self : WebGpuWasmRenderer,
  completion : @render.ImageResourceLoadCompletion,
) -> Bool {
  let changed = self.image_lifecycle.apply_load_completion(completion)
  if changed {
    match completion.status {
      ImageLoadReady => self.clear_pending_web_image_failure(completion.source)
      ImageLoadFailed =>
        self.queue_web_image_failure(completion.source, completion.diagnostic)
    }
  }
  changed
}

///|
priv struct WebImageDiagnosticRecord {
  source : String
  event : @diagnostics.DiagnosticEvent
}

///|
fn web_image_source_label(source : String) -> String {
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
fn WebGpuWasmRenderer::queue_web_image_failure(
  self : WebGpuWasmRenderer,
  source : String,
  diagnostic : String,
) -> Unit {
  let image_source = web_image_source_label(source)
  self.image_diagnostics.push({
    source,
    event: @diagnostics.DiagnosticEvent::new(
      code="render.image.decode_failed",
      severity=@diagnostics.DiagnosticSeverity::Warning,
      domain=@diagnostics.DiagnosticDomain::Render,
      message="browser image source failed: " + image_source + ": " + diagnostic,
      source="webgpu-wasm",
      generation=Some(self.image_lifecycle.generation().reinterpret_as_uint64()),
      detail=Some("image_source=" + image_source),
    ),
  })
}

///|
fn WebGpuWasmRenderer::clear_pending_web_image_failure(
  self : WebGpuWasmRenderer,
  source : String,
) -> Unit {
  self.image_diagnostics = self.image_diagnostics.filter(record => {
    record.source != source
  })
}

///|
fn WebGpuWasmRenderer::mark_web_image_loading(
  self : WebGpuWasmRenderer,
  source : String,
) -> Unit {
  if self.image_lifecycle.mark_loading(source) {
    self.clear_pending_web_image_failure(source)
  }
}

///|
fn WebGpuWasmRenderer::mark_web_image_ready(
  self : WebGpuWasmRenderer,
  source : String,
  width~ : Int32,
  height~ : Int32,
) -> Unit {
  if self.image_lifecycle.mark_ready(source, width~, height~) {
    self.clear_pending_web_image_failure(source)
  }
}

///|
fn WebGpuWasmRenderer::mark_web_image_failed(
  self : WebGpuWasmRenderer,
  source : String,
  diagnostic~ : String,
) -> Unit {
  if self.image_lifecycle.mark_failed(source, diagnostic~) {
    self.queue_web_image_failure(source, diagnostic)
  }
}

///|
fn WebGpuWasmRenderer::queue_web_gpu_fallback(
  self : WebGpuWasmRenderer,
  message : String,
) -> Unit {
  self.gpu_diagnostics.push(
    @diagnostics.DiagnosticEvent::new(
      code="render.gpu.worker_fallback",
      severity=@diagnostics.DiagnosticSeverity::Warning,
      domain=@diagnostics.DiagnosticDomain::Render,
      message~,
      source="webgpu-wasm",
    ),
  )
}

///|
fn WebGpuWasmRenderer::report_web_submission_failure(
  self : WebGpuWasmRenderer,
) -> Unit {
  if !self.submission_failure_reported {
    self.submission_failure_reported = true
    self.queue_web_gpu_fallback(
      "browser WebGPU host submission failed; frame was not presented",
    )
  }
}

///|
fn WebGpuWasmRenderer::take_web_frame_diagnostics(
  self : WebGpuWasmRenderer,
) -> Array[@diagnostics.DiagnosticEvent] {
  let diagnostics = self.image_diagnostics.map(record => record.event)
  self.image_diagnostics = []
  diagnostics.append(self.gpu_diagnostics)
  self.gpu_diagnostics = []
  diagnostics
}

///|
fn WebGpuWasmRenderer::record_web_image_commands(
  self : WebGpuWasmRenderer,
  commands : Array[@core.DrawCommand],
) -> Unit {
  for command in commands {
    match command {
      DrawImage(run) =>
        match self.image_lifecycle.lookup(run.source) {
          Some(record) =>
            if record.status == ImageDisposed {
              self.mark_web_image_loading(run.source)
            }
          None => self.mark_web_image_loading(run.source)
        }
      _ => ()
    }
  }
}

///|
fn WebGpuWasmRenderer::refresh_web_image_commands(
  self : WebGpuWasmRenderer,
  commands : Array[@core.DrawCommand],
) -> Unit {
  for command in commands {
    match command {
      DrawImage(run) => self.sync_web_image_resource(run.source)
      _ => ()
    }
  }
}

///|
fn WebGpuWasmRenderer::sync_web_image_resource(
  self : WebGpuWasmRenderer,
  source : String,
) -> Unit {
  match self.port.image_resource(source) {
    Some({ status: ImageReady, width, height, .. }) =>
      self.mark_web_image_ready(source, width~, height~)
    Some({ status: ImageFailed, diagnostic, .. }) =>
      self.mark_web_image_failed(source, diagnostic~)
    Some({ status: ImageDisposed, .. }) =>
      if self.image_lifecycle.dispose(source) {
        self.clear_pending_web_image_failure(source)
      }
    Some({ status: ImageLoading, .. }) =>
      match self.image_lifecycle.lookup(source) {
        Some(record) =>
          if record.status == ImageDisposed {
            self.mark_web_image_loading(source)
          }
        None => self.mark_web_image_loading(source)
      }
    None => ()
  }
}

///|
