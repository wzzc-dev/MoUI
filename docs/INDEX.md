# Docs Index

Progressive-disclosure catalog for MoUI. Start here after `AGENTS.md`.
Statuses are editorial signals for agents (not CI evidence grades).

| Status | Meaning |
|---|---|
| `canonical` | Prefer this page for the topic |
| `map` | Short orientation; follow links for depth |
| `deep` | Long-form; load only when needed |
| `generated` | Do not hand-edit; regenerate via scripts |
| `historical` | Context only; not day-to-day routing |

## Entry points

| Doc | Status | Use when |
|---|---|---|
| [../AGENTS.md](../AGENTS.md) | `map` | Agent cold start (short map only) |
| [architecture-map.md](architecture-map.md) | `map` | Package layers and dependency direction |
| [architecture.md](architecture.md) | `deep` | Full package narrative and target routes |
| [invariants.md](invariants.md) | `canonical` | Structural constraints (sole source) |
| [testing.md](testing.md) | `canonical` | Validation policy and command catalog |
| [development.md](development.md) | `canonical` | Setup, workspace, window-dev-mode |
| [getting-started.md](getting-started.md) | `canonical` | New apps via `moui` CLI (not monorepo clone) |

## Core product & API

| Doc | Status | Use when |
|---|---|---|
| [moui-app-package-boundary.md](moui-app-package-boundary.md) | `canonical` | App imports and owning-package rules |
| [api-surface.md](api-surface.md) | `canonical` | Public API tiers and guards |
| [compatibility-policy.md](compatibility-policy.md) | `canonical` | SemVer, deprecation, quality levels, and external consumers |
| [view-catalog.md](view-catalog.md) | `canonical` | Public controls coverage |
| [grid-layout.md](grid-layout.md) | `canonical` | Responsive `grid_template`, `fr`, spans, gaps, auto rows, and min/max constraints |
| [animation-timeline.md](animation-timeline.md) | `canonical` | Keyframe timelines, composition, playback control, and frame budget |
| [custom-control-sdk.md](custom-control-sdk.md) | `canonical` | Package-local `ViewNode` controls, conformance, and migration |
| [event-propagation.md](event-propagation.md) | `canonical` | Capture/target/bubble phases, result controls, overlay and shortcut-scope priority |
| [addon-package-guide.md](addon-package-guide.md) | `canonical` | Third-party addon packages: module layout, stable extension surface, versioning, publication |
| [views-api-guide.md](views-api-guide.md) | `deep` | Views API usage |
| [tea-program-model.md](tea-program-model.md) | `canonical` | Program / Effect / Subscription model |
| [task-lifecycle.md](task-lifecycle.md) | `canonical` | Effect/Subscription/ServiceTask/image/GPU ownership, cancellation, and teardown order |
| [diagnostics.md](diagnostics.md) | `canonical` | DiagnosticEvent envelope, caller-owned sink, and producer/consumer map |
| [agent-semantics.md](agent-semantics.md) | `canonical` | Committed semantics, generations, typed Agent actions, and MCP surface |
| [plans/active/native-accessibility.md](plans/active/native-accessibility.md) | `map` | Native accessibility adapters, Probe work graph, and evidence rollout |
| [plans/active/pointer-input-parity.md](plans/active/pointer-input-parity.md) | `map` | Gesture, touch selection, multi-pointer, scroll rebound and RTL parity work graph |
| [plans/active/font-features-wiring.md](plans/active/font-features-wiring.md) | `map` | OpenType feature consumption in Skia/Web with cache-key and follow-up notes |
| [plans/done/visual-quality.md](plans/done/visual-quality.md) | `map` | Default visual baseline: Desktop preset, control craft, expression, motion, and a visual gate |
| [canvas-and-custom-paint.md](canvas-and-custom-paint.md) | `canonical` | Custom paint / canvas |
| [non-render-component-cookbook.md](non-render-component-cookbook.md) | `canonical` | Host services from app code |
| [button-styling-guide.md](button-styling-guide.md) | `canonical` | Button colors / styles pipeline |
| [text-system.md](text-system.md) | `deep` | Text architecture |
| [internationalization.md](internationalization.md) | `canonical` | Message catalogs, locale selection, and bilingual docs workflow |
| [visual-theme-system.md](visual-theme-system.md) | `deep` | Theme system |
| [design-metrics.md](design-metrics.md) | `canonical` | Default type/radius/layout/elevation metrics per preset |
| [markdown-editor.md](markdown-editor.md) | `shallow` | Markdown editor: external MoMark repository and MoUI-side richtext/markdown pieces |
| [vendor-workflow.md](vendor-workflow.md) | `canonical` | Local vendor checkout → MoUI PR workflow for MoMark and MoUI Studio |
| [../moui_openui/README.md](../moui_openui/README.md) | `canonical` | Host-neutral OpenUI Lang 1.1 parser, streaming runtime, evaluator, and MoUI view adapter (`wzzc-dev/moui_openui`, lab addon) |
| [../examples/mo_desktop/ARCHITECTURE.md](../examples/mo_desktop/ARCHITECTURE.md) | `deep` | Desktop shell example: windows, registry, persistence, session flow |

## Platforms & readiness

