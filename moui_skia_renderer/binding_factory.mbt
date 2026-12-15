///|
/// The marker prefix used by the native evidence hosts. Keeping this in the
/// renderer module makes both markers come from live renderer state instead of
/// from the requested provider order or the app entrypoint name.
fn route_marker_prefix(platform : NativeGpuPlatform) -> String? {
  match platform {
    MacOS => Some("macOS renderer route:")
    Windows => Some("Windows renderer route:")
    Linux => Some("Linux renderer route:")
    _ => None
  }
}

///|
/// Print the route a native evidence run actually presented with, after the
/// first successful frame. The line is emitted from live renderer state, not
/// from the requested provider order or the app entrypoint name.
fn report_skia_renderer_route_once(
  platform : NativeGpuPlatform,
  presenter_route : String,
  renderer : SkiaRasterRenderer,
  reported : Ref[Bool],
) -> Unit {
  if reported.val {
    return
  }
  let prefix = match route_marker_prefix(platform) {
    Some(prefix) => prefix
    None => return
  }
  reported.val = true
  println(
    prefix +
    " presenter_route=" +
    presenter_route +
    "; " +
    renderer.surface_diagnostic_summary(),
  )
}

///|
/// Build a Skia CPU raster provider from the renderer-neutral host contract.
pub fn raster(
  font_resolution~ : SkiaFontResolution = SystemFontMgr,
  on_session_bound~ : (@render.RendererSession) -> Unit = _ => (),
) -> @render.RendererProvider {
  raster_for_platform(None, font_resolution~, on_session_bound~)
}

///|
fn raster_for_platform(
  platform : NativeGpuPlatform?,
  font_resolution~ : SkiaFontResolution = SystemFontMgr,
  on_session_bound~ : (@render.RendererSession) -> Unit = _ => (),
) -> @render.RendererProvider {
  let image_decoder = skia_image_decoder()
  let caps = skia_provider_capabilities(
    provider_id="skia-raster",
    backend=SkiaRasterNative,
  )
  @render.RendererProvider::new(
    id="skia-raster",
    descriptor=skia_raster_native_descriptor(),
    capabilities=() => caps,
    bind=surface => {
      match @render_common.host_surface_metrics_error(surface) {
        Some(message) => return Rejected(message)
        None => ()
      }
      guard surface.cpu_present() is Some(host) else {
        return Rejected("skia-raster requires a CPU presenter")
      }
      let target = skia_present_target_from_host(Some(host))
      let surface_damage = if target.supports_partial_present() {
        @render.SubRect
      } else {
        @render.FullSurfaceOnly
      }
      let renderer = create_with_present_target(
        surface.metrics(),
        target,
        font_resolution~,
        async_image_loading=true,
        surface_damage~,
      ) catch {
        err => return Rejected("skia-raster unavailable: " + err.message())
      }
      let route_reported : Ref[Bool] = Ref(false)
      let session = renderer.to_renderer_session_with_presented_hook(
        image_source=surface
          .image_source()
          .unwrap_or(@render.HostImageSource::unavailable()),
        image_decoder=Some(image_decoder),
        on_presented=presented => {
          match platform {
            Some(platform) =>
              report_skia_renderer_route_once(
                platform, "skia-raster", presented, route_reported,
              )
            None => ()
          }
        },
      )
      on_session_bound(session)
      Bound(session)
    },
  )
}

///|
/// Build a Skia direct GPU provider. The platform policy belongs to this
/// renderer module and interprets the opaque native handles after binding.
pub fn gpu(
  platform~ : NativeGpuPlatform,
  font_resolution~ : SkiaFontResolution = SystemFontMgr,
  on_session_bound~ : (@render.RendererSession) -> Unit = _ => (),
) -> @render.RendererProvider {
  let image_decoder = skia_image_decoder()
  let caps = skia_provider_capabilities(
    provider_id="skia-hybrid",
    backend=SkiaGpuNative,
  )
  @render.RendererProvider::new(
    id="skia-hybrid",
    descriptor=skia_gpu_native_descriptor(),
    capabilities=() => caps,
    bind=surface => {
      match @render_common.host_surface_metrics_error(surface) {
        Some(message) => return Rejected(message)
        None => ()
      }
      guard surface.native_surface() is Some(native_surface) else {
        return Rejected("skia-hybrid requires a native surface capability")
      }
      match skia_native_surface_error(platform, native_surface) {
        Some(message) => return Rejected(message)
        None => ()
      }
      if !skia_gpu_runtime_available(platform) {
        return Rejected(
          "skia-hybrid GPU runtime unavailable for \{NativePlatformSurface::platform_label(platform)}",
        )
      }
      let session = create_skia_gpu_host_renderer(
        surface.metrics(),
        skia_present_target_from_host(surface.cpu_present()),
        platform,
        native_surface,
        font_resolution,
        image_source=surface
          .image_source()
          .unwrap_or(@render.HostImageSource::unavailable()),
        image_decoder=Some(image_decoder),
      ) catch {
        err => return skia_gpu_binding_failure(err)
      }
      on_session_bound(session)
      Bound(session)
    },
  )
}

