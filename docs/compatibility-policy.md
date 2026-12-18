# Compatibility And Ecosystem Policy

MoUI publishes the machine-readable source of truth in
[`checks/compatibility-policy.json`](../checks/compatibility-policy.json) and
[`checks/component-quality.json`](../checks/component-quality.json). This page
explains how package consumers should use it.

## Versioning

MoUI uses SemVer for published modules, in two stages. `0.x` is a preview line:
`stable` below means tested, documented, and maintained by an example, not a
promise that any declaration survives any release. `1.0.0` is the first line
that carries the strict promise: patch releases contain fixes and docs only,
minor releases add backward-compatible app APIs, and major releases may change
public APIs, package boundaries, or host wire contracts.

The frozen public surface is enforced now, not at 1.0.
`checks/api-freeze.json` records one canonical declaration per public symbol in
the entry package of every `stable`, `integration`, and `advanced` tier root:
`moui`, the domain facades, `moui/views`, `moui/backend`, `moui/render`,
`moui/runtime`, and `moui/core` for `ViewNode`. Every PR runs
`node scripts/validate-api-freeze.mjs`; an unrecorded addition, signature
change, or removal fails. Refreshing the manifest is the approval record, and
the PR diff shows the exact declarations that changed:

- additive change: allowed in a patch, with the refreshed manifest and a
  release note that names the new API
  (`node scripts/validate-api-freeze.mjs --write --release-note <path>`);
- removal or signature change: requires the next minor line before `1.0.0`
  (`0.10.x` -> `0.11.0`) or the next major after `1.0.0`, plus a release note
  with a migration example (`--release <version>`);
- security or legal exception: a shorter deprecation window needs an ADR,
  passed as `--exception adr:docs/decisions/<file>.md`.

`checks/compatibility-policy.json` records the same reading in `versioning`
and `apiFreeze`. The freeze covers module entry packages; integration
subpackages remain governed by their host contracts and the generated-interface
drift gate.

## 0.11.x Line

The current synchronized line is `0.11.x`. `0.11.2` is a patch release that
replaces the quadratic dirty-element marking with one linear post-order pass,
so large conversations no longer stall frames, and adds the CLI renderer
selection axis (`skia` default, `sun` opt-in) named in
`docs/releases/0.11.2.md`; it is additive for existing call sites and keeps the
`0.11.0` API and package boundaries. `0.11.1` normalized flattened Lucide
shape paths. `0.11.0` ("Visual craft fixes and design-system trim") advances
every public module together with responsive grid, spring property animation,
event-propagation controls, idle-frame presentation, a runtime render-failure
boundary, and table virtualization. It is breaking for
`ThemePreset`/`DesignPreset` consumers and for direct
`ViewEventContext`/`ViewEventResult` struct literals; migration examples are in
`docs/releases/0.11.0.md`. The patch details are in
`docs/releases/0.11.1.md` and `docs/releases/0.11.2.md`.
`checks/compatibility-policy.json` `currentReleaseLine` is the machine-readable
source of truth; the docs, module manifests, and `docs/compatibility-matrix.md`
must agree with it.

## 0.10.x Line

