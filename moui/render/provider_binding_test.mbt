///|
fn provider_test_descriptor() -> @render.RendererDescriptor {
  @render.RendererDescriptor::new(
    backend=SkiaRasterNative,
    family=Skia,
    presentation=CpuPixelFrame,
    supported_targets=[Native],
    capabilities=[],
    description="provider test",
  )
}

///|
fn provider_test_session(
  native_surface~ : @render.NativeSurface? = None,
  dispose~ : () -> Unit = () => (),
) -> @render.RendererSession {
  @render.RendererSession::new(
    resize=_metrics => (),
    render_frame=_frame => @render.RenderFrameResult::new(presented=true),
    text_system=() => @core.TextSystem::fallback(),
    native_surface~,
    dispose~,
  )
}

///|
fn provider_test_surface(
  native_surface~ : @render.NativeSurface? = None,
) -> @render.HostSurface {
  @render.HostSurface::new(
    surface_id="test-surface",
    metrics=@core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=100.0, height=50.0),
      scale_factor=2.0,
    ),
    cpu_present=Some(
      @render.PresentTarget::new(description="test", present=_frame => true),
    ),
    native_surface~,
  )
}

///|
fn provider_test_provider(
  id : String,
  accepts : Bool,
  bind_count : Ref[Int32],
  allocation_count : Ref[Int32],
) -> @render.RendererProvider {
  @render.RendererProvider::new(
    id~,
    descriptor=provider_test_descriptor(),
    capabilities=() => [],
    bind=surface => {
      bind_count.val = bind_count.val + 1
      if !accepts {
        return Rejected("rejected by test")
      }
      if surface.cpu_present() is None {
        return Rejected("missing CPU presenter")
      }
      allocation_count.val = allocation_count.val + 1
      Bound(provider_test_session())
    },
  )
}

///|
test "resolve_renderer stops after the first bound provider" {
  let first_bind_count = Ref(0)
  let second_bind_count = Ref(0)
  let first_allocations = Ref(0)
  let second_allocations = Ref(0)
  let session = @render_common.resolve_renderer(
    [
      provider_test_provider("first", true, first_bind_count, first_allocations),
      provider_test_provider(
        "second", true, second_bind_count, second_allocations,
      ),
    ],
    provider_test_surface(),
  )
  assert_true(session is Some(_))
  inspect(first_bind_count.val, content="1")
  inspect(first_allocations.val, content="1")
  inspect(second_bind_count.val, content="0")
  inspect(second_allocations.val, content="0")
}

///|
test "resolve_renderer advances after side-effect-free rejection" {
  let first_bind_count = Ref(0)
  let second_bind_count = Ref(0)
  let first_allocations = Ref(0)
  let second_allocations = Ref(0)
  let session = @render_common.resolve_renderer(
    [
      provider_test_provider(
        "first", false, first_bind_count, first_allocations,
      ),
      provider_test_provider(
        "second", true, second_bind_count, second_allocations,
      ),
    ],
    provider_test_surface(),
  )
  assert_true(session is Some(_))
  inspect(first_bind_count.val, content="1")
  inspect(first_allocations.val, content="0")
  inspect(second_bind_count.val, content="1")
  inspect(second_allocations.val, content="1")
}

///|
test "native surface rejects zero handles" {
  assert_true(@render.NativeSurface::new(surface_handle=0UL) is None)
  assert_true(
    @render.NativeSurface::new(surface_handle=1UL, display_handle=Some(0UL))
    is None,
  )
}

///|
test "renderer session disposes renderer and native surface exactly once" {
  let renderer_disposals = Ref(0)
  let surface_disposals = Ref(0)
  guard @render.NativeSurface::new(surface_handle=7UL, dispose=() => {
      surface_disposals.val = surface_disposals.val + 1
    })
    is Some(native_surface) else {
    fail("expected valid native surface")
  }
  let session = provider_test_session(native_surface=Some(native_surface), dispose=() => {
    renderer_disposals.val = renderer_disposals.val + 1
  })
  session.dispose()
  session.dispose()
  inspect(renderer_disposals.val, content="1")
  inspect(surface_disposals.val, content="1")
  guard session.recover("after dispose") is RecoveryFailed(message) else {
    fail("expected disposed recovery failure")
  }
  inspect(message, content="renderer session is disposed")
}

