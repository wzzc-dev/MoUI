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

On `LAPTOP-9MQ4MLTN` (Windows 10.0.26300.0, x86_64) the owner-authorized
assisted run `l3-20261206c` started NVDA 2026.3 from
`C:\Program Files\NVDA\nvda_noUIAccess.exe` in interactive session 1 (PID 7284)
at implementation head `cbb0d1ca594`. It ran from
`2026-12-06T13:11:38.998Z` to `13:12:19.671Z`, refreshed the separate UIA L2
manifest, focused `a11y.button`, walked the flattened object hierarchy with
`NVDA+numpad3`, invoked the dialog through `InvokePattern.Invoke`, and recorded
the following real `speech.speech.speak` lines:

| Identifier | Action | Observed NVDA speech |
|---|---|---|
| `a11y.button` | `AutomationElement.SetFocus` | `Open probe dialog 按钮` |
| `a11y.checkbox` | `NVDA+numpad3` | `Enable feature 复选框 已选中` |
| `a11y.slider` | `NVDA+numpad3` | `Coverage 滑块 1` |
| `a11y.textfield` | `NVDA+numpad3` | `Probe text 编辑框 mobile-service-probe` |
| `a11y.tree` | `NVDA+numpad3` | `Project tree 树视图 已折叠 ，2 之 1 项` |
| `a11y.grid` | `NVDA+numpad3` | `Responsive grid 数据网格` |
| `a11y.scroll` | `NVDA+numpad3` | `Scrollable content` |
| `a11y.status` | `NVDA+numpad3` | `Actions: 0` |
| `a11y.alert` | `NVDA+numpad3` | `Probe alert` |
| `a11y.image` | `NVDA+numpad3` | `MoonBit logo 图形` |
| `a11y.dialog` | `InvokePattern.Invoke(a11y.button)` | `Probe dialog 窗口` |

`a11y.separator` was observed by NVDA as `Probe separator 分隔符` and is kept as
native structural evidence, not navigation. The Chinese role words are the
configured OneCore voice (`MSTTS_V110_zhCN_HuihuiM`); the labels are the
English Probe names. The passed manifest is
`artifacts/accessibility/windows/screenreader/manifest.json` (SHA-256
`68d5b22181a99623ccd0a1f94d0b364542f157b0eb6d7dca5c50c4afaf1130a8`); the
NVDA log (`e55c0f16be5b08d50ef013791a148e092a3b26690f36a55a7ddf705c6eef69e9`),
session transcript (`8269b6fda86c7a2710a317c32e6a7f81fef2ccb052b64b5e7ed73d2cf62143f3`),
and UIA L2 manifest (`c1c331685e8676849439e050180fee539b781782e6a70fb7537475a3603fa9bc`)
are hash-checked under gitignored `artifacts/`. This record proves the 11
navigable Probe controls and the structural separator on this host and commit
only, not Narrator, exhaustive states, keyboard-only parity, braille, or future
Windows releases.

## Blocked Evidence

The producer writes blocked evidence when the interactive session, NVDA,
debug speech logging, the UIA L2 manifest, or canonical navigation is absent.
The blocked manifest records the exact host, reader state, missing
prerequisites, command, and runbook path; it contains no navigation or spoken
output.
