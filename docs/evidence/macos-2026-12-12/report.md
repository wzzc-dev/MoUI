# macOS / iOS evidence and Skia baseline — 2026-12-12 (Mac mini)

This report records a matching-host macOS run on a physical Mac mini and the
physical-iOS availability check from the same host. It deliberately separates
observed facts from capability status: no simulator output is presented as
physical-device evidence, and no capability row is promoted by this report
alone.

## Host and source

| Item | Value |
|---|---|
| Host | `zcdeMac-mini.local` (Darwin `25.3.0`, arm64) |
| Machine | `Mac16,10`, Apple M4 (10-core GPU), 16 GB |
| OS | macOS `26.3` build `25D125` |
| Display | 3840x2160 physical, 1920x1080 UI @100 Hz, main display |
| Xcode | `26.3` (build `17C529`) |
| Moon | `0.1.20261126` (`ccd306a`) |
| Skia provider | release commit `6d73578a36506d10bc044e920cc71037982e481d`, static arm64 |
| Source base | `origin/main` at `3f4ccdd4a` (merge of PR #109) |

PR #109 (`6a3426a1e`, skip clean idle frames and lock paragraph cache bounds)
is already in `origin/main` at `3f4ccdd4a`. The pre-PR comparison used its
parent `fa63006fd` (`chore: retire MoUI p5 addon (#108)`).

## macOS platform evidence

Command:

```sh
sh scripts/macos-platform-evidence.sh \
  --log-dir artifacts/platform-evidence/macos-macmini-2026-12-12 \
  --run-showcase-smoke --run-ime-smoke
```

Result: **passed**. The real Showcase window was built and presented on the
host's WindowServer/Metal surface; the IME fixture ran on the same host.

| Check | Result | Evidence |
|---|---|---|
| Showcase build (`examples/showcase/macos_skia`, static release Skia) | passed | `logs/preflight.txt` |
| Window first frame | passed; exit 0 | `logs/showcase-first-frame.txt` |
| Live Skia route | `presenter_route=skia-hybrid; surface_route=metal-gpu; surface_gpu=true; gpu_context=available; present_kind=host-gpu-surface; dimensions=2200x1360` | `logs/route-verification.txt` |
| Route marker verifier | passed; exactly one post-present marker | `logs/route-verification.txt` |
| IME preedit/commit runtime markers | passed 8/8, `app=text-input-fixture`, `NSTextInputClient` | `logs/ime-fixture.txt` |
| Summary | `showcase_exit_status=0`, `showcase_first_frame_status=passed`, `showcase_route_status=passed`, `ime_runtime_markers=passed` | `logs/summary.txt` |

The first-frame screenshot is `screenshots/showcase-window.png`. The renderer
route marker is emitted from live renderer state after a successful present,
not from provider preference or the app entrypoint. The IME fixture covers
candidate anchor, surrounding text, composition visual (preedit underline and
selection), commit/delete, cursor update, scroll anchor, scale/DPR anchor, and
resize anchor.

### P5 desktop services probe

The P5 probe package is `moui_tests/tester/macos_p5_l3` from PR #110
(https://github.com/wzzc-dev/MoUI/pull/110). It is a native probe with a real
window and the same Skia route marker; it is not merged into `main` by the
evidence branch.

Build recipe:

```sh
eval "$(bash moui_skia/scripts/fetch-release-skia.sh \
  --platform macos --arch auto --config Release --link-mode static --print-env 2>/dev/null)"
export MOUI_SKIA_PLATFORM=macos
export MOUI_SKIA_LINK_MODE=static
export MOUI_SKIA_STUB_MODE=build
export MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM=1
moon build moui_tests/tester/macos_p5_l3 --target native
```

Binary:

```sh
_build/native/debug/build/wzzc-dev/moui_tests/tester/macos_p5_l3/macos_p5_l3.exe
```

Each probe mode is selected with `MOUI_P5_MODE=<mode>` and exits after its
service callbacks. Dialog modes wait for user selection or Escape.

| Capability | Observed on this host | Capability record | Difference / blocker |
|---|---|---|---|
| `clipboard` | Text write/read OK; image read initially `unavailable` because the clipboard had no image; 1x1 PNG write OK (69 bytes); image read-after-write OK (69 bytes, `application/octet-stream`); text restored. External `pbpaste` confirmed the token. | `checks/desktop-capabilities.json`: `planned`; `docs/desktop-services.md`: `planned` | Matching-host text+image round-trip evidence now exists, but the row is not promoted here; promotion needs a separate metadata/code change. |
| `file_dialog` (Open) | Native NSOpenPanel appeared; `MOUI_P5_FILE_DIALOG_OPEN_OK path=/private/tmp/p5-open-proof.txt`. | `planned` | Presentation **and** selection round-trip observed. Promotion candidate, not promoted here. |
| `file_dialog` (Save) | Native NSSavePanel appeared; `MOUI_P5_FILE_DIALOG_SAVE_OK path=/private/tmp/p5-save-proof.txt`. | `planned` | Selection round-trip observed. Save records the selected path; file creation is not claimed. |
| `file_dialog` (PickDirectory) | Native directory picker appeared; `MOUI_P5_FILE_DIALOG_DIRECTORY_OK path=/private/tmp`. | `planned` | Selection round-trip observed. |
| `system_menu` | Real menu-bar item `P5Probe` installed (`MOUI_P5_SYSTEM_MENU_INSTALL_OK`). System Events read `["P5 Menu Action"]`, clicked it, and a screenshot shows the item highlighted. | `planned` | Native install and AX click observed; the probe does not print the app command dispatch, so activation/dispatch is not claimed. |
| `system_volume` | `system-volume.get` returned `code=unavailable message=macOS platform channel operation is not implemented: system-volume.get`. | `planned` | No macOS native volume handler; precise blocker. |
| `display_info` | `display.list` returned `code=unavailable message=macOS platform channel operation is not implemented: display.list`. | `planned` | No macOS native display enumeration handler; precise blocker. |
| `power_management` | `power.status` and `power.set-sleep-inhibited` both returned `not implemented`. | `planned` | No macOS native power handler; precise blocker. |
| `notifications` | Probe binary returned `macOS notifications require an app bundle; use \`moui run macos\` or \`moui package macos\``. | `degraded` (already recorded) | P5 probe is unbundled and cannot exercise the notification API. Existing bundled-app evidence remains permission-denied; no new L3 claim. |

P5 raw logs are under `p5/`; screenshots are
`screenshots/file-dialog-open.png` and `screenshots/system-menu-open.png`.

Dialog selection was reproduced by activating the probe process, pressing
`Cmd+Shift+G`, setting the sheet path, and pressing Return twice:

```text
MOUI_P5_FILE_DIALOG_OPEN_OK path=/private/tmp/p5-open-proof.txt
MOUI_P5_FILE_DIALOG_SAVE_OK path=/private/tmp/p5-save-proof.txt
MOUI_P5_FILE_DIALOG_DIRECTORY_OK path=/private/tmp
```

The save-panel round-trip initially produced the malformed path
`/private/tmp/:tmp:p5-save-proof.txt` when `MOUI_P5_SAVE_PATH` contained a
slash. Using a basename (`p5-save-proof.txt`) with the folder chosen through
the native sheet produced the correct path above. This is a probe-input
limitation, not presented as a product failure.

## Physical iOS check

Commands:

```sh
xcrun devicectl list devices --json-output artifacts/platform-evidence/macos-macmini-2026-12-12/ios/devices.json --log-output artifacts/platform-evidence/macos-macmini-2026-12-12/ios/devicectl.log
xcrun xcdevice list
security find-identity -v -p codesigning
```

Observed:

- `devicectl` sees `zc的iPhone`, identifier
  `D008FD1C-6A08-51B9-9355-7AFB76E39D4A`, model `iPhone Air (iPhone18,4)`,
  with state `unavailable`.
- `xcdevice` sees `zc的iPhone`
  (`00008150-001E43AE2688401C`) with `available=False` for
  `com.apple.platform.iphoneos`; the Mac destination is available.
- `security find-identity -v -p codesigning` returns `0 valid identities found`,
  and no provisioning profile is installed for this account.

Conclusion: **physical iPhone R6 and VoiceOver evidence is blocked**. The
device is not connected/available (CoreDevice tunnel is unavailable), and the
host has no signing identity or provisioning profile. No simulator evidence is
substituted. Raw outputs: `ios/devices.txt`, `ios/xcdevice-summary.txt`,
`ios/codesigning.txt`, `ios/devices.json`, `ios/xcdevice.json`.

`checks/platforms/ios.json` already records this blocked state; this run adds a
fresh timestamped host check and does not change the record.

## Skia memory and frame-time baseline

### Build and run

Both current `main` and pre-#109 `fa63006fd` were built with the same release
Skia provider and static link mode:

```sh
eval "$(bash moui_skia/scripts/fetch-release-skia.sh \
  --platform macos --arch auto --config Release --link-mode static --print-env 2>/dev/null)"
export MOUI_SKIA_PLATFORM=macos
export MOUI_SKIA_LINK_MODE=static
export MOUI_SKIA_STUB_MODE=build
export MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM=1
moon build examples/showcase/macos_skia --target native
moon build moui_tests/tester/macos_skia_drag_smoke --target native
```

Binaries:

```text
_build/native/debug/build/examples/showcase/macos_skia/macos_skia.exe
_build/native/debug/build/wzzc-dev/moui_tests/tester/macos_skia_drag_smoke/macos_skia_drag_smoke.exe
```

The drag smoke uses
`MacosHostSmokeOptions::new(slider_drag_smoke=true)` and reports 40 presented
frames of a synthetic slider drag. It is a present-to-present cadence probe,
not pointer-to-present latency.

### Idle RSS

Showcase was started with `MOUI_FRAME_LOG=1`, left idle for 30 seconds, and
sampled with `ps -o pid,rss,%cpu,time` every 0.5 seconds. The synchronous
`.run()` path emitted no frame-log lines, so no idle frame-time claim is made
from these runs.

| Build | Peak RSS | Steady-state RSS | Final sample | Notes |
|---|---:|---:|---:|---|
| current `main` (`3f4ccdd4a`) | 114,464 KB (111.8 MiB) | 100,048 KB median of last 10 samples (97.7 MiB) | 95,408 KB (93.2 MiB) | CPU 0.0% in steady samples; startup/GC bursts only |
| pre-#109 (`fa63006fd`) | 114,592 KB (111.9 MiB) | 112,464 KB (109.8 MiB) | 112,464 KB (109.8 MiB) | CPU 0.0% in steady samples |

Observed delta at the end of the idle window: **~17.1 MB lower RSS** on current
`main` than pre-#109. Peak RSS is essentially unchanged (about 128 KB apart).
This is consistent with #109 reducing retained paragraph/cache memory during
clean idle frames; it is a single 30-second observation, not a long-soak claim.
Raw samples: `perf/current-main-idle-rss.txt`,
`perf/pre109-idle-rss.txt` and `perf/raw/*/rss.txt`.

### Synthetic slider-drag frame times

Five valid runs per build; two additional current-main attempts were killed by
the local wrapper timeout and are not counted.

| Build | Runs | p50 (ms) | p95 (ms) | max (ms) | fps | maxRSS |
|---|---:|---|---|---|---|---:|
| current `main` | 5 | 16.56–17.44 | 22.34–24.97 | 23.60–28.40 | 55.67–56.98 | 144.8–145.4 MB |
| pre-#109 | 5 | 16.55–17.52 | 21.09–26.13 | 21.79–33.46 | 54.59–57.56 | 145.1–146.0 MB |

Both builds present at roughly vsync (`p50` ≈ 16.7 ms) on the 100 Hz display;
the drag smoke reports about 56–57 fps because it measures the synthetic
40-frame sequence and present cadence, not a pointer-event timestamp. #109 does
not show a material drag-frame-time improvement in this sample; its visible
effect is the idle RSS reduction above.

Caveat: the host was shared with other agent/CI-like work during the run, and
two current-main attempts timed out before printing a summary. Only completed
runs are included. Raw per-run logs and `/usr/bin/time -l` outputs are under
`perf/raw/current-main/` and `perf/raw/pre109/`.

## Status summary

| Item | Status | Reproducible |
|---|---|---|
| macOS Showcase first frame and Skia/Metal route | passed | yes, matching host WindowServer |
| macOS IME preedit/commit | passed (8/8 markers) | yes |
| macOS clipboard text+image round-trip | passed on real window | yes; probe from PR #110 |
| macOS Open/Save/PickDirectory dialogs with selection | passed | yes; native panels and AX keystrokes |
| macOS system menu install + AX click | presentation verified; dispatch not observed | yes |
| macOS system volume / display info / power management | blocked: native handlers not implemented (`not implemented` responses) | yes |
| macOS notifications | blocked for this probe: requires `.app` bundle; existing bundled evidence is permission-denied | reproducible with `moui run macos`; not claimed L3 |
| Physical iPhone R6 + VoiceOver | blocked: device unavailable, no signing identity/profile | yes; fresh `devicectl`/`xcdevice` outputs |
| Skia idle RSS and drag frame-time baseline | passed (with stated caveats) | yes; current `main` vs pre-#109 |

This evidence branch does **not** change capability status or production code.
Promoting clipboard/file-dialog/system-menu would require a separate
metadata/code change with its own review; volume/display/power still need
native implementations before any promotion.

## Evidence files

```text
docs/evidence/macos-2026-12-12/
  report.md
  host.txt
  logs/{preflight,showcase-first-frame,route-verification,ime-fixture,summary}.txt
  p5/{clipboard,file-dialog-open,file-dialog-save,file-dialog-directory,
       file-dialog-open-select,file-dialog-save-select,
       file-dialog-directory-select,system-menu,system-volume,
       display-info,power,notifications}.txt
  perf/{current-main-idle-rss,pre109-idle-rss,
         current-main-drag-runs,pre109-drag-runs}.txt
  perf/raw/{current-main,pre109}/*.log, *.time, rss.txt, drag-runs.txt
  ios/{devices,xcdevice-summary,codesigning}.txt
  ios/{devices,xcdevice}.json
  screenshots/{showcase-window,file-dialog-open,system-menu-open}.png
```

The `artifacts/` source tree is gitignored; the files above are the committed
copies used by this report. Screenshots were downscaled to 1600 px wide for
repository size.
