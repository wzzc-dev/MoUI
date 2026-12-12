# Plan: Native accessibility and Agent evidence

- **Status**: active
- **Last reviewed**: 2026-12-07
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
- [x] Web exposes legal DOM/ARIA roles, relations, ranges, collections, modal, and live metadata through real Chrome CDP, Edge CDP, and Safari macOS `AXWebArea` trees, with dialog evidence only after real button activation; Chrome VoiceOver L3 is recorded separately, while Safari and Edge L3 remain open.
- [x] macOS publishes real NSAccessibility objects and passes AX query/action
  evidence for the Showcase Probe; `record-macos-accessibility-evidence.mjs
  --require-passed` records 201 AX nodes, all 12 canonical probe identifiers
  (11 initial-tree plus dialog when open), and 18 native actions (press, dialog
  dismiss, checkbox, slider, text field focus/text/selection/submit,
  tree/grid/select) plus three-phase keyboard focus, accessibility focus, and
  announcements.
- [x] macOS VoiceOver and five-scenario AX/L3 evidence stay separate and
  scoped to the recorded matching host and observations.
- [x] Windows raised `native_accessibility_available=true` after matching-host UIA L2 observed the canonical tree, actions, dialog, focus, live events, and receipts.
- [ ] Windows screen-reader L3 remains unverified.
- [x] Linux passes L2 AT-SPI client evidence on the matching host; a separate fail-closed Orca L3 producer, validator, manual gate, tests, and runbook require real navigation and spoken output. On 2026-12-07 an owner-authorized assisted interactive GNOME X11 session at the same commit observed all 11 navigable Probe controls with actual Orca speech-log output, while L2 remained unmodified and was not promoted.
- [ ] Mobile physical screen-reader evidence: a real-device TalkBack, iOS
  VoiceOver, and HarmonyOS screen-reader session with navigation, spoken
  output, and prerequisites recorded in
  `checks/accessibility-mobile-screen-reader.json`; emulator/simulator
  semantics never satisfy this gate.
- [x] Agent MCP remains exactly `read_semantics` and `perform_action`, backed by
  the same committed generation/action/receipt protocol as native adapters.
- [x] L1 runs on PRs, L2 on controlled platform/nightly hosts, and L3 only on
  matching screen-reader hosts; generated evidence stays under `artifacts/`.

Historical macOS fixes (2026-11-07): `Option` serialization, `Latest` dispatch,
causal request/receipt pairing, and a resolved zero-window display gap.

### macOS AX and VoiceOver scenario evidence

AX L2 and VoiceOver L3 remain separate; neither proves mature macOS accessibility.
A 2026-12-05 authorized session recorded 11 navigable Probe controls plus `a11y.separator` at head `352b2c2cb`.
`checks/accessibility-macos-scenarios.json` covers menu, modal dialog,
text/native IME, dynamic live region, and multi-window. AX actions and runtime
announcements stay separate from OCR captions but bind to one clean commit;
missing evidence fails closed, with claims scoped rather than exhaustive.

