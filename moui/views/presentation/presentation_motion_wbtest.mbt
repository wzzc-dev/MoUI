///|
test "presentation scale and slide include an opacity channel" {
  let scale = PresentationTransition::Scale.spec()
  let slide = PresentationTransition::Slide.spec()
  let scale_start = scale.sample_elapsed(0.0)
  let slide_start = slide.sample_elapsed(0.0)
  assert_true(scale_start.style.opacity < 0.01)
  assert_true(scale_start.style.scale.x < 1.0)
  assert_true(slide_start.style.opacity < 0.01)
  assert_true(slide_start.style.offset.y > 0.0)
}

///|
test "presentation none is a zero-duration transition" {
  assert_eq(PresentationTransition::None.spec().duration_ms, 0.0)
}
