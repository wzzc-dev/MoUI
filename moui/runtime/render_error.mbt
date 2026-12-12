///|
/// A recoverable render-pipeline failure. The stage names the phase that
/// rejected the frame; `recoverable` says whether the runtime can keep the
/// last committed tree and retry on the next frame.
pub(all) struct RuntimeRenderFailure {
  stage : String
  message : String
  recoverable : Bool
}

///|
pub fn RuntimeRenderFailure::new(
  stage~ : String,
  message~ : String,
  recoverable~ : Bool,
) -> RuntimeRenderFailure {
  { stage, message, recoverable, }
}

///|
pub(all) suberror RuntimeRenderError {
  RuntimeLayoutNotStable(RuntimeRenderFailure)
}

///|
fn RuntimeRenderError::failure(
  self : RuntimeRenderError,
) -> RuntimeRenderFailure {
  match self {
    RuntimeLayoutNotStable(failure) => failure
  }
}

///|
pub fn RuntimeRenderError::stage(self : RuntimeRenderError) -> String {
  self.failure().stage
}

///|
pub fn RuntimeRenderError::message(self : RuntimeRenderError) -> String {
  self.failure().message
}

///|
pub fn RuntimeRenderError::recoverable(self : RuntimeRenderError) -> Bool {
  self.failure().recoverable
}

///|
pub fn RuntimeRenderError::diagnostic(
  self : RuntimeRenderError,
) -> @diagnostics.DiagnosticEvent {
  @diagnostics.DiagnosticEvent::new(
    code="render.layout-unstable",
    severity=@diagnostics.DiagnosticSeverity::Error,
    domain=@diagnostics.DiagnosticDomain::Runtime,
    message=self.message(),
    source="runtime.render_pipeline",
    detail=Some(
      "stage=" +
      self.stage() +
      "; recoverable=" +
      self.recoverable().to_string(),
    ),
  )
}

///|
fn RuntimeState::record_render_failure(
  self : RuntimeState,
  error : RuntimeRenderError,
) -> Unit {
  self.diagnostics.push(error.diagnostic())
  if error.recoverable() {
    // A layout pass may have cleared the dirty flags before the fixpoint
    // rejected the frame. Re-arm the work so the next host tick retries
    // instead of leaving the runtime stuck on the last committed tree.
    self.dirty.needs_layout = true
    self.dirty.needs_paint = true
    self.dirty.needs_redraw = true
  }
}
