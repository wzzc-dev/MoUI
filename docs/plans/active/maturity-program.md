# Plan: Maturity program — close the external-adopter loop

- **Status**: active
- **Last reviewed**: 2026-12-24
- **Goal**: Turn the maturity gap analysis into a sequenced program: make the
  external developer path (`new → dev → inspect → package → verify`) work
  without repo-local hacks, seed a real addon/app ecosystem, and make platform
  claims match recorded evidence.
- **Non-goals**: renderer/layout rewrite, new built-in controls, interpreter
  or wasm in-process hot reload in Phase 1, a browser-hosted compiler/IDE.

## Context

MoUI's kernel and evidence chain are ahead of most pre-1.0 frameworks: L1-L3
proof, golden rendering, release-module closures, API budgets, and the platform
matrix are all enforced. The remaining adoption blockers are the developer
loop, ecosystem, productization, and documentation truth. This plan sequences
those fixes without expanding the renderer or control surface.

Chosen routes:

- Hot reload: restart-based with transient-state handoff (ADR 0068).
- Ecosystem: find 2-3 genuinely external apps before building a registry.
- Program shape: three release phases with explicit exit gates.

## Phase 1 — close the loop (next release)

| Workstream | Owner plan | Exit |
|---|---|---|
| W1 Developer loop | [maturity-dev-loop](maturity-dev-loop.md) | `moui dev` restores scroll/focus/caret; `moui inspect` reads live tree/trace/diagnostics |
| W2 Productization | [maturity-productization](maturity-productization.md) | release packaging on macOS/Windows/Linux/Web; `moui verify` provenance fixed; physical-device Android/iOS evidence recorded |
| W3 Ecosystem seed | [maturity-ecosystem](maturity-ecosystem.md) | 2-3 external apps onboarded; addon registry seed; notifications/permissions vertical slice on macOS/Web/Android |
| W4 Governance truth | [maturity-governance](maturity-governance.md) | docs, backend flags, and `checks/platforms/*.json` agree; validators catch regressions |

## Phase 2 — public quality (P1)

- **W5 Test assets**: publish `runtime/test_support` as a documented test API,
  add `moui test`, put golden rendering in a profile.
- **W6 Accessibility**: macOS VoiceOver L3 (all 11 navigable Probe controls
  plus structural separator evidence, 2026-12-05), Windows UIA L2, Linux
  AT-SPI L2; flip capability flags; AX recorders in nightly/manual workflows.
- **W7 Motion**: wire `SpringSpec` into `View::transition`/`View::presence`,
  add paired exit transitions, integrate `SpringState` frame pumping.
- **W8 Learning path**: 30-minute tutorial, cookbook, and a preset-example
  playground; CI builds the referenced examples.
- **W9 Distribution depth**: macOS notarization, Windows installer,
  Linux Debian archive shipped (`--linux-format=deb`); AppImage remains open.

## Phase 3 — 1.0 readiness (P2)

- **W10 API freeze (shipped)**: `checks/api-freeze.json` freezes the tier entry
  packages plus `moui/core` (`ViewNode`); `pr` runs
  `node scripts/validate-api-freeze.mjs`, and breaking changes need the next
  line plus a migration note (ADR 0079).
- **W11 Performance visibility**: dedicated benchmark runner, per-release
  baseline table, timing ratchet, full-surface redraw debt.
- **W12 Desktop integration**: AppShell/WindowProgram decision, tray/
  notifications/associations, P2b single instance/deep links, P2c native share, P2d native print, P2e window state, P3a bounded system info, P3b desktop window management. P2a macOS L3 `bb22c43d9` (Windows/Linux pending); P2b macOS L3 passed, Windows/Linux pending; P2c macOS L3 `e0e733d1d`, Windows pending, Linux unsupported; P2d macOS L3 `d12790f5f` (observed pre-rebase at `c205da1d2`), Windows/Linux pending; P3a uses one fail-closed `system-info.read` contract and native APIs, macOS L3 `ac3d419cc`; P3b maps minimize/maximize/restore/fullscreen through `WindowControlSource` and mirrors native macOS maximize/fullscreen transitions, with macOS L3 passed and decorations honestly excluded; Windows/Linux remain `degraded` until matching-host evidence.
