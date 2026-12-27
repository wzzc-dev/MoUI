///|
priv struct RuntimeState {
  mut element_tree : ElementTree
  mut layout_tree : LayoutTree
  anchor_registry : AnchorFrameRegistry
  mut render_tree : RenderTree
  mut platform_tree : PlatformTree
  mut size : Size
  dirty : DirtyTracking
  stats : RenderStats
  mut next_element_id : Int32
  animfocus : AnimFocusState
  mut environment : Environment
  mut text_system : TextSystem
  mut redraw_callback : (() -> Unit)?
  mut action_commands : ActionCommandMap
  begin_message_batch : () -> Unit
  end_message_batch : () -> Unit
  mut event_observer : (AppEvent) -> Unit
  mut root_builder : (() -> &RuntimeViewNode)?
  /// Shared host overlay slot (`AppRuntime::set_host_overlay`); the root
  /// adapter reads it live, so the layer survives rebuilds without changing
  /// root identity.
  host_overlay_slot : HostOverlaySlot
  /// Root builder for runtimes created from a fixed root view. Installed
  /// lazily, the first time a host overlay is set, so ordinary `new_view`
  /// runtimes keep their "no root builder, nothing to reconcile" behavior.
  mut host_overlay_builder : (() -> &RuntimeViewNode)?
  /// Whether the mounted host layer is non-activating (`HostOverlay`'s
  /// `keeps_focus`): a primary press on it leaves the app's focus owner alone.
  mut host_overlay_keeps_focus : Bool
  clock : Clock
  mut pending_scroll_request : ScrollRequest?
  mut last_event_hit_path : Array[Int32]
  /// Last known primary pointer position, the target proxy for
  /// position-less host gestures (a trackpad pinch belongs to the content
  /// under the cursor). `None` until the first pointer sample arrives.
  mut last_pointer_position : Point?
  mut last_frame_timing : RuntimeFrameTiming
  /// Pending declarative drag press: a primary press landed on a `DragSource`
  /// and the pointer has not yet travelled its `min_distance`. `None` when no
  /// in-app drag is armed.
  mut drag_press : ViewDragPress?
  /// Active declarative drag session. The runtime owns the pointer stream
  /// while this is `Some`; it ends exactly once with `Ended`.
  mut drag_session : ViewDragSession?
  /// Post-layout overlay frame overrides: host element id -> (child index,
  /// absolute rect). Applied by the placement pass after the layout fixpoint.
  mut overlay_overrides : Array[(Int32, Array[(Int32, Rect)])]
  /// Keyboard dismissal layer stack, back-to-front. The top-most entry
  /// receives Escape/Back before in-flow content (ADR 0033).
  mut layer_stack : Array[ElementId]
  /// Exiting overlay subtrees (ADR 0033): removed presentations/popups are
  /// replayed as transitioned command snapshots until their exit completes.
  exiting_overlays : Array[ExitingOverlay]
  /// Overlay-positioned surfaces active in the last placement pass with their
  /// resolved transition; drives exit retention and enter bookkeeping.
  mut active_surfaces : Array[(ElementId, TransitionSpec)]
  /// First-seen frame-clock time and transition per active overlay surface;
  /// drives enter transitions.
  overlay_enter_transitions : Array[OverlayEnterTransition]
  /// Overlay placement input generation (C3). Bumped by every entry point
  /// that can change what `place_overlays` observes: dispatched events,
  /// delivered messages, rebuilds, layout passes, semantics actions, and
  /// focus moves. A custom `ViewNode.place_overlays` may read arbitrary
  /// declaration-captured state, so the placement pass never tries to
  /// memoize per node — it re-collects whenever the generation moved and
  /// skips entirely when it did not.
  mut overlay_input_generation : Int32
  /// The input generation the last overlay collect ran at. Equal values mean
  /// nothing observable changed since then: the previous overrides, dismissal
  /// layer stack, and surface lifecycle stay valid untouched.
  mut overlay_collected_at_generation : Int32
  mut closed : Bool
  /// Dev-only transient handoff transport (ADR 0068). None in production.
  mut dev_transient_transport : @core.ProgramStateTransport?
  mut dev_transient_last_save_ms : Double
  /// Dev-only DevTools sampling hook; the composition root installs a
  /// publisher. None in production.
  mut devtools_sample_observer : (() -> Unit)?
  mut devtools_last_sample_ms : Double
  diagnostics : @diagnostics.DiagnosticSink
  /// Test-only fault injection for the layout fixpoint. Production runtimes
  /// always keep this false; whitebox tests flip it to prove the render
  /// pipeline degrades instead of aborting.
  layout_instability_injected : Ref[Bool]
  mut last_reported_full_damage_reason : String?
  semantics : SemanticsSubsystem
}

