# Event Propagation Control Plane

MoUI has one typed routing surface for pointer and keyboard input.
`ViewEventResult` adds three controls, all defaulting to `false`:

| Field | Meaning |
|---|---|
| `handled` | The handler consumed the event, even without a visual change. |
| `stop_propagation` | Stop delivery to remaining phases, ancestors, or sibling scopes. |
| `prevent_default` | Suppress the runtime routing default after this delivery. |

`ViewEventContext.phase` is `Capture` (top-down filtering before the hit or
focused target), `Target` (hit element for pointer, focused element for
keyboard), or `Bubble` (child-first pointer unwind and ordinary shortcut-scope
hook). `.on_capture(...)` and `.on_event(...)` are separate hooks; a capture
handler never repeats the ordinary handler.

Result helpers keep intent explicit: `ignored()`, `observed(msg)`,
`consumed()`, `stopped()`, `preventing_default()`,
`with_stop_propagation()`, and `with_prevent_default()`. `message(msg)` keeps
its historical fields and also sets `handled=true`.

## Pointer order

1. Hoisted overlays dispatch top-most first.
2. A covering overlay blocks in-flow siblings unless a pointer capture is active.
3. Capture handlers run top-down on the selected path.
4. The hit target runs its target handler, child-first for nested content.
5. Non-activated ancestors receive the bubble handler.

An active capture stream bypasses ordinary hit testing and overlay selection,
routing Move/Up/Cancel to the captured target and unwinding through ancestors;
capture handlers still precede the target. Capture is a filter: activation,
focus, capture claims, and gesture ownership in a capture result are ignored,
though it may update state, emit messages, repaint, and set the three controls.
The synthetic `Exit` hover-cleanup phase does not run capture handlers. For a
captured stream, `prevent_default` suppresses scroll-ancestor bubbling and
`stop_propagation` stops at the current element.

## Keyboard order

1. Host drag Escape handling and top-most dismissal layers.
2. `ShortcutScope` child-first priority dispatch.
3. Top-down capture handlers on the focused target path.
4. The focused target handler.

Keyboard has no in-tree bubble pass after the focused target; ancestor capture
handlers may filter or stop, and shortcut scopes remain the priority mechanism.
`keyboard_shortcut(..., stop_propagation=true)` stops later sibling scopes after
a match; `prevent_default` consumes the shortcut without activating the scope's
first child and, on the focused Tab path, suppresses focus-traversal fallback.

## Overlay and capture

Overlay selection is unchanged: the prepass picks the path, then capture
handlers filter it. A hoisted overlay runs before covered in-flow content;
`stop_propagation` stops that path without reordering candidates or making a
covered view hittable; an in-flow element holding active capture stays
reachable under an overlay. `prevent_default` never bypasses overlay covering
or capture path selection. Capture runs top-down, so stopping at an ancestor
also suppresses its subtree and any overlay candidate beneath it; default
`ignored()` leaves the prepass untouched.

## Compatibility

`ignored()` and `message()` keep prior routing. Existing views-helper results
default the new fields to false, and `View::from_node` accepts an optional
`capture_event~` callback defaulting to `ignored()`. Direct
`ViewEventContext`/`ViewEventResult` literals must add `phase` and the three
controls; prefer the helpers and `{ ..context, phase }`. The ordinary
child-first pointer pass, overlay covering, pointer capture, focus scope/trap,
`ShortcutScope`, and top-most `Escape` dismissal remain authoritative.

Regression coverage: `moui/core/event_propagation_test.mbt` and
`moui/runtime/event_propagation_test.mbt`.
