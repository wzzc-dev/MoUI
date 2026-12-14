# iOS Support

iOS uses the **embedded runtime backend** route and is **committed**
(product_class `committed`, `ready=true`) on matching-simulator R6 evidence
(`checks/platforms/ios.json` `runtimeL3=passed`, ADR 0067).
`wzzc-dev/window/ios` owns UIKit lifecycle, surface, and
input callbacks; `moui/backend/ios` assembles the MoUI runtime session and
exposes the neutral UIKit/Metal presenter surface. The entrypoint supplies
`moui_skia_renderer` providers with an explicit iOS platform policy; the
backend has no Skia dependency.

## Entry Points

| Piece | Location |
|---|---|
| App logic | `examples/<app>/app` |
| Mobile metadata | `examples/<app>/moui.mobile.json` |
| MoonBit entrypoint | `examples/<app>/ios_window_hosted` |
| iOS host template | `wzzc-dev/window/ios/template` |
| MoUI embedded runtime backend | `moui/backend/ios/window_hosted.mbt` |

The entrypoint constructs `IosEmbeddedRuntimeBackend` and calls
`window/ios::EventLoop.run_app`. UIKit must feed lifecycle, surface, and touch
events through this path only.

## Toolchain

- Xcode 15.4 or newer
- Swift 5 or newer
- iOS deployment target 15.0 or newer
- `UILaunchScreen` and `UIApplicationSupportsMultipleScenes=false` remain in
  the template Info.plist

## Xcode And Simulator Setup

Install Xcode from Apple, select the active developer directory, and verify the
Simulator SDK before building:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
xcodebuild -version
xcrun --sdk iphonesimulator --show-sdk-path
```

Create or select a simulator in Xcode's Devices and Simulators window, then
boot it before running an app. Use its UDID rather than assuming a device name.

```sh
xcrun simctl list devices available
xcrun simctl boot <simulator-udid>
xcrun simctl bootstatus <simulator-udid> -b
open -a Simulator
```

Run `moui doctor --platform ios` before a native build.

## Build And Run

```sh
moon check examples/showcase/ios_window_hosted --target native
moui build ios showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json"
moui run ios showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json"
```

`--prepare-only` stops after input generation. `--fallback-skia` is useful for
packaging diagnostics only and cannot promote iOS runtime readiness.

## Validation And Evidence

```sh
sh scripts/window-hosted-hostsim-smoke.sh
moon test moui/backend/ios --target native
```

Simulator or device evidence must cover first frame, touch/input, surface
detach/recreate, IME, clipboard, accessibility, and async-image behavior.
Update `checks/platforms/ios.json` only when the actual presenter route is
verified by matching-host evidence; `moui verify ios` dispatches on the
observed device kind (`simctl`/`devicectl`), and simulator evidence never
satisfies the physical-device boundary.

## Simulator Build (2026-11-07, unblocked)

`moui build ios showcase --sdk iphonesimulator` builds and links a runnable
simulator .app. `build_ios.mbt` compiles the split Moon runtime sources, with
`moui/backend/ios/runtime_compat/` providing the simulator SDK shims for
`sys/vnode.h`, `sys/random.h`, and the posix_spawn addchdir stub. The shim is
`-I`/`-include` scoped to that build; an upstream runtime port remains the clean
fix. The .app installs, launches, and renders the probe on the iPhone 17
simulator (iOS 26.3) with real Skia pixels and viewport 402 x 874.

## Matching-simulator evidence (2026-11-08, idb pass)

With `idb` installed (CLI + `idb_companion`), the pointer/IME flows are
drivable from the host, and the clipboard channel landed the same day:

- **Build trap**: `moui build ios` without `--sdk iphonesimulator` links a
  device-platform binary that SpringBoard rejects; the matrix command pins the
  flag. The template plist also pins `UIDeviceFamily`, bundle version, and
  landscape orientations.
- **Pointer**: `idb ui tap` on "Activate service probe" -> Action count
  0 -> 1.
- **IME text + delete**: `idb ui text` inserts at the caret through the
  hidden-UITextView diff adapter (`mobile-servicea-probebc-probe`);
  `idb ui key 42` backspaces shorten it.
- **Clipboard write + read** (`aedd44897`): Host services write -> "Last:
  Clipboard written"; host-side `simctl pbpaste` prints
  "showcase-platform ticks=0"; read -> "Last: Clipboard read:
  showcase-platform ticks=0" through the general UIPasteboard bridge
  (`moui/backend/ios/ios_clipboard.{mm,mbt}` + `app_environment()`
  ClipboardServices + `service_handler`).
- **Surface detach/recreate**: terminate + relaunch -> fresh probe session.
- **Cross-extent**: the same .app installs and runs on the iPad simulator.

Named keys (`MBW_IOS_HOST_NAMED_KEY` 16) submit via `insertText:` interception
and forward Backspace/Tab/Escape/arrows through `pressesBegan/Ended`. The
UIAccessibilityElement bridge exposes 19 nodes with labels/traits/frames and
`accessibilityActivate` synthesizes a center tap.

Rotation note: device rotation was not captured live — host-side mechanisms are
blocked by the automation host's TCC permissions; it is an evidence limitation,
not an R6 gap. Physical-device evidence is also blocked: the separate
`physicalDevice` record has `status=blocked` for the unavailable `zc的iPhone`
(`26.3.1`, UDID `00008150-001E43AE2688401C`, unavailable tunnel/DDI, no
signing identity/profile), with no first-frame marker or artifact.

### VoiceOver screen-reader boundary (2026-12-06)

The separate `screenReader` record is `status=blocked`. The 2026-12-06 live inventory (`artifacts/accessibility/mobile/inventory/20261206T132534Z/inventory-summary.json`, SHA-256 `446e6dac615c6ea4ddda49a2683e089648004e2e48927ea1d94a38406fefc008`) reports `zc的iPhone` as physical but unavailable (`tunnelState=unavailable`, `ddiServicesAvailable=false`, `xcdevice available=false`), with 0 codesigning identities and no provisioning-profile directory, so no device app or VoiceOver session could run.

The iPhone 17 simulator's UIAccessibilityElement tree (19 nodes with labels, traits, frames) is semantics evidence only; simulator accessibility does not start VoiceOver, and a simulator pass never satisfies the physical gate. Exact reconnect/sign/install/navigate prerequisites are in `checks/accessibility-mobile-screen-reader.json` under `ios-physical-voiceover`; `node scripts/validate-mobile-screen-reader-evidence.mjs --require-passed` fails closed and prints them.

The route presents through the CALayer CPU blit (`cpu-blit-calayer`); a
direct-GPU/Metal-surface claim needs the seven-gate manifests and stays a
separate renderer item (the same standing as the Android and HarmonyOS routes).

## Status

The route compiles and is usable for template integration and now carries
matching-simulator evidence for every R6 capability — pixels, input
(pointer + IME text + named keys), detach/recreate, IME, clipboard
write/read, accessibility node publishing, async image:
`productClass=committed`, `ready=true` (ADR 0067). See
`docs/platform-readiness-declaration.md` and
`docs/window-hosted-moui.md` for the promotion criteria. Physical-device
evidence remains blocked on this host and is recorded separately; the
simulator pass does not imply physical-device verification.
