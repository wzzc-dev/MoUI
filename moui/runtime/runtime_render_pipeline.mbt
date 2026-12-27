///|
fn RuntimeState::request_redraw(self : RuntimeState) -> Unit {
  self.dirty.needs_redraw = true
  match self.redraw_callback {
    Some(callback) => callback()
    None => ()
  }
}

///|
fn RuntimeState::request_rebuild_wakeup(self : RuntimeState) -> Unit {
  if !self.dirty.needs_redraw {
    self.dirty.rebuild_wakeup_redraw = true
  }
  self.request_redraw()
}

///|
fn RuntimeState::mark_visual_work(self : RuntimeState) -> Unit {
  self.dirty.rebuild_wakeup_redraw = false
}

///|
/// Why a paint pass wants the whole surface.
///
/// `Absolute` covers changes placement tracking cannot describe: global input
/// whose paint effects leave bounds untouched (environment, viewport,
/// activation), element structure changes, and exit ghosts, which are command
/// snapshots with no render node to compare. `Placement` covers layout moving
/// content; `DamageIndex::placement_changes` can localize it once both the
/// previous and current render trees exist.
priv enum FullDamageClass {
  Absolute(String)
  Placement(String)
}

///|
fn RuntimeState::ensure_full_surface_damage(
  self : RuntimeState,
  reason : FullDamageClass,
) -> Unit {
  if self.dirty.full_damage_reason is None {
    self.dirty.full_damage_reason = Some(reason)
  }
}

///|
fn RuntimeState::settle_rebuild_wakeup(self : RuntimeState) -> Unit {
  if self.dirty.rebuild_wakeup_redraw &&
    !self.dirty.needs_rebuild &&
    !self.dirty.needs_layout &&
    !self.dirty.needs_paint &&
    !self.animfocus.active_animations &&
    !self.animfocus.timeline_active {
    self.dirty.needs_redraw = false
    self.dirty.rebuild_wakeup_redraw = false
  }
}

///|
fn RuntimeState::ensure_render_tree(self : RuntimeState) -> Unit {
  try self.ensure_render_tree_checked() catch {
    err => self.record_render_failure(err)
  } noraise {
    _ => ()
  }
}

///|
fn RuntimeState::ensure_render_tree_checked(
  self : RuntimeState,
) -> Unit raise RuntimeRenderError {
  self.rebuild_if_possible()
  if self.dirty.needs_layout || self.dirty.needs_paint {
    self.ensure_layout_tree_checked()
    self.render_current_tree()
  }
  if self.dirty.needs_platform {
    self.refresh_platform_tree_checked()
  }
}

///|
fn RuntimeState::refresh_platform_tree(self : RuntimeState) -> Unit {
  try self.refresh_platform_tree_checked() catch {
    err => self.record_render_failure(err)
  } noraise {
    _ => ()
  }
}

///|
fn RuntimeState::refresh_platform_tree_checked(
  self : RuntimeState,
) -> Unit raise RuntimeRenderError {
  self.ensure_layout_tree_checked()
  self.platform_tree = {
    root: self.element_tree.root.platform_with_environment(
      self.layout_tree.root,
      RenderEnvironment::from_environment(self.environment).with_text_system(
        self.text_system,
      ),
      environment_id=environment_identity(self.environment),
    ),
  }
  self.dirty.needs_platform = false
  self.dirty.dirty_platform_elements.clear()
  self.refresh_dirty_element_queue()
  self.settle_rebuild_wakeup()
}

///|
fn RuntimeState::ensure_layout_tree(self : RuntimeState) -> Unit {
  try self.ensure_layout_tree_checked() catch {
    err => self.record_render_failure(err)
  } noraise {
    _ => ()
  }
}