///|
priv struct ScrollRequest {
  key : String
  alignment : ScrollAlignment
}

///|
fn[Msg] RuntimeState::new_view(
  root~ : @core.View[Msg],
  size~ : Size,
  environment~ : Environment = Environment::neutral(),
  on_message~ : ((Msg) -> Unit)? = None,
  begin_message_batch~ : () -> Unit = () => (),
  end_message_batch~ : () -> Unit = () => (),
) -> RuntimeState {
  let emit = match on_message {
    Some(handler) => handler
    None => _message => ()
  }
  let slot = HostOverlaySlot::new()
  let state = RuntimeState::new_runtime_view_node(
    root=runtime_view_node_with_overlays(root, emit, overlays=Some(slot)),
    host_overlay_slot=Some(slot),
    size~,
    environment~,
    begin_message_batch~,
    end_message_batch~,
  )
  state.host_overlay_builder = Some(() => {
    runtime_view_node_with_overlays(root, emit, overlays=Some(slot))
  })
  state
}

///|
fn RuntimeState::new_runtime_view_node(
  root~ : &RuntimeViewNode,
  host_overlay_slot~ : HostOverlaySlot? = None,
  size~ : Size,
  environment~ : Environment = Environment::neutral(),
  begin_message_batch~ : () -> Unit = () => (),
  end_message_batch~ : () -> Unit = () => (),
) -> RuntimeState {
  let initial = mount_runtime_view_node_with_next(root, 1)
  let state = {
    element_tree: ElementTree::new(initial.node),
    layout_tree: LayoutTree::empty(),
    anchor_registry: AnchorFrameRegistry::new(),
    render_tree: RenderTree::empty(),
    platform_tree: PlatformTree::empty(),
    size,
    dirty: DirtyTracking::new(),
    stats: RenderStats::new(),
    next_element_id: initial.next_id,
    animfocus: AnimFocusState::new(),
    environment,
    text_system: TextSystem::fallback(),
    redraw_callback: None,
    action_commands: ActionCommandMap::new(),
    begin_message_batch,
    end_message_batch,
    event_observer: _event => (),
    root_builder: None,
    host_overlay_slot: match host_overlay_slot {
      Some(slot) => slot
      None => HostOverlaySlot::new()
    },
    host_overlay_builder: None,
    host_overlay_keeps_focus: false,
    clock: Clock::new(),
    pending_scroll_request: None,
    last_event_hit_path: [],
    last_pointer_position: None,
    last_frame_timing: RuntimeFrameTiming::zero(),
    drag_press: None,
    drag_session: None,
    overlay_overrides: [],
    layer_stack: [],
    exiting_overlays: [],
    active_surfaces: [],
    overlay_enter_transitions: [],
    overlay_input_generation: 0,
    overlay_collected_at_generation: -1,
    closed: false,
    dev_transient_transport: None,
    dev_transient_last_save_ms: 0.0,
    devtools_sample_observer: None,
    devtools_last_sample_ms: 0.0,
    diagnostics: @diagnostics.DiagnosticSink::new(capacity=64),
    layout_instability_injected: Ref(false),
    last_reported_full_damage_reason: None,
    semantics: SemanticsSubsystem::new(),
  }
  state.mark_dirty(state.element_tree.id())
  state.render_current_tree()
  state
}

///|
fn RuntimeState::environment(self : RuntimeState) -> Environment {
  self.environment
}

///|
/// Record that an overlay placement input may have changed (C3): the next
/// placement pass must re-collect overlay overrides instead of reusing the
/// previous ones. Deliberately coarse — any event, message, rebuild, layout
/// pass, semantics action, or focus move bumps it — because a custom
/// `ViewNode.place_overlays` may read arbitrary declaration-captured state.
fn RuntimeState::bump_overlay_input_generation(self : RuntimeState) -> Unit {
  self.overlay_input_generation = self.overlay_input_generation + 1
}

///|
fn RuntimeState::text_system(self : RuntimeState) -> TextSystem {
  self.text_system
}

///|
fn RuntimeState::set_text_system(
  self : RuntimeState,
  text_system : TextSystem,
) -> Unit {
  self.text_system = text_system
  self.dirty.needs_layout = true
  self.dirty.needs_paint = true
  self.dirty.needs_redraw = true
  self.element_tree.root.mark_subtree_layout_dirty()
  self.mark_layout_dirty(self.element_tree.id())
}

