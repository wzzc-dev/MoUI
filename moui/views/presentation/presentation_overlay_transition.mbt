///|
/// Map an overlay host child position back to its presentation so the runtime
/// receives the declared transition instead of a fade-only flag. A modal
/// barrier shares the presentation's transition so its scrim fades with the
/// surface; an invisible outside-tap barrier opts out of motion. The mapping
/// mirrors `overlay_host_with_sizing` child order, `OverlayHostNode::layout`,
/// and `place_overlays`: base at 0, then for each presented spec its optional
/// barrier and content.
fn[Msg] overlay_host_child_transition(
  presentations : Array[PresentationSpec[Msg]],
  child_index : Int32,
) -> @core.TransitionSpec? {
  let mut index = 1
  for presentation in presentations {
    if presentation.presented {
      if presentation_needs_barrier(presentation) {
        if index == child_index {
          return if presentation.modality is Modal {
            Some(presentation.transition.spec())
          } else {
            Some(@core.TransitionSpec::new(duration_ms=0.0))
          }
        }
        index = index + 1
      }
      if index == child_index {
        return Some(presentation.transition.spec())
      }
      index = index + 1
    }
  }
  None
}
