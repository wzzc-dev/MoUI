///|
/// Install the desktop host's lifecycle exit projection on the app-facing quit
/// source.
///
/// The composition root passes the same source to `app_environment` and the
/// platform host options. A missing or unhosted source fails closed and returns
/// `false`; no exit callback is retained or fabricated.
pub fn install_quit_intent_handler(
  source : @services.QuitIntentSource?,
  lifecycle : @window_lifecycle.WindowLifecycle,
  exit~ : () -> Unit,
) -> Bool {
  match source {
    Some(source) =>
      source.install_host_handler(() => {
        lifecycle.request_exit(0)
        exit()
      })
    None => false
  }
}
