# Plan: Event propagation control plane (capture / target / bubble)

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Add an explicit, typed event propagation surface to
  `ViewEventResult` and the runtime dispatch pipeline. Views can observe the
  capture phase before the target, stop propagation, consume an event without
  repainting, and prevent runtime routing defaults. Existing child-first
  pointer traversal, overlay prepass/covering, pointer capture, focus
  scope/trap, `ShortcutScope`, and top-most `Escape` dismissal stay
  behavior-compatible by default.
- **Non-goals**: No new control vocabulary, no second event system, no
  renderer or platform backend changes, no Sun lab changes, no broad rename of
  existing modifiers, no DOM-style default actions invented for unrelated
  events.

## Acceptance

- [x] `ViewEventResult` carries `handled`, `stop_propagation`, and
  `prevent_default`; `ignored()` and `message()` keep their current routing
  defaults.
- [x] `EventPhase` (`Capture`/`Target`/`Bubble`) is visible to handlers.
- [x] Pointer dispatch runs capture -> target/child-first -> bubble, with
  opt-in capture handlers only; overlay prepass and overlay covering still
  decide the path.
- [x] Keyboard dispatch runs capture -> focused target; the shortcut-scope
  pass keeps child-first priority and honors stop propagation.
- [x] Pointer capture streams honor `stop_propagation` and `prevent_default`
  (scroll-ancestor default bubbling is the concrete prevent-default case).
- [x] Public filtering/priority mechanism: `.on_capture()` and `.on_event()`
  modifiers; `keyboard_shortcut(..., stop_propagation~)` for scope priority.
- [x] Regression tests cover nested capture/target/bubble, stop, overlay +
  in-flow, pointer capture, scroll + gesture prevent-default/stop, keyboard
  shortcut scope, and existing pointer/keyboard/focus suites.
- [x] Docs explain semantics, defaults, and the overlay/pointer-capture
  relationship.

## Decision log

| Date | Decision |
|------|----------|
| 2026-12-12 | Capture is opt-in through a separate `capture_event` hook so existing `event` handlers are never invoked twice. |
| 2026-12-12 | `stop_propagation` stops remaining phases/ancestors/siblings; it does not undo phases already delivered. `prevent_default` only suppresses runtime routing defaults after dispatch (scroll-ancestor bubbling, shortcut auto-activation, focus fallback); it never bypasses overlay or pointer-capture path selection. |
| 2026-12-12 | `handled` is the consumed signal without requiring `changed`; `message()` keeps setting `changed`/`activated`/`captured` exactly as before. |
| 2026-12-13 | Capture runs as a filter on the path already selected by overlay prepass/covering and active pointer capture; captured pointer streams keep their target and can suppress scroll-ancestor default bubbling. |

## Progress

| Date | Note |
|------|------|
| 2026-12-12 | Baseline on `origin/main` `3f4ccdd4a`; mapping dispatch sites and result literals. |
| 2026-12-13 | Core/runtime implementation and regression coverage complete; documentation added in `docs/event-propagation.md`; validation and PR handoff in progress. |
| 2026-12-13 | Validation passed: `moon check`; core 231, runtime 299, views 42/10/65/55/5/18, richtext 387, custom-control 5; all pre-push static guards plus active-plan bookkeeping. |