///|
fn RuntimeState::register_font_data(
  self : RuntimeState,
  family : FontFamily,
  data : Bytes,
) -> Unit {
  self.text_system.register_font_data(family, data)
  self.dirty.needs_layout = true
  self.dirty.needs_paint = true
  self.dirty.needs_redraw = true
  self.element_tree.root.mark_subtree_layout_dirty()
  self.mark_layout_dirty(self.element_tree.id())
}

///|
fn RuntimeState::set_environment(
  self : RuntimeState,
  environment : Environment,
) -> Unit {
  if self.environment != environment {
    self.environment = environment
    self.request_root_rebuild(reason="environment changed", damage=FullSurface)
    self.dirty.needs_layout = true
    self.dirty.needs_paint = true
    self.dirty.needs_redraw = true
    self.element_tree.root.mark_subtree_layout_dirty()
    self.mark_build_dirty(self.element_tree.id())
  }
}

///|
fn RuntimeState::request_destroy(
  self : RuntimeState,
  destroy_program : () -> Unit,
) -> Unit {
  if self.semantics.semantics_action_dispatching {
    self.semantics.semantics_destroy_requested = true
    self.semantics.semantics_destroy_program = Some(destroy_program)
  } else {
    destroy_program()
    self.destroy_now()
  }
}

///|
fn RuntimeState::discard_semantics_destroy_request(self : RuntimeState) -> Unit {
  self.semantics.semantics_destroy_requested = false
  self.semantics.semantics_destroy_program = None
}

///|
fn RuntimeState::complete_semantics_destroy_request(
  self : RuntimeState,
) -> Bool {
  if !self.semantics.semantics_destroy_requested {
    return false
  }
  let destroy_program = self.semantics.semantics_destroy_program
  self.discard_semantics_destroy_request()
  match destroy_program {
    Some(destroy) => destroy()
    None => ()
  }
  self.destroy_now()
  true
}

///|
fn RuntimeState::destroy_now(self : RuntimeState) -> Unit {
  self.element_tree = ElementTree::empty()
  self.layout_tree = LayoutTree::empty()
  self.anchor_registry.clear()
  self.render_tree = RenderTree::empty()
  self.platform_tree = PlatformTree::empty()
  self.next_element_id = 1
  self.dirty.clear()
  self.animfocus.focused_element = None
  self.animfocus.pointer_captures.clear()
  self.animfocus.gesture_arena.clear()
  self.animfocus.active_focus_trap = None
  self.animfocus.saved_focus_key = None
  self.animfocus.saved_focus_semantic_id = None
  self.animfocus.saved_focus_order = None
  self.pending_scroll_request = None
  self.stats.rebuild_pass_count = 0
  self.stats.layout_pass_count = 0
  self.stats.paint_pass_count = 0
  self.stats.semantics_recompute_count = 0
  self.stats.draw_command_build_count = 0
  self.stats.last_damage_region = DamageRegion::empty()
  self.last_reported_full_damage_reason = None
  self.closed = true
  self.semantics.semantics_tree = SemanticsTree::empty()
  self.semantics.committed_semantics = SemanticsSnapshot::empty()
  self.semantics.semantics_initialized = false
  self.semantics.semantics_journal.clear()
  self.semantics.semantic_id_index.clear()
  self.semantics.semantics_commit_in_progress = false
  self.semantics.semantics_action_dispatching = false
  self.discard_semantics_destroy_request()
}

///|
fn RuntimeState::set_redraw_callback(
  self : RuntimeState,
  callback : () -> Unit,
) -> Unit {
  self.redraw_callback = Some(callback)
}

///|
fn RuntimeState::layout(self : RuntimeState) -> LayoutResult {
  self.ensure_layout_tree()
  self.layout_tree.root.to_layout_result(Transform2D::identity())
}

///|
fn RuntimeState::cached_layout(self : RuntimeState) -> LayoutResult {
  self.layout_tree.root.to_layout_result(Transform2D::identity())
}

///|
fn RuntimeState::cached_layout_tree_root(self : RuntimeState) -> PlacedNode {
  self.layout_tree.root
}

///|
fn RuntimeState::view_tree_inspector_snapshot(
  self : RuntimeState,
) -> ViewTreeInspectorSnapshot {
  self.element_tree.root.view_tree_inspector_snapshot()
}

///|
fn RuntimeState::cached_semantics(self : RuntimeState) -> SemanticsSnapshot {
  self.commit_semantics()
  self.semantics.committed_semantics
}

///|
fn RuntimeState::inspector_rebuild_reason(self : RuntimeState) -> String {
  if self.dirty.needs_rebuild {
    "rebuild requested"
  } else if self.dirty.needs_layout {
    "layout requested"
  } else if self.dirty.needs_paint {
    "paint requested"
  } else if self.dirty.needs_redraw {
    "redraw requested"
  } else {
    "clean"
  }
}

