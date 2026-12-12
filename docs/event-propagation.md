# Event Propagation Control Plane

MoUI exposes one typed event-routing surface for pointer and keyboard input.
Handlers can observe the dispatch phase, consume an event, stop later
deliveries, or suppress a runtime routing default. The default result keeps the
historical child-first behavior.

`ViewEventResult` now carries three explicit controls:

| Field | Meaning | Default |
|---|---|---|
| `handled` | The handler consumed the event, even without a visual change. | `false` |
| `stop_propagation` | Stop delivering the event to remaining phases, ancestors, or sibling scopes. | `false` |
| `prevent_default` | Suppress the runtime routing default after this delivery. | `false` |

`ViewEventContext.phase` reports the current `EventPhase`:

- `Capture`: top-down filtering before the hit or focused target.
- `Target`: the hit element for pointer input, or the focused element for
  keyboard input.
- `Bubble`: the child-first unwind through pointer ancestors, and the ordinary
  event hook used by shortcut scopes.

## Handler API

Use `.on_capture(...)` for a top-down filter and `.on_event(...)` for the
ordinary target/bubble observer. They are separate hooks: a capture handler
never runs a view's ordinary event handler a second time.

```moonbit
let leaf = @views.button("Action", on_click="action")
let panel = @views.column([leaf], spacing=0.0)
  .on_capture(context => {
    if should_block(context.event) {
      @core.ViewEventResult::stopped()
    } else {
      @core.ViewEventResult::ignored()
    }
  })
  .on_event(context => {
    @core.ViewEventResult::observed("panel-bubble")
  })
```

Result helpers keep the intent explicit:

- `ignored()`: no consumption or routing change.
- `observed(msg)`: emits a message and marks `handled`, without claiming
  activation or pointer capture.
- `consumed()`: marks `handled` with no paint change or message.
- `stopped()`: marks `handled` and `stop_propagation`.
- `preventing_default()`: marks `handled` and `prevent_default`.
- `with_stop_propagation()` / `with_prevent_default()` compose either control
  onto an existing result.

`message(msg)` keeps its historical fields (`changed`, `activated`,
`captured`, and a message) and additionally sets `handled=true`.

## Pointer Order

The runtime first selects the pointer path:

1. Hoisted overlay surfaces are dispatched top-most first.
2. A covering overlay blocks in-flow siblings, except for an active pointer
   capture.
3. Capture handlers run top-down on the selected path.
4. The hit target receives the target handler, with child-first target
   handling for nested content.
5. Non-activated ancestors receive the bubble handler.

An active pointer-capture stream bypasses ordinary hit testing and overlay
selection: the runtime routes Move/Up/Cancel directly to the captured target,
then lets ancestors observe the captured stream as it unwinds. Capture
handlers on that target path still run before the target.

Capture is a filter phase. Activation, focus, pointer-capture claims, and
gesture ownership reported by a capture result are ignored; those claims
belong to the target/bubble result. Capture results may still update state,
emit messages, repaint, and set `handled`/`stop_propagation`/
`prevent_default`.

The runtime-synthetic `Exit` phase used for hover cleanup does not run capture
handlers. `Exit` is not a host input phase, and letting a filter suppress it
would strand hover/press state in descendants.

For a captured pointer stream, `prevent_default` suppresses the runtime's
scroll-ancestor bubbling default, and `stop_propagation` stops the stream at
the current element. This lets a gesture recognizer keep ownership without
also scrolling an enclosing view.

## Keyboard Order

Keyboard routing keeps the existing special passes in front of ordinary
focused-target delivery:

1. Host drag Escape handling and the top-most dismissal layer stack.
2. `ShortcutScope` child-first priority dispatch.
3. On the focused target path, top-down capture handlers.
4. The focused target handler.

Keyboard has no in-tree bubble pass after the focused target. Ancestor capture
handlers may filter or stop the event, while shortcut scopes remain the
explicit keyboard priority mechanism.

`keyboard_shortcut(..., stop_propagation=true)` stops later sibling scopes
after a match. `prevent_default` on a matched scope consumes the shortcut
without activating the scope's first child. On the focused Tab path,
`prevent_default` also suppresses the runtime's focus-traversal fallback.

## Overlay And Pointer-Capture Relationship

No new overlay rule is introduced. With no capture handler, the overlay
prepass selects the path exactly as before. Capture handlers then filter that
selected path:

- A hoisted overlay at the pointer position runs before covered in-flow
  content.
- Returned `stop_propagation` stops that selected path, but does not reorder
  overlay candidates or make a covered view hittable.
- An in-flow element holding active pointer capture remains reachable even
  when an overlay covers the point; the captured stream keeps its target.
- `prevent_default` never bypasses overlay covering or pointer-capture path
  selection. It only suppresses the documented routing defaults after the
  event has reached its target.

Capture recursion is top-down inside the dispatch tree, so an ancestor
capture handler runs before that ancestor's child selection. An explicit
`stop_propagation` there therefore suppresses the whole subtree, including
any overlay candidate beneath it. That is the opt-in filter behavior; the
default `ignored()` result leaves overlay prepass and covering untouched.

## Compatibility

- `ignored()` and `message()` retain the previous routing behavior.
- Existing event results constructed through the views helpers default all
  three new fields to `false`.
- `View::from_node` accepts an optional `capture_event~` callback whose
  default is `ignored()`, so existing custom nodes are unaffected.
- Direct `ViewEventContext` and `ViewEventResult` struct literals must add
  `phase` and the three result controls. Prefer the result helpers above and
  struct-update syntax (`{ ..context, phase }`) so future fields do not require
  another full literal rewrite.
- The ordinary child-first pointer pass, overlay covering, pointer capture,
  focus scope/trap, `ShortcutScope`, and top-most `Escape` dismissal remain
  the routing authorities.

Regression coverage lives in `moui/core/event_propagation_test.mbt` and
`moui/runtime/event_propagation_test.mbt`.
