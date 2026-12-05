# Mobile Device Evidence Runbook
This runbook records matching-device evidence for committed mobile routes; a
physical run is additional evidence, not a substitute for `checks/platforms/*.json`.

## Evidence model
`checks/platforms/android.json` and `checks/platforms/ios.json` keep the
emulator/simulator records separate from a `physicalDevice` record carrying
`status`, `deviceKind`, `deviceIdentity`, `os`, `transport`, `observedAt`,
`firstFrameMarkers`, `presenterRoute`, `surfaceRoute`, `artifact`,
`runProvenance`, `command`, and `reason`.

`node scripts/validate-platform-provenance.mjs` fails closed: `passed` requires
an online physical identity, concrete OS/transport, a passed
`stability:first_frame` marker, the platform presenter/surface route
(`cpu-blit-anative-window`/`anative-window` or `cpu-blit-calayer`/`calayer`),
concrete artifact/run provenance, the exact command, and a supporting reason;
emulator/simulator, offline, missing-marker, and missing-route records cannot pass.

`moui verify` writes the same boundary into `artifacts/<platform>/<app>/verify-manifest.json`:
a first-frame-only physical probe is reported through `runtimeProbeStatus` /
`firstFrameMarkers`, while `physicalDevice.status` stays `unverified` until
presenter/surface evidence is observed.

## Android
```sh
adb devices -l
moui build android <app> --mobile-config "$PWD/moui.mobile.json" --release
adb -s <serial> install -r artifacts/android/<app-id>.apk
moui verify android <app> --device <serial> --require-passed
```
`adb devices -l` must show state `device`, not `offline` or `unauthorized`. An
explicit `--device` must exist in observed inventory; automatic selection
prefers an online physical device, then an online emulator. Without
`MOUI_ANDROID_KEYSTORE`, `--release` keeps the unsigned fallback APK. Observed
2026-12-05T05:18:36Z (rechecked 05:22:31Z): no devices were listed; `adb` is
`/opt/homebrew/bin/adb` 36.0.0. `physicalDevice` is `status=blocked`,
`deviceKind=unknown`, no marker/route/artifact; the `emulator-5554` record
remains emulator-only.

## iOS
Simulator verification uses `simctl` and never satisfies the physical boundary:
```sh
moui verify ios <app> --device <simulator-udid> --require-passed
```

Physical-device prerequisites and checks:
```sh
xcrun xctrace list devices
xcrun devicectl list devices --json-output /tmp/devices.json
security find-identity -v -p codesigning
ls "$HOME/Library/MobileDevice/Provisioning Profiles"
```
The device must be paired/trusted with an online CoreDevice tunnel, available
DDI services, Developer Mode, a signing identity, and a provisioning profile. Then:
```sh
moui build ios <app> --mobile-config "$PWD/moui.mobile.json" --release \
  --sdk iphoneos --signing-identity "Apple Development: <name> (<team>)" \
  --provisioning-profile /secure/path/profile.mobileprovision
xcrun devicectl device install app --device <udid> artifacts/ios/<app-id>.app
moui verify ios <app> --device <udid> --require-passed
```
The probe runs `xcrun devicectl device process launch --device <udid>
--terminate-existing --console --timeout 30 <bundle-id>`; an unavailable device
yields a blocked observation and no first-frame claim, never a `simctl` fallback.
Observed 2026-12-05 (rechecked 05:22:31Z): `zc的iPhone` was under `Devices Offline`
(`26.3.1`, UDID `00008150-001E43AE2688401C`); `devicectl` reported `unavailable`
(`iPhone Air (iPhone18,4)`, serial `DN7XGTDWMH`, `tunnelState=unavailable`,
`ddiServicesAvailable=false`). No signing identities or profile directory
existed. `physicalDevice` is `status=blocked` with that identity/OS and no
marker/route/artifact; the iPhone 17 simulator record remains separate.

## Recording evidence
- Keep generated logs/screenshots/manifests under `artifacts/` (gitignored).
- Update `physicalDevice` only from an observed physical device; never copy
  emulator/simulator markers, routes, artifacts, or timestamps into it.
- Record the exact inventory output, identity, command, marker text, artifact,
  and timestamp for every status.
- Do not claim a route promotion or GPU seven-gate closure from a physical run.

Reproduce with `node --test scripts/test-platform-provenance.mjs`,
`node scripts/validate-platform-provenance.mjs`,
`moon test moui_cli/project --target native`, and
`moon test moui_cli/run --target native`.