///|
fn skia_gpu_binding_failure(
  err : SkiaRendererError,
) -> @render.RendererBindResult {
  Rejected(
    "skia-hybrid unavailable: " +
    err.message() +
    " (stage=" +
    err.stage() +
    "; recoverable=" +
    err.recoverable().to_string() +
    ")",
  )
}

///|
/// The renderer's image decoder: the shared vector decoder first, then Skia's
/// encoded-image codec.
///
/// Skia decodes raster formats only, so an `.svg` source would otherwise fall
/// through to the placeholder. SVG is rasterized by the cross-target plugin in
/// `moui/render/common`, which needs no host support, and the result is
/// delivered as ordinary premultiplied RGBA — indistinguishable downstream
/// from a codec's output. App-registered decoder plugins still take priority.
fn skia_image_decoder() -> @render.RendererImageDecoder {
  let raster = @render.RendererImageDecoder::new(decode=(source, bytes) => {
    match bytes {
      Some(data) =>
        skia_image_load_completion_from_bytes(source, data, background_io=true)
      None => skia_image_load_completion(source)
    }
  })
  @render_common.image_decoder_plugin_chain(raster, builtin=[
    @render_common.svg_image_decoder(),
  ])
}

///|
fn skia_present_target_from_host(
  host : @render.PresentTarget?,
) -> SkiaPresentTarget {
  match host {
    Some(host) =>
      SkiaPresentTarget::new(
        description=host.description(),
        present=frame => {
          host.present(
            @render.PixelFrame::new(
              width=frame.width(),
              height=frame.height(),
              row_bytes=frame.row_bytes(),
              scale_factor=frame.scale_factor(),
              pixels=frame.pixels(),
            ),
          )
        },
        supports_partial_present=host.supports_partial_present(),
        present_partial=Some((frame : SkiaPixelFrame, rects : Array[@core.Rect]) => {
          host.present_partial(
            @render.PixelFrame::new(
              width=frame.width(),
              height=frame.height(),
              row_bytes=frame.row_bytes(),
              scale_factor=frame.scale_factor(),
              pixels=frame.pixels(),
            ),
            rects,
          )
        }),
      )
    None =>
      SkiaPresentTarget::new(description="missing host CPU presenter", present=_ => {
        false
      })
  }
}

