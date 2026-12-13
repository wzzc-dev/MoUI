///|
/// The `PointerEvent.id` carried by the primary stream — mouse, pen, trackpad,
/// the first finger on hosts that report one finger only, and every event the
/// runtime synthesises. Hover and `Exit` belong to this stream; a secondary
/// finger moving must not clear the hover or press that the primary pointer set.
let primary_pointer_id : Int32 = 0

///|
fn ElementNode::dispatch_pointer(
  self : ElementNode,
  event : PointerEvent,
  render : RenderNode,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem = TextSystem::fallback(),
  capture_lookup~ : Bool = true,
  now_ms~ : Double = 0.0,
  node_to_screen~ : Transform2D = Transform2D::identity(),
  clip~ : Rect? = None,
) -> ElementEventResult {
  let capture = if event.phase != Exit {
    self.dispatch_view_event_capture(
      self.view_node,
      Pointer(event),
      render,
      text_system,
      environment~,
      style~,
      now_ms~,
      node_to_screen~,
    )
  } else {
    ElementEventResult::empty()
  }
  if capture.stop_propagation {
    return capture
  }
  let (child_result, child_dispatched) = self.dispatch_pointer_to_children(
    event,
    render,
    environment~,
    style~,
    text_system~,
    capture_lookup~,
    now_ms~,
    node_to_screen~,
    clip~,
  )
  if child_result.activated || child_result.stop_propagation {
    merge_element_event_results(capture, child_result)
  } else {
    let own = self.dispatch_view_event(
      self.view_node,
      Pointer(event),
      render,
      text_system,
      environment~,
      style~,
      now_ms~,
      node_to_screen~,
      phase=if child_dispatched {
        @core.EventPhase::Bubble
      } else {
        @core.EventPhase::Target
      },
    )
    let combined = merge_element_event_results(capture, child_result)
    let deliveries = combined.deliveries.copy()
    deliveries.append(own.deliveries)
    {
      changed: combined.changed || own.changed,
      activated: combined.activated || own.activated,
      captured: combined.captured || own.captured,
      handled: combined.handled || own.handled,
      stop_propagation: combined.stop_propagation || own.stop_propagation,
      prevent_default: combined.prevent_default || own.prevent_default,
      capture_target: match combined.capture_target {
        Some(target) => Some(target)
        None => own.capture_target
      },
      focused: match own.focused {
        Some(value) => Some(value)
        None => combined.focused
      },
      deliveries,
      gesture: combined.gesture.merge(own.gesture),
    }
  }
}

///|
fn ElementNode::dispatch_view_event(
  self : ElementNode,
  data : &RuntimeViewNode,
  event : AppEvent,
  render : RenderNode,
  text_system : TextSystem,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  now_ms~ : Double = 0.0,
  focused~ : Bool = false,
  node_to_screen~ : Transform2D = Transform2D::identity(),
  phase~ : @core.EventPhase = @core.EventPhase::Bubble,
) -> ElementEventResult {
  self.dispatch_view_event_with_geometry(
    data,
    event,
    render.screen_frame(node_to_screen),
    render.screen_child_frames(node_to_screen),
    text_system,
    environment~,
    style~,
    now_ms~,
    focused~,
    phase~,
  )
}

