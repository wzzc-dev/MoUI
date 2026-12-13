///|
/// The JS image caches evict by byte budget or failed-entry cap. A record that
/// was Ready or Failed can therefore outlive its host resource even though the
/// source is not painted by the current frame. Reconcile those records against
/// host ownership after submission: a missing host resource becomes Disposed,
/// so a later paint starts from Loading instead of a stale Ready.
fn WebGpuWasmRenderer::reconcile_web_image_lifecycle(
  self : WebGpuWasmRenderer,
  commands : Array[@core.DrawCommand],
) -> Unit {
  let drawn_sources : Map[String, Bool] = Map([])
  for command in commands {
    match command {
      DrawImage(run) => drawn_sources[run.source] = true
      _ => ()
    }
  }
  for record in self.image_lifecycle.snapshot() {
    if drawn_sources.contains(record.source) {
      continue
    }
    match self.port.image_resource(record.source) {
      Some(_) => ()
      None =>
        match record.status {
          ImageReady | ImageFailed =>
            ignore(self.image_lifecycle.dispose(record.source))
          _ => ()
        }
    }
  }
}
