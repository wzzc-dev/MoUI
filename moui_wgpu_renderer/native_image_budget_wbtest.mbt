///|
fn native_budget_renderer(width : Double, height : Double) -> RendererHandle {
  let renderer = new_test_renderer_handle()
  renderer.resize(
    @core.SurfaceMetrics::from_logical(size=@core.Size::new(width~, height~)),
  )
  renderer
}

///|
fn native_budget_renderer_with_limits(
  decoded_budget_bytes : Int64,
  texture_budget_bytes : Int64,
  failed_capacity : Int32,
) -> RendererHandle {
  {
    ..native_budget_renderer(16.0, 16.0),
    decoded_image_cache: NativeImageCache::new(max_bytes=decoded_budget_bytes),
    image_cache: NativeImageCache::new(max_bytes=texture_budget_bytes),
    failed_images: NativeFailedImageCache::new(capacity=failed_capacity),
  }
}

///|
fn native_budget_complete_image(
  renderer : WgpuRenderer,
  source : String,
  width : Int32,
  height : Int32,
) -> Unit {
  ignore(renderer.backend.image_lifecycle.mark_loading(source))
  let pixels = Bytes::from_array(
    Array::make(width.to_int() * height.to_int() * 4, b'\xff'),
  )
  ignore(
    renderer.apply_image_resource_load_completion(
      @render.ImageResourceLoadCompletion::ready_decoded_rgba(
        source,
        width~,
        height~,
        row_bytes=width * 4,
        pixels,
      ),
    ),
  )
}

///|
fn native_budget_fail_image(renderer : WgpuRenderer, source : String) -> Unit {
  ignore(renderer.backend.image_lifecycle.mark_loading(source))
  ignore(
    renderer.apply_image_resource_load_completion(
      @render.ImageResourceLoadCompletion::failed(
        source,
        diagnostic="test decode failed",
      ),
    ),
  )
}

///|
fn[V] native_budget_cache_contains(
  cache : NativeImageCache[V],
  source : String,
) -> Bool {
  cache.entries.get(source) is Some(_)
}

///|
test "native image cache defaults stay bounded" {
  let renderer = new_test_renderer_handle()
  let expected_bytes = 32L * 1024L * 1024L
  assert_eq(renderer.decoded_image_cache.max_bytes(), expected_bytes)
  assert_eq(renderer.image_cache.max_bytes(), expected_bytes)
  assert_eq(renderer.failed_images.capacity(), 256)
}

///|
test "native decoded image cache evicts LRU entries and reloads them" {
  let entry_bytes = native_image_entry_bytes(16, 16)
  let budget = entry_bytes * 3L
  let renderer : WgpuRenderer = {
    backend: native_budget_renderer_with_limits(budget, budget, 3),
  }
  assert_eq(renderer.backend.decoded_image_cache.max_bytes(), budget)
  let a = "native-budget://a"
  let b = "native-budget://b"
  let c = "native-budget://c"
  let d = "native-budget://d"
  let e = "native-budget://e"
  native_budget_complete_image(renderer, a, 16, 16)
  native_budget_complete_image(renderer, b, 16, 16)
  native_budget_complete_image(renderer, c, 16, 16)
  assert_eq(renderer.backend.decoded_image_cache.length(), 3)
  assert_eq(renderer.backend.decoded_image_cache.byte_size(), budget)
  // A is the oldest entry before this lookup, so it becomes most recent.
  assert_true(renderer.backend.decoded_image_cache.get(a) is Some(_))
  native_budget_complete_image(renderer, d, 16, 16)
  assert_true(
    native_budget_cache_contains(renderer.backend.decoded_image_cache, a),
  )
  assert_true(renderer.backend.decoded_image_cache.get(b) is None)
  assert_true(
    native_budget_cache_contains(renderer.backend.decoded_image_cache, c),
  )
  assert_true(
    native_budget_cache_contains(renderer.backend.decoded_image_cache, d),
  )
  native_budget_complete_image(renderer, e, 16, 16)
  assert_true(renderer.backend.decoded_image_cache.get(c) is None)
  assert_true(
    native_budget_cache_contains(renderer.backend.decoded_image_cache, a),
  )
  assert_true(
    native_budget_cache_contains(renderer.backend.decoded_image_cache, d),
  )
  assert_true(
    native_budget_cache_contains(renderer.backend.decoded_image_cache, e),
  )
  assert_true(renderer.backend.decoded_image_cache.length() <= 3)
  assert_true(renderer.backend.decoded_image_cache.byte_size() <= budget)
  // B was evicted; a fresh request must be able to load it again.
  assert_true(renderer.backend.decoded_image_cache.get(b) is None)
  native_budget_complete_image(renderer, b, 16, 16)
  assert_true(renderer.backend.decoded_image_cache.get(b) is Some(_))
  assert_true(renderer.backend.decoded_image_cache.length() <= 3)
  assert_true(renderer.backend.decoded_image_cache.byte_size() <= budget)
}