///|
fn ElementNode::dispatch_view_event_with_geometry(
  self : ElementNode,
  data : &RuntimeViewNode,
  event : AppEvent,
  frame : Rect,
  child_frames : Array[Rect],
  text_system : TextSystem,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  now_ms~ : Double = 0.0,
  focused~ : Bool = false,
  phase~ : @core.EventPhase = @core.EventPhase::Bubble,
  capture~ : Bool = false,
) -> ElementEventResult {
  if !environment.enabled {
    // `.disabled` only sets the child environment; enforce it at the dispatch
    // funnel so every control (not just Button) is inert. Down/Up and
    // activation keys are consumed to block click-through; hover/other keys
    // pass so ancestors can still observe them.
    let empty = ElementEventResult::empty()
    match event {
      Pointer(pointer) =>
        return if pointer.phase == Down || pointer.phase == Up {
          { ..empty, captured: true, }
        } else {
          empty
        }
      Keyboard(key_event) =>
        return if key_event.pressed &&
          (
            key_event.key == "Enter" ||
            key_event.key == "Space" ||
            key_event.key == " "
          ) {
          { ..empty, captured: true, }
        } else {
          empty
        }
      TextInput(_) | Gesture(_) | DragDrop(_) => return empty
      _ => ()
    }
  }
  let context : @core.ViewEventContext = {
    frame,
    child_frames,
    event,
    phase: if capture {
      @core.EventPhase::Capture
    } else {
      phase
    },
    focused,
    state: self.control.view_context(focused),
    text_control: self.control.text_context(),
    text_system,
    environment,
    style,
    now_ms,
  }
  let result = if capture {
    data.capture_event(context)
  } else {
    data.event(context)
  }
  let slots_changed = match result.state {
    Some(next_state) => next_state.slots != self.control.view_state.slots
    None => false
  }
  let text_control_changed = match result.text_control {
    Some(next_control) => next_control != self.control.text_context()
    None => false
  }
  let gesture = if capture {
    // Capture is a pre-target filter: it cannot claim the gesture,
    // activation, focus, or pointer capture. Those claims belong to the
    // target/bubble result. Capture may still consume, repaint, and deliver
    // messages.
    PointerGestureTrace::empty()
  } else {
    pointer_gesture_trace(
      event,
      self.id,
      result,
      slots_changed,
      text_control_changed,
      self.is_scroll_view_node(),
    )
  }
  match result.state {
    Some(next_state) => self.control.apply_view_context(next_state)
    None => ()
  }
  match result.text_control {
    Some(next_control) => self.control.apply_text_context(next_control)
    None => ()
  }
  if result.state is Some(_) || result.text_control is Some(_) {
    self.dirty.mark_semantics()
  }
  self.apply_view_dirty_hint(result.dirty)
  {
    changed: if capture {
      result.changed
    } else {
      result.changed || result.captured
    },
    activated: if capture {
      false
    } else {
      result.activated
    },
    captured: if capture {
      false
    } else {
      result.captured
    },
    handled: result.handled,
    stop_propagation: result.stop_propagation,
    prevent_default: result.prevent_default,
    capture_target: if !capture && result.captured {
      Some(self.id)
    } else {
      None
    },
    focused: if !capture && result.focused {
      Some(self.id)
    } else {
      None
    },
    deliveries: result.deliveries,
    gesture,
  }
}

///|
fn ElementNode::dispatch_view_event_capture(
  self : ElementNode,
  data : &RuntimeViewNode,
  event : AppEvent,
  render : RenderNode,
  text_system : TextSystem,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  now_ms~ : Double = 0.0,
  focused~ : Bool = false,
  node_to_screen~ : Transform2D = Transform2D::identity(),
) -> ElementEventResult {
  self.dispatch_view_event_with_geometry(
    data,
    event,
    render.screen_frame(node_to_screen),
    render.screen_child_frames(node_to_screen),
    text_system,
    environment~,
    style~,
    now_ms~,
    focused~,
    phase=@core.EventPhase::Capture,
    capture=true,
  )
}

///|
fn ElementNode::apply_view_dirty_hint(
  self : ElementNode,
  dirty : ViewDirtyHint,
) -> Unit {
  match dirty {
    ViewClean => ()
    ViewPaintDirty => self.mark_pointer_paint_dirty()
    ViewLayoutDirty => {
      self.dirty.mark_layout()
      self.clear_cached_layout_and_paint()
    }
    ViewBuildDirty => self.dirty.mark_build_only()
  }
}

///|
fn ElementNode::mark_pointer_paint_dirty(self : ElementNode) -> Unit {
  self.dirty.mark_paint()
  self.render_cache.clear()
}

