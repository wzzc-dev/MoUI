# Plan: Native accessibility and Agent evidence

- **Status**: active
- **ADR**: [0029](../../decisions/0029-native-accessibility-adapters-and-evidence.md)
- **Goal**: Complete the path from committed neutral semantics through real
  native accessibility objects to matching-screen-reader evidence, while
  keeping Agent automation on the same generation-checked protocol.
- **Non-goals**: replacing the committed semantics runtime, moving native
  objects into `core` or `runtime`, treating AccessKit-shaped data as native
  evidence, or raising a capability before matching-host proof exists.

## Delivery sequence

1. Record ADR 0029, the Probe contract, Agent work packages, evidence schema,
   and current capability baseline before production changes.
2. Freeze the expanded neutral semantics DTO and migrate runtime, Agent wire,
   AccessKit conversion, Web ARIA, controls, and tests in one API change.
3. Complete focus-trap/modal behavior, independent accessibility focus, live
   announcements, relationship resolution, and stale-action invalidation.
4. Add the fixed Showcase Accessibility Probe and L1 contract matrix.
5. Harden Web, then complete a macOS NSAccessibility vertical slice with AX
   query/action proof and VoiceOver evidence.
6. Implement Windows UIA and Linux AT-SPI adapters without changing readiness
   until their matching-host evidence passes.
7. Add layered PR/platform/release gates and synchronize capability docs.

## Acceptance

- [x] Every public Probe control has role/name/value/state/relation/action
  contract tests.
- [x] Snapshot relations resolve stable `SemanticId` declarations into
  committed `SemanticsNodeId` values and report missing/ambiguous targets.
- [x] Focus traps constrain keyboard and explicit semantic focus; modal close
  restores a stable target without retaining an obsolete `ElementId`.
- [x] Accessibility browsing focus is distinct from keyboard input focus.
- [x] Live-region deltas produce announcements without moving either focus.
- [x] Web exposes legal DOM/ARIA roles, relations, ranges, collections, modal,
  and live metadata through a real Chrome accessibility-tree smoke.
- [x] macOS publishes real NSAccessibility objects and passes AX query/action
  evidence for the Showcase Probe:
  `node scripts/record-macos-accessibility-evidence.mjs --timeout-ms 45000
  --require-passed` records `result=passed` with 199 committed AX nodes, all
  11 probe identifiers, 18 native actions (press, dialog dismiss, checkbox,
  slider increment/set_numeric_value, text-field focus/text/selection/submit,
  tree/grid/select), three-phase keyboard focus, accessibility focus, and
  announcements.
- [ ] macOS VoiceOver navigation evidence (screen-reader session over the
  probe; `unverifiedCapabilities` records `voiceover` pending).
- [ ] Mobile physical screen-reader evidence: a real-device TalkBack, iOS
  VoiceOver, and HarmonyOS screen-reader session with navigation, spoken
  output, and prerequisites recorded in
  `checks/accessibility-mobile-screen-reader.json`; emulator/simulator
  semantics never satisfy this gate.
- [x] Windows and Linux remain `native_accessibility_available=false` until
  real UIA/AT-SPI client evidence exists.
- [x] Agent MCP remains exactly `read_semantics` and `perform_action`, backed by
  the same committed generation/action/receipt protocol as native adapters.
- [x] L1 runs on PRs, L2 on controlled platform/nightly hosts, and L3 only on
  matching screen-reader hosts; generated evidence stays under `artifacts/`.


### macOS diagnosis (2026-11-07 session)

- The native layer publishes a healthy remote AX tree: a manual `AXUIElement`
  walk of the Showcase window listed 97 elements with correct roles
  (AXButton/AXStaticText/AXTextField/AXScrollArea/AXGroup/AXCheckBox/AXSlider/
  AXOutline/AXGrid) and a full parent/child hierarchy.
- The probe still failed because `moui_macos_accessibility_sync` serialized
  every `Option`-typed node field through the derived `Option[T] : ToJson`
  shape, which wraps `Some(v)` as a one-element JSON array (`[v]`). The native
  bridge reads scalars/dictionaries, so `semantic_id` arrived empty for all 97
  nodes and every element fell back to the `moui.ax.<node_id>` identifier —
  the probe's `a11y.*` identifier contract could never match.
- Fix: `macos_semantics_node_json` now serializes `semantic_id`, `level`,
  `numeric`, `text`, `collection`, and `focus_order` explicitly (scalar or
  object or null), matching the native reader expectations. Unit coverage:
  `moui/backend/macos/macos_accessibility_payload_wbtest.mbt`; route
  regression: `examples/showcase/initial_section_probe_wbtest.mbt` proves
  `initial_section_code=2` lands on the probe route.
- End-to-end AX evidence recording is currently blocked by the local machine's
  display session (freshly launched apps — including Calculator via
  LaunchServices — report 0 windows through System Events, so no AX tree is
  reachable). Re-run `node scripts/record-macos-accessibility-evidence.mjs`
  on a host with a live display session; VoiceOver navigation evidence stays
  open.
