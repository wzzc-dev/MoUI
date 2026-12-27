///|
fn RuntimeState::set_action_commands(
  self : RuntimeState,
  commands : ActionCommandMap,
) -> Unit {
  self.action_commands = commands
}

///|
fn RuntimeState::action_commands(self : RuntimeState) -> Array[ActionCommand] {
  self.action_commands.commands()
}

///|
fn RuntimeState::dispatch_command(
  self : RuntimeState,
  intent : CommandIntent,
) -> Bool {
  let text_result = self.dispatch_focused_text_command(intent)
  if text_result.handled {
    text_result.changed
  } else if self.action_commands.dispatch_intent(intent) {
    self.request_activation_rebuild()
    true
  } else {
    false
  }
}

///|
/// Route a text-editing event to the focused text control, the same path a
/// host-originated `TextInput` event takes. Used by
/// `AppRuntime::place_focused_text_caret` / `set_focused_text_selection`,
/// which let a host position the caret without synthesizing key chords.
fn RuntimeState::dispatch_focused_text_input(
  self : RuntimeState,
  event : TextInputEvent,
) -> Bool {
  match self.animfocus.focused_element {
    Some(target) => {
      let layout = self.layout_tree_for_input()
      let result = self.element_tree.root.dispatch_text_input(
        target,
        event,
        layout~,
        environment=self.environment,
        text_system=self.text_system,
      )
      self.apply_event_dispatch_outcome(
        result.changed,
        result.activated,
        result.deliveries,
        request_activation=result.activated,
      )
      result.changed
    }
    None => false
  }
}

///|
fn RuntimeState::dispatch_action_command(
  self : RuntimeState,
  command : ActionCommand,
) -> Bool {
  if self.action_commands.dispatch_command(command) {
    self.request_activation_rebuild()
    true
  } else {
    false
  }
}

///|
fn RuntimeState::dispatch_focused_text_command(
  self : RuntimeState,
  intent : CommandIntent,
  paste_text~ : String? = None,
) -> TextCommandResult {
  match self.animfocus.focused_element {
    Some(target) => {
      let outcome = self.element_tree.root.dispatch_text_command(
        target,
        intent,
        paste_text~,
        environment=self.environment,
        text_system=self.text_system,
      )
      let result = outcome.result
      if result.changed {
        self.dirty.needs_redraw = true
        self.dirty.needs_rebuild = true
        self.dirty.needs_paint = true
        self.mark_build_dirty(self.element_tree.id())
      }
      self.deliver_messages(outcome.deliveries)
      result
    }
    None => TextCommandResult::ignored()
  }
}

///|
/// Shared invalidation template for one dispatched input outcome (F2). Folds
/// `changed`/`activated` into the frame dirty flags, enqueues the currently
/// dirty elements, requests the activation rebuild, and delivers the
/// outcome's messages. Every dispatch site below previously repeated these
/// five statements; `request_activation` covers the two variants: dismissal
/// layers never request the activation rebuild, and platform-view events
/// request it whenever any of changed/activated/captured held.
fn RuntimeState::apply_event_dispatch_outcome(
  self : RuntimeState,
  changed : Bool,
  activated : Bool,
  deliveries : Array[() -> Unit],
  request_activation~ : Bool = false,
) -> Unit {
  self.dirty.needs_redraw = self.dirty.needs_redraw || changed
  self.dirty.needs_rebuild = self.dirty.needs_rebuild || activated
  self.dirty.needs_paint = self.dirty.needs_paint || changed
  if changed || activated {
    self.mark_current_dirty_elements()
  }
  if request_activation {
    self.request_activation_rebuild()
  }
  self.deliver_messages(deliveries)
}