///|
fn ElementNode::mark_pointer_descendant_paint_dirty(self : ElementNode) -> Unit {
  self.dirty.mark_paint_descendant()
  self.render_cache.invalidate_composition()
}

///|
/// A captured stream bypasses the ordinary hit-test traversal, so the dirty
/// hints a target reports must be lifted through its ancestors here too. In
/// particular a child's layout work invalidates ancestor place caches, which
/// embed the child's old placed subtree; without this an ancestor replays the
/// stale placement on the next frame (a dragged/scrolled popup keeps its
/// pre-scroll row frames). Mirrors the non-captured traversal in
/// `dispatch_pointer_to_children`.
fn ElementNode::propagate_captured_child_dirty(
  self : ElementNode,
  child : ElementNode,
) -> Unit {
  if child.has_dirty_layout() || self.has_dirty_layout() {
    self.dirty.mark_layout_descendant()
    self.clear_cached_layout_and_paint()
  }
  self.mark_pointer_paint_dirty()
}

///|
fn ElementNode::dispatch_pointer_to_children(
  self : ElementNode,
  event : PointerEvent,
  render : RenderNode,
  environment~ : Environment,
  style~ : ViewStyle,
  text_system~ : TextSystem,
  capture_lookup~ : Bool,
  now_ms~ : Double,
  node_to_screen~ : Transform2D,
  clip~ : Rect?,
) -> (ElementEventResult, Bool) {
  let mut changed = false
  let mut activated = false
  let mut captured = false
  let mut handled = false
  let mut stop_propagation = false
  let mut prevent_default = false
  let mut capture_target : ElementId? = None
  let mut focused : ElementId? = None
  let deliveries : Array[() -> Unit] = []
  let mut gesture = PointerGestureTrace::empty()
  let mut layout_changed = false
  let mut child_dispatched = false
  let child_environment = self.view_node.child_environment(environment)
  let child_style = self.view_node.child_style(style)
  let own_screen_frame = render.screen_frame(node_to_screen)
  let child_clip : Rect? = if render.clips_children {
    Some(runtime_clip_intersection(clip, own_screen_frame))
  } else {
    clip
  }
  // On a `Move`, the pointer can only be over one element, so only one child
  // receives the event. Any *other* child that still holds hover (from a prior
  // move) has been left behind and must get a synthetic `Exit` to clear it —
  // host backends never emit a leave event, and a move outside a child is not
  // delivered to it by hit-testing. Doing this in the same traversal that
  // delivers the `Move` keeps the `Exit` target identical to whatever the
  // `Move` previously hovered, regardless of repaint boundaries, overlays, or
  // element-id churn, which a separate top-down hover resolver got wrong. An
  // `Exit` itself cascades the same way, so a hovered leaf deep inside an
  // overlay still gets cleared when the pointer leaves the overlay's frame.
  //
  // Touch hosts (HarmonyOS / Android) often never emit Move between taps: Up
  // leaves the control in `Hovered` (button_control treats Up-inside as hover),
  // and the next Down hits a *different* control without a Move. Without Exit
  // on Down, the previous button keeps its hover/press tint (gray-white) until
  // some later full redraw. Include Down (and Cancel) in the stale-hover clear.
  //
  // Only the primary stream may clear hover. Hover and press are per-element,
  // not per-pointer, so a second finger dragging somewhere else would otherwise
  // synthesise an Exit into the control the first finger is still holding —
  // cancelling its press tint and its in-flight gesture.
  let clear_stale_hover = event.id == primary_pointer_id &&
    (
      event.phase == Move ||
      event.phase == Exit ||
      event.phase == Down ||
      event.phase == Cancel
    )
  let mut delivered_main_event = false
  // Once a hoisted overlay surface covering the point has been dispatched,
  // in-flow siblings must not receive the same main event — even when the
  // overlay content itself is non-interactive (text, tooltips, spacer
  // containers). Without this, clicks fall through a popup onto whatever it
  // covers (focusing covered text fields, pressing covered buttons). Active
  // pointer captures are exempt so an ongoing gesture keeps its target.
  let mut overlay_covered = false
  // Hoisted overlay subtrees (control popups, presentations) receive pointer
  // events before in-flow content, top-most first — globally, via the
  // `subtree_overlay_contains` prepass: a popup hoisted anywhere inside a
  // child subtree wins over in-flow siblings painted underneath it. Their
  // placed frames bound the hit region, so a click outside the popup falls
  // through to in-flow content below.
  let dispatch_order : Array[Int32] = []
  let is_overlay_owner : Array[Bool] = []
  for _ in self.children {
    is_overlay_owner.push(false)
  }
  let mut overlay_search = render.children.length() - 1
  while overlay_search >= 0 {
    if overlay_search < self.children.length() &&
      render.children[overlay_search].is_overlay_child &&
      runtime_point_hits_frame(
        event.position,
        render.children[overlay_search].screen_frame(
          render.child_to_screen(
            node_to_screen,
            render.children[overlay_search],
          ),
        ),
        None,
      ) {
      dispatch_order.push(overlay_search)
      is_overlay_owner[overlay_search] = true
    } else if overlay_search < self.children.length() &&
      render.children[overlay_search].subtree_overlay_contains_in_screen(
        event.position,
        render.child_to_screen(node_to_screen, render.children[overlay_search]),
      ) {
      dispatch_order.push(overlay_search)
      is_overlay_owner[overlay_search] = true
    }
    overlay_search = overlay_search - 1
  }
  let mut regular_index = self.children.length() - 1
  while regular_index >= 0 {
    // Skip children the overlay prepass already enqueued (subtree overlay
    // owners): a nested overlay host is not itself `is_overlay_child`, so
    // without this guard it would be dispatched twice — the second pass ran
    // the stale-hover branch against the subtree the first pass just pressed
    // and synthesized an Exit that cancelled the fresh press (dialogs inside
    // a nested host — settings inside a toast host — never received taps).
    if regular_index < render.children.length() &&
      !render.children[regular_index].is_overlay_child &&
      !is_overlay_owner[regular_index] {
      dispatch_order.push(regular_index)
    }
    regular_index = regular_index - 1
  }
  for index in dispatch_order {
    if index < render.children.length() {
      let child = self.children[index]
      let child_render = render.children[index]
      let child_to_screen = render.child_to_screen(node_to_screen, child_render)
      let child_hit_clip = if child_render.is_overlay_child {
        None
      } else {
        child_clip
      }
      let has_capture = capture_lookup &&
        child.has_active_pointer_capture(event.phase)
      // An overlay owner is dispatched for its hoisted popup even when the
      // point lies outside the owner's own (possibly clipped) frame.
      let hit = is_overlay_owner[index] ||
        has_capture ||
        runtime_point_hits_frame(
          event.position,
          child_render.screen_frame(child_to_screen),
          child_hit_clip,
        )
      // In-flow children are skipped while an overlay surface covering the
      // point has been dispatched (unless an active capture targets them).
      let blocked_by_overlay = overlay_covered &&
        !is_overlay_owner[index] &&
        !has_capture
      if hit && !delivered_main_event && !blocked_by_overlay {
        if is_overlay_owner[index] {
          overlay_covered = true
        }
        child_dispatched = true
        let result = child.dispatch_pointer(
          event,
          child_render,
          environment=child_environment,
          style=child_style,
          text_system~,
          capture_lookup~,
          now_ms~,
          node_to_screen=child_to_screen,
          clip=child_hit_clip,
        )
        changed = changed || result.changed
        activated = activated || result.activated
        captured = captured || result.captured
        handled = handled || result.handled
        stop_propagation = stop_propagation || result.stop_propagation
        prevent_default = prevent_default || result.prevent_default
        deliveries.append(result.deliveries)
        gesture = gesture.merge(result.gesture)
        match (capture_target, result.capture_target) {
          (None, Some(target)) => capture_target = Some(target)
          _ => ()
        }
        layout_changed = layout_changed ||
          (result.changed && child.has_dirty_layout())
        match result.focused {
          Some(_) => focused = result.focused
          None => ()
        }
        // Only consider the main event delivered when the child actually
        // handled it — matching the original `break` condition. A hit child
        // that did not handle the event (e.g. a non-interactive container)
        // lets the traversal continue so a sibling beneath it can receive
        // the event; overlay owners are the exception — reaching one means
        // the point is inside a popup surface, so in-flow content is blocked
        // via `overlay_covered`. For Move/Exit, the loop keeps going
        // regardless so that previously hovered siblings get a synthetic
        // Exit to clear hover.
        if has_capture ||
          result.changed ||
          result.activated ||
          result.handled ||
          result.focused is Some(_) {
          delivered_main_event = true
        }
        if result.stop_propagation {
          break
        }
      } else if clear_stale_hover && child.has_hovered_descendant() {
        // Pointer left this child (Move) or pressed elsewhere (Down on touch)
        // without a host leave event — send `Exit` so hover/press clears. The
        // exit carries the current position, outside this child by definition.
        let exit_event = PointerEvent::new(position=event.position, phase=Exit)
        let exit_result = child.dispatch_pointer(
          exit_event,
          child_render,
          environment=child_environment,
          style=child_style,
          text_system~,
          capture_lookup=false,
          now_ms~,
          node_to_screen=child_to_screen,
          clip=child_hit_clip,
        )
        changed = changed || exit_result.changed
        captured = captured || exit_result.captured
        handled = handled || exit_result.handled
        prevent_default = prevent_default || exit_result.prevent_default
        deliveries.append(exit_result.deliveries)
        gesture = gesture.merge(exit_result.gesture)
        if exit_result.changed && child.has_dirty_layout() {
          layout_changed = true
        }
      }
    }
  }
  if changed {
    if layout_changed {
      self.dirty.mark_layout_descendant()
      self.layout_cache.clear()
      self.render_cache.clear()
    } else {
      self.mark_pointer_descendant_paint_dirty()
    }
  }
  (
    {
      changed,
      activated,
      captured,
      handled,
      stop_propagation,
      prevent_default,
      capture_target,
      focused,
      deliveries,
      gesture,
    },
    child_dispatched,
  )
}

