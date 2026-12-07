# Linux Orca screen-reader L3 evidence

This runbook records **real GNOME Orca navigation and spoken output** for the
canonical Showcase Accessibility Probe. It is separate from the Linux AT-SPI
L2 record: L2 proves a client can query and operate the tree, while L3 requires
the screen reader's own navigation and speech. L2 is never promoted to L3.

## Hard prerequisites

All of the following must be true on the matching Linux host:

- An interactive GNOME desktop session, Wayland or X11, with GNOME Shell
  running in the same user session. A `tty`, SSH-only shell, Xvfb, or headless
  Weston session is not L3 evidence.
- GNOME Orca installed system-wide at `/usr/bin/orca` and running in that
  session. The Orca coding CLI (`~/.orca/cli/bin/orca`, `orca-remote`, or an
  `orca` agent process) is not the GNOME screen reader and must not be used.
- The `org.a11y.Bus` AT-SPI accessibility bus reachable from the Orca process.
- `speech-dispatcher` and `spd-say` installed system-wide, with a running
  speech-dispatcher service.
- A real audio output device, or a reachable PulseAudio/PipeWire server with an
  output sink, so speech-dispatcher can actually speak. A log-only or inferred
  transcript is not sufficient.
- A separately recorded, passed Linux AT-SPI L2 manifest at the **same commit,
  host, OS, and architecture** as the L3 session. The L2 record remains
  `level=L2` and is not rewritten or promoted.
- Explicit owner authorization for the session and an operator who records the
  navigation commands and heard speech.

If any prerequisite is unavailable, record blocked evidence with
`--write-blocked`; do not fabricate navigation, spoken output, timestamps, or
speech logs.

## Record status and blocked evidence

Run these on the matching host. The producer never launches or controls Orca or
speech-dispatcher.

```sh
node scripts/record-linux-orca-evidence.mjs --status
node scripts/record-linux-orca-evidence.mjs --write-blocked
node scripts/validate-linux-orca-evidence.mjs \
  --manifest artifacts/accessibility/linux/orca-full/manifest.json
```

Blocked evidence must list exact missing prerequisites and fails closed when
the gate uses `--require-passed`.

## Begin and finalize a real session

Start Orca through the GNOME desktop's normal assistive-technology path, then
run:

```sh
node scripts/record-linux-orca-evidence.mjs --begin-session \
  --session artifacts/accessibility/linux/orca-full/session.json \
  --authorized-by "<owner name>" \
  --session-mode owner-authorized-assisted \
  --l2-manifest artifacts/accessibility/linux/manifest.json \
  --l2-probe artifacts/accessibility/linux/probe.json
```

Owner-authorized assisted mode permits ordinary keyboard chords and an operator
driving the live session; it does not permit automating Orca controls. The
record must therefore keep `automationUsed=true`, `keyboardShortcutsSent=true`,
and `screenReaderControlAutomationUsed=false`.

With Orca speaking in the live session, navigate the Probe with ordinary Orca
keyboard commands. For every one of the 11 navigable Probe controls, record:

- the exact Orca command and observed AT-SPI focus path;
- the canonical `a11y.*` identifier and native role;
- the speech heard or captured after that navigation event.

Record the observations in `session.json` under `observations.navigation` and
`observations.spokenOutput`. Each navigation event must include:

```json
{
  "sequence": 1,
  "at": "<ISO timestamp inside the session>",
  "identifier": "a11y.button",
  "action": "<observed Orca action>",
  "screenReaderCommand": "<exact key chord>",
  "focusTraversal": "probe window -> a11y.button",
  "focusedNode": {"identifier": "a11y.button", "role": "button"},
  "observedBy": "orca",
  "readerPid": 1234,
  "result": "observed"
}
```

Each spoken observation must reference the navigation sequence, contain the
actual heard or recorded text, use an accepted source, and be ordered:

```json
{
  "sequence": 1,
  "navigationSequence": 1,
  "at": "<ISO timestamp after navigation>",
  "text": "<actual spoken text, not a placeholder>",
  "source": "recorded-audio",
  "result": "observed"
}
```

Set `observations.operatorAttestation` to a short factual statement of what was
observed. Provide a hash-checked audio recording for
`listened-and-transcribed` / `audio-recording-transcript`, or a
speech-dispatcher/Orca speech log for the log methods. `a11y.separator` is
structural evidence copied from the L2 probe tree; it is not a navigation
event.

For a VM-backed matching host, launch the producer from a terminal inside the
GNOME user session, not from SSH. A VNC display exported from QEMU is an
acceptable operator display when GNOME Shell is running, but record
`physicalDisplay=false` and keep `ssh=false`, `interactive=true`, and
`headless=false`. A headless Weston/Xvfb session never satisfies this lane.

Orca may buffer its debug speech output until another keyboard event arrives.
A capture helper may send a standalone neutral `Shift` every few seconds to
flush the log without moving focus; this is not a navigation command and must
not be recorded as one. Match live status text such as `Actions: \d+` rather
than reusing the L2 post-action count. Every recorded command, focus path,
timestamp, and spoken string must come from the observed session; never
synthesize or infer any of them.

When the Showcase binary is built on the host and copied into the guest with
`--skip-build`, the L2 manifest records `build.log=skipped`. Keep the real build
log beside the artifacts and record its commit, exact build command, binary
sha256, and log sha256 in the evidence summary before claiming provenance; do
not present the skipped placeholder as build evidence.

Then finalize and validate:

```sh
node scripts/record-linux-orca-evidence.mjs --finalize \
  --session artifacts/accessibility/linux/orca-full/session.json
node scripts/validate-linux-orca-evidence.mjs \
  --manifest artifacts/accessibility/linux/orca-full/manifest.json \
  --require-passed
```

Both records stay under gitignored `artifacts/`. L2 artifacts remain
`artifacts/accessibility/linux/manifest.json` and `probe.json`; L3 artifacts
stay under `artifacts/accessibility/linux/orca-full/`.

## Fail-closed boundaries

- The producer does not launch, toggle, or automate Orca or speech-dispatcher.
- A headless Weston, Xvfb, SSH tty, or unobservable display is never L3.
- Missing Orca, speech-dispatcher, audio output, AT-SPI, matching L2, or a real
  transcript produces `result=blocked`, not a partial pass.
- A blocked manifest cannot pass the release gate with `--require-passed`.