///|
fn RuntimeState::ensure_layout_tree_checked(
  self : RuntimeState,
) -> Unit raise RuntimeRenderError {
  ignore(
    settle_layout_fixpoint(
      needs_work=() => {
        self.dirty.needs_rebuild ||
        self.dirty.needs_layout ||
        self.layout_instability_injected.val
      },
      layout_once=() => self.layout_current_tree(),
      max_passes=runtime_layout_fixpoint_limit(),
    ),
  )
  // Overlay/presentation placement runs after the layout fixpoint so anchor
  // resolution never re-enters layout and never keys layout caches.
  self.apply_overlay_placements()
}

///|
fn runtime_layout_fixpoint_limit() -> Int32 {
  64
}

///|
/// Drive a layout fixpoint with an injected work predicate. Production passes
/// the runtime's dirty flags; tests pass a predicate that never settles to
/// exercise the typed failure without relying on a hostile view tree.
fn settle_layout_fixpoint(
  needs_work~ : () -> Bool,
  layout_once~ : () -> Unit,
  max_passes~ : Int32,
) -> Int32 raise RuntimeRenderError {
  let mut passes = 0
  while needs_work() {
    if passes >= max_passes {
      raise RuntimeLayoutNotStable(
        RuntimeRenderFailure::new(
          stage="layout",
          message="runtime layout did not stabilize after " +
            max_passes.to_string() +
            " passes",
          recoverable=true,
        ),
      )
    }
    passes = passes + 1
    layout_once()
  }
  passes
}

///|
/// The placed tree an input event is dispatched against. Layout is normally
/// already settled by the previous frame; a key press or IME commit that needs
/// geometry (a caret move in a multiline field measures the line it lands on)
/// must not act on a stale tree, so settle it first when it is dirty.
fn RuntimeState::layout_tree_for_input(self : RuntimeState) -> PlacedNode {
  if self.dirty.needs_rebuild || self.dirty.needs_layout {
    self.ensure_layout_tree()
  }
  self.layout_tree.root
}

///|
fn RuntimeState::layout_current_tree(self : RuntimeState) -> Unit {
  self.rebuild_if_possible()
  self.stats.layout_pass_count = self.stats.layout_pass_count + 1
  self.layout_tree = {
    root: self.element_tree.root.place_with_text_system(
      Rect::new(x=0.0, y=0.0, width=self.size.width, height=self.size.height),
      environment=self.environment,
      text_system=self.text_system,
      environment_id=environment_identity(self.environment),
    ),
  }
  // A fresh placed tree invalidates the previous overlay collect (C3): the
  // next placement pass must re-resolve overrides against these anchors.
  self.bump_overlay_input_generation()
  self.anchor_registry.clear()
  self.element_tree.root.collect_anchor_frames(
    self.layout_tree.root,
    self.anchor_registry,
    Transform2D::identity(),
  )
  self.dirty.needs_rebuild = false
  self.dirty.needs_layout = false
  self.dirty.dirty_layout_elements.clear()
  self.refresh_dirty_element_queue()
  ignore(self.try_pending_scroll_from_current_layout())
}

