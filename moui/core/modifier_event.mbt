///|
/// Event modifiers: OnTap, OnSecondaryTap, OnLongPress, OnDoubleTap, OnDrag,
/// OnDragWithFrame, OnTapWithFrame, OnFileDrop, KeyboardShortcut, OnEvent,
/// CaptureEvent.

///|
/// Generic bubble/target observer. Unlike the typed `on_pointer` / `on_key`
/// helpers it exposes the complete `ViewEventResult`, so a caller can set
/// `handled`, `stop_propagation`, or `prevent_default` for an event it owns.
priv struct OnEventModifier[Msg] {
  handler : (ViewEventContext) -> ViewEventResult[Msg]
}

///|
fn[Msg] OnEventModifier::to_any_modifier(
  self : OnEventModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnEvent",
    event: fn(ctx) { handler(ctx) },
  }
}

///|
/// Capture-phase filter. It runs top-down before the hit/focused target and
/// before the ordinary bubble handlers; returning `stop_propagation` prevents
/// the target and ancestors from receiving the event.
priv struct CaptureEventModifier[Msg] {
  handler : (ViewEventContext) -> ViewEventResult[Msg]
}

///|
fn[Msg] CaptureEventModifier::to_any_modifier(
  self : CaptureEventModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "CaptureEvent",
    capture_event: fn(ctx) { handler(ctx) },
  }
}

///|
priv struct OnTapModifier[Msg] {
  message : Msg
}

///|
/// Secondary mouse-button activation. Native desktop backends normalize the
/// context-menu button to `button == 1`; primary taps continue to use 0.
///
/// The modifier is deliberately transparent: it contributes no semantics and
/// no focusability. A context-menu hook is an observer, not a control — making
/// it focusable would insert it into focus traversal, and any semantics role
/// it declared would override the host view's role (a tree row must stay a
/// TreeItem, a plain container must not become a Button).
priv struct OnSecondaryTapModifier[Msg] {
  message : Msg
}