- **W13 Security/supply chain**: signing, notarization, SBOM, dependency update policy, WebView bridge review.
- **W14 Ecosystem scale**: typed service registry, camera/share/print/associations plugins, addon quality badges and compatibility matrix.

## Acceptance

- [ ] Phase 1: external developer completes `new → dev → inspect → package →
      verify` in a generated project; 2-3 external pilots are running; docs
      and platform evidence agree.
- [ ] Phase 2: public test/golden API, three-desktop accessibility evidence,
      spring/exit motion, and the 30-minute tutorial are shipped.
- [ ] Phase 3: 1.0 freeze list, published performance baseline, signed
      artifacts, and desktop system integration are shipped.

## Decision log

| Date | Decision |
|---|---|
| 2026-11-10 | Program accepted; Phase 1 starts with governance truth + packaging correctness + spring wiring |
| 2026-11-10 | Hot reload narrowed to transient handoff (ADR 0068); web module reload stays an experiment |
| 2026-11-10 | Ecosystem starts with external pilots, not a registry-first build |
| 2026-12-24 | Issue #174: keep Linux GlobalShortcuts registration synchronous but classify portal activation timeout, no-owner, and service-activation GErrors as explicit `Unavailable`; preserve `Rejected` for genuine binding rejection and `Conflict` for duplicate chords. |

## Progress

