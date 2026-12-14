///|
test "testkit descriptor is renderer-neutral contract metadata" {
  let descriptor = @moui_renderer_testkit.contract_descriptor()
  inspect(descriptor.description, content="renderer contract test")
  assert_true(descriptor.supported_targets.contains(Native))
}

///|
test "testkit session defaults are full-surface and independent" {
  let first = @moui_renderer_testkit.contract_session(present_count=() => 1)
  let second = @moui_renderer_testkit.contract_session(present_count=() => 2)
  assert_true(
    first.surface_damage_capability()
    is @render.SurfaceDamageCapability::FullSurfaceOnly,
  )
  inspect(first.present_count(), content="1")
  inspect(second.present_count(), content="2")
}
