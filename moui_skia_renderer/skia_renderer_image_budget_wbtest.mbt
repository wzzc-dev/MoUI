///|
fn skia_budget_complete_image(
  renderer : SkiaRasterRenderer,
  source : String,
  width : Int32,
  height : Int32,
) -> Unit {
  renderer.mark_image_loading(source)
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
fn skia_budget_renderer(
  width : Double,
  height : Double,
) -> SkiaRasterRenderer raise SkiaRendererError {
  create_with_present_target(
    @core.SurfaceMetrics::from_logical(size=@core.Size::new(width~, height~)),
    SkiaPresentTarget::new(description="test", present=_ => true),
  )
}

///|
fn skia_budget_renderer_with_budget(
  width : Double,
  height : Double,
  budget : Int64,
) -> SkiaRasterRenderer raise SkiaRendererError {
  let renderer = skia_budget_renderer(width, height)
  { ..renderer, image_cache_budget_bytes: budget, }
}

///|
test "skia image cache evicts least recently used images within its byte budget" {
  guard skia_available() else { return () }
  let entry_bytes = 16L * 16L * 4L + skia_image_cache_entry_overhead_bytes
  let budget = entry_bytes * 3L
  let renderer = skia_budget_renderer_with_budget(16.0, 16.0, budget) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  let a = "moui-skia-image-budget://a"
  let b = "moui-skia-image-budget://b"
  let c = "moui-skia-image-budget://c"
  let d = "moui-skia-image-budget://d"
  let e = "moui-skia-image-budget://e"
  skia_budget_complete_image(renderer, a, 16, 16)
  skia_budget_complete_image(renderer, b, 16, 16)
  skia_budget_complete_image(renderer, c, 16, 16)
  assert_eq(renderer.image_cache.length(), 3)
  assert_eq(renderer.image_cache_total_bytes, budget)
  // A is the oldest entry before this lookup, so it becomes the most recent.
  assert_true(renderer.skia_image_for_source(a) is Some(_))
  skia_budget_complete_image(renderer, d, 16, 16)
  assert_true(renderer.image_cache.get(a) is Some(_))
  assert_true(renderer.image_cache.get(b) is None)
  assert_true(renderer.image_cache.get(c) is Some(_))
  assert_true(renderer.image_cache.get(d) is Some(_))
  assert_eq(renderer.image_cache.length(), 3)
  assert_true(renderer.image_cache_total_bytes <= budget)
  // B is gone; C is now the least recently used entry and must be next.
  skia_budget_complete_image(renderer, e, 16, 16)
  assert_true(renderer.image_cache.get(c) is None)
  assert_true(renderer.image_cache.get(a) is Some(_))
  assert_true(renderer.image_cache.get(d) is Some(_))
  assert_true(renderer.image_cache.get(e) is Some(_))
  assert_eq(renderer.image_cache.length(), 3)
  assert_eq(renderer.image_cache_total_bytes, budget)
  let mut accounted = 0L
  for source, bytes in renderer.image_cache_entry_bytes {
    accounted = accounted + bytes
    assert_true(renderer.image_cache.get(source) is Some(_))
  }
  assert_eq(accounted, renderer.image_cache_total_bytes)
}

///|
test "skia failed-image cache stays capped and retries an evicted source" {
  guard skia_available() else { return () }
  let retry_path = skia_test_temp_path("moui-skia-failed-cache-retry.png")
  @fs.remove_file(retry_path) catch {
    _ => ()
  }
  defer (@fs.remove_file(retry_path) catch { _ => () })
  let renderer = skia_budget_renderer(4.0, 4.0) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  // The first failure is the oldest entry and is evicted by the fill below.
  assert_true(renderer.skia_image_for_source(retry_path) is None)
  assert_true(renderer.failed_images.get(retry_path) is Some(_))
  let capacity = renderer.failed_image_cache_capacity
  inspect(capacity, content="256")
  for index in 0..<=(capacity + 8) {
    let source = "moui-skia-failed-cache://\{index}"
    ignore(renderer.skia_image_for_source(source))
    assert_true(renderer.failed_images.length() <= capacity)
    assert_true(renderer.image_resources().length() <= capacity)
    assert_eq(
      renderer.failed_image_last_used.length(),
      renderer.failed_images.length(),
    )
  }
  assert_eq(renderer.failed_images.length(), capacity)
  assert_true(renderer.failed_images.get(retry_path) is None)
  assert_true(renderer.image_lifecycle.lookup(retry_path) is None)
  // The evicted key is no longer suppressed: once the file appears, a reload
  // decodes and caches it instead of reusing the old failure.
  match skia_image_data_uri_bytes(skia_test_png_data_uri()) {
    Some(bytes) =>
      @fs.write_bytes_to_file(retry_path, bytes) catch {
        _ => fail("expected the retry fixture write")
      }
    None => fail("expected embedded test PNG bytes")
  }
  match renderer.skia_image_for_source(retry_path) {
    Some(image) => {
      inspect(image.width(), content="1")
      inspect(image.height(), content="1")
    }
    None => fail("expected the evicted failed source to retry")
  }
  assert_true(renderer.failed_images.get(retry_path) is None)
  assert_true(renderer.image_cache.get(retry_path) is Some(_))
  guard renderer.image_lifecycle.lookup(retry_path) is Some(ready) else {
    fail("expected the retried source to regain a ready lifecycle record")
  }
  assert_true(ready.status == ImageReady)
}

///|
test "skia reset and dispose clear image and failed-image caches" {
  guard skia_available() else { return () }
  let renderer = skia_budget_renderer(4.0, 4.0) catch {
    err => fail("expected Skia renderer creation: \{err.message()}")
  }
  skia_budget_complete_image(renderer, "moui-skia-cache-clear://ready", 4, 4)
  ignore(renderer.skia_image_for_source("moui-skia-cache-clear://missing"))
  assert_eq(renderer.image_cache.length(), 1)
  assert_eq(renderer.failed_images.length(), 1)
  assert_true(renderer.image_cache_total_bytes > 0L)
  renderer.reset_host_caches()
  assert_eq(renderer.image_cache.length(), 0)
  assert_eq(renderer.image_cache_entry_bytes.length(), 0)
  assert_eq(renderer.image_cache_last_used.length(), 0)
  assert_eq(renderer.image_cache_total_bytes, 0L)
  assert_eq(renderer.failed_images.length(), 0)
  assert_eq(renderer.failed_image_last_used.length(), 0)
  skia_budget_complete_image(renderer, "moui-skia-cache-clear://again", 4, 4)
  ignore(
    renderer.skia_image_for_source("moui-skia-cache-clear://missing-again"),
  )
  assert_eq(renderer.image_cache.length(), 1)
  assert_eq(renderer.failed_images.length(), 1)
  renderer.dispose()
  assert_eq(renderer.image_cache.length(), 0)
  assert_eq(renderer.image_cache_entry_bytes.length(), 0)
  assert_eq(renderer.image_cache_last_used.length(), 0)
  assert_eq(renderer.image_cache_total_bytes, 0L)
  assert_eq(renderer.failed_images.length(), 0)
  assert_eq(renderer.failed_image_last_used.length(), 0)
}
