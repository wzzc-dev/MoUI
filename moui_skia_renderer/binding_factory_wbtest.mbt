///|
test "Skia environment modes select the intended provider order" {
  let platform = NativeGpuPlatform::MacOS
  let raster_only = providers_for_mode(platform, Some(SkiaRaster))
  assert_eq(raster_only.length(), 1)
  assert_eq(raster_only[0].id(), "skia-raster")
  let gpu_only = providers_for_mode(platform, Some(SkiaGpu))
  assert_eq(gpu_only.length(), 1)
  assert_eq(gpu_only[0].id(), "skia-hybrid")
  let automatic = providers_for_mode(platform, Some(Auto))
  assert_eq(automatic.length(), 2)
  assert_eq(automatic[0].id(), "skia-hybrid")
  assert_eq(automatic[1].id(), "skia-raster")
  let default_mode = providers_for_mode(platform, None)
  assert_eq(default_mode.length(), 2)
  assert_eq(default_mode[0].id(), "skia-hybrid")
  assert_eq(default_mode[1].id(), "skia-raster")
}

///|
test "renderer route markers are emitted only for native evidence hosts" {
  assert_eq(route_marker_prefix(MacOS), Some("macOS renderer route:"))
  assert_eq(route_marker_prefix(Windows), Some("Windows renderer route:"))
  assert_eq(route_marker_prefix(Linux), Some("Linux renderer route:"))
  assert_true(route_marker_prefix(Android) is None)
  assert_true(route_marker_prefix(IOS) is None)
  assert_true(route_marker_prefix(HarmonyOS) is None)
}

///|
test "Skia platform policy requires a display handle only on Linux" {
  let macos = @render.NativeSurface::new(surface_handle=1UL).unwrap()
  assert_true(skia_native_surface_error(MacOS, macos) is None)
  assert_true(skia_native_surface_error(Linux, macos) is Some(_))
  let linux = @render.NativeSurface::new(
    surface_handle=1UL,
    display_handle=Some(2UL),
  ).unwrap()
  assert_true(skia_native_surface_error(Linux, linux) is None)
}

///|
test "Skia binding construction failure is a recoverable rejection" {
  let result = skia_gpu_binding_failure(
    GpuContextUnavailable("fault-injection"),
  )
  match result {
    Rejected(reason) => {
      assert_true(reason.contains("skia-hybrid unavailable"))
      assert_true(reason.contains("failed to create Skia GPU context"))
      assert_true(reason.contains("stage=gpu-context"))
      assert_true(reason.contains("recoverable=true"))
    }
    Bound(_) => fail("expected the injected binding failure to be rejected")
  }
  match skia_gpu_binding_failure(SkiaUnavailable) {
    Rejected(reason) => assert_true(reason.contains("recoverable=false"))
    Bound(_) => fail("expected unavailable Skia to be rejected")
  }
}
