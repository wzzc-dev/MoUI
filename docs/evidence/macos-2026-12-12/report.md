# macOS / iOS evidence and Skia baseline — 2026-12-12 (Mac mini)

Matching-host macOS run on a physical Mac mini plus the physical-iOS availability check from that host. Observed facts and capability status stay separate: no simulator output is claimed as device evidence, and this report does not promote any capability row.

## Host and source

| Item | Value |
|---|---|
| Host | `zcdeMac-mini.local` (Darwin `25.3.0`, arm64) |
| Machine | `Mac16,10`, Apple M4 (10-core GPU), 16 GB |
| OS / display | macOS `26.3` build `25D125`; 3840x2160 physical, 1920x1080 UI @100 Hz |
| Xcode / Moon | Xcode `26.3` (`17C529`); Moon `0.1.20261126` (`ccd306a`) |
| Skia provider | release `6d73578a36506d10bc044e920cc71037982e481d`, static arm64 |
| Source base | `origin/main` `3f4ccdd4a` (merge of PR #109); pre-PR parent `fa63006fd` |

PR #109 (`6a3426a1e`, skip clean idle frames and lock paragraph cache bounds) is already in `origin/main`; the pre-PR comparison used `fa63006fd`.

## macOS platform evidence

```sh
sh scripts/macos-platform-evidence.sh \
  --log-dir artifacts/platform-evidence/macos-macmini-2026-12-12 \
  --run-showcase-smoke --run-ime-smoke
```

Result: **passed**. The real Showcase window was built and presented on the host's WindowServer/Metal surface; the IME fixture ran on the same host.

| Check | Result | Evidence |
|---|---|---|
| Showcase build (static release Skia) / first frame | passed; exit 0 | `logs/preflight.txt`, `logs/showcase-first-frame.txt` |
| Live Skia route | `presenter_route=skia-hybrid; surface_route=metal-gpu; surface_gpu=true; gpu_context=available; present_kind=host-gpu-surface; dimensions=2200x1360`; exactly one post-present marker | `logs/route-verification.txt` |
| IME preedit/commit markers | passed 8/8, `app=text-input-fixture`, `NSTextInputClient` | `logs/ime-fixture.txt` |
| Summary | all four showcase/IME statuses passed | `logs/summary.txt` |

The first-frame screenshot is `screenshots/showcase-window.png`. The route marker comes from live renderer state after a successful present, not provider preference or the entrypoint. IME coverage: candidate anchor, surrounding text, composition visual (preedit underline and selection), commit/delete, cursor update, scroll anchor, scale/DPR anchor, and resize anchor.

### P5 desktop services probe

The probe is `moui_tests/tester/macos_p5_l3` from PR #110 (https://github.com/wzzc-dev/MoUI/pull/110), a native real-window probe with the same Skia route marker; it is not merged by the evidence branch.

```sh
eval "$(bash moui_skia/scripts/fetch-release-skia.sh --platform macos --arch auto --config Release --link-mode static --print-env 2>/dev/null)"
export MOUI_SKIA_PLATFORM=macos MOUI_SKIA_LINK_MODE=static MOUI_SKIA_STUB_MODE=build MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM=1
moon build moui_tests/tester/macos_p5_l3 --target native
```

Binary: `_build/native/debug/build/wzzc-dev/moui_tests/tester/macos_p5_l3/macos_p5_l3.exe`. Each mode is selected with `MOUI_P5_MODE=<mode>`; dialogs wait for selection or Escape.

| Capability | Observed on this host | Record | Difference / blocker |
|---|---|---|---|
| `clipboard` | Text write/read OK; image read initially `unavailable` (no image); 1x1 PNG write OK (69 bytes); read-after-write OK (69 bytes, `application/octet-stream`); text restored; external `pbpaste` confirmed the token. | `planned` | Matching-host text+image round-trip evidence exists; promotion needs a separate metadata/code change. |
| `file_dialog` Open / Save / PickDirectory | Native panels appeared; `MOUI_P5_FILE_DIALOG_{OPEN,SAVE,DIRECTORY}_OK` paths `/private/tmp/p5-open-proof.txt`, `/private/tmp/p5-save-proof.txt`, `/private/tmp`. | `planned` | Presentation and selection round-trip observed; Save records the path without claiming file creation. Promotion candidate only. |
| `system_menu` | Real menu-bar item `P5Probe` installed (`MOUI_P5_SYSTEM_MENU_INSTALL_OK`); System Events read `["P5 Menu Action"]`, clicked it, and a screenshot shows it highlighted. | `planned` | Native install and AX click observed; app command dispatch is not printed, so activation is not claimed. |
| `system_volume` / `display_info` / `power_management` | `system-volume.get` and `display.list` returned `code=unavailable ... not implemented`; `power.status` and `power.set-sleep-inhibited` returned `not implemented`. | `planned` | No native volume, display-enumeration, or power handlers; precise blockers. |
| `notifications` | Probe binary returned `macOS notifications require an app bundle; use \`moui run macos\` or \`moui package macos\``. | `degraded` | The unbundled probe cannot exercise the API; bundled-app evidence remains permission-denied, so no new L3 claim. |

P5 raw logs are under `p5/`; screenshots are `screenshots/file-dialog-open.png` and `screenshots/system-menu-open.png`. Activating the probe, pressing `Cmd+Shift+G`, setting the sheet path, and pressing Return twice produced `MOUI_P5_FILE_DIALOG_OPEN_OK path=/private/tmp/p5-open-proof.txt`, `..._SAVE_OK path=/private/tmp/p5-save-proof.txt`, and `..._DIRECTORY_OK path=/private/tmp`. With `MOUI_P5_SAVE_PATH` containing a slash, the save panel first produced `/private/tmp/:tmp:p5-save-proof.txt`; using a basename produced the correct path. This probe-input limitation is not presented as a product failure.

## Physical iOS check

```sh
xcrun devicectl list devices --json-output artifacts/platform-evidence/macos-macmini-2026-12-12/ios/devices.json --log-output artifacts/platform-evidence/macos-macmini-2026-12-12/ios/devicectl.log
xcrun xcdevice list
security find-identity -v -p codesigning
```

- `devicectl` sees `zc的iPhone` (`D008FD1C-6A08-51B9-9355-7AFB76E39D4A`, `iPhone Air (iPhone18,4)`), state `unavailable`.
- `xcdevice` sees `zc的iPhone` (`00008150-001E43AE2688401C`) with `available=False` for `com.apple.platform.iphoneos`; the Mac destination is available.
- `security find-identity` returns `0 valid identities found`; no provisioning profile is installed.

Conclusion: **physical iPhone R6 and VoiceOver evidence is blocked**: the device is unavailable (CoreDevice tunnel unavailable) and the host has no signing identity/profile. No simulator evidence is substituted. Raw outputs: `ios/{devices,xcdevice-summary,codesigning}.txt` and `ios/{devices,xcdevice}.json`. `checks/platforms/ios.json` already records this blocked state; this run adds a fresh host check only.

## Skia memory and frame-time baseline

Both current `main` and pre-#109 `fa63006fd` used the same release Skia provider and static link mode:

```sh
eval "$(bash moui_skia/scripts/fetch-release-skia.sh --platform macos --arch auto --config Release --link-mode static --print-env 2>/dev/null)"
export MOUI_SKIA_PLATFORM=macos MOUI_SKIA_LINK_MODE=static MOUI_SKIA_STUB_MODE=build MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM=1
moon build examples/showcase/macos_skia --target native
moon build moui_tests/tester/macos_skia_drag_smoke --target native
```

Binaries: `_build/native/debug/build/examples/showcase/macos_skia/macos_skia.exe` and `_build/native/debug/build/wzzc-dev/moui_tests/tester/macos_skia_drag_smoke/macos_skia_drag_smoke.exe`. The drag smoke uses `MacosHostSmokeOptions::new(slider_drag_smoke=true)` and reports 40 presented frames of a synthetic slider drag: present-to-present cadence, not pointer-to-present latency.

### Idle RSS

Showcase ran with `MOUI_FRAME_LOG=1`, idle 30 seconds, sampled with `ps -o pid,rss,%cpu,time` every 0.5 seconds. The synchronous `.run()` path emitted no frame-log lines, so no idle frame-time claim is made.

| Build | Peak RSS | Steady-state RSS | Final sample | Notes |
|---|---:|---:|---:|---|
| current `main` (`3f4ccdd4a`) | 114,464 KB (111.8 MiB) | 100,048 KB median of last 10 (97.7 MiB) | 95,408 KB (93.2 MiB) | CPU 0.0% in steady samples; startup/GC bursts only |
| pre-#109 (`fa63006fd`) | 114,592 KB (111.9 MiB) | 112,464 KB (109.8 MiB) | 112,464 KB (109.8 MiB) | CPU 0.0% in steady samples |

Observed delta at the end of the idle window: **~17.1 MB lower RSS** on current `main`; peak RSS is essentially unchanged (about 128 KB apart). This is consistent with #109 reducing retained paragraph/cache memory during clean idle frames; it is one 30-second observation, not a long-soak claim. Raw samples: `perf/current-main-idle-rss.txt`, `perf/pre109-idle-rss.txt` and `perf/raw/*/rss.txt`.

### Synthetic slider-drag frame times

Five valid runs per build; two additional current-main attempts were killed by the local wrapper timeout and are not counted.

| Build | Runs | p50 (ms) | p95 (ms) | max (ms) | fps | maxRSS |
|---|---:|---|---|---|---|---:|
| current `main` | 5 | 16.56–17.44 | 22.34–24.97 | 23.60–28.40 | 55.67–56.98 | 144.8–145.4 MB |
| pre-#109 | 5 | 16.55–17.52 | 21.09–26.13 | 21.79–33.46 | 54.59–57.56 | 145.1–146.0 MB |

Both builds present at roughly vsync (`p50` ≈ 16.7 ms) on the 100 Hz display; the drag smoke reports about 56–57 fps because it measures the synthetic 40-frame sequence and present cadence, not a pointer-event timestamp. #109 shows no material drag-frame-time improvement in this sample; its visible effect is the idle RSS reduction. Caveat: the host was shared with other agent/CI-like work, and two current-main attempts timed out before printing a summary; only completed runs are included. Raw per-run logs and `/usr/bin/time -l` outputs are under `perf/raw/current-main/` and `perf/raw/pre109/`.

## Status summary

- Passed on matching-host WindowServer: Showcase first frame and Skia/Metal route; IME preedit/commit (8/8); clipboard text+image round-trip; native Open/Save/PickDirectory dialogs; Skia idle RSS and drag baseline (with the stated caveats).
- Presentation verified, dispatch not observed: system menu install + AX click.
- Blocked: system volume/display info/power management (native handlers not implemented), notifications (probe needs `.app`; bundled evidence is permission-denied), physical iPhone R6/VoiceOver (device unavailable, no signing identity/profile).

This evidence branch does **not** change capability status or production code. Promoting clipboard/file-dialog/system-menu needs a separate metadata/code change with its own review; volume/display/power still need native implementations before any promotion.

## Evidence files

```text
docs/evidence/macos-2026-12-12/{report.md,host.txt}
logs/{preflight,showcase-first-frame,route-verification,ime-fixture,summary}.txt
p5/{clipboard,file-dialog-open,file-dialog-save,file-dialog-directory,
    file-dialog-open-select,file-dialog-save-select,
    file-dialog-directory-select,system-menu,system-volume,
    display-info,power,notifications}.txt
perf/{current-main-idle-rss,pre109-idle-rss,current-main-drag-runs,
      pre109-drag-runs}.txt
perf/raw/{current-main,pre109}/*.log, *.time, rss.txt, drag-runs.txt
ios/{devices,xcdevice-summary,codesigning}.txt, ios/{devices,xcdevice}.json
screenshots/{showcase-window,file-dialog-open,system-menu-open}.png
```

The `artifacts/` source tree is gitignored; these are the committed copies used by the report. Screenshots were downscaled to 1600 px wide for repository size.