///|
fn create_skia_gpu_host_renderer(
  metrics : @core.SurfaceMetrics,
  target : SkiaPresentTarget,
  platform : NativeGpuPlatform,
  native_surface : @render.NativeSurface,
  font_resolution : SkiaFontResolution,
  image_source~ : @render.HostImageSource = @render.HostImageSource::unavailable(),
  image_decoder~ : @render.RendererImageDecoder? = None,
) -> @render.RendererSession raise SkiaRendererError {
  let route = NativePlatformSurface::surface_route(platform)
  let damage_capability = skia_gpu_surface_damage_capability(route)
  // The host window's current physical size. Direct3D swap chains are resized
  // in place through the present path (ResizeBuffers); an HWND cannot hold a
  // second flip-model swap chain while the previous one is still referenced,
  // so recreating the surface on resize is not an option on Windows.
  let expected_metrics : Ref[@core.SurfaceMetrics] = Ref(metrics)
  let expected_size = () => {
    let metrics = expected_metrics.val
    Some(
      @moui_skia.ISize::new(
        metrics.physical_size.width.ceil().max(1.0).to_int(),
        metrics.physical_size.height.ceil().max(1.0).to_int(),
      ),
    )
  }
  let gpu_target = HostGpuPresentTarget::new_with_resize(
    description="Skia direct host GPU presenter",
    create_window_surface=(context, next_metrics) => {
      native_surface.resize(next_metrics)
      match context {
        Some(context) =>
          skia_gpu_window_surface(
            context, platform, native_surface, next_metrics,
          )
        None => None
      }
    },
    resize_window_surface=(context, surface, next_metrics) => {
      native_surface.resize(next_metrics)
      match context {
        Some(context) =>
          skia_gpu_resize_window_surface(
            surface, context, platform, native_surface, next_metrics,
          )
        None => None
      }
    },
    present_gpu=(context, surface) => {
      let next = match context {
        Some(context) =>
          skia_gpu_present_and_acquire_next(
            surface,
            context,
            platform,
            native_surface,
            expected_size=expected_size(),
          )
        None => None
      }
      match next {
        Some(next_surface) => {
          ignore(native_surface.present(1UL))
          HostGpuPresentOutcome::new(
            succeeded=true,
            next_surface=Some(next_surface),
          )
        }
        None => HostGpuPresentOutcome::new(succeeded=false)
      }
    },
  )
  let route_reported : Ref[Bool] = Ref(false)
  let gpu_renderer = create_with_present_target_and_route(
    metrics,
    target,
    surface_route=route,
    gpu_target=Some(gpu_target),
    font_resolution~,
    async_image_loading=true,
    surface_damage=damage_capability,
  ) catch {
    err => {
      // GPU context/surface creation can still fail after a positive native
      // capability probe. Keep the selected factory usable by constructing the
      // neutral CPU presenter immediately; the same path also handles hosts
      // that expose a stale drawable during attach.
      println(
        "Skia GPU renderer unavailable at attach; falling back to raster: " +
        err.message(),
      )
      return create_skia_raster_host_renderer(
        metrics,
        target,
        font_resolution,
        image_source~,
        image_decoder~,
        native_surface=Some(native_surface),
        platform=Some(platform),
        route_reported=Some(route_reported),
      )
    }
  }
  let fallback : Ref[SkiaRasterRenderer?] = Ref(None)
  let fallback_active : Ref[Bool] = Ref(false)
  let activate_fallback : (@core.SurfaceMetrics) -> Bool = next_metrics => {
    if fallback_active.val {
      return true
    }
    println(
      "Skia GPU presenter deactivated; switching to the CPU presenter at " +
      "\{next_metrics.physical_size.width}x\{next_metrics.physical_size.height}",
    )
    // Releasing the GPU surface before the CPU presenter locks the native
    // window is required on Android and HarmonyOS (both reuse the same host
    // window for the raster fallback).
    gpu_renderer.dispose()
    let raster_surface_damage = if target.supports_partial_present() {
      @render.SubRect
    } else {
      @render.FullSurfaceOnly
    }
    let raster : SkiaRasterRenderer? = Some(
      create_with_present_target(
        next_metrics,
        target,
        font_resolution~,
        async_image_loading=true,
        surface_damage=raster_surface_damage,
      ),
    ) catch {
      err => {
        println(
          "Skia raster fallback unavailable after GPU failure: " + err.message(),
        )
        None
      }
    }
    match raster {
      Some(renderer) => {
        fallback.val = Some(renderer)
        fallback_active.val = true
        true
      }
      None => false
    }
  }
  let with_active : ((SkiaRasterRenderer) -> Unit) -> Unit = action => {
    match fallback.val {
      Some(renderer) if fallback_active.val => action(renderer)
      _ => action(gpu_renderer)
    }
  }
  let active_render_frame : (@render.RenderFrameSubmission) -> @render.RenderFrameResult = submission => {
    let frame = submission.frame()
    match fallback.val {
      Some(renderer) if fallback_active.val => {
        let result = renderer.render_frame(frame)
        if result.presented {
          report_skia_renderer_route_once(
            platform, "skia-raster", renderer, route_reported,
          )
        }
        result
      }
      _ => {
        let result = gpu_renderer.render_frame(frame)
        if result.presented {
          report_skia_renderer_route_once(
            platform, "skia-hybrid", gpu_renderer, route_reported,
          )
          result
        } else if activate_fallback(gpu_renderer.metrics()) {
          let fallback_diagnostics = skia_gpu_worker_fallback_diagnostics(
            "Skia GPU drawable could not present; using CPU raster",
          )
          match fallback.val {
            Some(renderer) => {
              let fallback_result = renderer.render_frame(frame)
              if fallback_result.presented {
                report_skia_renderer_route_once(
                  platform, "skia-raster", renderer, route_reported,
                )
              }
              skia_frame_result_with_diagnostics(
                fallback_result, fallback_diagnostics,
              )
            }
            None =>
              skia_frame_result_with_diagnostics(result, fallback_diagnostics)
          }
        } else {
          result
        }
      }
    }
  }
  @render.RendererSession::new(
    resize=next_metrics => {
      if fallback_active.val {
        match fallback.val {
          Some(renderer) =>
            renderer.resize(next_metrics) catch {
              err =>
                println("error resizing Skia raster fallback: " + err.message())
            }
          None => ()
        }
      } else {
        expected_metrics.val = next_metrics
        gpu_renderer.resize(next_metrics) catch {
          err => {
            println("error resizing Skia GPU renderer: " + err.message())
            ignore(activate_fallback(next_metrics))
          }
        }
      }
    },
    render_frame=active_render_frame,
    text_system=() => {
      match fallback.val {
        Some(renderer) if fallback_active.val => renderer.text_system()
        _ => gpu_renderer.text_system()
      }
    },
    present_count=() => {
      match fallback.val {
        Some(renderer) if fallback_active.val => renderer.present_count()
        _ => gpu_renderer.present_count()
      }
    },
    reset_caches=Some(() => {
      // Reset the inactive fallback too: it may hold pixels from the previous
      // generation and can become active on a later GPU failure.
      gpu_renderer.reset_host_caches()
      match fallback.val {
        Some(renderer) => renderer.reset_host_caches()
        None => ()
      }
    }),
    dispose=() => {
      gpu_renderer.dispose()
      match fallback.val {
        Some(renderer) => renderer.dispose()
        None => ()
      }
    },
    image_records=() => {
      match fallback.val {
        Some(renderer) if fallback_active.val => renderer.image_resources()
        _ => gpu_renderer.image_resources()
      }
    },
    image_records_generation=Some(() => {
      match fallback.val {
        Some(renderer) if fallback_active.val =>
          renderer.image_lifecycle.generation()
        _ => gpu_renderer.image_lifecycle.generation()
      }
    }),
    apply_image_load_completion=completion => {
      match fallback.val {
        Some(renderer) if fallback_active.val =>
          renderer.apply_image_resource_load_completion(completion)
        _ => gpu_renderer.apply_image_resource_load_completion(completion)
      }
    },
    image_source~,
    image_decoder~,
    platform_view=@render.RendererPlatformViewCapability::new(
      draw_platform_view_pixels=fn(
        pixels,
        src_width,
        src_height,
        src_stride,
        dst_x,
        dst_y,
        dst_width,
        dst_height,
      ) {
        with_active(action => {
          action.draw_platform_view_pixels(
            pixels, src_width, src_height, src_stride, dst_x, dst_y, dst_width, dst_height,
          )
        })
      },
      set_platform_view_draw_fn=draw_fn => {
        with_active(action => action.set_platform_view_draw_fn(draw_fn))
      },
    ),
    gpu_recovery=@render.RendererGpuRecoveryCapability::new(gpu_fallback_active=() => {
      fallback_active.val
    }),
    surface_damage=damage_capability,
    partial_present=skia_gpu_partial_present_capability(route),
    native_surface=Some(native_surface),
  )
}

