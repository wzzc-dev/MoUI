# Android Support

Android uses the **embedded runtime backend** route and is **committed**
(product_class `committed`, `ready=true`) on matching-emulator R6 evidence
(`checks/platforms/android.json` `runtimeL3=passed`, ADR 0066).
`wzzc-dev/window/android` owns the Android lifecycle,
surface, and input queue; `moui/backend/android` converts those callbacks into
the MoUI runtime session, exposes neutral CPU/GPU surface capabilities, and
owns the platform presenter. The entrypoint supplies `moui_skia_renderer`
providers with an explicit Android platform policy; the backend has no Skia
dependency.

## Entry Points

| Piece | Location |
|---|---|
| App logic | `examples/<app>/app` |
| Mobile metadata | `examples/<app>/moui.mobile.json` |
| MoonBit entrypoint | `examples/<app>/android_window_hosted` |
| Android host template | `wzzc-dev/window/android/template` |
| MoUI embedded runtime backend | `moui/backend/android/window_hosted.mbt` |

The entrypoint constructs `AndroidEmbeddedRuntimeBackend` and runs it through
`window/android::EventLoop`. Do not add another lifecycle, surface, or input
bridge beside the window event loop.

Android status-bar layout is an application-owned host option. It defaults to
the normal inset layout; set `status_bar_immersive=true` to draw the MoUI
surface edge-to-edge behind the visible status bar. The option does not hide
the status bar or navigation bar:

```moonbit
.backend(
  @android_host.entry(
    options=@android_host.AndroidHostAppOptions::new(
      status_bar_immersive=true,
    ),
  ),
)
```

## Toolchain

- JDK 17 or newer (JDK 21 recommended)
- Android SDK compile API 36 and target API 35
- NDK `28.2.13676358` and CMake `3.22.1`
- Gradle `9.6.1` or compatible wrapper
- Application minimum SDK 23

## SDK, NDK, And Emulator Setup

Use a full JDK installation. Set the SDK root to the location chosen on the
local machine; the repository does not require a machine-specific path.

```sh
export JAVA_HOME=/path/to/full-jdk
export PATH="$JAVA_HOME/bin:$PATH"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$ANDROID_HOME/platform-tools:$PATH"

scripts/setup-android-sdk.sh --accept-licenses --ndk 28.2.13676358
eval "$(scripts/setup-android-sdk.sh --print-env)"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/28.2.13676358}"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
```

The helper installs platform tools, API 36, Build-Tools 35.0.0, CMake 3.22.1,
and the pinned NDK. It does not install an emulator image. On Apple Silicon use
an `arm64-v8a` image; on x86_64 hosts use the matching `x86_64` image.

```sh
sdkmanager --install \
  "emulator" \
  "system-images;android-34;google_apis;arm64-v8a"
echo no | avdmanager create avd \
  -n moui_api34 \
  -k "system-images;android-34;google_apis;arm64-v8a" \
  -d pixel_6 \
  --force

emulator -avd moui_api34 -gpu host -no-snapshot-save &
adb wait-for-device
adb shell getprop sys.boot_completed
```

Run `moui doctor --platform android` before a native build.

## Build And Run

From the repository root:

```sh
moon check examples/showcase/android_window_hosted --target native
moui build android showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json"
moui run android showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json"
```

Use `--prepare-only` to inspect generated native inputs without invoking
Gradle. `--fallback-skia` verifies packaging only; it does not establish
renderer or runtime support.

## Validation And Evidence

Host-sim validation does not require an emulator:

```sh
sh scripts/window-hosted-hostsim-smoke.sh
moon test moui/backend/android --target native
```

For a runtime claim, use a matching device or emulator and record first frame,
input, surface detach/recreate, IME, clipboard, accessibility, and async-image
observations. Emulator evidence stays emulator-only; the separate physical
record is described below.

### Physical-device boundary and TalkBack (2026-12-06)

`physicalDevice.status=blocked`, `deviceKind=unknown`, no identity/first-frame marker/presenter-surface route/artifact. The 2026-12-06 live inventory (`artifacts/accessibility/mobile/inventory/20261206T132534Z/inventory-summary.json`, SHA-256 `446e6dac615c6ea4ddda49a2683e089648004e2e48927ea1d94a38406fefc008`) shows `adb devices -l` with no serial; no physical target was attached. Prerequisites are USB debugging, host authorization, and a `device` state (not `offline`/`unauthorized`); then build/install and run `moui verify android showcase --device <serial> --require-passed`. Explicit ids must exist in observed inventory, and the provenance validator needs `cpu-blit-anative-window`/`anative-window` routes.

TalkBack 14.2.0.618048417 on matching emulator-5554 produced genuine window-state speech (`MoUI Showcase`, `keyboard hidden`, `Showing English (US) (QWERTY)`), but `ACTION_ACCESSIBILITY_FOCUS` returned false for MoUI virtual nodes (starting with `Back`). Swipe-by-node navigation and double-tap activation on content nodes were not observed, so the record is `status=partial` with no passed markers and is not a physical pass.

