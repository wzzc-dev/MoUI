# Windows Screen-Reader L3 Evidence Runbook

Run this from the repository root on the matching Windows host. This is the
L3 gate for real NVDA spoken output on `showcase/accessibility-probe`. It is
separate from the Windows UIA L2 probe in `checks/platforms/windows.json`:
L2 proves that the UIA tree and actions work, L3 proves that NVDA navigated
the Probe and actually spoke each navigable canonical control. L2 data is
never promoted to L3, and SAPI, a UIA text dump, or a hand-written transcript
never satisfy this gate.

## Prerequisites

- A live interactive Windows desktop session (`session > 0`). A session-0
  agent shell must self-host through a one-shot Scheduled Task, as this
  script does.
- NVDA installed at `C:\Program Files\NVDA`; the capture uses
  `nvda_noUIAccess.exe`, which is the same NVDA screen reader with debug
  logging enabled. Record the product version, install path, PID, and log.
- A passed matching-host Windows UIA L2 manifest at
  `artifacts/accessibility/windows/manifest.json`, captured at the same commit.
- The Showcase probe built at
  `_build/native/debug/build/examples/showcase/windows_skia/windows_skia.exe`.
- NumLock off. NVDA's desktop object-navigation gesture is `NVDA+numpad3`;
  with NumLock on the same physical key is a different gesture.

## Capture

The driver refreshes the UIA L2 baseline, starts the Probe with
`MOUI_ACCESSIBILITY_PROBE=1 MOUI_ACCESSIBILITY_EVIDENCE=1
MOUI_FIRST_FRAME_EXIT=0`, starts NVDA with `-l 10 -f <run>\nvda.log -m -d`,
focuses `a11y.button`, walks the flattened object hierarchy with
`NVDA+numpad3`, invokes the dialog through `InvokePattern.Invoke`, and records
the `Speaking [...]` lines NVDA emits. It then writes `session.json`, calls the
producer, and validates with `--require-passed`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts/windows-screenreader-evidence.ps1 -RunId manual-review -TimeoutMs 30000
```

Use `-SkipBuild` when the binary is already current, and `-AllowDirty` only for
an explicitly non-promoting diagnostic run. A clean tracked worktree is
required for passed evidence.

## Fail-Closed Producer

If NVDA, an interactive session, the speech log, or the UIA L2 manifest is
missing, write blocked evidence with the exact prerequisites:

```powershell
node scripts/record-windows-screenreader-evidence.mjs --write-blocked
node scripts/validate-windows-screenreader-evidence.mjs `
  --manifest artifacts/accessibility/windows/screenreader/manifest.json
```

Blocked manifests keep `level: "L3"`, `screenReader: "NVDA"`,
`result: "blocked"`, empty navigation and spoken arrays, the observed host,
reader state, and the missing prerequisite list. The validator rejects them
when `--require-passed` is used, so the gate never promotes L2 or synthetic
data.

## What A Passed L3 Manifest Proves

A passed manifest proves that, on the recorded host and commit:

- NVDA ran in a real interactive session before and after navigation;
- the captured `Speaking` log lines are the actual spoken output, one per
  navigable canonical Probe control, with non-placeholder text that contains
  the announced label or role;
- every navigable ID is also present in the matching passed UIA L2 tree;
- `a11y.separator` is observed structurally from the native tree and is not
  recorded as navigation;
- the NVDA log, session transcript, and UIA L2 manifest are hash-verified.

It does not prove Narrator coverage, NVDA Speech Viewer screenshots, exhaustive
control states, keyboard-only parity, braille, or future Windows builds. Those
limits stay in `unverifiedCapabilities`.

## Current Matching-Host Record

Pending the real capture run. The table and hashes are added in the evidence
commit, not fabricated here.

## Blocked Evidence

The producer writes blocked evidence when the interactive session, NVDA,
debug speech logging, the UIA L2 manifest, or canonical navigation is absent.
The blocked manifest records the exact host, reader state, missing
prerequisites, command, and runbook path; it contains no navigation or spoken
output.