///|
fn RuntimeState::dispatch_event(self : RuntimeState, event : AppEvent) -> Unit {
  // Additive observation hook: broadcast every AppEvent before processing.
  // Defaults to a no-op; only active when an observer is installed (agent layer).
  (self.event_observer)(event)
  self.bump_overlay_input_generation()
  match event {
    FrameTick(frame) => {
      // Advance the animation clock so controls can compute transition
      // progress from `ViewPaintContext.now_ms`. While any subtree is still
      // animating, keep paint + redraw dirty so the host ticks another frame;
      // once every animation settles (`active_animations` flips false) this
      // becomes a passive clock update with no extra redraw.
      self.animfocus.now_ms = frame.time_ms
      // Caller-owned timelines advance through the installed driver. `Active`
      // holds the frame-budget latch; `Completed` releases it but still dirties
      // the root once so the terminal sample is painted. `Idle` means the
      // timeline did not advance and must not request another frame.
      let (timeline_active, timeline_dirty) = match
        self.animfocus.timeline_driver {
        Some(driver) =>
          match driver(frame) {
            Idle => (false, false)
            Active => (true, true)
            Completed => (false, true)
          }
        None => (false, false)
      }
      self.animfocus.timeline_active = timeline_active
      // Collect every element this tick must damage into one deduplicated
      // set, then mark each once. The timeline path and the active-animation
      // path below both name the previous render tree's `paint_animating`
      // owners, so marking each path separately ran the root-to-node search
      // twice per animating element per tick; the second mark was a pure
      // re-walk because `mark_dirty` is idempotent (the queues deduplicate
      // and the node flags are already set). Unioning first keeps both
      // damage sources: a timeline may name binding targets the animation
      // path does not know, and an active animation may exist with no
      // timeline at all.
      let damage_targets = DirtyIdSet::new()
      if timeline_dirty {
        // Timeline samples are read by painted nodes, but the runtime does
        // not own the track-to-element mapping. Prefer the previous render
        // tree's `paint_animating` owners: their previous and current
        // bounds become the frame's damage. Consumers that sample the
        // clock without reporting `animating` can declare an
        // `AppRuntime::bind_animation_element` mapping; resolved binding
        // targets damage the same way. When neither source names an
        // element (a first tick, or a consumer that never reports or
        // binds), fall back to the full root, which keeps every existing
        // timeline working exactly as before.
        let mut timeline_ids = self.render_tree.animating_element_ids()
        if timeline_ids.is_empty() {
          timeline_ids = self.animation_binding_targets()
        }
        if timeline_ids.is_empty() {
          self.ensure_full_surface_damage(
            Absolute("timeline driver has no animating elements"),
          )
          damage_targets.push(self.element_tree.id())
        } else {
          for id in timeline_ids {
            damage_targets.push(id)
          }
        }
      }
      if self.animfocus.active_animations {
        self.dirty.needs_paint = true
        self.dirty.needs_redraw = true
        let animating_ids = self.render_tree.animating_element_ids()
        if animating_ids.length() == 0 {
          damage_targets.push(self.element_tree.id())
        } else {
          for id in animating_ids {
            damage_targets.push(id)
          }
        }
      }
      for id in damage_targets.items {
        self.mark_dirty(id)
      }
      if self.animfocus.active_animations {
        // A hold produces no pointer sample of its own, so a recognizer that
        // completes on elapsed time would have nothing to re-evaluate. Re-emit
        // the pressed position as a `Move` while the frame latch is held and a
        // pointer is down; recognizers at an unchanged position are idempotent,
        // so controls that only respond to movement see no effect. The subtree
        // stops asking for frames once it settles, which ends the re-sampling.
        // Snapshot first: dispatching can release a press and mutate the map.
        for stream in self.animfocus.pointer_presses.to_array() {
          let (id, position) = stream
          ignore(
            self.dispatch_pointer_event(
              PointerEvent::new(position~, phase=Move, id~),
            ),
          )
        }
        // Authoritative frame motion (scroll fling inertia) can only advance
        // through the normal event -> state -> layout -> `on_scroll` path, so
        // the tick itself is dispatched into the animating subtrees. See
        // `frame_pump.mbt`.
        self.dispatch_frame_ticks_to_animating(frame)
      }
    }
    Resize(size) => {
      self.size = size
      self.request_root_rebuild(reason="viewport resized", damage=FullSurface)
      self.dirty.needs_redraw = true
      self.dirty.needs_layout = true
      self.dirty.needs_paint = true
      self.element_tree.root.mark_subtree_layout_dirty()
      self.mark_build_dirty(self.element_tree.id())
    }
    Redraw(_) => {
      self.dirty.needs_redraw = false
      self.dirty.rebuild_wakeup_redraw = false
    }
    Pointer(event) => ignore(self.dispatch_pointer_event(event))
    Gesture(event) => self.dispatch_gesture_event(event)
    Keyboard(event) => {
      // An active in-app drag owns Escape: cancel the session instead of
      // letting a dismissal layer underneath consume the same key press.
      if event.pressed && event.key == "Escape" {
        let cancel = self.dispatch_view_drag_escape()
        if cancel.consumed {
          self.apply_event_dispatch_outcome(
            cancel.changed,
            false,
            cancel.deliveries,
          )
          return
        }
      }
      let layout = self.layout_tree_for_input()
      // Top-most dismissal layer stack (ADR 0033): overlay hosts registered
      // during the placement pass receive Escape/Back top-most-first, so a
      // popover nested inside a dialog dismisses before the dialog.
      let layer_consumed = self.dispatch_dismissal_layers(event)
      if layer_consumed {
        return
      }
      let shortcut = self.element_tree.root.dispatch_keyboard_shortcut(
        event,
        environment=self.environment,
        text_system=self.text_system,
      )
      if shortcut.changed ||
        shortcut.activated ||
        shortcut.handled ||
        shortcut.stop_propagation ||
        shortcut.prevent_default {
        self.apply_event_dispatch_outcome(
          shortcut.changed,
          shortcut.activated,
          shortcut.deliveries,
          request_activation=shortcut.activated,
        )
      } else if self.action_commands.dispatch_shortcut(event) is Some(_) {
        self.deliver_messages(shortcut.deliveries)
        self.request_activation_rebuild()
      } else if event.pressed && event.key == "Tab" {
        self.deliver_messages(shortcut.deliveries)
        match self.animfocus.focused_element {
          Some(target) => {
            let constrained_target = self.element_tree.root.constrained_focus_target(
              Some(target),
              current=Some(target),
            )
            if constrained_target != Some(target) {
              ignore(self.move_focus(reverse=event.modifiers.shift))
            } else {
              // A focused view may claim Tab (a popup commits and closes), the
              // same way it claims any other key. Only an unclaimed Tab falls
              // back to focus traversal; text inputs keep receiving it.
              let result = self.element_tree.root.dispatch_keyboard(
                target,
                event,
                layout~,
                environment=self.environment,
                text_system=self.text_system,
              )
              if result.changed ||
                result.activated ||
                result.captured ||
                result.handled ||
                result.stop_propagation ||
                result.prevent_default {
                self.apply_event_dispatch_outcome(
                  result.changed,
                  result.activated,
                  result.deliveries,
                  request_activation=result.activated,
                )
              } else if self.element_tree.root.accepts_tab_input(target) {
                self.deliver_messages(result.deliveries)
              } else {
                ignore(self.move_focus(reverse=event.modifiers.shift))
              }
            }
          }
          None => ignore(self.move_focus(reverse=event.modifiers.shift))
        }
      } else {
        self.deliver_messages(shortcut.deliveries)
        match self.animfocus.focused_element {
          Some(target) => {
            let result = self.element_tree.root.dispatch_keyboard(
              target,
              event,
              layout~,
              environment=self.environment,
              text_system=self.text_system,
            )
            self.apply_event_dispatch_outcome(
              result.changed,
              result.activated,
              result.deliveries,
              request_activation=result.activated,
            )
          }
          None => ()
        }
      }
    }
    TextInput(event) =>
      match self.animfocus.focused_element {
        Some(target) => {
          let layout = self.layout_tree_for_input()
          let result = self.element_tree.root.dispatch_text_input(
            target,
            event,
            layout~,
            environment=self.environment,
            text_system=self.text_system,
          )
          self.apply_event_dispatch_outcome(
            result.changed,
            result.activated,
            result.deliveries,
            request_activation=result.activated,
          )
        }
        None => ()
      }
    DragDrop(event) => {
      let result = self.element_tree.root.dispatch_drag_drop(
        event,
        self.render_tree.root,
      )
      self.apply_event_dispatch_outcome(
        result.changed,
        result.activated,
        result.deliveries,
        request_activation=result.activated,
      )
    }
    PlatformView(id, event) => {
      let result = self.element_tree.root.dispatch_web_view_event(
        id,
        event,
        environment=self.environment,
        text_system=self.text_system,
      )
      if result.changed || result.activated || result.captured {
        self.dirty.needs_rebuild = true
        self.dirty.needs_redraw = true
        self.dirty.needs_paint = true
        self.mark_current_dirty_elements()
        self.request_activation_rebuild()
      }
      self.deliver_messages(result.deliveries)
    }
    CloseRequested => ()
  }
  // Caret/selection reveals are resolved against the placed tree once the
  // event that moved the caret has been folded in. Only input events can
  // move a caret, so a frame tick or resize skips the walk entirely.
  match event {
    Pointer(_) | Keyboard(_) | TextInput(_) =>
      self.try_pending_text_reveal_from_current_layout()
    _ => ()
  }
}