///|
/// True if this element or any descendant currently reports `hovered` or
/// `pressed` in its view state. Used to decide which children to send a
/// synthetic `Exit` to when the pointer leaves them (Move) or presses
/// elsewhere (Down on touch). A child without hover/press has nothing to clear,
/// so it is skipped — this keeps the extra dispatch off the common case.
fn ElementNode::has_hovered_descendant(self : ElementNode) -> Bool {
  if self.control.view_state.hovered || self.control.view_state.pressed {
    return true
  }
  for child in self.children {
    if child.has_hovered_descendant() {
      return true
    }
  }
  false
}

///|
fn ElementNode::has_active_pointer_capture(
  self : ElementNode,
  phase : PointerPhase,
) -> Bool {
  if phase == Down {
    false
  } else if self.has_local_active_pointer_capture() {
    true
  } else {
    self.children.any(child => child.has_active_pointer_capture(phase))
  }
}

///|
fn ElementNode::has_local_active_pointer_capture(_self : ElementNode) -> Bool {
  false
}

///|
fn ElementNode::active_pointer_capture_id(
  self : ElementNode,
  phase : PointerPhase,
) -> ElementId? {
  if phase == Down {
    None
  } else if self.has_local_active_pointer_capture() {
    Some(self.id)
  } else {
    let mut index = self.children.length() - 1
    while index >= 0 {
      match self.children[index].active_pointer_capture_id(phase) {
        Some(id) => return Some(id)
        None => ()
      }
      index = index - 1
    }
    None
  }
}