The uiautomator dump in `runtimeL3` (`artifacts/accessibility/mobile/android/uiautomator-semantics.xml`) remains semantics-node evidence with labels, bounds, and role classNames; it does not populate TalkBack navigation or spoken output. Physical TalkBack stays blocked until a physical serial is attached, authorized, provisioned with the Showcase APK, and navigated; exact prerequisites are in `checks/accessibility-mobile-screen-reader.json` under `android-physical-talkback`.

## Matching-Emulator Evidence (2026-11-07)

A matching-emulator pass was recorded on `emulator-5554` (Pixel 6 AVD
`moui_api34`, API 34, arm64) with a debug APK built from HEAD via
`moui build android showcase --mobile-config examples/showcase/moui.mobile.json`
(Gradle 9.6.1 / AGP 9.2.1; set `local.properties` `sdk.dir` or export
`ANDROID_HOME` for the Gradle step). Screenshots:
`artifacts/android/emulator-evidence/`.

Observed: first frame (HostedActivity displayed 1.374s, Skia-rendered probe
UI), pointer (tap focused the probe field; tap activated the probe button —
Action count 0 -> 1, "Last: Probe action 1"), resize/rotation (landscape
responsive two-column reflow with the route header, no ghosting; portrait
restored), surface detach/recreate (force-stop + relaunch into a fresh
`MoUIWindow` init in a new process), and the app-visible viewport (411 x 914
reported by the probe).

The keyboard/IME text channel was fixed the same day (2026-11-07): the
window-hosted template now provides an `InputConnection` (IME commits and
deletions forwarded to the native `KeyboardText`/`KeyboardKey` channels) and
`dispatchKeyEvent` routes named keys (Backspace/Delete/Enter/arrows). The
evidence pass verified insert ("abc" at the caret), delete (Backspace), and
submit (Enter -> "Last: Probe submit 1") through the runtime.

## Clipboard + accessibility evidence (2026-11-08) → `committed` promotion

The last two R6 gaps closed on 2026-11-08, both in the `wzzc-dev/window`
embedder (branch `moui-support`):

- **Clipboard** (`f20be5e`): `HostedActivity` gains
  `writeClipboard`/`readClipboard` (ClipboardManager, UI-thread marshalled
  with a latch) and `native_android_host.c` exposes
  `mbw_android_clipboard_write_text`/`_read_text` over JNI. Emulator
  evidence: Host services write -> "Last: Clipboard written" plus the
  system clipboard bubble showing the payload; read-back -> "Last:
  Clipboard read: showcase-platform ticks=0".
- **Accessibility** (`be96543`): `publishAccessibility(String)` parses the
  MoonBit-encoded semantics tree and `HostedA11yProvider` maps virtual ids
  to `AccessibilityNodeInfo` (role -> className, logical*density screen
  bounds, state). Key detail: the provider's HOST branch must call
  `host.onInitializeAccessibilityNodeInfo(info)` — `obtain(host)` only sets
  the source, and without it the host node reports zero bounds/invisible,
  hiding the whole virtual subtree. Emulator evidence: uiautomator dump
  exposes 16 text nodes with correct bounds
  (`artifacts/android/emulator-evidence/uiautomator-semantics.xml`).
  ACTION_CLICK synthesizes a tap at the node center on the existing pointer
  channel (TalkBack's double-tap-to-activate contract).

MoUI side: `moui/backend/android/android_clipboard.mbt` +
`android_accessibility.mbt` bind the bridges; `app_environment()` wires
ClipboardServices; the window-hosted backend pumps semantics to the
provider from `about_to_wait` with a generation cursor.

Notifications and notification permission now use the same synchronous JNI
bridge shape: `android_notifications.mbt` calls the template's
`HostedActivity` `NotificationManager` / `POST_NOTIFICATIONS` helpers, and
`app_environment()` wires `NotificationServices` + `PermissionServices`. A
pending permission request reports `restricted`; the app retries after the
user responds. Matching-device smoke for the prompt and delivery is still an
open quality item (not part of the R6 matrix).

With these, every R6 capability is observed on the matching emulator and
the route is promoted to `committed` (`checks/platforms/android.json`
`runtimeL3=passed`, ADR 0066). The honest remaining gap is the presenter:
the route presents through the ANativeWindow CPU blit, and the
vulkan-direct GPU route stays an unclaimed renderer item (the GPU
seven-gate manifests), the same standing the HarmonyOS GPU gap had at
ADR 0046.

## Status

The route is usable for development and template integration and carries
complete matching-emulator runtime evidence for pixels, pointer, resize,
viewport, keyboard/IME text, clipboard write/read, accessibility node
publishing, surface lifecycle, and async image (`runtimeL3=passed`,
`productClass=committed`). The presenter is the ANativeWindow CPU blit;
a vulkan-direct GPU claim is the open renderer item. Physical-device evidence
remains blocked on this host and is recorded separately, never inferred from
the emulator pass. See `docs/mobile-device-evidence.md`,
`docs/platform-readiness-declaration.md`, and `docs/window-hosted-moui.md`
for the evidence boundary.