///|
fn RuntimeState::inspector_dirty_reasons(self : RuntimeState) -> Array[String] {
  let reasons : Array[String] = []
  if self.dirty.needs_rebuild {
    reasons.push("rebuild")
  }
  if self.dirty.needs_layout {
    reasons.push("layout")
  }
  if self.dirty.needs_paint {
    reasons.push("paint")
  }
  if self.dirty.needs_redraw {
    reasons.push("redraw")
  }
  if self.dirty.dirty_elements.length() > 0 {
    reasons.push("dirty elements: \{self.dirty.dirty_elements.length()}")
  }
  reasons
}

///|
fn RuntimeState::focused_text_input(self : RuntimeState) -> TextInputState {
  self.ensure_render_tree()
  match self.animfocus.focused_element {
    Some(target) =>
      match
        self.element_tree.root.focused_text_input(
          target,
          self.render_tree.root,
          text_system=self.text_system,
          environment=self.environment,
        ) {
        Some(state) => state
        None => TextInputState::none()
      }
    None => TextInputState::none()
  }
}

///|
fn RuntimeState::build_draw_commands(self : RuntimeState) -> Array[DrawCommand] {
  self.stats.draw_command_build_count = self.stats.draw_command_build_count + 1
  let commands : Array[DrawCommand] = Array(
    capacity=self.stats.last_command_count.max(64),
  )
  self.rebuild_if_possible()
  self.ensure_render_tree()
  commands.push(Clear(self.frame_background()))
  self.render_tree.root.collect_legacy_draw_commands(commands)
  self.append_exiting_overlay_commands(commands)
  self.stats.last_command_count = commands.length()
  commands
}

///|
/// The committed snapshot for hosts that opted into semantics-carrying frames.
/// Committing before painting keeps the payload and the commands describing the
/// same settled tree; the accessor copies nothing, it shares the committed
/// arrays that `SemanticsFramePayload`'s public accessors then project.
fn RuntimeState::frame_semantics_payload(
  self : RuntimeState,
) -> SemanticsFramePayload? {
  if !self.semantics.frames_carry_semantics {
    return None
  }
  let snapshot = self.cached_semantics()
  Some(
    @core.SemanticsFramePayload::new(
      generation=snapshot.generation,
      nodes=snapshot.nodes,
      root=snapshot.root,
      focused=snapshot.focused,
    ),
  )
}

///|
/// Page backdrop for this frame. A root view may scope its own theme
/// (`.theme(dark_theme())`) without changing the runtime environment; the
/// scoped value is what the whole surface renders against, so the frame clear
/// must follow it rather than the host environment.
fn RuntimeState::frame_background(self : RuntimeState) -> Color {
  self.element_tree.root.view_node.child_environment(self.environment).theme.palette.background
}

///|
fn RuntimeState::build_draw_frame(self : RuntimeState) -> DrawFrame {
  try self.try_build_draw_frame() catch {
    err => {
      self.record_render_failure(err)
      // Keep the last committed trees on screen instead of aborting the
      // process. The full-surface damage re-presents that stable frame; the
      // dirty flags stay set so the next host tick retries the fixpoint.
      self.emit_draw_frame(
        semantics=self.frame_semantics_payload(),
        force_full_damage=true,
      )
    }
  } noraise {
    frame => frame
  }
}

///|
fn RuntimeState::try_build_draw_frame(
  self : RuntimeState,
) -> DrawFrame raise RuntimeRenderError {
  self.stats.draw_command_build_count = self.stats.draw_command_build_count + 1
  let semantics = self.frame_semantics_payload()
  self.rebuild_if_possible()
  self.ensure_render_tree_checked()
  self.emit_draw_frame(semantics~, force_full_damage=false)
}

///|
fn RuntimeState::emit_draw_frame(
  self : RuntimeState,
  semantics~ : SemanticsFramePayload?,
  force_full_damage~ : Bool,
) -> DrawFrame {
  let commands : Array[DrawCommand] = Array(
    capacity=self.stats.last_command_count.max(64),
  )
  self.render_tree.root.collect_frame_commands(commands)
  self.append_exiting_overlay_commands(commands)
  let overlay_bounds = self.render_tree.root.overlay_bounds()
  let platform_views = self.platform_tree.placements()
  let transparent_platform_frame = (
      !platform_views.is_empty() && overlay_bounds is Some(_)
    ) ||
    platform_views.any(placement => {
      platform_view_covers_surface(placement, self.size)
    })
  let clear_color = if transparent_platform_frame {
    Color::rgba(r=0.0, g=0.0, b=0.0, a=0.0)
  } else {
    // The frame clear is the page backdrop: a theme without an opaque root
    // background must still clear to its palette background, not white.
    self.frame_background()
  }
  self.stats.last_command_count = commands.length()
  // Ship the union of damage across every paint pass since the last frame
  // build (event handling can paint mid-batch), then start accumulating for
  // the next frame.
  let damage = if force_full_damage {
    DamageRegion::full("render pipeline degraded")
  } else {
    self.dirty.accumulated_damage
  }
  self.dirty.accumulated_damage = DamageRegion::empty()
  self.record_frame_damage_diagnostic(damage)
  DrawFrame::new(
    commands~,
    platform_views~,
    overlay_bounds~,
    damage~,
    clear_color~,
    semantics~,
  )
}