///|
fn ElementNode::dispatch_pointer_to_target(
  self : ElementNode,
  target : ElementId,
  event : PointerEvent,
  render : RenderNode,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem,
  now_ms~ : Double = 0.0,
  node_to_screen~ : Transform2D = Transform2D::identity(),
  target_only~ : Bool = false,
) -> ElementEventResult? {
  let (result, _) = self.dispatch_pointer_to_target_with_scroll_ancestor(
    target,
    event,
    render,
    environment~,
    style~,
    text_system~,
    now_ms~,
    node_to_screen~,
    target_only~,
  )
  result
}

///|
/// Deliver a captured event to its target and, for Move/Up/Cancel, let the
/// nearest scroll-view ancestor observe the same stream. A child control can
/// keep its normal capture/click semantics while a surrounding scroll view
/// still recognizes a touch drag that started on that control.
fn ElementNode::dispatch_pointer_to_target_with_scroll_ancestor(
  self : ElementNode,
  target : ElementId,
  event : PointerEvent,
  render : RenderNode,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem,
  now_ms~ : Double = 0.0,
  bubble_scroll~ : Bool = true,
  node_to_screen~ : Transform2D,
  target_only~ : Bool = false,
) -> (ElementEventResult?, Bool) {
  if self.id == target {
    let result = if target_only {
      let capture = if event.phase != Exit {
        self.dispatch_view_event_capture(
          self.view_node,
          Pointer(event),
          render,
          text_system,
          environment~,
          style~,
          now_ms~,
          node_to_screen~,
        )
      } else {
        ElementEventResult::empty()
      }
      if capture.stop_propagation {
        capture
      } else {
        let target = self.dispatch_view_event(
          self.view_node,
          Pointer(event),
          render,
          text_system,
          environment~,
          style~,
          now_ms~,
          node_to_screen~,
          phase=@core.EventPhase::Target,
        )
        merge_element_event_results(capture, target)
      }
    } else {
      self.dispatch_pointer(
        event,
        render,
        environment~,
        style~,
        text_system~,
        capture_lookup=false,
        now_ms~,
        node_to_screen~,
      )
    }
    (Some(result), false)
  } else {
    // Captured streams bypass the ordinary hit-test descent. Run the capture
    // phase on every ancestor of the target before descending so an explicit
    // capture filter can still stop the stream. `Exit` is runtime-synthetic
    // hover cleanup, not a host pointer phase; capture is skipped for it.
    let capture = if event.phase != Exit && self.contains_element_id(target) {
      self.dispatch_view_event_capture(
        self.view_node,
        Pointer(event),
        render,
        text_system,
        environment~,
        style~,
        now_ms~,
        node_to_screen~,
      )
    } else {
      ElementEventResult::empty()
    }
    if capture.stop_propagation {
      return (Some(capture), false)
    }
    let child_environment = self.view_node.child_environment(environment)
    let child_style = self.view_node.child_style(style)
    let mut index = 0
    while index < self.children.length() {
      if index < render.children.length() {
        let child_to_screen = render.child_to_screen(
          node_to_screen,
          render.children[index],
        )
        match
          self.children[index].dispatch_pointer_to_target_with_scroll_ancestor(
            target,
            event,
            render.children[index],
            environment=child_environment,
            style=child_style,
            text_system~,
            now_ms~,
            bubble_scroll~,
            node_to_screen=child_to_screen,
            target_only~,
          ) {
          (Some(result), bubbled) => {
            let result = merge_element_event_results(capture, result)
            if target_only {
              if result.changed {
                if self.children[index].has_dirty_layout() {
                  self.dirty.mark_layout_descendant()
                  self.layout_cache.clear()
                  self.render_cache.clear()
                } else {
                  self.mark_pointer_descendant_paint_dirty()
                }
              }
              return (Some(result), false)
            }
            // Pointer capture normally routes Move/Up/Cancel only to the
            // target. Gesture modifiers are often stacked, though (for
            // example a tap wrapped by a drag), so ancestors must observe the
            // captured stream as it unwinds. A child activation wins the
            // gesture; ancestors receive a synthetic Cancel in that case so
            // they can release pending drag/tap state without activating a
            // second command.
            //
            // A captured *Move* is deduplicated to the first scroll view: two
            // live scrollers would both recognize one gesture and scroll
            // together. A release is different — every scroll container that
            // armed on the Down must see the matching Up/Cancel, or an outer
            // scroller keeps a stale drag state past the release and starts
            // scrolling on ordinary button-less mouse movement.
            let release = event.phase == Up || event.phase == Cancel
            let should_bubble = bubble_scroll &&
              event.phase != Down &&
              !result.activated &&
              !result.stop_propagation &&
              !result.prevent_default &&
              (!bubbled || !self.is_scroll_view_node() || release)
            if should_bubble {
              let ancestor_event = if result.activated && event.phase == Up {
                PointerEvent::new(
                  position=event.position,
                  phase=Cancel,
                  button=event.button,
                  modifiers=event.modifiers,
                  id=event.id,
                  pressure=event.pressure,
                )
              } else {
                event
              }
              let own = self.dispatch_view_event(
                self.view_node,
                Pointer(ancestor_event),
                render,
                text_system,
                environment~,
                style~,
                now_ms~,
                node_to_screen~,
                phase=@core.EventPhase::Bubble,
              )
              let combined = merge_element_event_results(result, own)
              if own.stop_propagation {
                return (Some(combined), bubbled)
              }
              // Once an ancestor drag recognizes a Move, cancel the child
              // press recognizer. Otherwise the captured child can still
              // activate on Up after the drag has already started.
              let combined = if event.phase == Move &&
                own.changed &&
                (own.activated || self.is_scroll_view_node()) &&
                result.captured {
                let cancel_event = PointerEvent::new(
                  position=event.position,
                  phase=Cancel,
                  button=event.button,
                  modifiers=event.modifiers,
                  id=event.id,
                  pressure=event.pressure,
                )
                match
                  self.children[index].dispatch_pointer_to_target_with_scroll_ancestor(
                    target,
                    cancel_event,
                    render.children[index],
                    environment=child_environment,
                    style=child_style,
                    text_system~,
                    now_ms~,
                    bubble_scroll=false,
                    node_to_screen=child_to_screen,
                    target_only~,
                  ) {
                  (Some(cancelled), _) =>
                    merge_element_event_results(combined, cancelled)
                  (None, _) => combined
                }
              } else {
                combined
              }
              if combined.changed {
                self.propagate_captured_child_dirty(self.children[index])
              }
              // `bubbled` tracks whether a scroll ancestor has already
              // observed the stream, rather than whether an arbitrary
              // gesture ancestor handled it. This lets a scroll view above a
              // tap/drag stack continue to receive the captured Move.
              return (
                Some(combined),
                bubbled || (self.is_scroll_view_node() && own.captured),
              )
            }
            if result.changed {
              self.propagate_captured_child_dirty(self.children[index])
            }
            return (Some(result), bubbled)
          }
          (None, _) => ()
        }
      }
      index = index + 1
    }
    (None, false)
  }
}

///|
fn merge_element_event_results(
  first : ElementEventResult,
  second : ElementEventResult,
) -> ElementEventResult {
  let deliveries = first.deliveries.copy()
  deliveries.append(second.deliveries)
  {
    changed: first.changed || second.changed,
    activated: first.activated || second.activated,
    captured: first.captured || second.captured,
    handled: first.handled || second.handled,
    stop_propagation: first.stop_propagation || second.stop_propagation,
    prevent_default: first.prevent_default || second.prevent_default,
    capture_target: match first.capture_target {
      Some(target) => Some(target)
      None => second.capture_target
    },
    focused: match second.focused {
      Some(value) => Some(value)
      None => first.focused
    },
    deliveries,
    gesture: first.gesture.merge(second.gesture),
  }
}

///|
fn ElementNode::is_scroll_view_node(self : ElementNode) -> Bool {
  self.view_node.semantics().role == Some(ScrollView)
}
