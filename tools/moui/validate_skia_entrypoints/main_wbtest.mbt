///|
test "Skia provider policy requires an explicit platform and GPU-first auto order" {
  let source =
    #|pub fn raster() {}
    #|pub fn gpu(platform~ : NativeGpuPlatform) {}
    #|pub fn from_env(
    #|  platform~ : NativeGpuPlatform,
    #|) {
    #|  let mode = @env.get_env_var("MOUI_SKIA_RENDERER")
    #|  ignore(NativeRendererMode::parse("auto"))
    #|  providers_for_mode(platform, mode, on_session_bound~)
    #|}
    #|fn raster_for_platform(platform : NativeGpuPlatform?, on_session_bound~) {}
    #|fn providers_for_mode(platform : NativeGpuPlatform, mode, on_session_bound~) {
    #|  [
    #|    gpu(platform~, on_session_bound~),
    #|    raster_for_platform(Some(platform), on_session_bound~),
    #|  ]
    #|}
  debug_inspect(
    validate_renderer_policy_source(source, "binding_factory.mbt"),
    content="[]",
  )
}

///|
test "legacy no-platform Skia factory policy is rejected" {
  let source =
    #|pub fn raster() {}
    #|pub fn gpu() {}
    #|pub fn from_env() {
    #|  ignore(@env.get_env_var("MOUI_SKIA_RENDERER"))
    #|  ignore(NativeRendererMode::parse("auto"))
    #|  [gpu(), raster()]
    #|}
  let failures = validate_renderer_policy_source(source, "binding_factory.mbt")
  assert_true(
    failures.any(failure => failure.contains("platform~ : NativeGpuPlatform")),
  )
  assert_true(
    failures.any(failure => {
      failure.contains("providers_for_mode(platform, mode")
    }),
  )
  assert_true(
    failures.any(failure => {
      failure.contains("gpu(platform~, on_session_bound~)")
    }),
  )
}

///|
test "Skia provider policy rejects a raster-first auto order" {
  let source =
    #|pub fn raster() {}
    #|pub fn gpu(platform~ : NativeGpuPlatform) {}
    #|pub fn from_env(
    #|  platform~ : NativeGpuPlatform,
    #|) {
    #|  let mode = @env.get_env_var("MOUI_SKIA_RENDERER")
    #|  ignore(NativeRendererMode::parse("auto"))
    #|  providers_for_mode(platform, mode, on_session_bound~)
    #|}
    #|fn raster_for_platform(platform : NativeGpuPlatform?, on_session_bound~) {}
    #|fn providers_for_mode(platform : NativeGpuPlatform, mode, on_session_bound~) {
    #|  [
    #|    raster_for_platform(Some(platform), on_session_bound~),
    #|    gpu(platform~, on_session_bound~),
    #|  ]
    #|}
  let failures = validate_renderer_policy_source(source, "binding_factory.mbt")
  assert_eq(failures.length(), 1)
  assert_true(
    failures[0].contains(
      "missing 'raster_for_platform(Some(platform), on_session_bound~)' after 'gpu(platform~, on_session_bound~)'",
    ),
  )
}
