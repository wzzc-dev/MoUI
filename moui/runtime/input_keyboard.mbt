///|
fn ElementNode::dispatch_keyboard(
  self : ElementNode,
  target : ElementId,
  event : KeyboardEvent,
  layout~ : PlacedNode,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem = TextSystem::fallback(),
) -> ElementEventResult {
  if self.id == target {
    let (frame, child_frames) = layout
      .event_geometry_for(target, Transform2D::identity())
      .unwrap_or_else(() => (Rect::new(x=0.0, y=0.0, width=0.0, height=0.0), []))
    let capture = self.dispatch_view_event_with_geometry(
      self.view_node,
      Keyboard(event),
      frame,
      child_frames,
      text_system,
      environment~,
      style~,
      focused=true,
      phase=@core.EventPhase::Capture,
      capture=true,
    )
    if capture.stop_propagation {
      capture
    } else {
      let target = self.dispatch_view_event_with_geometry(
        self.view_node,
        Keyboard(event),
        frame,
        child_frames,
        text_system,
        environment~,
        style~,
        focused=true,
        phase=@core.EventPhase::Target,
      )
      merge_element_event_results(capture, target)
    }
  } else {
    // Keyboard capture runs top-down on the path to the focused target. The
    // ordinary keyboard path still delivers only to the target; shortcut
    // scopes keep their separate child-first pass below.
    let capture = if self.contains_element_id(target) {
      let (frame, child_frames) = match
        layout.event_geometry_for(self.id, Transform2D::identity()) {
        Some(geometry) => geometry
        None => (
          Rect::new(x=0.0, y=0.0, width=0.0, height=0.0),
          [],
        )
      }
      self.dispatch_view_event_with_geometry(
        self.view_node,
        Keyboard(event),
        frame,
        child_frames,
        text_system,
        environment~,
        style~,
        phase=@core.EventPhase::Capture,
        capture=true,
      )
    } else {
      ElementEventResult::empty()
    }
    if capture.stop_propagation {
      return capture
    }
    let child_environment = self.view_node.child_environment(environment)
    let child_style = self.view_node.child_style(style)
    let mut changed = capture.changed
    let mut activated = false
    let mut handled = capture.handled
    let mut stop_propagation = capture.stop_propagation
    let mut prevent_default = capture.prevent_default
    let deliveries : Array[() -> Unit] = []
    deliveries.append(capture.deliveries)
    for child in self.children {
      let result = child.dispatch_keyboard(
        target,
        event,
        layout~,
        environment=child_environment,
        style=child_style,
        text_system~,
      )
      changed = changed || result.changed
      activated = activated || result.activated
      handled = handled || result.handled
      stop_propagation = stop_propagation || result.stop_propagation
      prevent_default = prevent_default || result.prevent_default
      deliveries.append(result.deliveries)
      if result.stop_propagation {
        break
      }
    }
    if changed {
      self.dirty.mark_paint_descendant()
      self.render_cache.invalidate_composition()
    }
    {
      changed,
      activated,
      captured: false,
      handled,
      stop_propagation,
      prevent_default,
      capture_target: None,
      focused: None,
      deliveries,
      gesture: PointerGestureTrace::empty(),
    }
  }
}