```sh
scripts/macos-accessibility-scenarios.sh record --require-passed
scripts/macos-accessibility-scenarios.sh capture --authorized-by zc
scripts/macos-accessibility-scenarios.sh validate --require-passed --require-head --require-voiceover
```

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
| 2026-12-05 | Added a fail-closed macOS VoiceOver L3 producer, manifest validation, manual matching-host gate, and runbook. After owner authorization, a real matching-host VoiceOver 10 session passed L3 with all 11 navigable Probe controls, OCR-verified speech captions, structural separator evidence, and hash-checked provenance; AX L2 remains separately recorded and unmodified. |
| 2026-12-05 | Added the Windows matching-host UIA client evidence path. `scripts/windows-accessibility-evidence.ps1` launched the Showcase Probe in the user's interactive session, recorded 12/12 canonical identifiers, eight real UIA actions, modal dialog open/close, focus transitions, notification/live-region events, and causality-checked runtime receipts. Windows `native_accessibility_bridge_available` is now `true` for that L2 surface; Narrator/NVDA L3 and unsupported UIA patterns remain open. |
| 2026-12-06 | Implemented the real Linux AT-SPI client probe and matching-host recorder/validator. On `ubunutu2404` (Ubuntu 24.04.3 LTS, x86_64, Weston 13.0.0 headless, isolated `dbus-run-session`, libatspi 2.52.0), `node scripts/record-linux-accessibility-evidence.mjs --require-passed` (self-wrapped in isolated D-Bus) passed L2 with 12/12 Probe IDs, 14/14 AT-SPI actions, dialog open/dismiss, focus and polite/assertive live signals, generation-checked runtime receipts, clean lifecycle disposal, and hashed artifact provenance. Raised only Linux `native_accessibility_bridge_available=true`; physical desktop, screen-reader navigation, spoken output, keyboard focus traversal, libatspi action cache, and Vulkan/GPU remain unverified. Also added the separate fail-closed Linux Orca L3 producer, validator, runbook, release gate, and tests; because this host is an SSH tty without GNOME Shell, system Orca/speech-dispatcher, audio output, or matching-commit L2, it writes blocked evidence with exact prerequisites and never promotes L2. |
| 2026-12-07 | Closed the Linux screen-reader evidence lane on a local KVM Ubuntu 24.04.5 GNOME X11 guest. Re-recorded L2 at commit `0931366ad9ced42a21785333a68e58dcc6e587c5` (`dac6a40c2e41acf14f0b095ec51dc7b905d313036a12932af30831132fd5f228`) and separately recorded passed L3 (`8f1d7048b3e88f2bc1dc110e66ba8cb1a124e14f51c356c1dc34f78e89761ef4`) with system Orca 46.1, speech-dispatcher 0.12.0~rc2, a live PulseAudio/PipeWire sink, and 11/11 navigable Probe controls plus structural `a11y.separator`; the Orca speech log hash is `902bb47309f0ed3974ee00420187c97369ed62ba81aea222b58cb77e9a6babf7`. The Showcase binary built from the same commit has sha256 `43b36f168a39a6d77cfcc469e98e757acf0c769b3d7866efc9512a5d757096e7` (build log `2640ec1d93c0aa3bc7afcf86ba996e77a0798df9814915b9dcfc7da6edf8183c`). The producer ran inside the GNOME session (`ssh=false`, `interactive=true`, `headless=false`), L2 was not promoted, and headless Weston/Xvfb/SSH were never accepted as L3. |
| 2026-12-12 | Landed the Linux CSD titlebar AT-SPI slice. Attached client-decorated windows publish a synthetic "Window controls" panel with Close, Minimize, and Maximize/Restore children under the committed window root; reserved stable IDs, slot geometry, enabled state, hidden-button policy, maximize/restore names, full/delta relinking, collision-safe cleanup, and dispose cleanup are covered by white-box and action-routing tests. `dbus-run-session -- node scripts/record-linux-csd-titlebar-evidence.mjs --require-passed --skip-build` passed L2 on `ubunutu2404` (Ubuntu 24.04.3 LTS, kernel 6.8.0-147-generic, x86_64; Weston 13 headless, libatspi 2.52.0) at commit `0d6c9fff05fb` with per-button `DoAction` reaching the pointer `WindowRequest` path and observed maximize/restore, minimize `ICONIFIED`, close bus disappearance, clean disposal, and an unchanged passing Probe recorder. Linux `native_accessibility_bridge_available` and screen-reader L3 status are unchanged; this is L2 host-chrome client evidence only. |
| 2026-12-05 | Added the mobile screen-reader catalog, producer, strict validator, and tests. Android emulator TalkBack produced genuine window-state speech but content nodes rejected ACTION_ACCESSIBILITY_FOCUS, so the record is partial; iOS physical VoiceOver and HarmonyOS screen-reader sessions are blocked with exact prerequisites; `--require-passed` fails closed. |
| 2026-12-05/06 | Extended the Web L2 matrix beyond Chrome: Chrome 157.0.8103.38 CDP, Edge 158.0.4370.61 Edge CDP, and Safari 26.3 macOS `AXWebArea` passed all canonical Probe IDs and button-activated dialog evidence on a matching macOS 26.3 arm64 host; Chrome 157.0.8103.38 also passed Web VoiceOver L3 with OCR-decoded captions and generation receipts for all 11 navigable Probe controls (10 initial plus the activated dialog), while Safari and Edge VoiceOver L3 remain unverified. Firefox 151.0.4 remains blocked after enabling `dom.webgpu.enabled=true`, `gfx.webgpu.enabled=true`, `gfx.webgpu.force-enabled=true`, `gfx.webrender.all=true`, `gfx.webrender.enabled=true`, `webgl.force-enabled=true`, `layers.acceleration.force-enabled=true`, `MOZ_WEBRENDER=1`, and `MOZ_ACCELERATED=1`: `navigator.gpu` was present but `No WebGPU adapter available.` persisted, and Canvas2D was not accepted. |
| 2026-12-06 | Added the live mobile inventory harness, schema-v2 screen-reader producer/validator, and accepted/rejected tests. The 2026-12-06 run found no adb device, an offline/unsigned `zc的iPhone`, only shutdown simulators, and empty `hdc`; Android emulator TalkBack remains partial and all physical records stay blocked with hashed inventory and exact prerequisites, so `--require-passed` still fails closed. |