///|
/// A full-surface native view owns the ordinary frame background. Keeping the
/// renderer clear transparent lets a presenter remain above that view without
/// obscuring it, so modal overlay state does not require native sibling churn.
fn platform_view_covers_surface(
  placement : PlatformViewPlacement,
  surface_size : Size,
) -> Bool {
  let frame = placement.frame
  let covers_surface = frame.origin.x <= 0.0 &&
    frame.origin.y <= 0.0 &&
    frame.max_x() >= surface_size.width &&
    frame.max_y() >= surface_size.height
  let clip_covers_surface = match placement.clip {
    Some(clip) =>
      clip.origin.x <= 0.0 &&
      clip.origin.y <= 0.0 &&
      clip.max_x() >= surface_size.width &&
      clip.max_y() >= surface_size.height
    None => true
  }
  covers_surface && clip_covers_surface
}

///|
fn RuntimeState::cached_draw_commands(
  self : RuntimeState,
) -> Array[DrawCommand] {
  let commands : Array[DrawCommand] = [Clear(self.frame_background())]
  self.render_tree.root.collect_legacy_draw_commands(commands)
  commands
}

///|
fn RuntimeState::rebuild_if_possible(self : RuntimeState) -> Unit {
  if self.dirty.needs_rebuild {
    match self.root_builder {
      Some(build) => {
        self.stats.rebuild_pass_count = self.stats.rebuild_pass_count + 1
        self.bump_overlay_input_generation()
        self.capture_focus_restore_candidate_before_rebuild()
        let result = reconcile_element_for_runtime(
          self.element_tree.root,
          build(),
          Some(self),
          self.next_element_id,
        )
        self.element_tree = ElementTree::new(result.node)
        self.next_element_id = result.next_id
        if result.structure_changed {
          self.ensure_full_surface_damage(Absolute("structure changed"))
        } else if result.dirty_kind.layout {
          self.ensure_full_surface_damage(Placement("layout changed"))
        }
        self.sync_focus_trap_after_rebuild()
        self.clear_stale_pointer_capture()
        self.mark_current_dirty_elements(fallback=NoFallback)
      }
      None => ()
    }
    self.dirty.needs_rebuild = false
    self.dirty.dirty_build_elements.clear()
    self.refresh_dirty_element_queue()
  }
}

///|
fn RuntimeState::set_root_builder(
  self : RuntimeState,
  builder : () -> &RuntimeViewNode,
) -> Unit {
  self.root_builder = Some(builder)
}

///|
/// Replace the host overlay layer and reconcile the root so the change is
/// reflected in the element, layout and render trees.
fn RuntimeState::set_host_overlay_nodes(
  self : RuntimeState,
  nodes : Array[&RuntimeViewNode],
  keeps_focus~ : Bool = false,
) -> Unit {
  self.host_overlay_slot.nodes = nodes
  self.host_overlay_keeps_focus = keeps_focus
  if self.root_builder is None {
    match self.host_overlay_builder {
      Some(build) => self.root_builder = Some(build)
      None => ()
    }
  }
  self.request_root_rebuild(reason="host overlay changed", damage=FullSurface)
}

///|
fn RuntimeState::request_root_rebuild(
  self : RuntimeState,
  reason~ : String = "program model changed",
  damage~ : RebuildDamage = Projection,
) -> Unit {
  if self.root_builder is Some(_) {
    self.dirty.needs_rebuild = true
    if damage is FullSurface {
      self.ensure_full_surface_damage(Absolute(reason))
    }
    self.queue_dirty_element(self.element_tree.id())
    self.queue_build_dirty(self.element_tree.id())
    self.request_rebuild_wakeup()
  }
}

///|
fn RuntimeState::request_activation_rebuild(self : RuntimeState) -> Unit {
  self.request_root_rebuild(reason="activation rebuild", damage=FullSurface)
}

///|
/// Rebuild invalidation class. A program projection may be a no-op or may
/// produce paint-only changes that reconciliation can localize. Callers that
/// know the rebuild is caused by global input (environment, viewport,
/// activation, or overlay lifecycle) force a full surface until their effects
/// have a precise move model.
priv enum RebuildDamage {
  Projection
  FullSurface
}