`0.10.x` is closed: `0.10.0` ("Partial repaint
observability") advances every public module together and resolves frame
damage per draw target: the retained raster surface and the Metal persistent
backing accept sub-rect damage after their first full draw, and the new
`SkiaDamageReport`/`SkiaPartialRepaintReport` expose the requested and
effective region, fallback reason, draw target, timings, and retention. The
public surface is additive — no existing symbol is removed or renamed, no new
parameter is introduced, and no package boundary or host wire contract
changes. The release also lands the stale `dev_hot` artifact diagnosis, the
`moonc 1.0.0-rc1` toolchain baseline, and the workflow-YAML parse gate.
`checks/compatibility-policy.json` `currentReleaseLine` is the machine-readable
source of truth; the docs, module manifests, and `docs/compatibility-matrix.md`
must agree with it.

## 0.9.x Line

`0.9.x` is closed: `0.9.0` ("Navigation surface") advanced every public module
together with the keyboard and pointer surface a workbench shell needs — tree
navigation targets, the tab strip, command-menu navigation and type-ahead, a
keyboard-only focus ring, and a compact find bar. Every new parameter carried
a default, no enum gained a variant, and nothing existing changed.

`0.9.1` uses the line-level pre-1.0 allowance above for the first time: it is a
patch that adds public API — the `SemanticsRole` variants `TabList`,
`Toolbar`, and `MenuItem`, the `inline_edit` control, `on_cancel?`/`key?` on
`text_field`, `on_select_command?` on `command_menu`, focused-text selection
(`select_focused_text_all`, `place_focused_text_caret`,
`set_focused_text_selection`), and the Linux view-level context-menu fallback.
No package boundary and no host wire contract changes, and the release ships
its own `0.9.1` release note with the upgrade note and migration examples the
policy requires.

`0.9.2` uses the same allowance for the declarative in-app drag and drop
surface, the hot-reload host seams (`HostDriverHooks`, the semantics frame
adapter, the renderer cache-reset calls), and the optional parameters those
additions introduce; its release note carries the upgrade note.

## 0.8.x Line

`0.8.x` is closed: `0.8.0` ("Markdown input surface") advanced every public
module together and published the WYSIWYG markdown input path the first-party
apps had duplicated — block and selection targets, edit history with selection
snapshots, opt-in wiki links, and editor chrome — with defaults throughout.

## 0.7.x Line

`0.7.x` is closed: `0.7.0` advanced every public module together, and `0.7.1`
(font candidates), `0.7.2` (asset download), `0.7.3` (macOS dev hot-reload)
were patches with no public API, package boundary, or wire-contract change.

## 0.4.0 Architecture Program

`0.4.0` is a declared breaking architecture program on the normal `0.x` minor
path: the pre-1 policy permits breaking changes when the release ships an
upgrade note and migration examples. No SemVer exception is recorded for this
program. The release still moves the synchronized line and every public module
to `0.4.x` together, and it still passes the external consumer gate. The
synchronized-line policy (ADR 0065) continued on the `0.5.x` line, then the
`0.6.x` line, the `0.7.x` line, the `0.8.x` line, the `0.9.x` line, and now
the `0.10.x` line, and now the `0.11.x` line: each minor advances every public
module together with the
features recorded in `docs/releases/0.5.0.md`, `docs/releases/0.6.0.md`,
`docs/releases/0.7.md`, `docs/releases/0.8.0.md`, `docs/releases/0.9.0.md`,
`docs/releases/0.10.0.md`, and `docs/releases/0.11.0.md`.

The program does not keep a compatibility layer. Moved public symbols are
removed from their old package in the same release; in-tree call sites and the
external consumer fixture move with them.

## Deprecation

An API deprecation records its replacement, the release where the notice began,
the planned removal release, and a migration description. The default notice is
at least two releases and six months. Security or legal removals may shorten the
window only with an ADR and a release note explaining the impact.

## Quality Levels

`stable` means focused tests, documentation, and a maintained consumer/example
exist. `preview` means the API is public but host coverage or behavior remains
incomplete. `experimental` is diagnostic or platform-specific and carries no
product-readiness commitment. Evidence paths are validated by
`node scripts/validate-ecosystem-metadata.mjs`.

## Consumer Gate

Every package change should be checked from outside the repository with:

```sh
node scripts/validate-ecosystem-metadata.mjs
node scripts/external-consumer-ci.mjs --source package --profile base
```

The gate resolves a staged package closure, rejects monorepo source paths,
checks the dependency closure, and compiles/tests an external consumer. CI runs
the gate across the base, Skia, and Web profiles where the source is available.
Use the extension templates in [`docs/templates.md`](templates.md) for new
controls and host services.
