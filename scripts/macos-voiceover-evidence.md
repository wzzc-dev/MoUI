# macOS VoiceOver L3 Evidence Runbook

Run this file from the repository root. It is kept beside the recorder scripts
so the executable producer and the operator instructions stay together.

This is the matching-host manual gate for macOS screen-reader evidence. It is
separate from the macOS AX L2 probe: L2 proves that the native AX tree and
actions work, while L3 proves that VoiceOver actually navigated the Showcase
Accessibility Probe and produced spoken output. L2 evidence is never promoted
to L3.

The producer never launches, enables, disables, or sends shortcuts to
VoiceOver. It only observes an already-running VoiceOver process. Starting a
screen reader can disrupt the desktop session, so the owner must explicitly
start it and explicitly authorize the evidence session.

## Prerequisites

- A live macOS desktop session with `/System/Library/CoreServices/VoiceOver.app`.
- Accessibility permission for the terminal or agent host that runs the
  recorder. This is checked with `AXIsProcessTrusted()` and without prompting.
- A passing matching-host AX L2 manifest, normally
  `artifacts/accessibility/macos/manifest.json`.
- Every canonical Probe ID classified as navigable or structural in
  `checks/accessibility-probe.json`; currently 11 navigable plus `a11y.separator`.
- VoiceOver already running. This runbook does not start it.
- Explicit owner authorization, passed as `--authorized-by`.
- The Showcase Accessibility Probe running in a real macOS window. The L3
  session is over `showcase/accessibility-probe`, not another Showcase route.

## 1. Record the separate AX L2 baseline

```sh
node scripts/record-macos-accessibility-evidence.mjs --timeout-ms 45000 --require-passed
node scripts/validate-accessibility-foundation.mjs \
  --evidence artifacts/accessibility/macos/manifest.json \
  --require-native-client
```

This launches and closes its own Showcase probe. It records native AX queries,
actions, runtime receipts, focus, and announcements. It is L2 only.

## 2. Start the probe window

```sh
moon build examples/showcase/macos_skia --target native
MOUI_ACCESSIBILITY_PROBE=1 MOUI_ACCESSIBILITY_EVIDENCE=1 MOUI_FIRST_FRAME_EXIT=0 \
  _build/native/debug/build/examples/showcase/macos_skia/macos_skia.exe
```

Leave the window open. Only the owner starts VoiceOver; do not automate that
step.

## 3. Check the host before recording

```sh
node scripts/record-macos-voiceover-evidence.mjs --status
```

The JSON reports `accessibilityTrusted`, whether VoiceOver is running, its PID,
version, and the exact host/OS/architecture. If VoiceOver is not running, stop
here. The fail-closed command below writes a blocked manifest with the missing
prerequisites and does not fabricate a session:

```sh
node scripts/record-macos-voiceover-evidence.mjs --write-blocked
```

## 4. Begin the authorized session

After the owner has started VoiceOver and authorized this run:

```sh
node scripts/record-macos-voiceover-evidence.mjs --begin-session \
  --session artifacts/accessibility/macos/voiceover/session.json \
  --l2-manifest artifacts/accessibility/macos/manifest.json \
  --authorized-by "Owner name"
```

This writes `session.json`, `status-start.json`, and an empty observation
section; it does not start VoiceOver or synthesize observations.

## 4b. Owner-authorized assisted capture

With explicit owner authorization for keyboard automation and caption capture:

```sh
node scripts/capture-macos-voiceover-session.mjs --authorized-by zc --session artifacts/accessibility/macos/voiceover-full/session.json --l2-manifest artifacts/accessibility/macos/manifest.json --force
```

It sends ordinary `VO` shortcuts without launching/toggling VoiceOver, OCRs its
own caption window, uses real `AXPress`/`AXCancel`, and verifies the separator.

## 5. Navigate with VoiceOver and transcribe what was heard

Use the real VoiceOver session to navigate the probe. Five distinct targets are
no longer sufficient: a passed manifest must cover every ID in
`screenReaderCoverage.navigable` (currently 11), with matching speech for each,
plus structural evidence for `a11y.separator`; `Control+Option` is `VO`.

Edit `session.json` while VoiceOver is still running. Fill the
`observations` object with the exact timestamps, actions, identifiers, and
spoken text that were heard. Do not copy expected labels from the source code
or use placeholder spoken text.

```json
{
  "observations": {
    "startedAt": "2026-12-05T15:30:00.000Z",
    "endedAt": "2026-12-05T15:35:00.000Z",
    "recordedBy": "Owner name",
    "transcriptionMethod": "listened-and-transcribed",
    "navigation": [
      {
        "sequence": 1,
        "at": "2026-12-05T15:30:05.000Z",
        "action": "VO+Right",
        "identifier": "a11y.button",
        "role": "button",
        "focusTraversal": "probe window -> a11y.button",
        "result": "observed"
      }
    ],
    "spokenOutput": [
      {
        "sequence": 1,
        "navigationSequence": 1,
        "at": "2026-12-05T15:30:05.200Z",
        "text": "The exact phrase VoiceOver spoke",
        "source": "listened",
        "result": "observed"
      }
    ]
  }
}
```