///|
/// Insertion-ordered element-id set backing the per-phase dirty queues.
/// The map gives O(1) dedup where `push_unique_element_id` previously
/// scanned the array (`Array.any`, O(n²) per queue fold on full-tree
/// invalidation); the array preserves queue order for phase processing.
priv struct DirtyIdSet {
  items : Array[ElementId]
  seen : Map[Int32, Unit]
}

///|
fn DirtyIdSet::new() -> DirtyIdSet {
  { items: [], seen: Map([]), }
}

///|
fn DirtyIdSet::push(self : DirtyIdSet, id : ElementId) -> Unit {
  let key = id.value()
  if !self.seen.contains(key) {
    self.seen[key] = ()
    self.items.push(id)
  }
}

///|
fn DirtyIdSet::contains(self : DirtyIdSet, id : ElementId) -> Bool {
  self.seen.contains(id.value())
}

///|
fn DirtyIdSet::clear(self : DirtyIdSet) -> Unit {
  self.items.clear()
  self.seen.clear()
}

///|
fn DirtyIdSet::length(self : DirtyIdSet) -> Int32 {
  self.items.length()
}

///|
fn DirtyIdSet::is_empty(self : DirtyIdSet) -> Bool {
  self.items.is_empty()
}

///|
fn DirtyIdSet::to_array(self : DirtyIdSet) -> Array[ElementId] {
  self.items.copy()
}

///|
/// Subsystem: combined dirty flags + per-phase element queues.
priv struct DirtyTracking {
  mut needs_redraw : Bool
  mut needs_rebuild : Bool
  mut needs_layout : Bool
  mut needs_paint : Bool
  mut needs_semantics : Bool
  mut needs_platform : Bool
  // Rebuilding can remove pixels that no current render node covers. Keep a
  // full-surface damage request until the rebuilt tree has been painted.
  mut full_damage_reason : FullDamageClass?
  // Union of damage from every paint pass since the last frame build. Events
  // can paint (via `ensure_render_tree`) before the host asks for a frame;
  // shipping only the latest pass's damage would leave earlier changes —
  // e.g. a scrolled image's moved pixels — outside the rendered clip.
  mut accumulated_damage : DamageRegion
  mut rebuild_wakeup_redraw : Bool
  dirty_elements : DirtyIdSet
  dirty_build_elements : DirtyIdSet
  dirty_layout_elements : DirtyIdSet
  dirty_paint_elements : DirtyIdSet
  dirty_semantics_elements : DirtyIdSet
  dirty_platform_elements : DirtyIdSet
}

///|
/// Subsystem: semantics tree, snapshot, journal, and action-safe destroy lifecycle.
priv struct SemanticsSubsystem {
  mut semantics_tree : SemanticsTree
  mut committed_semantics : SemanticsSnapshot
  mut semantics_initialized : Bool
  /// Opt-in for non-pixel renderers: when set, every built `DrawFrame` carries
  /// the committed snapshot as payload. Pixel hosts leave this off and pay
  /// nothing.
  mut frames_carry_semantics : Bool
  semantics_journal : Array[SemanticsDelta]
  mut next_semantics_node_id : UInt64
  semantic_id_index : Map[SemanticId, SemanticIdIndexEntry]
  mut semantics_commit_in_progress : Bool
  mut semantics_action_dispatching : Bool
  mut semantics_destroy_requested : Bool
  mut semantics_destroy_program : (() -> Unit)?
}