///|
fn RuntimeState::commit_focus(self : RuntimeState, next : ElementId?) -> Bool {
  let previous = self.animfocus.focused_element
  if previous == next {
    return false
  }
  self.animfocus.focused_element = next
  self.bump_overlay_input_generation()
  match previous {
    Some(id) => {
      self.mark_dirty(id)
      self.mark_semantics_dirty(id)
    }
    None => ()
  }
  match next {
    Some(id) => {
      self.mark_dirty(id)
      self.mark_semantics_dirty(id)
    }
    None => ()
  }
  true
}

///|
/// Dispatches one pointer event and reports whether the runtime consumed it.
/// This is intentionally separate from `dispatch_event`: browser hosts need
/// this result synchronously, while ordinary hosts can continue to ignore it.
fn RuntimeState::dispatch_pointer_event(
  self : RuntimeState,
  event : PointerEvent,
) -> InputDispatchResult {
  self.bump_overlay_input_generation()
  self.ensure_render_tree()
  // Declarative in-app drag (`.draggable` / `.drop_target`) observes the
  // primary stream before ordinary pointer dispatch and owns it once a session
  // starts. Phases are collected here and delivered with the ordinary event
  // outcome below, so neither path observes a half-rebuilt tree.
  let view_drag = self.advance_view_drag(event)
  // Trackpad gestures carry no position of their own; the last primary
  // pointer sample is the target proxy (see `input_gesture.mbt`).
  self.last_pointer_position = Some(event.position)
  self.last_event_hit_path = self.element_tree.root.inspector_hit_path(
    event.position,
    self.render_tree.root,
  )
  let release_pointer = match self.animfocus.pointer_captures.get(event.id) {
    Some(_) => event.phase == Up || event.phase == Cancel
    None => false
  }
  // Track the pressed position per stream for the frame-tick re-sample that
  // lets a duration-based recognizer complete while a finger holds still
  // (`Move` updates it so the synthesised sample follows the real pointer, and
  // `Exit` must not clear it: hover can leave a control while the press
  // continues).
  match event.phase {
    Down => {
      self.animfocus.pointer_presses[event.id] = event.position
      // Freeze the cursor of the pressed region for the duration of the press:
      // a splitter drag that leaves its 8px gutter keeps the resize cursor
      // instead of flickering back to the arrow, and the style cannot drift
      // with the moving sample above.
      if event.id == primary_pointer_id {
        self.animfocus.press_cursor[event.id] = self.resolve_cursor_at(
          event.position,
        )
      }
    }
    Move =>
      if self.animfocus.pointer_presses.contains(event.id) {
        self.animfocus.pointer_presses[event.id] = event.position
      }
    Up | Cancel => {
      self.animfocus.pointer_presses.remove(event.id)
      self.animfocus.press_cursor.remove(event.id)
    }
    _ => ()
  }
  // Focus, like hover, has one owner: the primary stream. A second finger
  // pressing elsewhere mid-gesture must not pull focus away from the control
  // the first finger is dragging (hosts that report one finger only, such as
  // the embedded ones, always arrive as the primary id and are unaffected).
  //
  // A non-activating host layer (a native-style context menu) is the one
  // exception: its press must not move the app's focus, because the command it
  // runs acts on the focus the menu was opened over. Taking focus away here
  // — before the press is dispatched — would hand that command no target.
  if event.phase == Down &&
    event.id == primary_pointer_id &&
    !self.host_overlay_keeps_focus {
    let previous_focus = self.animfocus.focused_element
    let candidate_focus = self.element_tree.root.find_focusable_at(
      event.position,
      self.render_tree.root,
    )
    ignore(
      self.commit_focus(
        self.element_tree.root.constrained_focus_target(
          candidate_focus,
          current=previous_focus,
        ),
      ),
    )
  }
  let arena_owner = if event.phase == Down {
    None
  } else {
    self.animfocus.gesture_arena.owner(event.id)
  }
  let mut result = match arena_owner {
    Some(target) =>
      match
        self.element_tree.root.dispatch_pointer_to_target(
          target,
          event,
          self.render_tree.root,
          environment=self.environment,
          text_system=self.text_system,
          now_ms=self.animfocus.now_ms,
          target_only=true,
        ) {
        Some(result) => result
        None => {
          self.animfocus.gesture_arena.end(event.id)
          self.dispatch_pointer_without_arena_owner(event)
        }
      }
    None => self.dispatch_pointer_without_arena_owner(event)
  }
  if event.phase == Down {
    self.animfocus.gesture_arena.begin(event.id, result.gesture.candidates)
  } else if self.animfocus.gesture_arena.has_stream(event.id) {
    match result.gesture.winner {
      Some(winner) =>
        if self.animfocus.gesture_arena.claim(event.id, winner) {
          let cancelled = self.cancel_pointer_gesture_losers(event, winner)
          result = merge_element_event_results(result, cancelled)
        }
      None => ()
    }
    if event.phase == Up || event.phase == Cancel {
      self.animfocus.gesture_arena.end(event.id)
    }
  }
  // Views can claim focus from the pointer handler (e.g. picker popup
  // interaction). Prefer that claim over the geometry-only hit from
  // `find_focusable_at` so focus tracks the control that handled the event.
  match result.focused {
    Some(target) => ignore(self.commit_focus(Some(target)))
    None => ()
  }
  if event.phase == Down {
    // Standard controls report `captured` on a handled Down. Retain the
    // focusable hit target so the matching Up reaches the same element even
    // if browser focus/semantics updates repaint the tree between DOM events.
    // A control with an explicit local capture keeps precedence.
    let captured_target = match
      self.element_tree.root.active_pointer_capture_id(Move) {
      Some(target) => Some(target)
      None =>
        if result.captured {
          match result.capture_target {
            Some(target) => Some(target)
            None => self.animfocus.focused_element
          }
        } else {
          None
        }
    }
    match captured_target {
      Some(target) => self.animfocus.pointer_captures[event.id] = target
      None => self.animfocus.pointer_captures.remove(event.id)
    }
  } else if event.phase == Up || event.phase == Cancel {
    self.animfocus.pointer_captures.remove(event.id)
  }
  let dispatch_result = {
    // A wheel event is consumed only when a scroll target actually moved. In
    // particular, this keeps the browser default available at a scroll edge.
    // Pointer capture is a separate host concern and must not stand in for
    // consumption on every input phase. An active in-app drag consumes the
    // stream it owns.
    handled: if event.wheel_delta.x != 0.0 || event.wheel_delta.y != 0.0 {
      result.changed ||
      result.handled ||
      result.stop_propagation ||
      result.prevent_default ||
      view_drag.consumed
    } else {
      result.handled ||
      result.stop_propagation ||
      result.prevent_default ||
      result.captured ||
      result.changed ||
      result.activated ||
      view_drag.consumed
    },
    capture_pointer: event.phase == Down && result.captured,
    release_pointer,
  }
  // The shared outcome template (F2). `dispatch_result` above reads only
  // locals captured before this call, so folding the dirty-flag updates and
  // the delivery into one helper call here is behavior-preserving. Drag
  // deliveries lead so a `Started`/`Dropped` message is observed before any
  // message the same pointer sample produces for ordinary controls.
  let deliveries = view_drag.deliveries.copy()
  deliveries.append(result.deliveries)
  self.apply_event_dispatch_outcome(
    result.changed || view_drag.changed,
    result.activated,
    deliveries,
    request_activation=result.activated,
  )
  dispatch_result
}

