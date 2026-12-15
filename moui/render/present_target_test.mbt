///|
fn present_target_test_frame() -> @render.PixelFrame {
  @render.PixelFrame::new(
    width=8,
    height=4,
    row_bytes=32,
    scale_factor=2.0,
    pixels=b"\xff\x00\x00\xff",
  )
}

///|
test "present target defaults to full-frame-only" {
  let presented = Ref(0)
  let target = @render.PresentTarget::new(description="full", present=_frame => {
    presented.val = presented.val + 1
    true
  })
  assert_false(target.supports_partial_present())
  assert_true(target.present(present_target_test_frame()))
  inspect(presented.val, content="1")
  // An unsupported partial call must not be treated as a full-frame present.
  assert_false(
    target.present_partial(present_target_test_frame(), [
      @core.Rect::new(x=1.0, y=1.0, width=2.0, height=2.0),
    ]),
  )
  assert_false(target.present_partial(present_target_test_frame(), []))
  inspect(presented.val, content="1")
}

///|
test "partial present forwards physical rects and empty rects are a no-op" {
  let calls = Ref(0)
  let last_rect = Ref(@core.Rect::new(x=0.0, y=0.0, width=0.0, height=0.0))
  let last_width = Ref(0)
  let last_height = Ref(0)
  let last_count = Ref(0)
  let target = @render.PresentTarget::with_partial_present(
    description="partial",
    present=_ => false,
    present_partial=(frame : @render.PixelFrame, rects : Array[@core.Rect]) => {
      calls.val = calls.val + 1
      last_width.val = frame.width()
      last_height.val = frame.height()
      last_count.val = rects.length()
      last_rect.val = rects[0]
      true
    },
  )
  assert_true(target.supports_partial_present())
  let rect = @core.Rect::new(x=3.0, y=1.0, width=2.0, height=3.0)
  assert_true(target.present_partial(present_target_test_frame(), [rect]))
  inspect(calls.val, content="1")
  inspect(last_width.val, content="8")
  inspect(last_height.val, content="4")
  inspect(last_count.val, content="1")
  assert_true(last_rect.val == rect)
  // Empty rects mean Empty damage: no presenter work and no failure.
  assert_true(target.present_partial(present_target_test_frame(), []))
  inspect(calls.val, content="1")
}

///|
fn present_target_copy_full_frame(
  buffer : FixedArray[Byte],
  frame : @render.PixelFrame,
) -> Unit {
  let row_bytes = frame.width() * 4
  for row in 0..<frame.height() {
    buffer.blit_from_bytes(
      row * row_bytes,
      frame.pixels(),
      row * frame.row_bytes(),
      row_bytes,
    )
  }
}

///|
fn present_target_copy_partial_frame(
  buffer : FixedArray[Byte],
  frame : @render.PixelFrame,
  rects : Array[@core.Rect],
) -> Unit {
  let surface_row_bytes = frame.width() * 4
  let mut source_offset = 0
  for rect in rects {
    let x = rect.origin.x.to_int()
    let y = rect.origin.y.to_int()
    let rect_width = rect.size.width.to_int()
    let rect_height = rect.size.height.to_int()
    let row_bytes = rect_width * 4
    for row in 0..<rect_height {
      buffer.blit_from_bytes(
        (y + row) * surface_row_bytes + x * 4,
        frame.pixels(),
        source_offset + row * row_bytes,
        row_bytes,
      )
    }
    source_offset = source_offset + row_bytes * rect_height
  }
}

///|
test "partial present matches full present on a persistent buffer" {
  let width = 4
  let height = 3
  let surface : FixedArray[Byte] = FixedArray::make(width * height * 4, 0)
  let initial = @render.PixelFrame::new(
    width~,
    height~,
    row_bytes=width * 4,
    scale_factor=1.0,
    pixels=b"\x10\x20\x30\xff\x11\x21\x31\xff\x12\x22\x32\xff\x13\x23\x33\xff\x14\x24\x34\xff\x15\x25\x35\xff\x16\x26\x36\xff\x17\x27\x37\xff\x18\x28\x38\xff\x19\x29\x39\xff\x1a\x2a\x3a\xff\x1b\x2b\x3b\xff",
  )
  let patch = b"\x90\x91\x92\x93\xa0\xa1\xa2\xa3"
  let patch_rect = @core.Rect::new(x=1.0, y=1.0, width=2.0, height=1.0)
  let target = @render.PresentTarget::with_partial_present(
    description="persistent-buffer",
    present=frame => {
      present_target_copy_full_frame(surface, frame)
      true
    },
    present_partial=(frame, rects) => {
      present_target_copy_partial_frame(surface, frame, rects)
      true
    },
  )
  assert_true(target.present(initial))
  assert_true(
    target.present_partial(
      @render.PixelFrame::new(
        width~,
        height~,
        row_bytes=0,
        scale_factor=1.0,
        pixels=patch,
      ),
      [patch_rect],
    ),
  )
  let expected : FixedArray[Byte] = FixedArray::make(width * height * 4, 0)
  present_target_copy_full_frame(expected, initial)
  for row in 1..<2 {
    for column in 1..<3 {
      for channel in 0..<4 {
        expected[(row * width + column) * 4 + channel] = patch[(column - 1) * 4 +
          channel]
      }
    }
  }
  for index in 0..<surface.length() {
    assert_eq(surface[index], expected[index])
  }
}