///|
fn ElementNode::dispatch_keyboard_shortcut(
  self : ElementNode,
  event : KeyboardEvent,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem = TextSystem::fallback(),
) -> ElementEventResult {
  // Keyboard policy is typed (ADR 0033): overlay hosts own top-most-first
  // dismissal, keyboard-shortcut modifier scopes handle their own shortcuts.
  let owns_dismissal = self.view_node.keyboard_policy() is TopMostDismissal
  let is_shortcut_scope = self.view_node.keyboard_policy() is ShortcutScope
  let own = if owns_dismissal {
    // Give the host the first chance to consume Escape so a focused base
    // control cannot observe the event before the top-most presentation
    // dismisses. (The runtime layer stack runs hosts top-most-first before
    // this tree dispatch; this pass stays for unconsumed fall-through.)
    self.dispatch_view_event(
      self.view_node,
      Keyboard(event),
      RenderNode::empty(),
      text_system,
      environment~,
      style~,
      phase=@core.EventPhase::Bubble,
    )
  } else {
    ElementEventResult::empty()
  }
  if owns_dismissal &&
    (own.changed || own.handled || own.stop_propagation || own.prevent_default) {
    own
  } else {
    let child_result = self.dispatch_keyboard_shortcut_to_children(
      event,
      environment~,
      style~,
      text_system~,
    )
    if child_result.activated || child_result.stop_propagation {
      child_result
    } else if is_shortcut_scope || owns_dismissal {
      if owns_dismissal {
        child_result
      } else {
        // Give the modifier node itself a chance to handle the keyboard event
        // (so its `handle_keyboard_shortcut` runs). Only if the node reports a
        // change (meaning the shortcut matched) do we activate the first child.
        let scope_own = self.dispatch_view_event(
          self.view_node,
          Keyboard(event),
          RenderNode::empty(),
          text_system,
          environment~,
          style~,
          phase=@core.EventPhase::Bubble,
        )
        if scope_own.changed || scope_own.handled {
          // `prevent_default` consumes the shortcut without the default
          // first-child activation.
          let activated = if scope_own.prevent_default {
            ElementEventResult::empty()
          } else {
            self.activate_first_child(environment~, style~, text_system~)
          }
          merge_element_event_results(scope_own, activated)
        } else if child_result.changed || child_result.handled {
          child_result
        } else {
          ElementEventResult::empty()
        }
      }
    } else {
      child_result
    }
  }
}

///|
fn ElementNode::dispatch_keyboard_shortcut_to_children(
  self : ElementNode,
  event : KeyboardEvent,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem = TextSystem::fallback(),
) -> ElementEventResult {
  let mut changed = false
  let mut activated = false
  let mut handled = false
  let mut stop_propagation = false
  let mut prevent_default = false
  let deliveries : Array[() -> Unit] = []
  let child_environment = self.view_node.child_environment(environment)
  let child_style = self.view_node.child_style(style)
  for child in self.children {
    let result = child.dispatch_keyboard_shortcut(
      event,
      environment=child_environment,
      style=child_style,
      text_system~,
    )
    changed = changed || result.changed
    activated = activated || result.activated
    handled = handled || result.handled
    stop_propagation = stop_propagation || result.stop_propagation
    prevent_default = prevent_default || result.prevent_default
    deliveries.append(result.deliveries)
    if result.activated || result.stop_propagation {
      break
    }
  }
  if changed {
    self.dirty.mark_paint_descendant()
    self.render_cache.invalidate_composition()
  }
  {
    changed,
    activated,
    captured: false,
    handled,
    stop_propagation,
    prevent_default,
    capture_target: None,
    focused: None,
    deliveries,
    gesture: PointerGestureTrace::empty(),
  }
}

///|
fn ElementNode::activate_primary(
  self : ElementNode,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem = TextSystem::fallback(),
) -> ElementEventResult {
  let child_result = self.activate_first_child(
    environment~,
    style~,
    text_system~,
  )
  if child_result.activated {
    child_result
  } else {
    self.dispatch_view_event(
      self.view_node,
      Keyboard(KeyboardEvent::new(key="Enter")),
      RenderNode::empty(),
      text_system,
      environment~,
      style~,
      phase=@core.EventPhase::Bubble,
    )
  }
}

///|
fn ElementNode::activate_first_child(
  self : ElementNode,
  environment~ : Environment = Environment::neutral(),
  style~ : ViewStyle = ViewStyle::empty(),
  text_system~ : TextSystem = TextSystem::fallback(),
) -> ElementEventResult {
  let child_environment = self.view_node.child_environment(environment)
  let child_style = self.view_node.child_style(style)
  for child in self.children {
    let result = child.activate_primary(
      environment=child_environment,
      style=child_style,
      text_system~,
    )
    if result.activated || result.changed {
      return result
    }
  }
  ElementEventResult::empty()
}