///|
/// Compute final overlay frames from the fresh anchor registry. Overlay hosts
/// position their presentation children during layout only provisionally
/// (correct sizes, placeholder origins); this pass resolves the anchors and,
/// when a computed frame differs from the placed frame, re-places the tree
/// with the overrides applied. The registry is position-snapshotted from the
/// base tree, so the resolved frames are stable across subsequent cache hits.
///
/// C3: the pass is generation-gated and the re-place is localized. When no
/// input that `place_overlays` could observe changed since the previous
/// collect (no event, message, rebuild, layout pass, semantics action, or
/// focus move), the previous overrides, dismissal layer stack, and surface
/// lifecycle stay valid and the whole traversal is skipped — idle frames and
/// the repeated `ensure_layout_tree` calls within one frame pay nothing. When
/// it does run, only the spine from the root to each host (inclusive) is
/// forced to re-place; unaffected sibling subtrees hit their per-node place
/// caches and keep their previous `PlacedNode` verbatim, so an open dropdown
/// no longer re-places the whole application on every layout frame.
fn RuntimeState::apply_overlay_placements(self : RuntimeState) -> Unit {
  if self.overlay_collected_at_generation == self.overlay_input_generation {
    return
  }
  let context : @core.OverlayPlacementContext = {
    viewport: Rect::new(
      x=0.0,
      y=0.0,
      width=self.size.width,
      height=self.size.height,
    ),
    host_frame: Rect::new(x=0.0, y=0.0, width=0.0, height=0.0),
    child_sizes: self.layout_tree.root.children.map(child => child.frame.size),
    anchor_frames: self.anchor_registry.snapshot(),
    state: self.element_tree.root.control.view_state,
    layout_direction: self.environment.layout_direction,
  }
  let overrides : Array[(Int32, Array[(Int32, Rect)])] = []
  let spines : Array[ElementId] = []
  let layers : Array[ElementId] = []
  let active_surfaces : Array[(ElementId, TransitionSpec?)] = []
  self.stats.overlay_collect_count = self.stats.overlay_collect_count + 1
  collect_overlay_overrides(
    self.element_tree.root,
    self.layout_tree.root,
    Transform2D::identity(),
    context,
    [],
    overrides,
    spines,
    layers,
    active_surfaces,
  )
  self.overlay_collected_at_generation = self.overlay_input_generation
  self.layer_stack = layers
  self.track_overlay_surface_lifecycle(active_surfaces)
  if overrides.is_empty() {
    self.overlay_overrides = []
    return
  }
  self.overlay_overrides = overrides
  // Force a re-place that consumes the overrides. Nodes on a host spine skip
  // their place cache; every other subtree consults its per-node place cache
  // and is reused verbatim when nothing touched it (C3).
  let affected = DirtyIdSet::new()
  for id in spines {
    affected.push(id)
  }
  self.layout_tree = {
    root: self.element_tree.root.place_with_text_system(
      Rect::new(x=0.0, y=0.0, width=self.size.width, height=self.size.height),
      environment=self.environment,
      text_system=self.text_system,
      overlay_overrides=self.overlay_overrides,
      overlay_affected=Some(affected),
      environment_id=environment_identity(self.environment),
    ),
  }
  // Ancestor render caches embed descendant paint bounds; the re-place moved
  // overlay frames, so every cache along the hosts' ancestor spines is stale.
  for id in spines {
    self.mark_dirty(id)
  }
  // Re-placing an overlay moves clean in-flow pixels as well as the overlay
  // itself. Placement tracking compares screen-space bounds across frames, so
  // those exposed strips are now covered by the moved ids' previous bounds.
  self.ensure_full_surface_damage(Placement("overlay placement changed"))
  self.dirty.needs_paint = true
  self.dirty.needs_redraw = true
}