///|
/// Subsystem: animation clock, active-animation latch, focus and pointer capture.
priv struct AnimFocusState {
  mut now_ms : Double
  mut active_animations : Bool
  /// Caller-installed timeline driver. It advances caller-owned
  /// `TimelinePlayer`s and reports whether a timeline is active, finished
  /// this tick, or fully idle.
  mut timeline_driver : ((Frame) -> TimelineTick)?
  /// Latched from an `Active` driver result. Kept separate from
  /// `active_animations`, which describes the painted view tree and drives
  /// `FrameTick` delivery into animating subtrees.
  mut timeline_active : Bool
  /// Caller-declared animation bindings: element key -> element key.
  /// A consumer that reads a timeline sample during layout or state
  /// updates without reporting `ViewPaintPlan.animating` registers the
  /// key of the element whose pixels it moves, so timeline ticks can
  /// damage that element instead of falling back to the full root.
  /// Keys are view identity keys (`ViewIdentity.key`); a key that
  /// resolves to no element is ignored and never fails the tick.
  animation_bindings : Map[String, String]
  mut focused_element : ElementId?
  mut semantic_focused : SemanticsNodeId?
  /// Pointer capture, keyed by `PointerEvent.id`. One slot per stream: a second
  /// finger pressing elsewhere must neither steal the target the first finger
  /// is dragging inside nor release it on its own `Up`.
  pointer_captures : Map[Int32, ElementId]
  /// Position of each pointer that is currently down, re-sampled on every frame
  /// the subtree keeps animating so a recognizer that completes on elapsed time
  /// can fire while a finger holds still. Absent key means not pressed.
  pointer_presses : Map[Int32, Point]
  /// Cursor frozen by the press on each stream (set on `Down`, cleared on
  /// `Up`/`Cancel`). Keeps a drag cursor stable while the pointer travels out of
  /// the declaring region.
  press_cursor : Map[Int32, @core.CursorStyle]
  /// Per-pointer recognizer ownership for the current press stream. This is
  /// transient input state, not component state: it exists only to arbitrate
  /// competing tap/long-press/drag/scroll recognizers and is discarded when the
  /// pointer is released.
  gesture_arena : PointerGestureArena
  mut active_focus_trap : ElementId?
  mut saved_focus_key : String?
  mut saved_focus_semantic_id : SemanticId?
  mut saved_focus_order : Int32?
}

///|
/// Subsystem: render counters and damage bookkeeping.
priv struct RenderStats {
  mut rebuild_pass_count : Int32
  mut layout_pass_count : Int32
  mut paint_pass_count : Int32
  mut semantics_recompute_count : Int32
  mut draw_command_build_count : Int32
  mut last_command_count : Int32
  mut last_damage_region : DamageRegion
  /// Overlay placement collects actually run (C3). The generation gate makes
  /// idle placement passes skip the traversal entirely; this counter observes
  /// that skip.
  mut overlay_collect_count : Int32
  /// Cursor resolution work. The resolver runs on every presented frame, so its
  /// walk must stay linear in the visited nodes. These counters let regression
  /// tests pin that shape without depending on wall-clock timing.
  mut cursor_resolve_visit_count : Int32
  mut cursor_overlay_scan_count : Int32
  /// Element-granular damage counters, updated once per paint pass in
  /// `render_current_tree`. `element_damage_frames` counts passes whose
  /// damage localized to rects; `element_damage_full_frames` counts passes
  /// that fell back to the full surface. The pair is the deterministic
  /// evidence that an animation or layout tick damaged only the elements it
  /// touched instead of the whole root.
  mut element_damage_frames : Int32
  mut element_damage_full_frames : Int32
  /// Element nodes visited by dirty marking: the bulk collect-and-lift pass
  /// plus any single-id root-to-node search. Marking runs on every rebuild and
  /// on changed input dispatches, so it must stay one pass over the tree no
  /// matter how many elements are dirty; this counter lets regression tests
  /// pin that shape without wall-clock timing.
  mut dirty_mark_visit_count : Int32
}

///|
fn DirtyTracking::new() -> DirtyTracking {
  {
    needs_redraw: true,
    needs_rebuild: false,
    needs_layout: true,
    needs_paint: true,
    needs_semantics: true,
    needs_platform: true,
    full_damage_reason: None,
    accumulated_damage: DamageRegion::empty(),
    rebuild_wakeup_redraw: false,
    dirty_elements: DirtyIdSet::new(),
    dirty_build_elements: DirtyIdSet::new(),
    dirty_layout_elements: DirtyIdSet::new(),
    dirty_paint_elements: DirtyIdSet::new(),
    dirty_semantics_elements: DirtyIdSet::new(),
    dirty_platform_elements: DirtyIdSet::new(),
  }
}

///|
/// Full reset of all dirty flags and queues. Reset semantics only: safe at
/// teardown (`destroy_now`) or whole-tree reset. Never call mid-frame — the
/// phase passes (`layout_current_tree` / `render_current_tree` /
/// `refresh_platform_tree`) own incremental clearing, and a blanket clear
/// would drop pending work (e.g. `needs_paint` while `needs_rebuild` is
/// still outstanding → stale rendering).
fn DirtyTracking::clear(self : DirtyTracking) -> Unit {
  self.needs_redraw = false
  self.needs_rebuild = false
  self.needs_layout = false
  self.needs_paint = false
  self.needs_semantics = false
  self.needs_platform = false
  self.full_damage_reason = None
  self.accumulated_damage = DamageRegion::empty()
  self.rebuild_wakeup_redraw = false
  self.dirty_elements.clear()
  self.dirty_build_elements.clear()
  self.dirty_layout_elements.clear()
  self.dirty_paint_elements.clear()
  self.dirty_semantics_elements.clear()
  self.dirty_platform_elements.clear()
}

