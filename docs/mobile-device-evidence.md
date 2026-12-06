# Mobile Device Evidence Runbook
This runbook records matching-device evidence for committed mobile routes. Physical runs are additions, not substitutes for `checks/platforms/*.json`.
## Evidence model
`checks/platforms/android.json` and `ios.json` keep emulator/simulator records separate from `physicalDevice` fields. `node scripts/validate-platform-provenance.mjs` fails closed unless a passed physical record has an online identity, concrete OS/transport, `stability:first_frame`, presenter/surface routes, artifact provenance, and an exact command.
`checks/accessibility-mobile-screen-reader.json` (schema v2) is the separate screen-reader catalog. L2 `semanticsEvidence` (`relation=separate-from-screen-reader`, `level=L2`) never populates L3 `session.navigation` or `session.spokenOutput`. A passed physical record requires `deviceKind=physical`, online inventory identity, OS/build, active TalkBack/VoiceOver service and version, a real navigation step with a spoken result linked to actual `spokenOutput`, `session.capture`, and host/commit/commands/artifact SHA-256 provenance. Emulator/simulator records stay `physicalDeviceClaim=false`; `--require-passed` fails closed until all three platforms pass.
## Live inventory (2026-12-06)
Run the read-only harness before recording a boundary:
```sh
node scripts/capture-mobile-screen-reader-inventory.mjs
```
It saves raw command output, timestamps, hashes, and `inventory-summary.json` under the ignored `artifacts/accessibility/mobile/inventory/<run-id>/` tree. The authoritative 2026-12-06 run was `20261206T132534Z` on `zcdeMac-mini.local` (macOS `26.3 (25D125)`, Darwin `25.3.0`, arm64), summary SHA-256 `446e6dac615c6ea4ddda49a2683e089648004e2e48927ea1d94a38406fefc008`.
Observed: `adb devices -l` listed no serial; `devicectl` reported `zc的iPhone` (`00008150-001E43AE2688401C`, iPhone Air, iOS `26.3.1`/`23D8133`) unavailable with `tunnelState=unavailable`, `ddiServicesAvailable=false`; `xcdevice` reported `available=false`; `simctl` listed 11 shutdown iOS 26.3 simulators; `hdc list targets` returned `[Empty]`; `security find-identity -v -p codesigning` found 0 identities; the provisioning-profile directory was absent.
## Current screen-reader records
- Android emulator TalkBack remains `partial`: genuine window-state speech was observed, but MoUI virtual nodes rejected `ACTION_ACCESSIBILITY_FOCUS`; no content-node swipe/double-tap navigation or spoken output was observed.
- Android physical TalkBack, physical iOS VoiceOver, and HarmonyOS screen reader are `blocked`; their inventory timestamps and exact prerequisites are in the catalog.
- iOS simulator UIAccessibilityElement and HarmonyOS ArkUI provider-publish evidence are L2 semantics-only and never satisfy the physical gate.
## Android TalkBack
Use a physical serial in `device` state, then install and launch the Showcase:
```sh
adb devices -l && adb -s <serial> install -r artifacts/android/showcase.apk && adb -s <serial> shell am start -n dev.wzzc.moui.showcase/dev.wzzc.window.template.HostedActivity && adb -s <serial> logcat -d > artifacts/accessibility/mobile/android/talkback-session.log
```
Enable TalkBack, perform real next/previous and double-tap navigation, and record only observed speech from `SpeechController`/`TalkBackService` plus focused/activated results. If MoUI virtual nodes reject `ACTION_ACCESSIBILITY_FOCUS`, fix the Android accessibility provider so TalkBack can focus/activate them as far as the platform permits, and record the remaining rejection. Feed the log to the producer:
```sh
node scripts/record-mobile-screen-reader-evidence.mjs --descriptor <descriptor.json> \
  --inventory-artifact artifacts/accessibility/mobile/inventory/<run-id>/inventory-summary.json \
  --session-artifact artifacts/accessibility/mobile/android/talkback-session.log \
  --require-passed --verify-artifacts
```
## iOS VoiceOver manual runbook
Restore a paired/trusted iPhone with an online CoreDevice tunnel, DDI services, Developer Mode, one codesigning identity, and a profile. Build/install the `iphoneos` app, enable VoiceOver, launch it, and navigate with ordinary VoiceOver gestures; capture spoken captions only from what the operator actually heard or saw in VoiceOver's caption panel. If automatic capture is unavailable, write `session.spokenOutput` and each navigation `spokenText` from that manual record; never invent a transcript.
```sh
xcrun devicectl list devices --json-output /tmp/moui-devices.json
xcrun xcdevice list
security find-identity -v -p codesigning
sh -c 'ls -la "$HOME/Library/MobileDevice/Provisioning Profiles"'
moui build ios showcase --sdk iphoneos --release --signing-identity <identity> --provisioning-profile <profile> && xcrun devicectl device install app --device <udid> artifacts/ios/showcase.app
```
Descriptor fields: `platform=ios`, `deviceKind=physical`, online `deviceIdentity{id,name,model,serial,state,coreDeviceId}`, `os{version,build}`, `screenReader{name,service,version,active=true}`, `inventory{artifact,artifactSha256,commands,onlinePhysicalDevices}`, `session.navigation[{action,target,result,spokenText}]`, matching `session.spokenOutput`, `session.capture{method,command,artifact,artifactSha256,capturedAt}`, `passedMarkers`, and `provenance{commands,artifact,artifactSha256,observedAt,commit,host}`. Run the producer above with the VoiceOver artifact; `--verify-artifacts` re-hashes every cited file. If the iPhone is offline or signing is unavailable, keep VoiceOver blocked and retain the inventory evidence rather than substituting simulator semantics.
## HarmonyOS
Connect a matching device or HVD and confirm `hdc list targets` is non-empty, install the signed Showcase HAP, enable the HarmonyOS screen reader, navigate it, and capture the screen-reader speech from hilog. The ArkUI provider publish remains L2 semantics-only; exact connect/install/navigate prerequisites are in the catalog under `harmonyos-device-screen-reader`.
## Recording evidence
Keep logs, screenshots, and manifests under `artifacts/`; update platform `physicalDevice` only from observed physical devices. Record exact inventory output, identity, command, marker text, artifact, and timestamp; do not claim a route promotion or GPU closure from a physical run.
Reproduce with `node --test scripts/test-mobile-screen-reader-evidence.mjs`, `node scripts/validate-mobile-screen-reader-evidence.mjs --verify-artifacts`, `node scripts/validate-platform-provenance.mjs`, `moon test moui_cli/project --target native`, and `moon test moui_cli/run --target native`.