///|
/// The GPU provider advertises sub-rect damage only on the route with an
/// implemented persistent backing (Metal). Other GPU routes draw directly into
/// a fresh drawable, so they keep the historical full-surface contract.
fn skia_gpu_surface_damage_capability(
  route : SkiaSurfaceRoute,
) -> @render.SurfaceDamageCapability {
  match route {
    MetalGpuSurfaceRoute => @render.SubRect
    _ => @render.FullSurfaceOnly
  }
}

///|
/// GPU presentation is still a full-frame submission on every route. Metal
/// keeps an offscreen backing for partial redraw, but the fresh drawable gets
/// a full backing copy; direct routes draw and present a full drawable. The
/// CPU fallback used after GPU loss also presents full pixel frames.
fn skia_gpu_partial_present_capability(
  route : SkiaSurfaceRoute,
) -> @render.PartialPresentCapability {
  if route is MetalGpuSurfaceRoute {
    @render.Unsupported(
      "Skia metal-gpu retains a backing for partial redraw, but each drawable receives a full backing copy; the CPU fallback presents full pixel frames",
    )
  } else {
    @render.Unsupported(
      "Skia " +
      route.label() +
      " presents a fresh full drawable; the CPU fallback presents full pixel frames",
    )
  }
}

///|
/// Construct the synchronous CPU host path used both by the explicit raster
/// factory and by GPU creation/recovery failures. The CPU raster surface
/// retains its pixels, so this path advertises sub-rect damage.
fn create_skia_raster_host_renderer(
  metrics : @core.SurfaceMetrics,
  target : SkiaPresentTarget,
  font_resolution : SkiaFontResolution,
  image_source~ : @render.HostImageSource = @render.HostImageSource::unavailable(),
  image_decoder~ : @render.RendererImageDecoder? = None,
  native_surface~ : @render.NativeSurface? = None,
  platform~ : NativeGpuPlatform? = None,
  route_reported~ : Ref[Bool]? = None,
) -> @render.RendererSession raise SkiaRendererError {
  let reported = match route_reported {
    Some(reported) => reported
    None => Ref(false)
  }
  let surface_damage = if target.supports_partial_present() {
    @render.SubRect
  } else {
    @render.FullSurfaceOnly
  }
  let renderer = create_with_present_target(
    metrics,
    target,
    font_resolution~,
    async_image_loading=true,
    surface_damage~,
  )
  renderer.to_renderer_session_with_presented_hook(
    image_source~,
    image_decoder~,
    native_surface~,
    on_presented=presented => {
      match platform {
        Some(platform) =>
          report_skia_renderer_route_once(
            platform, "skia-raster", presented, reported,
          )
        None => ()
      }
    },
  )
}

