///|
priv struct ElementEventResult {
  changed : Bool
  activated : Bool
  captured : Bool
  handled : Bool
  stop_propagation : Bool
  prevent_default : Bool
  capture_target : ElementId?
  focused : ElementId?
  deliveries : Array[() -> Unit]
  gesture : PointerGestureTrace
}

///|
fn ElementEventResult::empty() -> ElementEventResult {
  {
    changed: false,
    activated: false,
    captured: false,
    handled: false,
    stop_propagation: false,
    prevent_default: false,
    capture_target: None,
    focused: None,
    deliveries: [],
    gesture: PointerGestureTrace::empty(),
  }
}

///|
fn ElementNode::has_dirty_layout(self : ElementNode) -> Bool {
  self.dirty.has_layout()
}

///|
fn ElementNode::has_dirty_paint(self : ElementNode) -> Bool {
  self.dirty.has_paint()
}

///|
fn ElementNode::has_dirty_platform(self : ElementNode) -> Bool {
  self.dirty.has_platform()
}

///|
fn ElementNode::has_dirty_semantics(self : ElementNode) -> Bool {
  self.dirty.has_semantics()
}

///|
fn ElementNode::refresh_descendant_dirty_flags(self : ElementNode) -> Unit {
  self.dirty.descendant_build = self.children.any(child => {
    child.dirty.has_build()
  })
  self.dirty.descendant_layout = self.children.any(child => {
    child.dirty.has_layout()
  })
  self.dirty.descendant_paint = self.children.any(child => {
    child.dirty.has_paint()
  })
  self.dirty.descendant_semantics = self.children.any(child => {
    child.dirty.has_semantics()
  })
  self.dirty.descendant_platform = self.children.any(child => {
    child.dirty.has_platform()
  })
}

///|
fn ElementNode::view_tree_inspector_snapshot(
  self : ElementNode,
) -> ViewTreeInspectorSnapshot {
  let nodes : Array[ViewInspectorSummary] = []
  self.collect_view_summaries(nodes, depth=0)
  {
    root_kind: runtime_view_node_inspector_kind_label(self.view_node),
    node_count: nodes.length(),
    control_count: self.inspector_control_count(),
    modified_count: self.inspector_modified_count(),
    dirty_build_count: nodes.filter(node => node.needs_build).length(),
    dirty_layout_count: nodes.filter(node => node.needs_layout).length(),
    dirty_paint_count: nodes.filter(node => node.needs_paint).length(),
    nodes,
  }
}

///|
fn ElementNode::inspector_layout_cache_hits(self : ElementNode) -> Int32 {
  let mut total = self.layout_cache.hit_count
  for child in self.children {
    total = total + child.inspector_layout_cache_hits()
  }
  total
}

///|
fn ElementNode::inspector_layout_cache_misses(self : ElementNode) -> Int32 {
  let mut total = self.layout_cache.miss_count
  for child in self.children {
    total = total + child.inspector_layout_cache_misses()
  }
  total
}

///|
fn ElementNode::inspector_render_cache_hits(self : ElementNode) -> Int32 {
  let mut total = self.render_cache.hit_count
  for child in self.children {
    total = total + child.inspector_render_cache_hits()
  }
  total
}

///|
fn ElementNode::inspector_render_cache_misses(self : ElementNode) -> Int32 {
  let mut total = self.render_cache.miss_count
  for child in self.children {
    total = total + child.inspector_render_cache_misses()
  }
  total
}

///|
fn ElementNode::inspector_hit_path(
  self : ElementNode,
  point : @core.Point,
  render : RenderNode,
  node_to_screen~ : Transform2D = Transform2D::identity(),
  clip~ : Rect? = None,
) -> Array[Int32] {
  let path = [self.id.value()]
  let own_screen_frame = render.screen_frame(node_to_screen)
  let child_clip : Rect? = if render.clips_children {
    Some(runtime_clip_intersection(clip, own_screen_frame))
  } else {
    clip
  }
  let mut index = self.children.length() - 1
  while index >= 0 {
    if index < render.children.length() &&
      ({
        let child_to_screen = render.child_to_screen(
          node_to_screen,
          render.children[index],
        )
        if runtime_point_hits_frame(
            point,
            render.children[index].screen_frame(child_to_screen),
            child_clip,
          ) {
          path.append(
            self.children[index].inspector_hit_path(
              point,
              render.children[index],
              node_to_screen=child_to_screen,
              clip=child_clip,
            ),
          )
          true
        } else {
          false
        }
      }) {
      return path
    }
    index = index - 1
  }
  path
}

///|
fn ElementNode::collect_view_summaries(
  self : ElementNode,
  nodes : Array[ViewInspectorSummary],
  depth~ : Int32,
) -> Unit {
  nodes.push({
    element_id: self.id.value(),
    kind: runtime_view_node_inspector_kind_label(self.view_node),
    key: match self.key {
      Some(key) => key.value()
      None => ""
    },
    depth,
    child_count: self.children.length(),
    needs_build: self.dirty.needs_build,
    needs_layout: self.dirty.needs_layout,
    needs_paint: self.dirty.needs_paint,
  })
  for child in self.children {
    child.collect_view_summaries(nodes, depth=depth + 1)
  }
}

