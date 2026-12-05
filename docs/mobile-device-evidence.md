# Mobile Device Evidence Runbook
This runbook records matching-device evidence for committed mobile routes; physical runs are additional evidence, not substitutes for `checks/platforms/*.json`.

## Evidence model
`checks/platforms/android.json` and `ios.json` keep emulator/simulator records separate from `physicalDevice` fields (`status`, `deviceKind`, `deviceIdentity`, `os`, `transport`, `observedAt`, `firstFrameMarkers`, `presenterRoute`, `surfaceRoute`, `artifact`, `runProvenance`, `command`, `reason`). `node scripts/validate-platform-provenance.mjs` fails closed: `passed` requires an online physical identity, concrete OS/transport, a passed `stability:first_frame` marker, the platform presenter/surface route, artifact/run provenance, the exact command, and a supporting reason. `moui verify` writes the same boundary into `artifacts/<platform>/<app>/verify-manifest.json`; `physicalDevice.status` stays `unverified` until presenter/surface evidence is observed.

## Screen-reader evidence boundary
`checks/accessibility-mobile-screen-reader.json` is the canonical catalog: platform, device kind, identity, OS/build, screen reader, navigation, spoken output, prerequisites, and provenance. A separate `semanticsEvidence` node-tree object cannot populate `navigation` or `spokenOutput`. Emulator/simulator/blocked records set `physicalDeviceClaim=false`; a passed physical record requires an online identity, OS/build, the named screen reader, actual navigation, non-empty spoken output, passed markers, and provenance. Emulator/simulator passes never satisfy the physical gate. Run `node scripts/validate-mobile-screen-reader-evidence.mjs` (catalog), add `--require-passed` for the fail-closed release gate, run `node --test scripts/test-mobile-screen-reader-evidence.mjs`, and see `node scripts/record-mobile-screen-reader-evidence.mjs --help`.

Observed 2026-12-05:
- Android emulator `emulator-5554` (Pixel 6 AVD `moui_api34`, API 34, TalkBack 14.2.0.618048417) genuinely spoke `MoUI Showcase`, `keyboard hidden`, and `Showing English (US) (QWERTY)`, but `ACTION_ACCESSIBILITY_FOCUS` returned false for MoUI nodes, so the record is `partial` with no passed markers.
- Android physical TalkBack is `blocked`: `adb devices -l` listed only the emulator.
- iOS physical VoiceOver is `blocked`: `zc的iPhone` (`00008150-001E43AE2688401C`) was paired but offline (`tunnelState=unavailable`, `ddiServicesAvailable=false`), with 0 signing identities/profile.
- iOS simulator VoiceOver is `blocked`: its UIAccessibilityElement tree is semantics evidence only; simulator accessibility does not start VoiceOver.
- HarmonyOS screen reader is `blocked`: `hdc list targets` returned `[Empty]`; the ArkUI provider publish remains semantics-only.

`--require-passed` fails closed today and prints exact prerequisites for all three platforms. Existing `runtimeL3` semantics-node/provider claims are separate from spoken-output evidence.

## Android
```sh
adb devices -l
moui build android <app> --mobile-config "$PWD/moui.mobile.json" --release
adb -s <serial> install -r artifacts/android/<app-id>.apk
moui verify android <app> --device <serial> --require-passed
```
`adb devices -l` must show `device`, not `offline`/`unauthorized`; automatic selection prefers online physical, then online emulator. Observed 2026-12-05T14:45:05Z (SDK `adb` 37.0.1): only `emulator-5554` was listed, so `physicalDevice.status=blocked` with no marker/route/artifact.

## iOS
`moui verify ios <app> --device <simulator-udid> --require-passed` uses `simctl` and never satisfies the physical boundary. Physical prerequisites:
```sh
xcrun xctrace list devices
xcrun devicectl list devices --json-output /tmp/devices.json
security find-identity -v -p codesigning
ls "$HOME/Library/MobileDevice/Provisioning Profiles"
```
The device must be paired/trusted with an online CoreDevice tunnel, DDI services, Developer Mode, a signing identity, and a provisioning profile. Build with `moui build ios <app> --sdk iphoneos --release --mobile-config "$PWD/moui.mobile.json" --signing-identity <identity> --provisioning-profile <profile>`, install with `xcrun devicectl device install app --device <udid> artifacts/ios/<app-id>.app`, and run `moui verify ios <app> --device <udid> --require-passed`. The probe uses `xcrun devicectl device process launch --device <udid> --terminate-existing --console --timeout 30 <bundle-id>`; an unavailable device yields a blocked observation and no first-frame claim, never a `simctl` fallback. Observed 2026-12-05T14:45:05Z: `zc的iPhone` was under Devices Offline (`26.3.1`, UDID `00008150-001E43AE2688401C`), `devicectl` reported unavailable (`iPhone Air (iPhone18,4)`, serial `DN7XGTDWMH`, `tunnelState=unavailable`, `ddiServicesAvailable=false`); no signing identity/profile existed and the iPhone 17 simulator record remains separate.

## Recording evidence
Keep logs/screenshots/manifests under `artifacts/`; update `physicalDevice` only from observed physical devices and never copy emulator/simulator evidence into it. Record exact inventory output, identity, command, marker text, artifact, and timestamp; do not claim a route promotion or GPU closure from a physical run.

Reproduce with `node --test scripts/test-platform-provenance.mjs`, `node scripts/validate-platform-provenance.mjs`, `moon test moui_cli/project --target native`, and `moon test moui_cli/run --target native`.