///|
fn skia_gpu_surface_descriptor(
  metrics : @core.SurfaceMetrics,
) -> @moui_skia.SurfaceDescriptor {
  @moui_skia.SurfaceDescriptor::gpu_n32_premul(
    @moui_skia.ISize::new(
      metrics.physical_size.width.ceil().max(1.0).to_int(),
      metrics.physical_size.height.ceil().max(1.0).to_int(),
    ),
  )
}

///|
fn skia_frame_result_with_diagnostics(
  result : @render.RenderFrameResult,
  extra : Array[@diagnostics.DiagnosticEvent],
) -> @render.RenderFrameResult {
  if extra.is_empty() {
    return result
  }
  let diagnostics = result.diagnostics.copy()
  diagnostics.append(extra)
  @render.RenderFrameResult::new(
    presented=result.presented,
    queued=result.queued,
    cache_hit_count=result.cache_hit_count,
    cache_miss_count=result.cache_miss_count,
    cache_update_count=result.cache_update_count,
    cache_evict_count=result.cache_evict_count,
    diagnostics~,
  )
}

///|
fn skia_gpu_window_surface(
  context : @skia_native.GpuContext,
  platform : NativeGpuPlatform,
  native_surface : @render.NativeSurface,
  metrics : @core.SurfaceMetrics,
) -> @skia_native.Surface? {
  let surface = skia_gpu_surface_descriptor(metrics)
  match platform {
    MacOS | IOS =>
      @skia_native.Surface::metal_window_surface(
        context,
        native_surface.surface_handle(),
        surface,
      )
    Windows =>
      @skia_native.Surface::direct3d_window_surface(
        context,
        native_surface.surface_handle(),
        surface,
      )
    Android =>
      @skia_native.Surface::vulkan_window_surface(
        context,
        native_surface.surface_handle(),
        surface,
      )
    Linux =>
      @skia_native.Surface::vulkan_wayland_surface(
        context,
        native_surface.display_handle().unwrap(),
        native_surface.surface_handle(),
        surface,
      )
    HarmonyOS =>
      @skia_native.Surface::egl_window_surface(
        context,
        native_surface.surface_handle(),
        surface,
      )
  }
}