`transcriptionMethod` is one of `listened-and-transcribed`,
`audio-recording-transcript`, or `voiceover-speech-log`. If an audio recording
exists, keep it under `artifacts/accessibility/macos/voiceover/` and mention it
in the session notes; the current helper records transcript evidence even when
no audio file is available.

Every navigation event must use a stable `a11y.*` identifier from
`checks/accessibility-probe.json`. Every navigation sequence needs at least one
spoken-output observation with `result: "observed"`. Failed observations may be
recorded in notes, but they cannot satisfy L3.

## 6. Finalize and validate

Keep the same VoiceOver process running, then:

```sh
node scripts/record-macos-voiceover-evidence.mjs --finalize \
  --session artifacts/accessibility/macos/voiceover-full/session.json
node scripts/validate-accessibility-foundation.mjs \
  --evidence artifacts/accessibility/macos/voiceover-full/manifest.json \
  --require-screen-reader
```

Finalization rechecks the host, commit, L2 manifest, Accessibility permission,
and the same VoiceOver PID. It hashes the transcript, status snapshots, and L2
manifest. It writes a passed L3 manifest only when all checks succeed; otherwise
it writes a `blocked` manifest and exits nonzero.

## What A Passed L3 Manifest Proves

A passed macOS L3 manifest proves that, on the recorded host and commit:

- VoiceOver was running before and after the transcribed session;
- the operator was explicitly authorized and transcribed actual spoken output;
- every navigable canonical Probe control was observed with matching spoken
  output, and every structural control was verified in the native AX tree;
- every navigation identifier exists in the matching passed AX L2 tree;
- the transcript, session status snapshots, and L2 manifest artifacts are
  present and hash-verified.

It does not prove every VoiceOver command, every control state, or all future
macOS releases. The plan records those limits explicitly. A blocked manifest
proves only that the matching prerequisites above were absent at the recorded
host and time.

## Current Matching-Host Record (2026-12-05)

On `zcdeMac-mini.local` (macOS 26.3 build `25D125`, arm64), operator `zc`
completed an owner-authorized assisted VoiceOver 10 build `993` session at
implementation head `352b2c2cb` with VoiceOver PID `75332`. The session ran
from `2026-12-05T14:40:03Z` to `14:40:20Z` and passed
`validate-accessibility-foundation.mjs --require-screen-reader` with 11
navigation/speech events and one structural separator observation:

| Identifier | Action | Observed speech caption |
|---|---|---|
| `a11y.button` | `VO+Left` | `Open probe dialog，已折叠，button` |
| `a11y.checkbox` | `VO+Right` | `Enable feature，已勾选，checkbox` |
| `a11y.slider` | `VO+Right` | `66 percent, Coverage，已折叠，slider` |
| `a11y.textfield` | `VO+Right` | `mobile-service-probe，在文本的开头插入的内容。，Probe text, text field` |
| `a11y.tree` | `VO+Right` | `空的 已折叠，表格` |
| `a11y.grid` | `VO+Right` | `Responsive grid，已折叠，grid,1行，2列` |
| `a11y.scroll` | `VO+Right` | `Scrollable content` |
| `a11y.status` | `VO+Right` | `Actions:0` |
| `a11y.alert` | `VO+Right` | `Probe alert` |
| `a11y.image` | `VO+Right` | `MoonBit logo,image` |
| `a11y.dialog` | `AXPress a11y.button` | `Probe dialog Dialog body, Probe dialog Dismiss Dialog body Done，已折叠，group` |

The raw OCR text includes a leading caption-window close glyph (`×`/`X`), omitted
from the table. `a11y.separator` was confirmed as native `AXSplitter` with label
`Probe separator` and is deliberately not recorded as navigation.

The passed manifest is
`artifacts/accessibility/macos/voiceover-full/manifest.json`. The transcript
`session.json`, status snapshots, caption screenshots, and L2 manifest are
hash-checked under gitignored `artifacts/`. This record proves the 11 navigable
Probe controls and the structural separator on this matching host only, not
exhaustive screen-reader coverage, every state, menu/dialog parity, or future
releases. The producer did not launch or toggle VoiceOver; after owner
authorization the assistant sent ordinary `VO` shortcuts and captured
VoiceOver's own captions.

## Blocked Evidence

The current producer writes blocked evidence when macOS, Accessibility
permission, VoiceOver, a passing L2 manifest, owner authorization, or a real
transcript is missing. The blocked manifest keeps `level: "L3"`,
`screenReader: "VoiceOver"`, `result: "blocked"`, empty navigation/spoken
arrays, the exact host and prerequisite list, and the manual command. The
screen-reader validator rejects it because it is not a passed transcript.