| Doc | Status | Use when |
|---|---|---|
| [platform-host-contract.md](platform-host-contract.md) | `canonical` | Event and host services |
| [desktop-services.md](desktop-services.md) | `canonical` | Desktop service capability matrix, statuses, and `AppIdentity` |
| [platform-readiness-declaration.md](platform-readiness-declaration.md) | `canonical` | Product class / readiness claims |
| [platform-notes.md](platform-notes.md) | `canonical` | Cross-platform caveats hub |
| [platform-notes-macos.md](platform-notes-macos.md) | `deep` | macOS |
| [macos-voiceover-evidence.md](../scripts/macos-voiceover-evidence.md) | `deep` | Owner-authorized macOS VoiceOver L3 capture, the 2026-12-05 full 11-control pass plus structural separator evidence, and fail-closed blocked evidence |
| [platform-notes-windows.md](platform-notes-windows.md) | `deep` | Windows |
| [platform-notes-linux.md](platform-notes-linux.md) | `deep` | Linux |
| [platform-notes-web.md](platform-notes-web.md) | `deep` | Web |
| [android-support.md](android-support.md) | `deep` | Android window-hosted route |
| [ios-support.md](ios-support.md) | `deep` | iOS window-hosted route |
| [mobile-device-evidence.md](mobile-device-evidence.md) | `canonical` | Signing, install, and evidence runbook for physical Android/iOS devices |
| [harmonyos-support.md](harmonyos-support.md) | `deep` | HarmonyOS window-hosted route |
| [wechat-support.md](wechat-support.md) | `deep` | WeChat Mini Program (微信小程序) Skyline Canvas 2D + wasm-gc host |
| [window-hosted-moui.md](window-hosted-moui.md) | `canonical` | Embedded-runtime event-loop ownership and route |
| [renderer-capability-report.md](renderer-capability-report.md) | `canonical` | Renderer capability matrix |
| [decisions/0084-renderer-repositories-compose-explicitly-no-skia-retirement.md](decisions/0084-renderer-repositories-compose-explicitly-no-skia-retirement.md) | `canonical` | Renderer composition policy: Skia stays supported/default; Sun opt-in; explicit providers are never force-migrated |
| [prd/sun-renderer-v1.md](prd/sun-renderer-v1.md) | `canonical` | Sun v1 scope, six-platform qualification gates, opt-in rollout, and rollback |
| [3d-capability-report.md](3d-capability-report.md) | `canonical` | 3D addon moved to `moui-mbt/moui_3d`; pointer doc |
| [gpu-promotion-runbook.md](gpu-promotion-runbook.md) | `deep` | GPU promotion process |

## Examples, release, maintenance

| Doc | Status | Use when |
|---|---|---|
| [examples.md](examples.md) | `canonical` | Example commands and coverage |
| [moui-studio.md](moui-studio.md) | `canonical` | External MoUI Studio IDE positioning, dual-track semantics, market comparison |
| [showcases.md](showcases.md) | `canonical` | Showcase routes |
| [app-templates.md](app-templates.md) | `canonical` | Templates |
| [release-readiness.md](release-readiness.md) | `canonical` | Release gates |
| [compatibility-matrix.md](compatibility-matrix.md) | `canonical` | 0.11.x module intents and exact base pins |
| [maintenance.md](maintenance.md) | `canonical` | Baselines and ratchets |
| [feature-status-dashboard.md](feature-status-dashboard.md) | `canonical` | Feature status overview |
| [feature-proof-matrix.md](feature-proof-matrix.md) | `canonical` | Proof / evidence matrix |
| [repository-facts.md](repository-facts.md) | `generated` | Workspace members and generated facts |
| [api-surface-audit.md](api-surface-audit.md) | `generated` | API audit snapshot (if present) |

## Agent harness & history

| Doc | Status | Use when |
|---|---|---|
| [ai-collaboration.md](ai-collaboration.md) | `canonical` | Agent workflow and anti-patterns |
| [plans/README.md](plans/README.md) | `canonical` | Exec plan layout |
| [plans/done/INDEX.md](plans/done/INDEX.md) | `canonical` | Retired-plan archive: one row per finished plan (stem, outcome, landing sha) |
| [decisions/README.md](decisions/README.md) | `canonical` | ADR index |
| [ai-sessions/](ai-sessions/) | `historical` | Past multi-file sessions |
| [harness-mechanize-invariants-batch1.md](plans/done/harness-mechanize-invariants-batch1.md) | `map` | First mechanizable invariants batch (done) |
| [golden-principles.md](golden-principles.md) | `canonical` | Short mechanical taste rules |
| [../memories/repo/](../memories/repo/) | `map` | Short durable facts for agents |

## Roadmaps & proposals

| Doc | Status | Use when |
|---|---|---|
| [roadmap-2026.md](roadmap-2026.md) | `deep` | Year roadmap |
| [PROPOSAL.md](PROPOSAL.md) | `historical` | Proposals |
| [tutorials.md](tutorials.md) | `deep` | Tutorials index |
| [tutorials/30-minute-app.md](tutorials/30-minute-app.md) | `canonical` | Create, test, inspect, and package a first app |
| [templates.md](templates.md) | `deep` | Template notes |
| [mo-workbench.md](mo-workbench.md) | `deep` | Mo Workbench |

## Validation surfaces (not prose docs)

| Path | Role |
|---|---|
| `checks/profiles.json` | `pr` / `daily` / `platform` / `theme` steps |
| `smoke/gates.json` | daily / nightly / release smoke suites |
| `scripts/check.sh` | Check facade |
| `node scripts/smoke-gate.mjs` | Smoke catalog runner |
| `tools/moui/*` | MoonBit-backed validators |

## Maintenance rules for this index

1. New standing guidance page → add a row here in the same PR.
2. Do not duplicate invariant text; link `invariants.md`.
3. Do not duplicate command lists; link `testing.md` / check catalogs.
4. After large renames, run `node scripts/validate-guidance-consistency.mjs`.
