# Compatibility And Ecosystem Policy

MoUI publishes the machine-readable source of truth in [`checks/compatibility-policy.json`](../checks/compatibility-policy.json) and
[`checks/component-quality.json`](../checks/component-quality.json); this page explains how package consumers use it.

## Versioning

MoUI uses SemVer for published modules in two stages. `0.x` is a preview line: `stable` means tested, documented, and
maintained by an example, not a promise of declaration survival. `1.0.0` carries the strict promise: patches are fixes/docs
only, minors add backward-compatible app APIs, and majors may change APIs, boundaries, or wire contracts.

The frozen public surface is enforced now, not at 1.0. `checks/api-freeze.json` records one canonical declaration per public
symbol in the entry package of every `stable`, `integration`, and `advanced` tier root (`moui`, its domain facades,
`moui/views`, `moui/backend`, `moui/render`, `moui/runtime`, and `moui/core` for `ViewNode`). Every PR runs
`node scripts/validate-api-freeze.mjs`; unrecorded additions, signature changes, and removals fail. Refreshing the manifest
is the approval record, and the PR diff shows the exact declarations that changed:

- additive change: allowed in a patch with the refreshed manifest and a release note naming the new API (`node scripts/validate-api-freeze.mjs --write --release-note <path>`);
- removal or signature change: requires the next minor line before `1.0.0` (`0.10.x` -> `0.11.0`) or the next major after `1.0.0`, plus a release note with a migration example (`--release <version>`);
- security or legal exception: a shorter deprecation window needs an ADR, passed as `--exception adr:docs/decisions/<file>.md`.

`checks/compatibility-policy.json` records the same reading in `versioning` and `apiFreeze`. The freeze covers module entry
packages; integration subpackages remain governed by their host contracts and the generated-interface drift gate.

## 0.11.x Line

The current synchronized line is `0.11.x`. `0.11.5` fixes the standalone `moui new` dev runner to send `Content-Type` for `.wasm`, `.js`/`.mjs`, `.css`, and `.json` static assets (issue #206, PR #207), as detailed in `docs/releases/0.11.5.md`. `0.11.4` added element-granular animation timeline damage and keyed bindings, structural/sample retained-layer revisions with transform samples, TransitionSpec-driven overlay transitions, immediate button press feedback, and the macOS AppKit external event loop with prompt input wake. `0.11.3` added capability-gated window `show`, host-supplied tray quit intent, and clipboard change subscriptions, fixed Linux tray/portal service behavior, and closed seven MoReader external-consumer gaps. `0.11.2` replaced quadratic dirty-element marking with one linear pass and added CLI renderer selection (`skia` default, `sun` opt-in). `0.11.1` normalized flattened Lucide shape paths. `0.11.0` ("Visual craft fixes and design-system trim") advanced every public module together with responsive grid, spring property animation, event-propagation controls, idle-frame presentation, a runtime render-failure boundary, and table virtualization; it is breaking for `ThemePreset`/`DesignPreset` consumers and direct `ViewEventContext`/`ViewEventResult` struct literals (migration examples in `docs/releases/0.11.0.md`). Patch details are in `docs/releases/0.11.1.md`, `docs/releases/0.11.2.md`, `docs/releases/0.11.3.md`, `docs/releases/0.11.4.md`, and `docs/releases/0.11.5.md`; `checks/compatibility-policy.json` `currentReleaseLine` is the machine-readable source of truth; the docs, module manifests, and `docs/compatibility-matrix.md` must agree with it.

## 0.10.x Line

`0.10.x` is closed: `0.10.0` ("Partial repaint observability") advanced every public module together and resolved frame damage
per draw target (`SkiaDamageReport`/`SkiaPartialRepaintReport` report requested/effective regions, fallback, target,
timings, and retention; retained raster and Metal backing accept sub-rect damage). It is additive with no boundary or
wire-contract change, and landed stale `dev_hot` artifact diagnosis, `moonc 1.0.0-rc1` baseline, and workflow-YAML parse gate.

## 0.9.x Line

`0.9.x` is closed: `0.9.0` ("Navigation surface") advanced every public module together with tree navigation targets, tab strip,
command-menu navigation/type-ahead, a keyboard-only focus ring, and compact find bar, all with defaults. `0.9.1` and `0.9.2`
used the pre-1.0 patch allowance for additive APIs — `SemanticsRole` variants (`TabList`, `Toolbar`, `MenuItem`), `inline_edit`,
`text_field`/`command_menu` options, focused-text selection, Linux context-menu fallback, drag and drop, and hot-reload seams
(`HostDriverHooks`, semantics frame adapter, renderer cache resets) — with migration notes and no boundary or wire change.

## 0.8.x Line

`0.8.x` is closed: `0.8.0` ("Markdown input surface") advanced every public module together and published the WYSIWYG markdown
input path — block/selection targets, edit history with selection snapshots, opt-in wiki links, and editor chrome — with defaults.

## 0.7.x Line

`0.7.x` is closed: `0.7.0` advanced every public module together; `0.7.1` (font candidates), `0.7.2` (asset download), and
`0.7.3` (macOS dev hot-reload) were patches with no public API, boundary, or wire-contract change.

## 0.4.0 Architecture Program

`0.4.0` is a declared breaking architecture program on the normal `0.x` minor path: the pre-1 policy permits breaking changes
when the release ships an upgrade note and migration examples (no SemVer exception is recorded). It moved the synchronized
line and every public module to `0.4.x` together and passed the external consumer gate. Synchronized-line policy (ADR 0065)
continued on `0.5.x` through `0.11.x`, each minor advancing every public module together with features recorded in
`docs/releases/0.5.0.md`, `0.6.0.md`, `0.7.md`, `0.8.0.md`, `0.9.0.md`, `0.10.0.md`, and `0.11.0.md` under `docs/releases/`.
There is no compatibility layer: moved symbols leave their old package in the same release and call sites move with them.

## Deprecation

An API deprecation records its replacement, the release where notice began, the planned removal release, and a migration
description. The default notice is at least two releases and six months. Security or legal removals may shorten notice only
with an ADR and a release note explaining the impact.

## Quality Levels

`stable` means focused tests, documentation, and a maintained consumer/example exist. `preview` means the API is public but
host coverage or behavior remains incomplete. `experimental` is diagnostic or platform-specific and carries no
product-readiness commitment. Evidence paths are validated by `node scripts/validate-ecosystem-metadata.mjs`.

## Consumer Gate

Every package change should be checked from outside the repository with:

```sh
node scripts/validate-ecosystem-metadata.mjs
node scripts/external-consumer-ci.mjs --source package --profile base
```

The gate resolves a staged package closure, rejects monorepo source paths, checks the dependency closure, and compiles/tests
an external consumer. CI runs the gate across the base, Skia, and Web profiles where the source is available. Use the
extension templates in [`docs/templates.md`](templates.md) for new controls and host services.