- Status 2026-11-07 (evidence session): after the user reconnected the
  remote display, the recorder passed end to end. Two more real defects were
  fixed on the way:
  1. The bridge dispatched AX actions with an `Exact(element generation)`
     precondition, but back-to-back actions commit semantics in between, so
     the captured generation went stale and the runtime rejected the action
     (`StaleGeneration(3 vs 4)`); AX actions now dispatch with `Latest`.
  2. The recorder's request/receipt pairing required
     `receipt.before === request.generation`, which only held under the old
     Exact behavior; it now checks the causal contract
     (`receipt.before >= request.generation`, same node and kind).
  Earlier status (display down): 82 probes from 03:54 to 10:07 all reported
  `Calculator windows=0` via System Events; a control experiment confirmed
  the blocker was environmental, not the code changes. The serializer fix
  and its unit/route regression tests are committed; resume by re-running
  `node scripts/record-macos-accessibility-evidence.mjs --timeout-ms 45000`
  once any freshly launched app reports a nonzero window count, then check
  the acceptance box above only with the recorder's `--require-passed`
  evidence (matching-host provenance).
## Agent work protocol

Work ownership and dependency order are canonical in
`checks/accessibility-work-packages.json`. Each handoff uses:

```json
{
  "task": "NA-xxx",
  "changed_files": [],
  "tests": [],
  "api_diff": true,
  "evidence": [],
  "known_gaps": [],
  "blocked_by": []
}
```

No platform work package may modify `moui/core/semantics.mbt`. Platform work
starts only after NA-01 freezes the DTO and its wire codes.

## Decision log

| Date | Decision |
|------|----------|
| 2026-08-12 | Keep `moui/backend/accesskit` as the neutral AccessKit-shaped mapping and implement narrow platform-native adapters. |
| 2026-08-12 | Make the semantics DTO migration once, without compatibility aliases, and migrate all in-repository consumers atomically. |
| 2026-08-12 | Use stable SemanticId values for declarations and resolve committed relations to SemanticsNodeId values in runtime. |
| 2026-08-12 | Make the macOS Showcase Probe plus VoiceOver the first native vertical-slice acceptance target. |
| 2026-08-12 | Separate PR L1, controlled-host L2, and matching-screen-reader L3 evidence. |
| 2026-12-05 | Mobile screen-reader evidence is a distinct lane: UIAccessibilityElement trees, Android AccessibilityNodeProvider dumps, and ArkUI provider publishes are semantics evidence, never TalkBack/VoiceOver spoken output; emulator/simulator records stay `physicalDeviceClaim=false`. |

## Progress

| Date | Note |
|------|------|
| 2026-08-12 | Plan, ADR, Probe manifest, Agent work packages, and conservative Linux baseline established. |
| 2026-08-12 | Neutral DTO, runtime focus/modal/live/delta behavior, control contracts, Agent wire shape, and AccessKit mapping migrated and covered by L1 tests. |
| 2026-08-12 | Web DOM/ARIA hardening and Chrome Accessibility Tree L2 Probe passed; evidence is recorded under `artifacts/accessibility/web/`. |
| 2026-08-12 | Added a matching-host macOS AX client and evidence recorder; it emits a failed L2 manifest when Accessibility permission or the external tree/action trace is unavailable. Capability remains false until `--require-passed` succeeds. |
| 2026-08-12 | Added Windows UIA and Linux GDBus transport implementations. Linux now carries exact-generation actions, removals, frames, collection metadata, and lifecycle cleanup, but remains non-native-ready until AT-SPI accessibility-bus/Registry integration and matching-client evidence pass. Windows likewise remains false pending Windows SDK build and UIA client evidence. |
| 2026-08-12 | Extended embedded, Web, macOS, Windows, and Linux wire payloads with numeric/text/collection/relations/live/announcement data and independent semantic browsing focus. Added live announcements for newly inserted nodes, UIA action gating, and host-loop synchronization of existing contrast/reduced-motion/text-scale Environment settings where the platform exposes them. |
| 2026-08-13 | Added Windows TextScaleFactor and Linux GNOME `gsettings`/environment-backed contrast, reduced-motion, and text-scale synchronization. macOS remains limited to settings with a stable AppKit API; unsupported text-scale sources preserve the existing Environment value. |
| 2026-11-07 | Raised the macOS `native_accessibility_bridge_available` capability to `true` in `moui/backend/macos` now that the external AX L2 probe has passed on a matching host (`record-macos-accessibility-evidence.mjs --require-passed`); VoiceOver screen-reader session evidence stays open and Windows/Linux remain `false` pending their client evidence. |
| 2026-12-05 | Added the mobile screen-reader catalog, producer, strict validator, and tests. Android emulator TalkBack produced genuine window-state speech but content nodes rejected ACTION_ACCESSIBILITY_FOCUS, so the record is partial; iOS physical VoiceOver and HarmonyOS screen-reader sessions are blocked with exact prerequisites; `--require-passed` fails closed. |