///|
/// Descend the element/placed trees in lockstep and collect final overlay
/// frames for every node that reports `place_overlays` positions differing
/// from its currently placed child frames. `spines` receives the ancestor
/// element paths (including the host) of every host whose frames changed, so
/// stale ancestor render caches can be cleared.
///
/// C3: `path` is one shared stack (push on entry, pop on exit) instead of a
/// per-node copy, so the traversal allocates nothing for non-host nodes;
/// host spines are still flattened into `spines` exactly as before.
fn collect_overlay_overrides(
  element : ElementNode,
  placed : PlacedNode,
  node_to_screen : Transform2D,
  context : @core.OverlayPlacementContext,
  path : Array[ElementId],
  out : Array[(Int32, Array[(Int32, Rect)])],
  spines : Array[ElementId],
  layers : Array[ElementId],
  active_surfaces : Array[(ElementId, TransitionSpec?)],
) -> Unit {
  path.push(element.id)
  match
    element.view_node.place_overlays({
      ..context,
      host_frame: runtime_screen_frame(node_to_screen, placed.frame),
      child_sizes: placed.children.map(child => child.frame.size),
      state: element.control.view_state,
    }) {
    Some(pairs) => {
      // Overrides must cover every overlay-positioned child: the re-place
      // rebuilds the spine and would otherwise drop unchanged children back to
      // their provisional frames.
      let any_changed = pairs
        .iter()
        .any(pair => {
          pair.0 < placed.children.length() &&
          placed.children[pair.0].frame != pair.1
        })
      if any_changed {
        out.push((element.id.value(), pairs))
        for id in path {
          spines.push(id)
        }
      }
      if pairs.length() > 0 &&
        element.view_node.keyboard_policy() is TopMostDismissal {
        layers.push(element.id)
      }
      for pair in pairs {
        if pair.0 < element.children.length() {
          active_surfaces.push(
            (
              element.children[pair.0].id,
              element.view_node.overlay_child_transition(pair.0),
            ),
          )
        }
      }
    }
    None => ()
  }
  for index, child in element.children {
    if index < placed.children.length() {
      let child_placed = placed.children[index]
      let child_to_screen = if placed.overlay_child_indices.contains(index) {
        runtime_overlay_to_screen(child_placed.frame)
      } else {
        runtime_child_to_screen(
          node_to_screen,
          placed.child_transform,
          child_placed.frame,
        )
      }
      collect_overlay_overrides(
        child, child_placed, child_to_screen, context, path, out, spines, layers,
        active_surfaces,
      )
    }
  }
  ignore(path.remove(path.length() - 1))
}

///|
fn RuntimeState::render_current_tree(self : RuntimeState) -> Unit {
  let previous_render = self.render_tree
  let dirty_ids = self.dirty.dirty_paint_elements.to_array()
  // Layout work can move clean subtrees that never enter the paint-dirty id
  // set. `compute_damage_region` compares screen-space placement across the
  // two render trees to recover those exposed strips, so a layout frame is a
  // placement request rather than an unconditional full surface.
  let layout_work = self.dirty.needs_layout
  let force_full_reason = match self.dirty.full_damage_reason {
    Some(reason) => Some(reason)
    None =>
      if previous_render.root.element_id.value() == 0 {
        Some(Absolute("initial frame"))
      } else if layout_work {
        Some(Placement("layout changed"))
      } else {
        None
      }
  }
  self.ensure_layout_tree()
  self.stats.paint_pass_count = self.stats.paint_pass_count + 1
  self.render_tree = {
    root: self.element_tree.root.render_focused_with_text_system(
      self.layout_tree.root,
      focused=self.animfocus.focused_element,
      environment=self.environment,
      text_system=self.text_system,
      now_ms=self.animfocus.now_ms,
      overlay_enter=self.overlay_enter_transitions,
    ),
  }
  // An in-flight enter transition changes scale/offset as well as opacity;
  // the transformed bounds can extend past the surface's static paint bounds.
  let enter_transition_active = self.overlay_enter_transitions.any(entry => {
    let elapsed = self.animfocus.now_ms - entry.started_ms
    entry.spec.sample_elapsed(elapsed).progress < 1.0
  })
  if enter_transition_active {
    self.ensure_full_surface_damage(Absolute("overlay transition"))
  }
  // Fold the per-subtree animation flag up to the root: if any painted node
  // reported a mid-animation sample, keep the host ticking redraws until the
  // animation settles. Controls clear this once progress reaches 1.0. Exit
  // ghosts are command snapshots without render nodes, so their in-flight
  // fades must be latched here explicitly or they freeze mid-fade.
  self.animfocus.active_animations = self.render_tree.root.animating ||
    !self.exiting_overlays.is_empty()
  // If an animation is still in flight, request another frame right after the
  // paint that observed it. This is evaluated after `active_animations` and
  // the timeline latch are updated, so once everything settles the flag flips
  // false and the redraw loop stops naturally instead of ticking one extra
  // frame forever.
  if self.animfocus.active_animations || self.animfocus.timeline_active {
    self.dirty.needs_redraw = true
    match self.redraw_callback {
      Some(callback) => callback()
      None => ()
    }
  }
  let damage = self.compute_damage_region(
    previous_render,
    self.render_tree,
    dirty_ids,
    force_full_reason~,
  )
  self.stats.last_damage_region = damage
  // One count per paint pass, not per frame: a pass that localizes to rects
  // proves the dirty ids carried concrete bounds; a full pass is the
  // fail-closed fallback. Empty passes carry no pixels and count neither.
  match damage {
    Rects(_) =>
      self.stats.element_damage_frames = self.stats.element_damage_frames + 1
    FullSurface(_) =>
      self.stats.element_damage_full_frames = self.stats.element_damage_full_frames +
        1
    Empty => ()
  }
  // Accumulate across paint passes: events can force a paint
  // (`ensure_render_tree`) long before the host builds the next frame, and
  // each pass's damage describes only what that pass re-painted. The frame
  // must carry the union of everything painted since the last frame, or the
  // renderer clips away earlier changes and stale pixels ghost through.
  self.dirty.accumulated_damage = self.dirty.accumulated_damage.union_with(
    damage,
    surface=Rect::new(
      x=0.0,
      y=0.0,
      width=self.size.width,
      height=self.size.height,
    ),
  )
  self.dirty.full_damage_reason = None
  self.dirty.needs_rebuild = false
  self.dirty.needs_layout = false
  self.dirty.needs_paint = false
  self.dirty.dirty_paint_elements.clear()
  self.refresh_dirty_element_queue()
  if self.dirty.needs_platform {
    self.refresh_platform_tree()
  }
}

