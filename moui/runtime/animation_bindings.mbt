///|
/// Resolve the elements a timeline tick must damage from the
/// caller-declared animation bindings.
///
/// The walk is over the current element tree, not the previous render
/// tree: bindings are keyed by view identity, so they survive rebuilds
/// and remounts, and a target that has not been painted yet still gets
/// damaged through its first paint. A binding whose target key matches
/// no element is skipped; an empty result means the caller must fall
/// back to the previous tree's animating owners, then to the full root.
///
/// Resolution is O(bindings x tree) on the tick path. Binding counts
/// are expected to be small (one per clock consumer), and the walk
/// stops at the first match per binding.
fn RuntimeState::animation_binding_targets(
  self : RuntimeState,
) -> Array[ElementId] {
  let targets : Array[ElementId] = []
  let seen : Map[Int32, Bool] = Map([])
  for (_, element_key) in self.animfocus.animation_bindings.to_array() {
    match find_element_id_by_key(self.element_tree.root, element_key) {
      Some(id) =>
        if !seen.contains(id.value()) {
          seen[id.value()] = true
          targets.push(id)
        }
      None => ()
    }
  }
  targets
}

///|
fn find_element_id_by_key(node : ElementNode, key : String) -> ElementId? {
  match node.view_node.identity().key {
    Some(identity_key) =>
      if identity_key.value() == key {
        Some(node.id)
      } else {
        find_element_id_by_key_in_children(node, key)
      }
    None => find_element_id_by_key_in_children(node, key)
  }
}

///|
fn find_element_id_by_key_in_children(
  node : ElementNode,
  key : String,
) -> ElementId? {
  for child in node.children {
    match find_element_id_by_key(child, key) {
      Some(id) => return Some(id)
      None => ()
    }
  }
  None
}