///|
test "native decoded image cache retains one oversized entry" {
  let small_bytes = native_image_entry_bytes(4, 4)
  let oversized_bytes = native_image_entry_bytes(64, 64)
  assert_true(oversized_bytes > small_bytes * 3L)
  let renderer : WgpuRenderer = {
    backend: native_budget_renderer_with_limits(small_bytes, small_bytes, 3),
  }
  let small = "native-oversized://small"
  let oversized = "native-oversized://large"
  native_budget_complete_image(renderer, small, 4, 4)
  native_budget_complete_image(renderer, oversized, 64, 64)
  assert_eq(renderer.backend.decoded_image_cache.length(), 1)
  assert_eq(renderer.backend.decoded_image_cache.byte_size(), oversized_bytes)
  for _ in 0..<16 {
    assert_true(renderer.backend.decoded_image_cache.get(oversized) is Some(_))
  }
  assert_true(renderer.backend.decoded_image_cache.get(small) is None)
  // Re-admitting the oversized source replaces it in place; there is never a
  // second resident oversized entry.
  native_budget_complete_image(renderer, oversized, 64, 64)
  assert_eq(renderer.backend.decoded_image_cache.length(), 1)
  assert_eq(renderer.backend.decoded_image_cache.byte_size(), oversized_bytes)
  let replacement = "native-oversized://replacement"
  native_budget_complete_image(renderer, replacement, 64, 64)
  assert_eq(renderer.backend.decoded_image_cache.length(), 1)
  assert_true(renderer.backend.decoded_image_cache.get(oversized) is None)
  assert_true(renderer.backend.decoded_image_cache.get(replacement) is Some(_))
}

///|
test "native image cache LRU hands evicted texture values back for release" {
  let cache : NativeImageCache[Int32] = NativeImageCache::new(max_bytes=12L)
  ignore(cache.store("a", 1, 6L))
  ignore(cache.store("b", 2, 6L))
  assert_eq(cache.length(), 2)
  assert_eq(cache.byte_size(), 12L)
  assert_true(cache.get("a") is Some(1))
  let evicted = cache.store("c", 3, 6L)
  assert_eq(evicted.length(), 1)
  assert_eq(evicted[0], 2)
  assert_true(cache.get("a") is Some(1))
  assert_true(cache.get("b") is None)
  assert_true(cache.get("c") is Some(3))
  assert_eq(cache.byte_size(), 12L)
  let oversized : Array[Int32] = cache.store("large", 4, 24L)
  assert_eq(oversized.length(), 2)
  assert_eq(cache.length(), 1)
  assert_eq(cache.byte_size(), 24L)
  assert_true(cache.get("large") is Some(4))
  let values = cache.take_all()
  assert_eq(values.length(), 1)
  assert_eq(values[0], 4)
  assert_eq(cache.length(), 0)
  assert_eq(cache.byte_size(), 0L)
}

///|
test "native failed-image cache stays capped and permits retry" {
  let capacity = 3
  let renderer : WgpuRenderer = {
    backend: native_budget_renderer_with_limits(
      native_image_entry_bytes(16, 16) * 4L,
      native_image_entry_bytes(16, 16) * 4L,
      capacity,
    ),
  }
  assert_eq(renderer.backend.failed_images.capacity(), capacity)
  let first = "native-failed://0"
  for index in 0..<=(capacity + 4) {
    let source = "native-failed://\{index}"
    native_budget_fail_image(renderer, source)
    assert_true(renderer.backend.failed_images.length() <= capacity)
    assert_true(renderer.image_resources().length() <= capacity)
  }
  assert_eq(renderer.backend.failed_images.length(), capacity)
  assert_true(renderer.backend.failed_images.get(first) is None)
  assert_true(renderer.backend.image_lifecycle.lookup(first) is None)
  native_budget_complete_image(renderer, first, 16, 16)
  assert_true(renderer.backend.failed_images.get(first) is None)
  assert_true(renderer.backend.decoded_image_cache.get(first) is Some(_))
  match renderer.backend.image_lifecycle.lookup(first) {
    Some(record) => assert_true(record.status == ImageReady)
    None => fail("expected retried source to become ready")
  }
}

///|
test "native dispose clears image caches and lifecycle bookkeeping" {
  let renderer : WgpuRenderer = {
    backend: native_budget_renderer_with_limits(
      native_image_entry_bytes(16, 16) * 4L,
      native_image_entry_bytes(16, 16) * 4L,
      4,
    ),
  }
  native_budget_complete_image(renderer, "native-dispose://ready", 16, 16)
  native_budget_fail_image(renderer, "native-dispose://failed")
  assert_eq(renderer.backend.decoded_image_cache.length(), 1)
  assert_eq(renderer.backend.failed_images.length(), 1)
  assert_true(renderer.image_resources().length() > 0)
  renderer.dispose()
  assert_eq(renderer.backend.image_cache.length(), 0)
  assert_eq(renderer.backend.image_cache.byte_size(), 0L)
  assert_eq(renderer.backend.decoded_image_cache.length(), 0)
  assert_eq(renderer.backend.decoded_image_cache.byte_size(), 0L)
  assert_eq(renderer.backend.failed_images.length(), 0)
  assert_eq(renderer.backend.failed_images.last_used.length(), 0)
  assert_eq(renderer.image_resources().length(), 0)
  assert_eq(renderer.backend.image_cache.clock, 0L)
  assert_eq(renderer.backend.decoded_image_cache.clock, 0L)
  assert_eq(renderer.backend.failed_images.clock, 0L)
}
