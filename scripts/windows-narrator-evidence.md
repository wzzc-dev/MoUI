# Windows Narrator L3 Evidence Runbook

Run this from the repository root on the matching Windows host. This is the
L3 gate for real Narrator spoken output on `showcase/accessibility-probe`. It
is separate from the Windows UIA L2 probe and from the NVDA L3 record:

- UIA L2 proves the native tree and actions; it is never promoted to L3.
- NVDA L3 proves NVDA's spoken output; it does not satisfy the Narrator gate.
- Narrator L3 reads `SpokenText` from the
  `Microsoft-Windows-Narrator` ETW provider (EventID 5). The ETW XML is the
  only speech source; SAPI, UIA names, screenshots, or hand-written
  transcripts are rejected.

## Prerequisites

- A live interactive Windows desktop session (`session > 0`). A session-0
  agent shell self-hosts through a one-shot Scheduled Task, as this script
  does.
- `C:\Windows\System32\Narrator.exe`, recorded with its file/product version
  and the observed process IDs.
- A passed matching-host Windows UIA L2 manifest at
  `artifacts/accessibility/windows/manifest.json`, captured at the same commit.
- The Showcase probe built at
  `_build/native/debug/build/examples/showcase/windows_skia/windows_skia.exe`.
- Caps Lock off. The capture uses Narrator scan mode (`Caps+Space`) and
  `Caps+Right/Up/Down` for linear navigation.

## Capture

The driver refreshes the UIA L2 baseline, starts an ETW trace for
`Microsoft-Windows-Narrator`, starts the Probe with
`MOUI_ACCESSIBILITY_PROBE=1 MOUI_ACCESSIBILITY_EVIDENCE=1
MOUI_FIRST_FRAME_EXIT=0`, starts Narrator, focuses the Probe button, checkbox,
slider, and text field, toggles scan mode, focuses the README tree item, probes
the grid cells, walks the remaining controls, runs Narrator find for
`Responsive grid`, invokes the dialog through `InvokePattern.Invoke`, and
stops the ETW session. `tracerpt` writes `narrator.xml`; the producer maps the
normalized `SpokenText` events to canonical Probe IDs.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts/windows-narrator-evidence.ps1 -RunId manual-review -TimeoutMs 30000
```

Use `-SkipBuild` when the binary is already current, and `-AllowDirty` only for
an explicitly non-promoting diagnostic run. A clean tracked worktree is
required for real evidence.

## Fail-Closed Producer and Validator

If Narrator, an interactive session, the ETW XML, or the UIA L2 manifest is
missing, write blocked evidence with the exact prerequisites:

```powershell
node scripts/record-windows-narrator-evidence.mjs --write-blocked
node scripts/validate-windows-narrator-evidence.mjs `
  --manifest artifacts/accessibility/windows/narrator/manifest.json `
  --check-artifacts
```

The validator rejects blocked or partial evidence when `--require-passed` is
used. A partial manifest is allowed only for a per-identifier blocked record
that carries the observed speech, the attempted navigation, the exact product
prerequisite, and an explicit boundary. The UIA L2 and NVDA records stay
separate and are never promoted.

## What A Passed or Partial Manifest Proves

A passed manifest proves that, on the recorded host and commit:

- Narrator ran in a real interactive session before and after navigation;
- every navigable canonical Probe control was announced with actual
  `SpokenText` from the ETW trace, not a synthetic transcript;
- every announced control is also present in the matching passed UIA L2 tree;
- `a11y.separator` is observed structurally and is not recorded as navigation;
- the ETW trace, ETW XML, session transcript, and UIA L2 manifest are
  hash-verified.

A partial manifest proves the same for every observed control and records the
remaining control as blocked, with no promoted L2 or substituted NVDA speech.

It does not prove exhaustive control states, keyboard-only parity, braille,
other Windows builds, or Narrator Speech Viewer screenshots. Those limits stay
in `unverifiedCapabilities`.

## Current Matching-Host Record

The matching-host run is recorded in
`artifacts/accessibility/windows/narrator/manifest.json` and summarized in the
separate `narratorScreenReaderAccessibility` block in
`checks/platforms/windows.json`. The run keeps `a11y.grid` blocked: Narrator
scan next/up/down only speaks the A1/B1 cells, and Narrator find reports that
it cannot find `Responsivegrid`; the DataGrid container is not
keyboard-focusable and has no labeled focusable wrapper. The product
prerequisite is to make `a11y.grid` or a labeled wrapper keyboard-focusable,
or expose a labeled group, so Narrator can announce the container.