///|
/// Live-resize counterpart of `skia_gpu_window_surface`. Backends whose
/// drawable belongs to the native window (EGL on HarmonyOS) must re-wrap the
/// existing surface; creating a second EGLSurface for the same native window
/// leaves the previous one alive and makes the present fail, which drops the
/// renderer to the CPU presenter and leaves stale pixels behind on resize.
///
/// Per-drawable backends (Metal, Direct3D, Vulkan) fall back to recreating the
/// window surface, which is their existing correct behaviour.
fn skia_gpu_resize_window_surface(
  surface : @skia_native.Surface,
  context : @skia_native.GpuContext,
  platform : NativeGpuPlatform,
  native_surface : @render.NativeSurface,
  metrics : @core.SurfaceMetrics,
) -> @skia_native.Surface? {
  match platform {
    HarmonyOS => {
      let width = metrics.physical_size.width
      let height = metrics.physical_size.height
      if width <= 0.0 || height <= 0.0 {
        None
      } else {
        @skia_native.Surface::egl_resize_window(
          surface,
          context,
          native_surface.surface_handle(),
          width=width.ceil().to_int(),
          height=height.ceil().to_int(),
        )
      }
    }
    // Windows must resize the existing per-HWND swap chain (see
    // Surface::direct3d_resize_window); creating a second flip-model swap
    // chain via skia_gpu_window_surface is rejected by DXGI and poisoned the
    // live-resize path into the CPU fallback.
    Windows =>
      surface.direct3d_resize_window(
        context,
        native_surface.surface_handle(),
        skia_gpu_surface_descriptor(metrics),
      )
    _ => skia_gpu_window_surface(context, platform, native_surface, metrics)
  }
}

///|
fn skia_gpu_present_and_acquire_next(
  surface : @skia_native.Surface,
  context : @skia_native.GpuContext,
  platform : NativeGpuPlatform,
  native_surface : @render.NativeSurface,
  expected_size~ : @moui_skia.ISize? = None,
) -> @skia_native.Surface? {
  match platform {
    MacOS | IOS =>
      @skia_native.Surface::metal_present_and_acquire_next(
        surface,
        context,
        native_surface.surface_handle(),
      )
    Windows =>
      @skia_native.Surface::direct3d_present_and_acquire_next(
        surface,
        context,
        native_surface.surface_handle(),
        expected_size~,
      )
    Linux | Android =>
      @skia_native.Surface::vulkan_present_and_acquire_next(
        surface,
        context,
        native_surface.surface_handle(),
      )
    HarmonyOS =>
      @skia_native.Surface::egl_present_and_acquire_next(
        surface,
        context,
        native_surface.surface_handle(),
      )
  }
}

///|
fn skia_gpu_runtime_available(platform : NativeGpuPlatform) -> Bool {
  match platform {
    MacOS | IOS => @skia_native.Surface::metal_gpu_context_runtime_available()
    Windows => @skia_native.Surface::direct3d_gpu_context_runtime_available()
    Linux | Android =>
      @skia_native.Surface::vulkan_gpu_context_runtime_available()
    HarmonyOS => @skia_native.Surface::egl_gpu_context_runtime_available()
  }
}

///|
fn skia_native_surface_error(
  platform : NativeGpuPlatform,
  surface : @render.NativeSurface,
) -> String? {
  if surface.surface_handle() == 0UL {
    return Some("skia-hybrid requires a non-zero surface handle")
  }
  match platform {
    Linux =>
      match surface.display_handle() {
        Some(display) if display != 0UL => None
        _ => Some("skia-hybrid linux requires a non-zero display handle")
      }
    _ => None
  }
}

///|
/// Resolve the environment policy entirely inside the Skia renderer package.
pub fn from_env(
  platform~ : NativeGpuPlatform,
  on_session_bound~ : (@render.RendererSession) -> Unit = _ => (),
) -> Array[@render.RendererProvider] {
  let mode = match @env.get_env_var("MOUI_SKIA_RENDERER") {
    Some(value) => NativeRendererMode::parse(value)
    None => None
  }
  providers_for_mode(platform, mode, on_session_bound~)
}

///|
fn providers_for_mode(
  platform : NativeGpuPlatform,
  mode : NativeRendererMode?,
  on_session_bound~ : (@render.RendererSession) -> Unit = _ => (),
) -> Array[@render.RendererProvider] {
  match mode {
    Some(SkiaRaster) => [raster_for_platform(Some(platform), on_session_bound~)]
    Some(SkiaGpu) => [gpu(platform~, on_session_bound~)]
    Some(Auto) | None =>
      [
        gpu(platform~, on_session_bound~),
        raster_for_platform(Some(platform), on_session_bound~),
      ]
  }
}