| Date | Note |
|---|---|
| 2026-11-10 | Program plan created; sub-plans and ADR 0068 added. |
| 2026-11-10 | First slice landed: spring wiring, platform-claim sync, release packaging + Linux bundle, verify provenance/applicationId, and dev transient handoff. `moon test` for core/runtime/native/CLI and `sh scripts/check.sh --profile pr` pass. |
| 2026-11-10 | DevTools v1 landed: versioned document, native publisher, `moui inspect`, `moui dev --inspect`, and Web endpoints. PR profile passes; socket/NDJSON transport remains the next transport slice. |
| 2026-11-10 | Packaging depth landed: macOS icon/PkgInfo, Windows `icudtl.dat`, Web package metadata, plus macOS/Linux/Windows packaging tests. |
| 2026-11-10 | Governance drift check extended in `validate_portfolio_governance`; live Android/iOS experimental claims now fail the PR profile, and the remaining zh-Hans/WeChat drift was fixed. |
| 2026-11-10 | DevTools socket/NDJSON transport landed: loopback TCP server/client, read-only request methods, `moui inspect --port/--method`, and Web proxy; Windows keeps the file fallback. |
| 2026-11-10 | Mobile release plumbing landed: Android `assembleRelease` and iOS `-O2` behind `--release`; signing/device evidence stays host-gated. |
| 2026-11-10 | Verify hardening landed: bounded post-launch wait, `run --verify` manifest writing, and corrected artifact-path usage. |
| 2026-11-10 | Render diagnostics now flow into the runtime-owned sink and the DevTools document/socket response; frame hooks forward `RenderFrameResult.diagnostics`. |
| 2026-11-10 | Web packaging no longer depends on the repo-local script: the CLI fallback builds release wasm and emits a flat bundle with rewritten module paths. |
| 2026-11-10 | Android release signing is env-driven and injected into the staged Gradle file; keystores never enter the repo. |
| 2026-11-10 | W5 partial: the golden image suite is now a `pr` profile step, so deterministic Sun raster regressions block every PR. |
| 2026-11-10 | iOS signing flags and codesign landed, and the physical-device evidence runbook is documented. `devicectl` probing and fail-closed inventory selection later landed; with no online Android device, an unavailable iPhone tunnel, and no signing identity, Android/iOS `physicalDevice.status=blocked` remains the truthful record. |
| 2026-11-10 | W5/W8 partial: `moui test` wraps project test defaults, and a 30-minute create→test→inspect→package tutorial is in `docs/tutorials/30-minute-app.md`. |
| 2026-11-10 | macOS notification/permission `PlatformChannel` slice landed; Web/Android remain blocked on `window` host imports/templates. |
| 2026-11-10 | Web notification/permission slice landed via `wzzc-dev/window@0.5.4-0.2.8` (published) + `moui/backend/web/notifications`; Android template host-channel drain remains. |
| 2026-11-10 | Android notification/permission slice landed via `wzzc-dev/window@0.5.4-0.2.8` (published) + `moui/backend/android/android_notifications.mbt`; matching-device smoke remains. |
| 2026-11-10 | Showcase Platform workspace now exercises the notification/permission services end to end (request permission, notify, cancel, status counters). |
| 2026-11-10 | macOS notification delivery moved to `UNUserNotificationCenter`; `moui run macos` now launches an ad-hoc-signed, LaunchServices-registered dev `.app` so notifications and the Dock icon behave like a bundled app. |
| 2026-12-04 | W10 landed: `checks/api-freeze.json` records 3,082 declarations across 11 tier entry packages; `pr` fails unrecorded API changes, and approvals require a release note plus the next line for removals or signature changes (ADR 0079). |
| 2026-12-06 | P1a notifications landed: macOS/Linux send/cancel plus click/action/dismiss events; Windows WinRT send/cancel with fail-closed AUMID handling and click/action explicitly unsupported; matching-host L3 remains pending. |
| 2026-12-06 | P1b tray landed: app-facing actions/icon contract and `TrayEventSource`; macOS `NSStatusItem`/`NSMenu`, Windows `Shell_NotifyIconW`/hidden window/`TrackPopupMenu`, Linux GDBus StatusNotifierItem set/remove and click/menu-open events; macOS matching-host L3 passed at `b86ef9424` (Activated/MenuOpened/Action), and Windows/Linux L3 pending. Linux now publishes `com.canonical.dbusmenu` action menus at `<SNI object path>/Menu` with L2-only smoke coverage; matching-host visibility/click evidence remains missing. |
| 2026-12-06 | P1c global shortcuts landed: `GlobalShortcutServices`/`GlobalShortcutEventSource` plus macOS Carbon, Windows Win32 message-pump, and Linux GlobalShortcuts portal backends; duplicate-id replacement, conflicts, and fail-closed payloads are covered, macOS matching-host L3 passed at `e1c213b57` (Cmd+Shift+9 event plus same-chord Conflict), and Windows/Linux L3 remains pending. |
| 2026-12-06 | P1d autostart landed: `AutostartStatus`/`AutostartServices` plus macOS `SMAppService.mainAppService`, Windows current-user Run-key, and Linux XDG desktop-entry backends; macOS matching-host L3 passed at `224a402a6` (`disabled -> enabled -> disabled`), while Windows/Linux L3 remains pending. |
| 2026-12-07 | P2b single-instance/deep-link intake landed: `SingleInstanceOptions`, shared `DesktopRouteIntake`, macOS Unix-socket/AppKit delegate forwarding, Windows named-mutex/`WM_COPYDATA`, and Linux GDBus/session-name activation publish through the existing `RouteSource`; macOS matching-host L3 passed (initial argv, URL/file activations, forced secondary, reopen, malformed payload), while Windows/Linux L3 remains pending. |
| 2026-12-07 | P2c native share landed: one fail-closed `share.open` decoder, macOS `NSSharingServicePicker` at `e0e733d1d` with real-popover L3, Windows `DataTransferManager`/`IDataTransferManagerInterop` `ShowShareUIForWindow` (L3 pending), and Linux explicit unsupported because xdg-desktop-portal has no standard share sheet. |
| 2026-12-07 | P2d native print landed: one fail-closed `print.document` decoder, macOS `NSTextView`/`NSPrintOperation` at `d12790f5f` (L3 observed pre-rebase at `c205da1d2`) with real-sheet L3, Windows `PrintDlgExW`/GDI (L3 pending), and Linux GDBus `org.freedesktop.portal.Print` PDF/WinAnsi path (L3 pending). |
| 2026-12-24 | Issue #174 in progress: Linux GlobalShortcuts portal activation/IO timeout classification, explicit unavailable reasons, synchronous bounded waits, and matching-host evidence still pending. |
| 2026-12-24 | Issue #173: add host-supplied fail-closed `QuitIntentSource`, the canonical tray `"quit"` action pattern, and desktop host option/environment wiring so app code does not inject lifecycle glue. |
