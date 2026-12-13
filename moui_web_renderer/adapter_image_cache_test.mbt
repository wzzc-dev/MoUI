///|
test "wgpu web renderer reconciles image lifecycle after host eviction" {
  let present = Ref(true)
  let renderer = @moui_web_renderer.create_renderer(
    canvas_id="moui-web-wasm",
    logical_size=@core.Size::new(width=100.0, height=50.0),
    port=test_port(created=Ref(0), on_image_resource=source => {
      if present.val {
        Some(@render.ImageResourceRecord::ready(source, width=64, height=32))
      } else {
        None
      }
    }),
  )
  renderer.render([
    DrawImage({
      source: "evicted.png",
      frame: @core.Rect::new(x=0.0, y=0.0, width=20.0, height=20.0),
      opacity: 1.0,
      fit: Contain,
      src_rect: None,
    }),
  ])
  assert_true(renderer.image_resources()[0].status == ImageReady)
  present.val = false
  renderer.render([])
  let evicted = renderer.image_resources()
  inspect(evicted.length(), content="1")
  inspect(evicted[0].source, content="evicted.png")
  assert_true(evicted[0].status == ImageDisposed)
  present.val = true
  renderer.render([
    DrawImage({
      source: "evicted.png",
      frame: @core.Rect::new(x=0.0, y=0.0, width=20.0, height=20.0),
      opacity: 1.0,
      fit: Contain,
      src_rect: None,
    }),
  ])
  assert_true(renderer.image_resources()[0].status == ImageReady)
  renderer.dispose()
  inspect(renderer.image_resources().length(), content="0")
}
