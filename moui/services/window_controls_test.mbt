///|
/// App-facing window controls: capability gating, pending-intent queue, and the
/// observed-state mirror. These tests pin the honest-degradation rule — a host
/// that cannot do an operation must not accumulate intents for it.

///|
fn window_controls_all() -> @services.WindowControlCapabilities {
  @services.WindowControlCapabilities::all()
}

///|
test "window controls queue intents only for supported operations" {
  let source = @services.WindowControlSource::new()
  // Nothing published yet: an unsupported host must drop intents, not queue
  // them forever.
  source.maximize()
  source.toggle_fullscreen()
  assert_true(source.drain().is_empty())

  source.set_capabilities(window_controls_all())
  assert_true(source.can_maximize())
  assert_true(source.can_toggle_fullscreen())
  source.maximize()
  source.toggle_fullscreen()
  source.set_decorations(false)
  assert_eq(source.drain(), [
    @services.WindowControlRequest::Maximize,
    @services.WindowControlRequest::ToggleFullscreen,
    @services.WindowControlRequest::SetDecorations(false),
  ])
  // Drain is destructive: the host applies each intent once.
  assert_true(source.drain().is_empty())
}

///|
test "window controls report capabilities honestly for a browser-like host" {
  let source = @services.WindowControlSource::new()
  source.set_capabilities(@services.WindowControlCapabilities::{
    minimize: false,
    maximize: false,
    show: false,
    fullscreen: true,
    decorations: false,
  })
  assert_false(source.can_minimize())
  assert_false(source.can_maximize())
  assert_false(source.can_show())
  assert_true(source.can_toggle_fullscreen())
  assert_false(source.can_set_decorations())
  source.maximize()
  source.minimize()
  assert_eq(source.show(), @services.WindowControlShowOutcome::Unavailable)
  source.set_decorations(true)
  // Only fullscreen survives the capability gate.
  source.toggle_fullscreen()
  assert_eq(source.drain(), [@services.WindowControlRequest::ToggleFullscreen])
}

///|
test "show queues only when hosted capability supports it" {
  let source = @services.WindowControlSource::new()
  assert_false(source.can_show())
  assert_eq(source.show(), @services.WindowControlShowOutcome::Unavailable)
  assert_true(source.drain().is_empty())

  source.set_capabilities({
    minimize: true,
    maximize: true,
    show: false,
    fullscreen: true,
    decorations: true,
  })
  assert_false(source.can_show())
  assert_eq(source.show(), @services.WindowControlShowOutcome::Unavailable)
  assert_true(source.drain().is_empty())

  source.set_capabilities(window_controls_all())
  assert_true(source.can_show())
  assert_eq(source.show(), @services.WindowControlShowOutcome::Queued)
  assert_eq(source.drain(), [@services.WindowControlRequest::Show])
  assert_true(source.drain().is_empty())
}

///|
test "a desktop host without decoration guarantees drops only decorations" {
  let source = @services.WindowControlSource::new()
  source.set_capabilities({
    minimize: true,
    maximize: true,
    show: true,
    fullscreen: true,
    decorations: false,
  })
  source.minimize()
  source.maximize()
  source.restore()
  assert_eq(source.show(), @services.WindowControlShowOutcome::Queued)
  source.toggle_fullscreen()
  source.set_fullscreen(false)
  source.set_decorations(true)
  assert_eq(source.drain(), [
    @services.WindowControlRequest::Minimize,
    @services.WindowControlRequest::Maximize,
    @services.WindowControlRequest::Restore,
    @services.WindowControlRequest::Show,
    @services.WindowControlRequest::ToggleFullscreen,
    @services.WindowControlRequest::SetFullscreen(false),
  ])
}

///|
test "window controls revision advances only on real capability/state change" {
  let source = @services.WindowControlSource::new()
  assert_eq(source.revision(), 0)
  source.set_capabilities(window_controls_all())
  assert_eq(source.revision(), 1)
  // Re-publishing an equal value is free.
  source.set_capabilities(window_controls_all())
  assert_eq(source.revision(), 1)
  source.set_observed(maximized=true, fullscreen=false)
  assert_eq(source.revision(), 2)
  source.set_observed(maximized=true, fullscreen=false)
  assert_eq(source.revision(), 2)
  assert_true(source.maximized())
  assert_false(source.fullscreen())
}

///|
test "unavailable source keeps app chrome callable and inert" {
  let source = @services.WindowControlSource::unavailable()
  // Even with capabilities forced through the host setter, an unhosted source
  // must never hand a queue to a host that does not exist.
  source.set_capabilities(window_controls_all())
  assert_false(source.can_show())
  source.maximize()
  assert_eq(source.show(), @services.WindowControlShowOutcome::Unavailable)
  assert_true(source.drain().is_empty())
  assert_eq(source.capabilities(), window_controls_all())
}

///|
test "titlebar insets mirror from the host with revision bump on change" {
  let source = @services.WindowControlSource::new()
  assert_true(source.titlebar_insets() is None)
  source.set_titlebar_insets(
    insets=Some({ top: 32.0, right: 0.0, bottom: 0.0, left: 0.0, }),
  )
  let revision = source.revision()
  assert_eq(
    source.titlebar_insets(),
    Some({ top: 32.0, right: 0.0, bottom: 0.0, left: 0.0, }),
  )
  // Re-publishing the same occupancy does not churn the revision.
  source.set_titlebar_insets(
    insets=Some({ top: 32.0, right: 0.0, bottom: 0.0, left: 0.0, }),
  )
  assert_eq(source.revision(), revision)
  // A band change (or server-side decorations taking over) clears it.
  source.set_titlebar_insets(insets=None)
  assert_true(source.titlebar_insets() is None)
  assert_eq(source.revision(), revision + 1)
}
