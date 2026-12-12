///|
fn app_builder_test_runtime() -> @runtime.AppRuntime {
  let root : @core.View[Unit] = @views.text("builder test")
  @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=320.0, height=240.0),
  )
}

///|
fn app_builder_test_provider(id : String) -> @render.RendererProvider {
  @render.RendererProvider::new(
    id~,
    descriptor=@render.RendererDescriptor::new(
      backend=SkiaRasterNative,
      family=Skia,
      presentation=CpuPixelFrame,
      supported_targets=[Native],
      capabilities=[],
      description="app builder test provider",
    ),
    capabilities=() => [],
    bind=_surface => Rejected("not bound"),
  )
}

///|
test "AppBuilder passes ordered providers and window requests to backend" {
  let launched = Ref(false)
  let title = Ref("")
  let provider_ids : Array[String] = []
  let requests = @backend_host.WindowRequests::new(pending_count=() => 1)
  let pending_requests = Ref(0)
  let entry = @apphost.PlatformEntry::new(id="test", launch=request => {
    launched.val = true
    title.val = request.title()
    for provider in request.renderer_providers() {
      provider_ids.push(provider.id())
    }
    pending_requests.val = request.window_requests().pending_count()
  })
  @apphost.run_app("Builder Test", app_builder_test_runtime())
  .render(app_builder_test_provider("first"))
  .render_all([
    app_builder_test_provider("second"),
    app_builder_test_provider("third"),
  ])
  .window_requests(requests)
  .backend(entry)
  .run()
  assert_true(launched.val)
  inspect(title.val, content="Builder Test")
  inspect(provider_ids.length(), content="3")
  inspect(provider_ids[0], content="first")
  inspect(provider_ids[1], content="second")
  inspect(provider_ids[2], content="third")
  inspect(pending_requests.val, content="1")
}

///|
fn app_builder_checked_result(
  builder : @apphost.AppBuilder,
) -> @apphost.AppHostError? {
  try builder.run_checked() catch {
    err => Some(err)
  } noraise {
    _ => None
  }
}

///|
test "AppBuilder missing renderer provider is a typed configuration failure" {
  let launched = Ref(false)
  let entry = @apphost.PlatformEntry::new(id="test", launch=_request => {
    launched.val = true
  })
  let result = app_builder_checked_result(
    @apphost.run_app("Missing Provider", app_builder_test_runtime()).backend(
      entry,
    ),
  )
  assert_false(launched.val)
  match result {
    None => fail("expected a missing-provider failure")
    Some(err) => {
      inspect(err.stage(), content="validate")
      assert_true(err.recoverable())
      inspect(err.code(), content="apphost.renderer-provider-missing")
      assert_true(err.message().contains("at least one renderer provider"))
      let diagnostic = err.diagnostic()
      inspect(diagnostic.code, content="apphost.renderer-provider-missing")
      assert_true(diagnostic.detail.unwrap_or("").contains("stage=validate"))
    }
  }
}

///|
test "AppBuilder missing backend is a typed configuration failure" {
  let result = app_builder_checked_result(
    @apphost.run_app("Missing Backend", app_builder_test_runtime()).render(
      app_builder_test_provider("only"),
    ),
  )
  match result {
    None => fail("expected a missing-backend failure")
    Some(err) => {
      inspect(err.code(), content="apphost.platform-backend-missing")
      assert_true(err.message().contains("platform backend"))
    }
  }
}

///|
test "AppBuilder duplicate provider id is a typed configuration failure" {
  let launched = Ref(false)
  let entry = @apphost.PlatformEntry::new(id="test", launch=_request => {
    launched.val = true
  })
  let result = app_builder_checked_result(
    @apphost.run_app("Duplicate Provider", app_builder_test_runtime())
    .render(app_builder_test_provider("same"))
    .render(app_builder_test_provider("same"))
    .backend(entry),
  )
  assert_false(launched.val)
  match result {
    None => fail("expected a duplicate-provider failure")
    Some(err) => {
      inspect(err.code(), content="apphost.renderer-provider-duplicate")
      assert_true(err.message().contains("same"))
    }
  }
}

///|
test "AppBuilder missing required capability is a typed preflight failure" {
  let launched = Ref(false)
  let entry = @apphost.PlatformEntry::new(id="test", launch=_request => {
    launched.val = true
  })
  let result = app_builder_checked_result(
    @apphost.run_app("Missing Capability", app_builder_test_runtime())
    .render(app_builder_test_provider("only"))
    .capability_policy(
      @render_common.RendererCapabilityPolicy::new(
        required_features=[@render.RendererFeature::Rect],
        fail_on_missing=true,
      ),
    )
    .backend(entry),
  )
  assert_false(launched.val)
  match result {
    None => fail("expected a capability-preflight failure")
    Some(err) => {
      inspect(err.stage(), content="capability-preflight")
      inspect(err.code(), content="apphost.renderer-capabilities-missing")
      assert_true(err.message().contains("rect"))
    }
  }
}

///|
test "AppBuilder run_exit_code reports configuration failures as non-zero" {
  let code = @apphost.run_app("Missing Provider", app_builder_test_runtime()).run_exit_code()
  inspect(code, content="1")
}

///|
test "checked renderer binding reports every provider rejection" {
  let observed : Ref[@apphost.AppHostError?] = Ref(None)
  let surface = @render.HostSurface::new(
    surface_id="apphost-binding-test",
    metrics=@core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=320.0, height=240.0),
    ),
    cpu_present=Some(
      @render.PresentTarget::new(description="apphost binding test", present=_frame => {
        true
      }),
    ),
  )
  try
    ignore(
      @apphost.resolve_renderer_session_checked(
        [
          app_builder_test_provider("first-reject"),
          app_builder_test_provider("second-reject"),
        ],
        surface,
      ),
    )
  catch {
    err => observed.val = Some(err)
  } noraise {
    _ => ()
  }
  match observed.val {
    None => fail("expected a typed renderer binding failure")
    Some(err) => {
      inspect(err.stage(), content="renderer-bind")
      inspect(err.code(), content="apphost.renderer-binding-failed")
      assert_true(err.recoverable())
      assert_true(err.message().contains("first-reject"))
      assert_true(err.message().contains("second-reject"))
      assert_true(err.message().contains("not bound"))
    }
  }
}