///|
test "a session with no recovery path refuses rather than claiming success" {
  let session = provider_test_session()
  guard session.recover("device lost") is RecoveryFailed(message) else {
    fail("expected an uninstrumented session to refuse recovery")
  }
  inspect(message, content="renderer session was built without a recovery path")
}

///|
fn partial_present_test_session(
  surface_damage~ : @render.SurfaceDamageCapability = @render.FullSurfaceOnly,
  partial_present~ : @render.PartialPresentCapability = @render.Unsupported(
    "renderer session did not declare damaged-rect presentation",
  ),
) -> @render.RendererSession {
  @render.RendererSession::new(
    resize=_metrics => (),
    render_frame=_frame => @render.RenderFrameResult::new(presented=true),
    text_system=() => @core.TextSystem::fallback(),
    surface_damage~,
    partial_present~,
  )
}

///|
fn expect_partial_present_full(
  decision : @render.PartialPresentFrameDecision,
  reason_fragment : String,
) -> Unit raise {
  match decision {
    PresentFull(reason) => assert_true(reason.contains(reason_fragment))
    PresentDamagedRects =>
      fail("expected a full-surface decision containing: " + reason_fragment)
  }
}

///|
test "partial present defaults to unsupported even with subrect damage" {
  let session = partial_present_test_session(surface_damage=@render.SubRect)
  assert_true(session.surface_damage_capability() is @render.SubRect)
  assert_false(session.supports_partial_present())
  guard session.partial_present_capability() is @render.Unsupported(reason) else {
    fail("expected the default partial-present capability to be unsupported")
  }
  assert_true(reason.contains("did not declare damaged-rect presentation"))
}

///|
test "explicit partial present capability is queryable" {
  let session = partial_present_test_session(
    partial_present=@render.PartialPresentCapability::DamagedRects,
  )
  assert_true(session.supports_partial_present())
  assert_true(session.partial_present_capability() is @render.DamagedRects)
}

///|
test "partial present frame contract falls back until every gate passes" {
  let capability = @render.PartialPresentCapability::DamagedRects
  let rect = @core.Rect::new(x=2.0, y=3.0, width=4.0, height=5.0)
  let rects = @core.DamageRegion::Rects([rect])
  let unsupported = @render.PartialPresentCapability::Unsupported(
    "presenter copies the full frame",
  )
  expect_partial_present_full(
    unsupported.resolve_frame(
      rects,
      initialized=true,
      size_changed=false,
      retained_pixels=true,
    ),
    "presenter copies the full frame",
  )
  expect_partial_present_full(
    capability.resolve_frame(
      rects,
      initialized=false,
      size_changed=false,
      retained_pixels=true,
    ),
    "not initialized",
  )
  expect_partial_present_full(
    capability.resolve_frame(
      rects,
      initialized=true,
      size_changed=true,
      retained_pixels=true,
    ),
    "size changed",
  )
  expect_partial_present_full(
    capability.resolve_frame(
      rects,
      initialized=true,
      size_changed=false,
      retained_pixels=false,
    ),
    "no retained pixels",
  )
  expect_partial_present_full(
    capability.resolve_frame(
      rects,
      initialized=true,
      size_changed=false,
      scope_fallback=Some("cached layer contains scope commands"),
      retained_pixels=true,
    ),
    "scope fallback",
  )
  expect_partial_present_full(
    capability.resolve_frame(
      @core.DamageRegion::Empty,
      initialized=true,
      size_changed=false,
      retained_pixels=true,
    ),
    "empty",
  )
  expect_partial_present_full(
    capability.resolve_frame(
      @core.DamageRegion::Rects([]),
      initialized=true,
      size_changed=false,
      retained_pixels=true,
    ),
    "empty",
  )
  expect_partial_present_full(
    capability.resolve_frame(
      @core.DamageRegion::FullSurface("incomplete frame"),
      initialized=true,
      size_changed=false,
      retained_pixels=true,
    ),
    "full",
  )
  assert_true(
    capability.resolve_frame(
      rects,
      initialized=true,
      size_changed=false,
      retained_pixels=true,
    )
    is @render.PresentDamagedRects,
  )
}
