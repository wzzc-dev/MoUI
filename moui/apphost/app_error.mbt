///|
/// A composition/session failure with the stage that rejected it and whether
/// the caller can continue with a different configuration or surface.
pub(all) struct AppHostFailure {
  stage : String
  message : String
  recoverable : Bool
}

///|
pub fn AppHostFailure::new(
  stage~ : String,
  message~ : String,
  recoverable~ : Bool,
) -> AppHostFailure {
  { stage, message, recoverable, }
}

///|
/// Apphost-owned startup and binding failures. Each variant keeps its typed
/// cause so callers can branch without parsing a formatted string; the shared
/// failure payload carries the stage, message, and recoverability.
pub(all) suberror AppHostError {
  AppHostRendererProviderMissing(AppHostFailure)
  AppHostPlatformBackendMissing(AppHostFailure)
  AppHostRendererProviderDuplicate(AppHostFailure)
  AppHostRendererCapabilitiesMissing(AppHostFailure)
  AppHostRendererBindingFailed(AppHostFailure)
}

///|
fn AppHostError::failure(self : AppHostError) -> AppHostFailure {
  match self {
    AppHostRendererProviderMissing(failure) => failure
    AppHostPlatformBackendMissing(failure) => failure
    AppHostRendererProviderDuplicate(failure) => failure
    AppHostRendererCapabilitiesMissing(failure) => failure
    AppHostRendererBindingFailed(failure) => failure
  }
}

///|
pub fn AppHostError::stage(self : AppHostError) -> String {
  self.failure().stage
}

///|
pub fn AppHostError::message(self : AppHostError) -> String {
  self.failure().message
}

///|
pub fn AppHostError::recoverable(self : AppHostError) -> Bool {
  self.failure().recoverable
}

///|
pub fn AppHostError::code(self : AppHostError) -> String {
  match self {
    AppHostRendererProviderMissing(_) => "apphost.renderer-provider-missing"
    AppHostPlatformBackendMissing(_) => "apphost.platform-backend-missing"
    AppHostRendererProviderDuplicate(_) => "apphost.renderer-provider-duplicate"
    AppHostRendererCapabilitiesMissing(_) =>
      "apphost.renderer-capabilities-missing"
    AppHostRendererBindingFailed(_) => "apphost.renderer-binding-failed"
  }
}

///|
pub fn AppHostError::diagnostic(
  self : AppHostError,
) -> @diagnostics.DiagnosticEvent {
  @diagnostics.DiagnosticEvent::new(
    code=self.code(),
    severity=@diagnostics.DiagnosticSeverity::Error,
    domain=@diagnostics.DiagnosticDomain::Backend,
    message=self.message(),
    source="apphost",
    detail=Some(
      "stage=" +
      self.stage() +
      "; recoverable=" +
      self.recoverable().to_string(),
    ),
  )
}

///|
/// Emit the host-readable session diagnostic. The line is intentionally
/// stable: CLI and platform hosts can surface it without re-deriving the
/// typed error.
pub fn AppHostError::report(self : AppHostError) -> Unit {
  println(
    "apphost session failed [" +
    self.stage() +
    "]: " +
    self.message() +
    " (recoverable=" +
    self.recoverable().to_string() +
    ")",
  )
}