///|
fn ElementNode::inspector_control_count(self : ElementNode) -> Int32 {
  let mut count = if runtime_view_node_inspector_is_control(self.view_node) {
    1
  } else {
    0
  }
  for child in self.children {
    count = count + child.inspector_control_count()
  }
  count
}

///|
fn ElementNode::inspector_modified_count(self : ElementNode) -> Int32 {
  let mut count = if self.view_node.identity().kind.has_prefix("Modified<") {
    1
  } else {
    0
  }
  for child in self.children {
    count = count + child.inspector_modified_count()
  }
  count
}

///|
/// Root-to-node search used by single-id callers (focus moves, dev restore,
/// one-shot scroll marks). `visits` counts every element examined so the
/// runtime's dirty-marking visit statistics include these searches; bulk
/// marking must not use this per-id path (it is O(N) per id).
fn ElementNode::mark_paint_dirty_by_id(
  self : ElementNode,
  id : ElementId,
  visits : Ref[Int32],
) -> Bool {
  visits.val = visits.val + 1
  if self.id == id {
    self.dirty.mark_paint()
    self.render_cache.clear()
    true
  } else {
    for child in self.children {
      if child.mark_paint_dirty_by_id(id, visits) {
        self.dirty.mark_paint_descendant()
        self.render_cache.invalidate_composition()
        return true
      }
    }
    false
  }
}

///|
fn ElementNode::mark_semantics_dirty_by_id(
  self : ElementNode,
  id : ElementId,
  visits : Ref[Int32],
) -> Bool {
  visits.val = visits.val + 1
  if self.id == id {
    self.dirty.mark_semantics()
    true
  } else {
    for child in self.children {
      if child.mark_semantics_dirty_by_id(id, visits) {
        self.dirty.mark_semantics_descendant()
        return true
      }
    }
    false
  }
}

///|
fn ElementNode::invalidate_uncommitted_semantics(self : ElementNode) -> Unit {
  // Nodes omitted from the committed tree stay invalidated. That lets hidden
  // and merged descendants rebuild their contribution when an ancestor needs
  // it again without retaining an unreachable duplicate subtree.
  self.dirty.needs_semantics = true
  self.semantics_cache.clear()
  for child in self.children {
    child.invalidate_uncommitted_semantics()
  }
}

///|
/// One post-order pass over the element tree that both collects the elements
/// whose own dirty flags are set into the per-kind id sets and lifts
/// semantics/platform dirtiness onto their ancestors.
///
/// The ancestor lift is what the per-id root-to-node searches used to do one id
/// at a time (`mark_semantics_dirty_by_id` still serves single-id callers, and
/// the platform channel had an equivalent search used only by bulk marking).
/// Raising the flags from this pass instead keeps a frame's marking step
/// linear in the tree size: N dirty elements used to cost O(N²) node visits
/// for semantics and again for platform, because every queued id re-walked the
/// tree from the root. A node is visited once, and its own-subtree dirtiness
/// is folded into the parent on the way back up, which is exactly the
/// ancestor set the per-id searches used to mark.
///
/// Returns the number of elements visited so callers can pin the linear shape
/// in tests without wall-clock timing.
fn ElementNode::collect_dirty_element_ids_by_kind(
  self : ElementNode,
  all_ids : DirtyIdSet,
  build_ids : DirtyIdSet,
  layout_ids : DirtyIdSet,
  paint_ids : DirtyIdSet,
  semantics_ids : DirtyIdSet,
  platform_ids : DirtyIdSet,
) -> Int32 {
  if self.dirty.needs_build ||
    self.dirty.needs_layout ||
    self.dirty.needs_paint ||
    self.dirty.needs_semantics ||
    self.dirty.needs_platform {
    all_ids.push(self.id)
  }
  if self.dirty.needs_build {
    build_ids.push(self.id)
  }
  if self.dirty.needs_layout {
    layout_ids.push(self.id)
  }
  if self.dirty.needs_paint {
    paint_ids.push(self.id)
  }
  if self.dirty.needs_semantics {
    semantics_ids.push(self.id)
  }
  if self.dirty.needs_platform {
    platform_ids.push(self.id)
  }
  let mut visited = 1
  for child in self.children {
    visited = visited +
      child.collect_dirty_element_ids_by_kind(
        all_ids, build_ids, layout_ids, paint_ids, semantics_ids, platform_ids,
      )
    // The child has already folded its own subtree, so its flags describe
    // every dirty descendant below it; lift that onto this node.
    if child.dirty.has_semantics() {
      self.dirty.mark_semantics_descendant()
    }
    if child.dirty.has_platform() {
      self.dirty.mark_platform_descendant()
    }
  }
  visited
}

///|
fn ElementNode::mark_subtree_layout_dirty(self : ElementNode) -> Unit {
  self.dirty.mark_layout()
  self.clear_cached_layout_and_paint()
  for child in self.children {
    child.mark_subtree_layout_dirty()
  }
}

///|
fn ElementNode::clear_cached_layout_and_paint(self : ElementNode) -> Unit {
  self.layout_cache.clear()
  self.render_cache.clear()
}