///|
fn RuntimeState::compute_damage_region(
  self : RuntimeState,
  previous : RenderTree,
  current : RenderTree,
  dirty_ids : Array[ElementId],
  force_full_reason~ : FullDamageClass?,
) -> DamageRegion {
  let placement_reason = match force_full_reason {
    Some(Absolute(reason)) => return DamageRegion::full(reason)
    Some(Placement(reason)) => Some(reason)
    None => None
  }
  // Exit ghosts are command snapshots painted outside the render tree, so
  // placement tracking has no node to compare for their in-flight fades.
  match placement_reason {
    Some(reason) =>
      if !self.exiting_overlays.is_empty() {
        return DamageRegion::full(reason)
      }
    None => ()
  }
  // Every id in the dirty set was marked paint-dirty on itself, so its
  // own paint output may change anywhere inside its bounds. Descendant
  // rects never cover that: a scroll offset that an ancestor re-paints
  // moves content across the whole subtree, and clearing only the leaf
  // rects would leave previous-frame pixels (e.g. a scrolled image)
  // ghosting outside them. Union each id's previous and current damage
  // bounds unconditionally. One pass per tree keeps the index build O(n)
  // regardless of the number of dirty ids.
  let previous_index = DamageIndex::build(previous.root)
  let current_index = DamageIndex::build(current.root)
  let ids = dirty_ids
  if placement_reason is Some(_) {
    let seen : Map[Int32, Bool] = Map([])
    for id in ids {
      seen[id.value()] = true
    }
    for id in current_index.placement_changes(previous_index) {
      if !seen.contains(id.value()) {
        ids.push(id)
        seen[id.value()] = true
      }
    }
  }
  if ids.is_empty() {
    // Layout ran but nothing moved, faded or re-painted, so there is no pixel
    // to update. Without a placement request an empty dirty set still means
    // the caller could not describe its change.
    return match placement_reason {
      Some(_) => DamageRegion::empty()
      None => DamageRegion::full("dirty bounds unavailable")
    }
  }
  let surface = Rect::new(
    x=0.0,
    y=0.0,
    width=self.size.width,
    height=self.size.height,
  )
  let rects : Array[Rect] = []
  let mut missing_bounds = false
  for id in ids {
    let mut found_bounds = false
    match previous_index.damage_bounds(id) {
      Some(bounds) => {
        rects.push(bounds)
        found_bounds = true
      }
      None => ()
    }
    match current_index.damage_bounds(id) {
      Some(bounds) => {
        rects.push(bounds)
        found_bounds = true
      }
      None => ()
    }
    if !found_bounds {
      missing_bounds = true
    }
  }
  if missing_bounds || rects.is_empty() {
    DamageRegion::full("dirty bounds unavailable")
  } else {
    DamageRegion::from_rects(rects, surface)
  }
}

