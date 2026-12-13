# Plan: Event propagation control plane

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Add typed capture/target/bubble propagation, `handled`,
  `stop_propagation`, and `prevent_default` without changing existing
  child-first pointer traversal, overlay covering, pointer capture, focus
  scope/trap, `ShortcutScope`, or top-most `Escape` dismissal by default.
- **Non-goals**: no new controls, second event system, renderer/backend
  changes, broad modifier renames, or invented DOM-style defaults.

## Acceptance

- [x] `ViewEventResult` carries the three controls; `ignored()` and
      `message()` keep prior routing.
- [x] `EventPhase` exposes `Capture`/`Target`/`Bubble`.
- [x] Pointer order is capture -> target/child-first -> bubble; overlay
      prepass/covering still selects the path.
- [x] Keyboard order is capture -> focused target; shortcut scopes keep
      child-first priority and honor stop propagation.
- [x] Captured streams honor both controls; scroll-ancestor bubbling is the
      concrete prevent-default case.
- [x] Public hooks are `.on_capture()` / `.on_event()` and
      `keyboard_shortcut(..., stop_propagation~)`.
- [x] Tests cover nested phases, stop, overlay + in-flow, capture, scroll +
      gesture defaults, shortcut scopes, and existing suites; docs explain
      defaults and the overlay/capture relationship.

## Decision log

| Date | Decision |
|---|---|
| 2026-12-12 | Capture is opt-in via a separate hook, so ordinary handlers never run twice. |
| 2026-12-12 | `stop_propagation` stops remaining phases/ancestors/siblings without undoing delivered phases. `prevent_default` suppresses only runtime routing defaults after dispatch and never bypasses overlay/capture path selection. |
| 2026-12-12 | `handled` is the consumed signal without requiring `changed`; `message()` keeps its historical fields. |
| 2026-12-13 | Capture filters the already selected overlay/capture path; captured streams keep their target and can suppress scroll-ancestor bubbling. |

## Progress

2026-12-12 baseline `3f4ccdd4a`. 2026-12-13 implementation and regression
coverage complete; `docs/event-propagation.md` documents semantics. Validation
passed: `moon check`; core 231, runtime 299, views 42/10/65/55/5/18, richtext
387, custom-control 5, plus pre-push static guards and active-plan
bookkeeping.