///|
fn RuntimeState::dispatch_pointer_without_arena_owner(
  self : RuntimeState,
  event : PointerEvent,
) -> ElementEventResult {
  match self.animfocus.pointer_captures.get(event.id) {
    Some(target) =>
      if event.phase == Down {
        self.element_tree.root.dispatch_pointer(
          event,
          self.render_tree.root,
          environment=self.environment,
          text_system=self.text_system,
          capture_lookup=false,
          now_ms=self.animfocus.now_ms,
        )
      } else {
        match
          self.element_tree.root.dispatch_pointer_to_target(
            target,
            event,
            self.render_tree.root,
            environment=self.environment,
            text_system=self.text_system,
            now_ms=self.animfocus.now_ms,
          ) {
          Some(result) => result
          None => {
            self.animfocus.pointer_captures.remove(event.id)
            self.element_tree.root.dispatch_pointer(
              event,
              self.render_tree.root,
              environment=self.environment,
              text_system=self.text_system,
              capture_lookup=false,
              now_ms=self.animfocus.now_ms,
            )
          }
        }
      }
    None =>
      self.element_tree.root.dispatch_pointer(
        event,
        self.render_tree.root,
        environment=self.environment,
        text_system=self.text_system,
        capture_lookup=false,
        now_ms=self.animfocus.now_ms,
      )
  }
}

