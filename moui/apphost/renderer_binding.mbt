///|
/// Bind the ordered provider list and surface, retaining the startup rejection
/// reasons for the host log. Platform entrypoints keep their
/// `RendererSession?` contract; a failed selection now names which providers
/// were tried and why they rejected the surface instead of exiting silently.
pub fn resolve_renderer_session(
  providers : Array[@render.RendererProvider],
  surface : @render.HostSurface,
) -> @render.RendererSession? {
  let session = try resolve_renderer_session_checked(providers, surface) catch {
    err => {
      println("renderer selection failed: " + err.message())
      return None
    }
  } noraise {
    session => session
  }
  Some(session)
}

///|
/// Bind the ordered provider list and surface, returning a typed apphost
/// failure instead of collapsing every rejection into `None`. Hosts that can
/// degrade (embedded canvases, previews) keep the rejection reasons and push
/// them through the runtime diagnostics sink.
pub fn resolve_renderer_session_checked(
  providers : Array[@render.RendererProvider],
  surface : @render.HostSurface,
) -> @render.RendererSession raise AppHostError {
  let resolution = @render_common.resolve_renderer_with_plan(providers, surface)
  match resolution.session {
    Some(session) => session
    None => {
      let summary = resolution.plan.rejection_summary()
      raise AppHostRendererBindingFailed(
        AppHostFailure::new(
          stage="renderer-bind",
          message=if summary == "" {
            "no renderer providers registered"
          } else {
            summary
          },
          recoverable=true,
        ),
      )
    }
  }
}