///|
fn RuntimeState::queue_dirty_element(
  self : RuntimeState,
  id : ElementId,
) -> Unit {
  self.dirty.dirty_elements.push(id)
}

///|
fn RuntimeState::queue_build_dirty(self : RuntimeState, id : ElementId) -> Unit {
  self.dirty.dirty_build_elements.push(id)
}

///|
fn RuntimeState::queue_layout_dirty(
  self : RuntimeState,
  id : ElementId,
) -> Unit {
  self.dirty.dirty_layout_elements.push(id)
}

///|
fn RuntimeState::queue_paint_dirty(self : RuntimeState, id : ElementId) -> Unit {
  self.dirty.dirty_paint_elements.push(id)
}

///|
fn RuntimeState::queue_semantics_dirty(
  self : RuntimeState,
  id : ElementId,
) -> Unit {
  self.dirty.dirty_semantics_elements.push(id)
}

///|
fn RuntimeState::queue_platform_dirty(
  self : RuntimeState,
  id : ElementId,
) -> Unit {
  self.dirty.dirty_platform_elements.push(id)
}

///|
fn RuntimeState::mark_build_dirty(self : RuntimeState, id : ElementId) -> Unit {
  self.mark_visual_work()
  self.queue_dirty_element(id)
  self.queue_build_dirty(id)
  self.queue_layout_dirty(id)
  self.queue_paint_dirty(id)
  self.queue_semantics_dirty(id)
  self.queue_platform_dirty(id)
  self.dirty.needs_rebuild = true
  self.dirty.needs_layout = true
  self.dirty.needs_paint = true
  self.dirty.needs_semantics = true
  self.dirty.needs_platform = true
  self.dirty.needs_redraw = true
}

///|
fn RuntimeState::mark_layout_dirty(self : RuntimeState, id : ElementId) -> Unit {
  self.mark_visual_work()
  self.queue_dirty_element(id)
  self.queue_layout_dirty(id)
  self.queue_paint_dirty(id)
  self.queue_semantics_dirty(id)
  self.queue_platform_dirty(id)
  self.dirty.needs_layout = true
  self.dirty.needs_paint = true
  self.dirty.needs_semantics = true
  self.dirty.needs_platform = true
  self.dirty.needs_redraw = true
}

///|
fn RuntimeState::mark_dirty(self : RuntimeState, id : ElementId) -> Unit {
  self.mark_visual_work()
  self.queue_dirty_element(id)
  self.queue_paint_dirty(id)
  let visits = Ref(0)
  ignore(self.element_tree.root.mark_paint_dirty_by_id(id, visits))
  self.stats.dirty_mark_visit_count = self.stats.dirty_mark_visit_count +
    visits.val
  self.dirty.needs_paint = true
  self.dirty.needs_redraw = true
}

///|
fn RuntimeState::mark_semantics_dirty(
  self : RuntimeState,
  id : ElementId,
) -> Unit {
  self.queue_semantics_dirty(id)
  let visits = Ref(0)
  ignore(self.element_tree.root.mark_semantics_dirty_by_id(id, visits))
  self.stats.dirty_mark_visit_count = self.stats.dirty_mark_visit_count +
    visits.val
  self.dirty.needs_semantics = true
}

