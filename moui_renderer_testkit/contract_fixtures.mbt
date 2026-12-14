///|
/// Renderer descriptor shared by downstream renderer contract tests.
pub fn contract_descriptor() -> @render.RendererDescriptor {
  @render.RendererDescriptor::new(
    backend=SkiaRasterNative,
    family=Skia,
    presentation=CpuPixelFrame,
    supported_targets=[Native],
    capabilities=[],
    description="renderer contract test",
  )
}

///|
/// Opaque host surface fixture for provider binding and session tests.
pub fn contract_surface(
  native_surface~ : @render.NativeSurface? = None,
) -> @render.HostSurface {
  @render.HostSurface::new(
    surface_id="contract-surface",
    metrics=@core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=120.0, height=80.0),
      scale_factor=2.0,
    ),
    cpu_present=Some(
      @render.PresentTarget::new(description="contract CPU presenter", present=_ => {
        true
      }),
    ),
    native_surface~,
  )
}

///|
/// Renderer session fixture with injectable lifecycle observations.
pub fn contract_session(
  present_count~ : () -> Int32 = () => 0,
  recover~ : (String) -> @render.RecoveryResult = _ => RecoverySucceeded,
  drain~ : () -> Array[@render.RendererEvent] = () => [],
  image_records~ : () -> Array[@render.ImageResourceRecord] = () => [],
  apply_image_load_completion~ : (@render.ImageResourceLoadCompletion) -> Bool = _ => {
    false
  },
  image_source~ : @render.HostImageSource = @render.HostImageSource::unavailable(),
  image_decoder~ : @render.RendererImageDecoder? = None,
  native_surface~ : @render.NativeSurface? = None,
  dispose~ : () -> Unit = () => (),
) -> @render.RendererSession {
  @render.RendererSession::new(
    resize=_ => (),
    render_frame=_ => @render.RenderFrameResult::new(presented=true),
    drain_events=Some(drain),
    text_system=() => @core.TextSystem::fallback(),
    present_count~,
    recover~,
    image_records~,
    apply_image_load_completion~,
    image_source~,
    image_decoder~,
    native_surface~,
    dispose~,
  )
}