///|
fn RenderStats::new() -> RenderStats {
  {
    rebuild_pass_count: 0,
    layout_pass_count: 0,
    paint_pass_count: 0,
    semantics_recompute_count: 0,
    draw_command_build_count: 0,
    last_command_count: 0,
    last_damage_region: DamageRegion::empty(),
    overlay_collect_count: 0,
    cursor_resolve_visit_count: 0,
    cursor_overlay_scan_count: 0,
    dirty_mark_visit_count: 0,
    element_damage_frames: 0,
    element_damage_full_frames: 0,
  }
}

///|
fn AnimFocusState::new() -> AnimFocusState {
  {
    now_ms: 0.0,
    active_animations: false,
    timeline_driver: None,
    timeline_active: false,
    animation_bindings: Map([]),
    focused_element: None,
    semantic_focused: None,
    pointer_captures: Map([]),
    pointer_presses: Map([]),
    press_cursor: Map([]),
    gesture_arena: PointerGestureArena::new(),
    active_focus_trap: None,
    saved_focus_key: None,
    saved_focus_semantic_id: None,
    saved_focus_order: None,
  }
}

///|
fn SemanticsSubsystem::new() -> SemanticsSubsystem {
  {
    semantics_tree: SemanticsTree::empty(),
    committed_semantics: SemanticsSnapshot::empty(),
    semantics_initialized: false,
    frames_carry_semantics: false,
    semantics_journal: [],
    next_semantics_node_id: 1UL,
    semantic_id_index: Map([]),
    semantics_commit_in_progress: false,
    semantics_action_dispatching: false,
    semantics_destroy_requested: false,
    semantics_destroy_program: None,
  }
}

///|
/// Subsystem migration path:
///   1. Swap `RuntimeState` fields to `mut dirty: DirtyTracking` etc.
///   2. Compiler errors guide ~400 `self.needs_*` → `self.dirty.needs_*` renames.
///   3. Each rename is a `replace_all_preview` → `multi_edit` batch per file.
///   Constructors above produce correct initial values for the subsystem fields.

///|
/// An overlay surface's active enter transition. The start time is recorded
/// once per surface; a completed entry stays registered until the surface
/// disappears so a placement pass cannot restart the animation.
priv struct OverlayEnterTransition {
  element_id : ElementId
  spec : TransitionSpec
  started_ms : Double
}

///|
/// A removed overlay subtree replayed as a transitioned command snapshot while
/// its exit runs. `from_style` is the value visible when the surface was
/// removed, so an interrupted enter closes from the current frame rather than
/// jumping to the fully-entered style.
priv struct ExitingOverlay {
  commands : Array[DrawCommand]
  frame : Rect
  transition : TransitionSpec
  from_style : TransitionStyle
  started_ms : Double
  duration_ms : Double
}

///|
/// Replay exiting overlay snapshots; prune completed ones. Each snapshot is
/// interpolated from the style visible at removal toward the transition's
/// hidden endpoint, so an interrupted enter reverses from the current frame.
fn RuntimeState::append_exiting_overlay_commands(
  self : RuntimeState,
  commands : Array[DrawCommand],
) -> Unit {
  if self.exiting_overlays.is_empty() {
    return
  }
  let now_ms = self.animfocus.now_ms
  let mut index = 0
  while index < self.exiting_overlays.length() {
    let ghost = self.exiting_overlays[index]
    let elapsed = now_ms - ghost.started_ms
    if elapsed >= ghost.duration_ms {
      ignore(self.exiting_overlays.remove(index))
    } else {
      let progress = if ghost.duration_ms > 0.0 {
        (elapsed / ghost.duration_ms).clamp(min=0.0, max=1.0)
      } else {
        1.0
      }
      let style = ghost.transition.sample_exit(
        from_style=ghost.from_style,
        progress~,
      )
      let fades = style.opacity < 1.0
      if fades {
        commands.push(PushOpacity(style.opacity))
      }
      let transform = overlay_transition_transform(
        style,
        center=Point::new(
          x=ghost.frame.origin.x + ghost.frame.size.width / 2.0,
          y=ghost.frame.origin.y + ghost.frame.size.height / 2.0,
        ),
      )
      match transform {
        Some(value) => RenderNode::push_transform(commands, value)
        None => ()
      }
      for command in ghost.commands {
        commands.push(command)
      }
      match transform {
        Some(value) => RenderNode::pop_transform(commands, value)
        None => ()
      }
      if fades {
        commands.push(PopOpacity)
      }
      index = index + 1
    }
  }
  if !self.exiting_overlays.is_empty() {
    self.animfocus.active_animations = true
  }
}