///|
fn RuntimeState::mark_current_dirty_elements(
  self : RuntimeState,
  fallback~ : DirtyQueueFallback = FullSurface,
) -> Unit {
  let ids = DirtyIdSet::new()
  let build_ids = DirtyIdSet::new()
  let layout_ids = DirtyIdSet::new()
  let paint_ids = DirtyIdSet::new()
  let semantics_ids = DirtyIdSet::new()
  let platform_ids = DirtyIdSet::new()
  let visited = self.element_tree.root.collect_dirty_element_ids_by_kind(
    ids, build_ids, layout_ids, paint_ids, semantics_ids, platform_ids,
  )
  self.stats.dirty_mark_visit_count = self.stats.dirty_mark_visit_count +
    visited
  if ids.is_empty() {
    match fallback {
      NoFallback => ()
      FullSurface => self.mark_dirty(self.element_tree.id())
    }
  } else {
    for id in ids.items {
      self.queue_dirty_element(id)
    }
    if !build_ids.is_empty() {
      for id in build_ids.items {
        self.dirty.dirty_build_elements.push(id)
      }
      self.dirty.needs_rebuild = true
    }
    if !layout_ids.is_empty() {
      self.mark_visual_work()
      for id in layout_ids.items {
        self.dirty.dirty_layout_elements.push(id)
      }
      self.dirty.needs_layout = true
    }
    for id in paint_ids.items {
      self.dirty.dirty_paint_elements.push(id)
    }
    // The collect pass already put both the node's own flag and every
    // ancestor's descendant flag in place, so queueing is all that remains.
    // Re-running `mark_*_dirty_by_id` per id here is what made a frame with N
    // dirty elements O(N²).
    for id in semantics_ids.items {
      self.queue_semantics_dirty(id)
    }
    for id in platform_ids.items {
      self.queue_platform_dirty(id)
    }
    if !paint_ids.is_empty() {
      self.mark_visual_work()
      self.dirty.needs_paint = true
      self.dirty.needs_redraw = true
    }
    if !semantics_ids.is_empty() {
      self.dirty.needs_semantics = true
    }
    if !platform_ids.is_empty() {
      self.dirty.needs_platform = true
    }
  }
}

///|
/// How to treat a dirty-queue collection that finds no element work. Event
/// paths retain the historical conservative full-surface fallback; a
/// successful reconciliation that reports no declaration or structure change
/// is genuinely a no-op for pixels and must not manufacture a root repaint.
priv enum DirtyQueueFallback {
  NoFallback
  FullSurface
}

///|
fn RuntimeState::dirty_count(self : RuntimeState) -> Int32 {
  self.dirty.dirty_elements.length()
}

///|
fn RuntimeState::dirty_element_ids(self : RuntimeState) -> Array[ElementId] {
  self.dirty.dirty_elements.to_array()
}

///|
fn RuntimeState::refresh_dirty_element_queue(self : RuntimeState) -> Unit {
  self.dirty.dirty_elements.clear()
  for id in self.dirty.dirty_build_elements.items {
    self.dirty.dirty_elements.push(id)
  }
  for id in self.dirty.dirty_layout_elements.items {
    self.dirty.dirty_elements.push(id)
  }
  for id in self.dirty.dirty_paint_elements.items {
    self.dirty.dirty_elements.push(id)
  }
  for id in self.dirty.dirty_semantics_elements.items {
    self.dirty.dirty_elements.push(id)
  }
  for id in self.dirty.dirty_platform_elements.items {
    self.dirty.dirty_elements.push(id)
  }
}