///|
fn RuntimeState::cancel_pointer_gesture_losers(
  self : RuntimeState,
  event : PointerEvent,
  winner : ElementId,
) -> ElementEventResult {
  let cancel_event = PointerEvent::new(
    position=event.position,
    phase=Cancel,
    button=event.button,
    modifiers=event.modifiers,
    id=event.id,
    pressure=event.pressure,
  )
  let mut cancelled = ElementEventResult::empty()
  for candidate in self.animfocus.gesture_arena.candidate_ids(event.id) {
    if candidate != winner {
      match
        self.element_tree.root.dispatch_pointer_to_target(
          candidate,
          cancel_event,
          self.render_tree.root,
          environment=self.environment,
          text_system=self.text_system,
          now_ms=self.animfocus.now_ms,
          target_only=true,
        ) {
        Some(result) =>
          cancelled = merge_element_event_results(cancelled, result)
        None => ()
      }
    }
  }
  cancelled
}

///|
fn RuntimeState::move_focus(
  self : RuntimeState,
  reverse~ : Bool = false,
) -> Bool {
  self.ensure_render_tree()
  let previous_focus = self.animfocus.focused_element
  let next_focus = self.element_tree.root.next_focus(
    current=previous_focus,
    reverse~,
  )
  self.commit_focus(next_focus)
}