///|
fn[Msg] OnSecondaryTapModifier::to_any_modifier(
  self : OnSecondaryTapModifier[Msg],
) -> AnyModifier[Msg] {
  let message = self.message
  {
    ..noop_modifier(),
    identity_kind: "OnSecondaryTap",
    event: fn(ctx) {
      match ctx.event {
        // A secondary tap is a press, not a press/release pair: native
        // context menus open on button-down, and the host backends show the
        // context menu before the release can be dispatched to the tree.
        Pointer(event) if event.button == 1 => {
          let inside = ctx.frame.contains(event.position)
          let current = view_state_to_pressable_state(ctx.state)
          let tap = recognize_press_tap(current, inside, event.phase)
          let next_state = pressable_state_to_view_state(
            ctx.state,
            tap.next_state,
          )
          let activated = event.phase == Down && inside
          let changed = next_state != ctx.state || activated
          {
            changed,
            activated,
            focused: false,
            // No pointer capture: the tap is delivered on press and owns no
            // gesture. Capturing would route later presses (a second
            // right-click elsewhere before the release) to this element and
            // mis-attribute their context-menu target.
            captured: false,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: Some(next_state),
            text_control: None,
            dirty: if changed {
              ViewPaintDirty
            } else {
              ViewClean
            },
            messages: if activated {
              [message]
            } else {
              []
            },
          }
        }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
/// Secondary (right-button) tap **with position and frame**.
///
/// `OnSecondaryTapModifier` carries a fixed message, so a context-menu host
/// cannot learn *where* the user right-clicked and therefore cannot hit-test
/// which item to build a menu for. This variant hands over the pointer point
/// and the child frame, mirroring `OnTapWithFrameModifier`.
///
/// Fires on press (not press/release): native context menus open on
/// button-down, and the host backends show the menu before the release can be
/// dispatched to the tree — same rationale as `OnSecondaryTapModifier`.
priv struct OnSecondaryTapWithFrameModifier[Msg] {
  handler : (Point, Rect) -> Msg
}

///|
fn[Msg] OnSecondaryTapWithFrameModifier::to_any_modifier(
  self : OnSecondaryTapWithFrameModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnSecondaryTapWithFrame",
    event: fn(ctx) {
      match ctx.event {
        Pointer(event) if event.button == 1 => {
          let inside = ctx.frame.contains(event.position)
          let current = view_state_to_pressable_state(ctx.state)
          let tap = recognize_press_tap(current, inside, event.phase)
          let next_state = pressable_state_to_view_state(
            ctx.state,
            tap.next_state,
          )
          let activated = event.phase == Down && inside
          let changed = next_state != ctx.state || activated
          let frame = match ctx.child_frames {
            [cf, ..] => cf
            [] => ctx.frame
          }
          {
            changed,
            activated,
            focused: false,
            // No pointer capture — see `OnSecondaryTapModifier`: capturing
            // would mis-attribute a second right-click elsewhere.
            captured: false,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: Some(next_state),
            text_control: None,
            dirty: if changed {
              ViewPaintDirty
            } else {
              ViewClean
            },
            messages: if activated {
              [handler(event.position, frame)]
            } else {
              []
            },
          }
        }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
fn[Msg] OnTapModifier::to_any_modifier(
  self : OnTapModifier[Msg],
) -> AnyModifier[Msg] {
  let message = self.message
  {
    ..noop_modifier(),
    identity_kind: "OnTap",
    focusable: true,
    semantics: ViewSemanticsInfo::new(role=Button),
    semantics_actions: [
      ViewSemanticsActionHandler::activate(_ctx => {
        ViewSemanticsActionResult::message(message)
      }),
    ],
    event: fn(ctx) {
      // Only the primary button activates a tap. Host backends now route
      // right-button presses into the view tree (so per-target context menus
      // can observe them), and a secondary press must not also fire the
      // control's primary action. Touch/pen events decode to button 0.
      match ctx.event {
        Pointer(event) if event.button == 0 => {
          let inside = ctx.frame.contains(event.position)
          let current = view_state_to_pressable_state(ctx.state)
          let tap = recognize_press_tap(current, inside, event.phase)
          let next_state = pressable_state_to_view_state(
            ctx.state,
            tap.next_state,
          )
          let changed = next_state != ctx.state || tap.activated
          {
            changed,
            activated: tap.activated,
            focused: false,
            captured: inside || current == Pressed,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: Some(next_state),
            text_control: None,
            dirty: if changed {
              ViewPaintDirty
            } else {
              ViewClean
            },
            messages: if tap.activated {
              [message]
            } else {
              []
            },
          }
        }
        Keyboard(event) =>
          if event.pressed && (event.key == "Enter" || event.key == " ") {
            ViewEventResult::message(message)
          } else {
            ViewEventResult::ignored()
          }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
priv struct OnLongPressModifier[Msg] {
  message : Msg
}

///|
fn[Msg] OnLongPressModifier::to_any_modifier(
  self : OnLongPressModifier[Msg],
) -> AnyModifier[Msg] {
  let message = self.message
  {
    ..noop_modifier(),
    identity_kind: "OnLongPress",
    focusable: true,
    semantics: ViewSemanticsInfo::new(role=Button),
    event: fn(ctx) { handle_long_press_modifier_event(ctx, message~) },
    paint: fn(ctx) {
      // Draws nothing; claims a frame while the recognizer waits on elapsed
      // time. See `long_press_gesture_is_holding`.
      if long_press_gesture_is_holding(ctx.state) {
        ViewPaintPlan::animating_commands([])
      } else {
        ViewPaintPlan::empty()
      }
    },
  }
}

///|
fn[Msg] handle_long_press_modifier_event(
  ctx : ViewEventContext,
  message~ : Msg,
) -> ViewEventResult[Msg] {
  // Primary button only: see OnTapModifier.
  match ctx.event {
    Pointer(event) if event.button == 0 => {
      let slot = long_press_gesture_view_state_slot()
      let result = ctx.state
        .read_slot(slot)
        .update(
          event,
          inside=ctx.frame.contains(event.position),
          now_ms=ctx.now_ms,
        )
      let next_state = if result.state.phase == Idle {
        ctx.state.without_slot(slot)
      } else {
        ctx.state.with_slot(slot, result.state)
      }
      let settled = next_state != ctx.state
      if !result.recognized && !settled {
        // Nothing to commit: stay fully ignored so the runtime does not mark
        // this element's semantics dirty for an ordinary hover move.
        ViewEventResult::ignored()
      } else {
        // `captured` stays false on purpose. Capture would route the following
        // `Up` by target instead of by hit test, so a press that ends on
        // another control would be dispatched to this one.
        {
          changed: result.recognized || settled,
          activated: result.recognized,
          focused: false,
          captured: false,
          handled: false,
          stop_propagation: false,
          prevent_default: false,
          state: Some(next_state),
          text_control: None,
          dirty: if result.recognized || settled {
            ViewPaintDirty
          } else {
            ViewClean
          },
          messages: if result.recognized {
            [message]
          } else {
            []
          },
        }
      }
    }
    _ => ViewEventResult::ignored()
  }
}

///|
priv struct OnDoubleTapModifier[Msg] {
  message : Msg
}

///|
fn[Msg] OnDoubleTapModifier::to_any_modifier(
  self : OnDoubleTapModifier[Msg],
) -> AnyModifier[Msg] {
  let message = self.message
  {
    ..noop_modifier(),
    identity_kind: "OnDoubleTap",
    focusable: true,
    semantics: ViewSemanticsInfo::new(role=Button),
    event: fn(ctx) { handle_double_tap_modifier_event(ctx, message~) },
  }
}

///|
fn[Msg] handle_double_tap_modifier_event(
  ctx : ViewEventContext,
  message~ : Msg,
) -> ViewEventResult[Msg] {
  // Primary button only: see OnTapModifier.
  match ctx.event {
    Pointer(event) if event.button == 0 => {
      let slot = double_tap_gesture_view_state_slot()
      let result = ctx.state
        .read_slot(slot)
        .update(
          event,
          inside=ctx.frame.contains(event.position),
          now_ms=ctx.now_ms,
        )
      let next_state = if result.state.first_position is None {
        ctx.state.without_slot(slot)
      } else {
        ctx.state.with_slot(slot, result.state)
      }
      let settled = next_state != ctx.state
      if !result.recognized && !settled {
        ViewEventResult::ignored()
      } else {
        // A paired `on_tap` still activates on the second `Up`: suppressing it
        // from here needs a cross-modifier consume signal, which does not
        // exist yet. Documented in `docs/view-catalog.md`.
        {
          changed: result.recognized || settled,
          activated: result.recognized,
          focused: false,
          captured: false,
          handled: false,
          stop_propagation: false,
          prevent_default: false,
          state: Some(next_state),
          text_control: None,
          dirty: if result.recognized || settled {
            ViewPaintDirty
          } else {
            ViewClean
          },
          messages: if result.recognized {
            [message]
          } else {
            []
          },
        }
      }
    }
    _ => ViewEventResult::ignored()
  }
}

///|
priv struct OnDragModifier[Msg] {
  handler : (DragGestureEvent) -> Msg
}

///|
fn[Msg] OnDragModifier::to_any_modifier(
  self : OnDragModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnDrag",
    semantics: ViewSemanticsInfo::new(role=Button),
    event: fn(ctx) {
      handle_drag_modifier_event(ctx, handler=fn(event, _frame) {
        handler(event)
      })
    },
  }
}

///|
priv struct OnGestureModifier[Msg] {
  handler : (GestureEvent) -> Msg
}

///|
/// OS-recognized gestures (trackpad pinch/rotation/pan, double tap, pressure)
/// need no per-view recognizer state: the host recognizer has already done the
/// multi-finger work, so every sample that reaches this element is delivered
/// as-is and the app owns the accumulated transform.
fn[Msg] OnGestureModifier::to_any_modifier(
  self : OnGestureModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnGesture",
    event: fn(ctx) {
      match ctx.event {
        Gesture(event) =>
          {
            ..ViewEventResult::message(handler(event)),
            captured: true,
            dirty: ViewPaintDirty,
          }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
priv struct OnDragWithFrameModifier[Msg] {
  handler : (DragGestureEvent, Rect) -> Msg
}

///|
/// Tap-with-position modifier for canvas/custom-drawn surfaces: unlike
/// `OnTapModifier` (fixed message, no geometry) this hands the tap position
/// and the child frame to the handler so the app can hit-test in its own
/// coordinate space (`position - frame.origin` = view-local point).
///
/// Deliberately transparent like `OnSecondaryTapModifier`: a canvas surface
/// is an observer, not a control — a Button semantics role here would
/// override the host view's role and pollute focus traversal.
priv struct OnTapWithFrameModifier[Msg] {
  handler : (Point, Rect) -> Msg
}

///|
fn[Msg] OnTapWithFrameModifier::to_any_modifier(
  self : OnTapWithFrameModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnTapWithFrame",
    event: fn(ctx) {
      // Primary button only: see OnTapModifier.
      match ctx.event {
        Pointer(event) if event.button == 0 => {
          let inside = ctx.frame.contains(event.position)
          let current = view_state_to_pressable_state(ctx.state)
          let tap = recognize_press_tap(current, inside, event.phase)
          let next_state = pressable_state_to_view_state(
            ctx.state,
            tap.next_state,
          )
          let activated = tap.activated
          let changed = next_state != ctx.state || activated
          let frame = match ctx.child_frames {
            [cf, ..] => cf
            [] => ctx.frame
          }
          {
            changed,
            activated,
            focused: false,
            captured: inside || current == Pressed,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: Some(next_state),
            text_control: None,
            dirty: if changed {
              ViewPaintDirty
            } else {
              ViewClean
            },
            messages: if activated {
              [handler(event.position, frame)]
            } else {
              []
            },
          }
        }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
fn[Msg] OnDragWithFrameModifier::to_any_modifier(
  self : OnDragWithFrameModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnDragWithFrame",
    semantics: ViewSemanticsInfo::new(role=Button),
    event: fn(ctx) { handle_drag_modifier_event(ctx, handler~) },
  }
}

///|
fn[Msg] handle_drag_modifier_event(
  ctx : ViewEventContext,
  handler~ : (DragGestureEvent, Rect) -> Msg,
) -> ViewEventResult[Msg] {
  // Primary button only: secondary presses belong to context menus.
  match ctx.event {
    Pointer(event) if event.button == 0 => {
      let slot = drag_gesture_view_state_slot()
      let gesture = ctx.state.read_slot(slot)
      let result = gesture.update(
        event,
        inside=ctx.frame.contains(event.position),
      )
      let active = result.state.phase != Idle
      let next_state = if active {
        ctx.state.with_slot(slot, result.state)
      } else {
        ctx.state.without_slot(slot)
      }
      match result.event {
        Some(drag_event) => {
          let frame = match ctx.child_frames {
            [cf, ..] => cf
            [] => ctx.frame
          }
          {
            changed: true,
            activated: true,
            focused: false,
            captured: true,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: Some(next_state),
            text_control: None,
            dirty: ViewPaintDirty,
            messages: [handler(drag_event, frame)],
          }
        }
        None =>
          if active {
            {
              changed: next_state != ctx.state,
              activated: false,
              focused: false,
              captured: true,
              handled: false,
              stop_propagation: false,
              prevent_default: false,
              state: Some(next_state),
              text_control: None,
              dirty: if next_state != ctx.state {
                ViewPaintDirty
              } else {
                ViewClean
              },
              messages: [],
            }
          } else {
            // Terminal pointer phases must commit the reset even when the
            // gesture did not cross the drag slop.  In particular, a simple
            // click leaves the recognizer in `Pending`; returning `ignored`
            // here would preserve that slot forever and the next Move could
            // be interpreted as a drag from the old click.
            {
              // State is still committed, but terminal cleanup is transparent
              // to parent tap modifiers so they can observe the same Up.
              changed: false,
              activated: false,
              focused: false,
              captured: false,
              handled: false,
              stop_propagation: false,
              prevent_default: false,
              state: Some(next_state),
              text_control: None,
              dirty: if next_state != ctx.state {
                ViewPaintDirty
              } else {
                ViewClean
              },
              messages: [],
            }
          }
      }
    }
    _ => ViewEventResult::ignored()
  }
}

///|
priv struct OnFileDropModifier[Msg] {
  handler : (Array[String], Point) -> Msg
}

///|
fn[Msg] OnFileDropModifier::to_any_modifier(
  self : OnFileDropModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnFileDrop",
    event: fn(ctx) {
      match ctx.event {
        DragDrop(event) =>
          match (event.phase, event.position) {
            (Dropped, Some(position)) =>
              if ctx.frame.contains(position) && event.paths.length() > 0 {
                {
                  changed: true,
                  activated: true,
                  focused: false,
                  captured: true,
                  handled: false,
                  stop_propagation: false,
                  prevent_default: false,
                  state: None,
                  text_control: None,
                  dirty: ViewPaintDirty,
                  messages: [handler(event.paths, position)],
                }
              } else {
                ViewEventResult::ignored()
              }
            _ => ViewEventResult::ignored()
          }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
priv struct KeyboardShortcutModifier {
  shortcut : KeyboardShortcut
  stop_propagation : Bool
}

///|
fn[Msg] KeyboardShortcutModifier::to_any_modifier(
  self : KeyboardShortcutModifier,
) -> AnyModifier[Msg] {
  let shortcut = self.shortcut
  let stop_propagation = self.stop_propagation
  {
    ..noop_modifier(),
    identity_kind: "KeyboardShortcut",
    focusable: true,
    semantics: ViewSemanticsInfo::new(role=Button),
    event: fn(ctx) {
      handle_keyboard_shortcut_modifier(shortcut, ctx, stop_propagation~)
    },
  }
}

///|
fn[Msg] handle_keyboard_shortcut_modifier(
  shortcut : KeyboardShortcut,
  ctx : ViewEventContext,
  stop_propagation~ : Bool,
) -> ViewEventResult[Msg] {
  match ctx.event {
    Keyboard(event) =>
      if shortcut.matches(event) {
        {
          ..ViewEventResult::ignored(),
          activated: true,
          captured: true,
          handled: true,
          stop_propagation,
        }
      } else {
        ViewEventResult::ignored()
      }
    _ => ViewEventResult::ignored()
  }
}

///|
/// Raw pointer stream observer with hit-test geometry.
///
/// `on_drag_with_frame` deliberately waits for drag slop and `on_tap_with_frame`
/// only fires on a completed tap. Canvas/custom-drawn surfaces that track a
/// cursor need every `Move`, the exact `Down`/`Up` phases (including outside
/// release), and wheel deltas. This modifier is the transparent escape hatch:
/// it reports every `PointerEvent` with the child frame, never owns press
/// state, and lets the app decide how to interpret the stream.
///
/// Transparent like `on_secondary_tap_with_frame`: no semantics role and no
/// focus stop; a pointer observer must not turn a container into a Button.
priv struct OnPointerModifier[Msg] {
  handler : (PointerEvent, Rect) -> Msg
}

///|
fn[Msg] OnPointerModifier::to_any_modifier(
  self : OnPointerModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnPointer",
    event: fn(ctx) {
      match ctx.event {
        Pointer(event) => {
          let frame = match ctx.child_frames {
            [child, ..] => child
            [] => ctx.frame
          }
          {
            changed: true,
            activated: false,
            // Do not claim focus from the observer: the runtime's geometry
            // hit already focuses the nearest focusable wrapper (for example
            // a paired `on_key`), and claiming this inner element would route
            // keyboard events past that wrapper.
            focused: false,
            captured: event.phase == Down,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: None,
            text_control: None,
            dirty: ViewPaintDirty,
            messages: [handler(event, frame)],
          }
        }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
/// Raw keyboard observer. The element becomes focusable so keyboard events
/// reach it after a pointer press (pair with `on_pointer`) or tab traversal.
/// Every event, including repeats, is forwarded; the app owns key-down state
/// and repeat handling.
priv struct OnKeyModifier[Msg] {
  handler : (KeyboardEvent) -> Msg
}

///|
fn[Msg] OnKeyModifier::to_any_modifier(
  self : OnKeyModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnKey",
    focusable: true,
    event: fn(ctx) {
      match ctx.event {
        Keyboard(event) =>
          if ctx.focused {
            {
              changed: true,
              activated: false,
              focused: false,
              captured: true,
              handled: false,
              stop_propagation: false,
              prevent_default: false,
              state: None,
              text_control: None,
              dirty: ViewPaintDirty,
              messages: [handler(event)],
            }
          } else {
            ViewEventResult::ignored()
          }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
/// Combined keyboard + IME observer. One focusable modifier owns both streams
/// so composing `on_key` and a text-input observer cannot route keyboard
/// events to a wrapper that ignores them (and vice versa).
priv struct OnKeyboardInputModifier[Msg] {
  key_handler : (KeyboardEvent) -> Msg
  text_input_handler : (TextInputEvent) -> Msg
}

///|
fn[Msg] OnKeyboardInputModifier::to_any_modifier(
  self : OnKeyboardInputModifier[Msg],
) -> AnyModifier[Msg] {
  let key_handler = self.key_handler
  let text_input_handler = self.text_input_handler
  {
    ..noop_modifier(),
    identity_kind: "OnKeyboardInput",
    focusable: true,
    event: fn(ctx) {
      if !ctx.focused {
        return ViewEventResult::ignored()
      }
      match ctx.event {
        Keyboard(event) =>
          {
            changed: true,
            activated: false,
            focused: false,
            captured: true,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: None,
            text_control: None,
            dirty: ViewPaintDirty,
            messages: [key_handler(event)],
          }
        TextInput(event) =>
          {
            changed: true,
            activated: false,
            focused: false,
            captured: true,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: None,
            text_control: None,
            dirty: ViewPaintDirty,
            messages: [text_input_handler(event)],
          }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
/// Keyboard context-menu trigger, with position and frame.
///
/// Right-click is not the only way into a context menu: Shift+F10 and the
/// dedicated Menu key are the platform keyboard equivalents, and a host wired
/// only through `on_secondary_tap_with_frame` leaves those users without a
/// menu. This modifier fires only while the element is focused and hands the
/// same `(point, frame)` pair, so one anchor rule serves both paths. The point
/// is the frame's bottom-left corner: a keyboard invocation has no pointer, and
/// a menu opening at the element's lower edge reads as anchored to it instead
/// of floating at the window origin.
priv struct OnContextMenuKeyModifier[Msg] {
  handler : (Point, Rect) -> Msg
}

///|
fn[Msg] OnContextMenuKeyModifier::to_any_modifier(
  self : OnContextMenuKeyModifier[Msg],
) -> AnyModifier[Msg] {
  let handler = self.handler
  {
    ..noop_modifier(),
    identity_kind: "OnContextMenuKey",
    focusable: true,
    event: fn(ctx) {
      match ctx.event {
        Keyboard(event) if ctx.focused && is_context_menu_key(event) => {
          let frame = match ctx.child_frames {
            [cf, ..] => cf
            [] => ctx.frame
          }
          {
            changed: true,
            activated: false,
            focused: false,
            captured: true,
            handled: false,
            stop_propagation: false,
            prevent_default: false,
            state: None,
            text_control: None,
            dirty: ViewPaintDirty,
            messages: [
              handler(
                Point::new(
                  x=frame.origin.x,
                  y=frame.origin.y + frame.size.height,
                ),
                frame,
              ),
            ],
          }
        }
        _ => ViewEventResult::ignored()
      }
    },
  }
}

///|
/// Whether a key event is a platform context-menu request: the dedicated
/// Menu/ContextMenu key, or Shift+F10 (Windows and GTK both bind it).
fn is_context_menu_key(event : KeyboardEvent) -> Bool {
  if !event.pressed {
    return false
  }
  let key = if event.key != "" { event.key } else { event.code }
  key == "ContextMenu" ||
  key == "Menu" ||
  (key == "F10" && event.modifiers.shift)
}