///|
/// Overlay surface lifecycle (ADR 0033): surfaces that disappeared since the
/// previous pass are retained as transitioned command snapshots (exit);
/// surfaces that just appeared get an enter transition driven by the frame
/// clock through the render pass.
fn RuntimeState::track_overlay_surface_lifecycle(
  self : RuntimeState,
  active_surfaces : Array[(ElementId, TransitionSpec?)],
) -> Unit {
  let now_ms = self.animfocus.now_ms
  // Resolve the framework default once: a view without an explicit policy
  // keeps the theme's normal fade, while a declared transition supplies its
  // own spec (including zero duration for no motion).
  let resolved : Array[(ElementId, TransitionSpec)] = []
  for active in active_surfaces {
    let spec = match active.1 {
      Some(spec) => spec
      None =>
        TransitionSpec::fade(duration_ms=self.overlay_transition_duration_ms())
    }
    resolved.push((active.0, spec))
  }
  // Exit retention: capture removed surfaces from the previous render tree as
  // transitioned snapshots. A zero-duration transition still requests damage
  // so its old pixels are cleared immediately.
  for previous in self.active_surfaces {
    let id = previous.0
    let still_active = resolved.any(active => active.0 == id)
    if !still_active {
      match self.render_tree.root.find_render_node(id) {
        Some(node) => {
          let commands : Array[DrawCommand] = []
          // The exit interpolates from the currently visible style; capture a
          // clean command snapshot so opacity/transform are applied once by
          // the exit replay instead of compounding with the enter sample.
          let clean = { ..node, render_opacity: None, render_transition: None, }
          clean.collect_legacy_draw_commands_at(node.frame.origin, commands)
          if commands.length() > 0 {
            let duration_ms = previous.1.duration_ms
            if duration_ms > 0.0 && !self.environment.reduced_motion {
              let from_style = match node.render_transition {
                Some(style) => style
                None =>
                  match node.render_opacity {
                    Some(opacity) =>
                      TransitionStyle::identity().with_opacity(opacity)
                    None => TransitionStyle::identity()
                  }
              }
              self.exiting_overlays.push({
                commands,
                frame: node.frame,
                transition: previous.1,
                from_style,
                started_ms: now_ms,
                duration_ms,
              })
            }
            self.ensure_full_surface_damage(Absolute("overlay exited"))
          }
        }
        None => ()
      }
    }
  }
  self.active_surfaces = resolved.copy()
  // Enter bookkeeping: record first-seen time only for active surfaces with a
  // non-zero transition. Completed entries stay registered so an active
  // surface is never re-recorded (which would restart its transition every
  // placement pass and make it flicker); entries are dropped when the surface
  // disappears or its declared spec changes.
  let mut index = 0
  while index < self.overlay_enter_transitions.length() {
    let entry = self.overlay_enter_transitions[index]
    let still_active = resolved.any(active => {
      active.0 == entry.element_id && active.1 == entry.spec
    })
    if !still_active {
      ignore(self.overlay_enter_transitions.remove(index))
    } else {
      index = index + 1
    }
  }
  if !self.environment.reduced_motion {
    for active in resolved {
      if active.1.duration_ms > 0.0 {
        let known = self.overlay_enter_transitions.any(entry => {
          entry.element_id == active.0
        })
        if !known {
          self.overlay_enter_transitions.push({
            element_id: active.0,
            spec: active.1,
            started_ms: now_ms,
          })
        }
      }
    }
  }
  let any_fading = self.overlay_enter_transitions.any(entry => {
    let elapsed = now_ms - entry.started_ms
    entry.spec.sample_elapsed(elapsed).progress < 1.0
  })
  if any_fading {
    self.animfocus.active_animations = true
  }
}

///|
/// Duration of overlay enter/exit fades, resolved from the environment's
/// resolved theme motion tier. Reduced-motion environments complete
/// immediately (duration 0), matching the core animation primitives.
fn RuntimeState::overlay_transition_duration_ms(self : RuntimeState) -> Double {
  if self.environment.reduced_motion {
    return 0.0
  }
  self.environment.theme.motion.normal_ms
}
