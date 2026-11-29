# Plan: Mature Picker / Dropdown

- **Status**: active
- **Goal**: Close the picker maturity gap (trigger interaction states, scrollable popup, active-row keyboard/type-ahead navigation, disabled rows, focus trap, ComboBox semantics) and release as 0.10.4.
- **Acceptance**: wheel/drag scroll with selected-row reveal and scrollbar; disabled rows skipped by pointer, keys, and type-ahead; Arrow/Home/End/Page, Enter/Space/Escape/Tab, and focus restore; picker `disabled`/`invalid` inputs and trigger states; ComboBox/Option semantics; regression tests plus fmt/check/validators; 0.10.4 published topologically, consumer resolves, tag pushed, CI green.
- **Non-goals**: searchable combo box, multi-select, virtualized 10k-row lists, and a shared selection-list package.
- **Decisions**: one `ViewNode` owns popup offset/active/gesture state in a single `ViewStateValue` slot; state layers derive from the theme palette so `PickerStyle::new` callers do not break; single-character type-ahead only (no timer).
- **Progress**: 2026-11-29 implemented and tested in `moui/views/controls` and `moui/runtime`; captured-pointer dispatch now lifts a child's layout-dirty flag to ancestor place caches so dragged/scrolled popups re-place their rows.