///|
fn RuntimeState::focus_key(self : RuntimeState, key : String) -> Bool {
  self.ensure_render_tree()
  let found = self.element_tree.root.focusable_key_target(key)
  match found {
    Some(target) => {
      let previous_focus = self.animfocus.focused_element
      let constrained = self.element_tree.root.constrained_focus_target(
        Some(target),
        current=previous_focus,
      )
      if constrained == Some(target) {
        ignore(self.commit_focus(Some(target)))
        true
      } else {
        false
      }
    }
    None => false
  }
}

///|
fn RuntimeState::advance_time(self : RuntimeState, time_ms : Double) -> Unit {
  self.dispatch_event(FrameTick(self.clock.frame(time_ms)))
}

///|
fn RuntimeState::clear_stale_pointer_capture(self : RuntimeState) -> Unit {
  for stream in self.animfocus.pointer_captures.to_array() {
    let (id, target) = stream
    if !self.element_tree.root.contains_element_id(target) {
      self.animfocus.pointer_captures.remove(id)
    }
  }
  self.animfocus.gesture_arena.clear_missing(id => {
    self.element_tree.root.contains_element_id(id)
  })
  // A rebuild can remount the source or the hovered target; a session whose
  // element ids no longer resolve must not keep routing phases to recycled
  // ids.
  self.clear_stale_view_drag()
}

///|
/// Dispatch a keyboard event to the registered dismissal layers, top-most
/// first. Returns true when a layer consumed the event.
fn RuntimeState::dispatch_dismissal_layers(
  self : RuntimeState,
  event : KeyboardEvent,
) -> Bool {
  let mut consumed = false
  let mut index = self.layer_stack.length() - 1
  let layout = self.layout_tree_for_input()
  while index >= 0 {
    if !consumed {
      let result = self.element_tree.root.dispatch_keyboard(
        self.layer_stack[index],
        event,
        layout~,
        environment=self.environment,
        text_system=self.text_system,
      )
      if result.changed ||
        result.activated ||
        result.handled ||
        result.stop_propagation ||
        result.prevent_default {
        // Dismissal layers consume the event here, so the activation rebuild
        // is not requested (the layer's own host rebuild covers it) — the
        // shared template runs with the activation gate off (F2).
        self.apply_event_dispatch_outcome(
          result.changed,
          result.activated,
          result.deliveries,
        )
        consumed = true
      }
    }
    index = index - 1
  }
  consumed
}
