# macOS Platform Notes

The macOS host core uses `wzzc-dev/window/macos` for AppKit windows, lifecycle,
events, services, text-input session synchronization, renderer resize calls, and
redraw requests. It creates an opaque `HostSurface` with an `NSImageView` CPU
presenter, opaque native surface/display handles, and a `HostImageSource`. The
application supplies ordered providers from
`moui_skia_renderer`, the external
`MoUI-Sun:moui_sun_renderer`, or the external native WGPU renderer from
[`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu);
`backend/macos` never imports or constructs those renderers.
macOS native WebView support uses `WKWebView` as a host platform view attached
to the window content view. `backend/macos` reports native WebView available
when the WebKit-backed stub is linked, syncs placements from
`DrawFrame.platform_views`, forwards validated `WebViewEvent` values through
the composition root, and drains `WebViewController` tasks after frame
rendering. Page communication uses the versioned JSON Bridge; raw JavaScript
evaluation is not part of the public API.
For the full-window WebView/modal route, the active Skia presenter stays above
WKWebView and full-surface platform-view frames clear it transparently. Both the
GPU `CAMetalLayer` host view and CPU raster image view pass hit testing through
to WKWebView without an overlay. While `DrawFrame.overlay_bounds` is present,
the presenter routes input to MoUI and WKWebView excludes those bounds from hit
testing. Modal transitions therefore do not reorder or reattach WKWebView's
remote layer. Partial platform-view frames remain opaque white. This is
deliberately limited to modal MoUI composition over a full-window native
WebView rather than arbitrary native-view interleaving.
The macOS WebView also reserves the first 32 logical points as a drag region.
The host injects a small document-end script that reports top-bar rectangles
for links, buttons, form controls, editable elements, and explicit
`data-moui-no-drag` elements. Those rectangles remain clickable; blank points
in the same strip call AppKit's `performWindowDragWithEvent:`. This keeps a
web-owned title bar interactive without adding a native shell overlay.
Window events pass through the shared `backend` conversion helpers, and the
native host never imports `moui_wgpu_renderer`, `moui_skia_renderer`, `wgpu_mbt`, or
`moui_skia`.
The macOS service bridge routes text clipboard requests through `NSPasteboard`,
opens URLs through `NSWorkspace`, presents open/save/directory dialogs through
`NSOpenPanel` and `NSSavePanel`, presents command menus at the current pointer
position through `NSMenu`, reads/writes UTF-8 text files through the shared
text-file service contract, and reports the effective light/dark system
appearance through the shared `HostServiceBridge` contract. `NSPasteboard` exposes `changeCount` only and has no change notification API, so `PlatformServices::clipboard_events()` reports explicit `Unavailable`; apps use the debounced foreground polling fallback documented in `docs/desktop-services.md`.
`ApplicationMenu::application` items are inserted after About in the standard
application menu. The backend installs an Objective-C target/action bridge,
keeps the MoonBit command callback alive while installed, and releases the old
callback when the menu is replaced. Standard Services, Hide, and Quit items
remain AppKit-owned.
The native app entrypoint applies that reported appearance to the runtime
environment before creating the host driver, so components see the system color
scheme on their initial build. AppKit theme-change events use the shared
`Event::ThemeChanged` runtime path when emitted by the local window backend.
Right-click context-menu requests use the same `NSMenu` path and dispatch the
selected `ActionCommand` back through `HostRuntimeDriver`.
File drag/drop events emitted by the local `window/macos` backend are normalized
through `Event::DragDrop` and dispatched to `View::on_file_drop`
targets.
Native WGPU diagnostics can use either the shared Moon Cosmic provider or a platform
provider. The external [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu)
renderer defaults to the CoreText/CoreGraphics provider
for runtime measurement and glyph rasterization, explicitly composed with the
Moon Cosmic provider as fallback; the Objective-C CoreText stub lives in
`moui_text_providers/coretext`, while the selectable/composed Cosmic provider lives in
`moui_text_providers/cosmic_text`. The CoreText provider consumes the shared native
`FontSpec` payload, attempts named families from the structured family stack,
maps generic CSS families such as `ui-monospace` and `serif` to suitable macOS
fonts, registers app-provided font bytes under their requested family alias when
CoreText accepts them, and falls back to the system font for unavailable names
before the renderer tries the composed Cosmic fallback.
In that external repository, choose the text engine with
`@wgpu_renderer.native(text_engine=...)`, then compose it with
`@macos_host.entry(options=...)`. Host options can carry a
`WindowSceneResolver`; renderer options stay captured by the provider.
`core` still owns only the neutral `FontSpec`, `TextSystem`
contract, and deterministic fallback text system; it does not name concrete
macOS font files.
Native WGPU showcase and viewer entrypoints moved to
[`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu); MoUI has no `macos_wgpu`.
`AppBuilder::run_async_pump` uses the optional async launch closure exposed by
`backend/macos` for native app entrypoints that must run `moonbitlang/async`
side work on the same thread as the AppKit event pump. It lets
`examples/mo_workbench/macos_skia` interleave the Skia window pump with its
owned Pi JSONL transport worker.

The async pump is display-refresh paced: it processes input first, waits on the
window backend's `CVDisplayLink` clock when any open runtime slot owes a frame,
then pumps the redraw on the refresh boundary; idle keeps the timed sleep. The
clock callback only signals a semaphore and never enters MoonBit. Set
`MOUI_MACOS_FRAME_PACING=0` to fall back to the old timed polling when a
synchronous GPU present already waits on the display. `MOUI_FRAME_LOG=1` prints
present-to-present p50/p95/max and the count of frames that missed a refresh
every five seconds.

**Never join the window pump with `@async.all([window, ...workers])`.**
`@async.all` waits for *every* sibling, and entrypoint workers are almost always
`while true { queue.get() }` loops. Closing the window then returns only the
window task while the workers stay parked forever, so `all` never returns and
the process outlives its window: the traffic lights appear to do nothing, the
Dock icon stays, and the app can only be force-quit. Use
`@macos.run_window_with_workers(window=..., workers=[...])` instead — it treats
the window as primary and cancels the workers via
`TaskGroup::return_immediately` as soon as the window loop returns. The same
shape was present in four entrypoints (`moui_studio`, `agent_counter`,
`terminal`, `mo_workbench`); the helper exists so the correct composition is the
only one worth writing.

Select the native mainline Skia renderer by importing
`wzzc-dev/moui_skia_renderer`, adding
`@render_skia.from_env(platform=@render_skia.NativeGpuPlatform::MacOS)` to the app
builder, and capturing `MacosHostAppOptions` in `@macos.entry`. Auto mode offers
the direct Metal GPU provider first and the CPU raster provider second. The GPU
route attaches its `CAMetalLayer` to a dedicated transparent host view; if GPU
surface creation is unavailable, provider resolution falls back to CPU raster,
reads premultiplied pixels after each frame, and presents them through a
dedicated `NSImageView`. macOS Skia options default to the same system `FontMgr`
text path as the Windows and Linux Skia providers; tester-owned first-frame
smoke entrypoints explicitly select `EmptyTypeface`. These paths are
intentionally separate from the external WGPU renderer factory;

The former experimental **direct host-GPU route** (ADR 0045) moved to
[`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun) as the internal
`sun_metal` backend behind the one public `sun-raster` provider. It is no longer
a MoUI module, smoke, or composition-root provider; MoUI's default composition
roots register Skia only.
Skia is a renderer package, not a host-core `NativeRenderer` variant.
For local real Skia configuration, direct `moon run`/`moon build` commands use
the `moui_skia` prebuild hook and `MOUI_SKIA_LINK_MODE=dynamic|static|auto` to
choose the Skia library mode. Helper smoke runs can pass
`--link-mode dynamic|static|auto` to override the environment for that
invocation.
The macOS host loop drains `RendererEvent` image requests, stores only
cancellable byte-I/O tasks in `backend/common/image`, and returns the same
opaque token to the selected session. Renderer sessions own format detection,
decoding, resource caches, and applied-completion diagnostics; the host keeps
no image revision or cache-residency mirror. Applied completions request the
matching window's redraw, while stale or disposed tokens are ignored. The real
Skia smoke records matching-host async second-frame evidence only when the
token completion and repaint markers are present.

## Native Accessibility And VoiceOver Boundary

macOS AX L2 passed separately on the Showcase Accessibility Probe with 201 native
AX nodes and 18 actions at head `352b2c2cb`; it is not screen-reader evidence.
After authorization, operator `zc` ran an owner-authorized assisted VoiceOver 10
build `993` session on `zcdeMac-mini.local` (macOS 26.3 build `25D125`, arm64),
recording all 11 navigable Probe controls with matching captions and verifying
`a11y.separator` as native `AXSplitter` structural evidence. Manifest, transcript,
caption screenshots, status snapshots, and L2 reference are hash-checked under
gitignored `artifacts/`. The five-scenario matrix separately
exercises menu, modal dialog, text/native IME, dynamic live region, and
multi-window AX actions plus VoiceOver caption OCR against one clean commit;
neither record claims every state or future-OS parity.

## Text Input And IME (real-system verified)

Real-system IME verification (WeType pinyin, synthetic keyboard events, real
NSTextInputClient pipeline) passes on **both** the Sun CPU route and the Skia
GPU route as of 2026-11-21: composition preedit renders inline with underline,
the candidate window anchors at the caret rect, committed Chinese text lands in
the model (`Value:` mirror updates), and `cmd+A`/forward-delete/arrow-caret
motion behave identically. The IME runtime smoke fixtures
(`moui_tests/tester/macos_skia_ime_smoke` and the external lab's
`MoUI-Sun:moui_tests/tester/macos_sun_ime_smoke`, 8 markers each) cover the same
pipeline deterministically.

Known limitations (shared across routes, not renderer-specific):

- The platform-evidence IME step runs the real
  `moui_tests/tester/macos_skia_ime_smoke` fixture, not the Showcase. The
  fixture prints the same eight matching-host markers as the per-route smoke
  and writes `artifacts/platform-evidence/macos/ime-text-input-fixture.log`;
  `scripts/verify-macos-ime-markers.mjs` requires every marker to carry
  `app=text-input-fixture` and fails the gate with the missing marker, app, and
  absolute log path. GitHub-hosted macOS run 47358736941 provided a window
  server sufficient to make the fixture window key and passed 8/8; if a runner
  cannot do that, the bounded fixture exits with a failure marker and the gate
  fails instead of treating the absence of markers as a pass.
- The reproducible local path on a real Mac with a window server is
  `sh scripts/macos-platform-evidence.sh --log-dir artifacts/platform-evidence/macos --run-showcase-smoke --run-ime-smoke`.
  The Showcase portion requires the live `macOS renderer route:` marker after a
  successful present; the matching-host run on 2026-12-05 at implementation head
  `b7fc07a62fb1ea8398bee10bc36d89acf5fae004` observed `presenter_route=skia-hybrid`,
  `surface_route=metal-gpu`, `surface_gpu=true`, `gpu_context=available`, `present_kind=host-gpu-surface`, and `dimensions=2200x1360`, accepted by `scripts/verify-macos-route-markers.mjs`.
  The verifier fails closed on missing/ambiguous/mismatched fields, unavailable GPU context, raster fallback, or fixture/app-entrypoint provenance; `checks/platforms/macos.json` now records the actual routes as verified while preserving run 47358736941's first-frame and 8/8 IME record.
- Synthetic scroll-wheel injection (CGEvent scroll) is not delivered to the app
  by AppKit in automation contexts, so scripted scroll sweeps cannot drive the
  showcase scroll containers; the scroll pipeline itself (AppKit scrollWheel →
  runtime Scroll event → scroll container) is shared, renderer-independent code.
- Caret blink does not exist on either route (the caret is drawn solid while
  focused).
- Click-to-caret near a glyph boundary can differ by one character between the Sun and Skia shapers (their advance widths differ slightly); the click hit test is shared code, the measured caret positions are shaper-specific.

## Notifications And Permission

macOS notification delivery uses `UNUserNotificationCenter` (not the deprecated `NSUserNotificationCenter`). The backend's `PlatformChannel` handles `notification.send`, `notification.cancel`, and `permission.request(Notifications)`; other permission kinds stay `restricted`. The delegate presents banners, list entries, and sound while the app is foreground, and forwards `didReceiveNotificationResponse` as `NotificationEvent`: default click becomes `Opened`, `moui.action.<id>` becomes `Action` with the stripped action id, and dismiss becomes `Dismissed`. `app_environment` installs the shared `NotificationEventSource`; categories are registered per action set, and authorization stays lazy (first send or `permission.request`, never startup).

Notification identity is bundle-based: a bare `moon run` binary has no bundle identifier and the bridge reports an explicit `Unavailable` result instead of claiming delivery; `moui run macos` creates a minimal development `.app` under `_build/moui-run/`, ad-hoc signs it, registers it with LaunchServices, and executes the inner binary with `dev.wzzc.moui.dev.<product>.<entrypoint>` or `<manifest-id>.dev`; `moui package macos` emits a signable/notarizable `.app`. For matching-host L3, copy the packaged `.app` to `/Applications`, ad-hoc sign it with `codesign --force --deep --sign -`, register that copy with `lsregister -f`, and launch with `open -n`; launching the inner `Contents/MacOS` binary or an unregistered `_build` bundle can leave the app without a usable notification identity, even if the API reports `unavailable` only after the fact.

The first `permission.request` triggers the system prompt and completes with `restricted` while the response is pending. Query again after responding to observe `granted` or `denied`; `notification.send` returns an explicit error when permission is denied or still pending. Matching-host L3 passed on 2026-12-16 on `zcdeMac-mini.local` (macOS 26.3 build `25D125`, arm64) at implementation commit `13d3a7bb3` with Showcase packaged by `moui package macos`, copied to `/Applications`, ad-hoc signed, `lsregister -f`-registered, and launched through `open -n`: `Permission: granted`, a real banner was delivered, the default click produced `Opened id=showcase-notification-5` with `foreground: true` and the app frontmost, the system close action produced `Dismissed id=showcase-notification-9`, and the `Open` action produced `Action id=showcase-notification-10 action=open`. Evidence: `docs/evidence/macos-2026-12-16/p5/notifications.txt`; screenshots are under gitignored `artifacts/platform-evidence/macos/p5-l3/notifications/`.

## Tray
`tray.set` and `tray.remove` use an `NSStatusItem` and optional `NSMenu` on the AppKit main thread. Same-id sets update the existing item; remove tears down the status item, menu, delegate, and action targets. With actions, `menuWillOpen` emits `MenuOpened` and item targets emit `Action`; without actions the button emits `Activated`. `icon` accepts an absolute `NSImage` path and falls back to label text when loading fails; tooltip/accessibilityLabel reflect the label. macOS has no reliable status-item middle/right path, so `SecondaryActivated` is not emitted.
Matching-host L3 passed on 2026-12-06 on macOS 26.3 build `25D125` (Apple M4 arm64, Darwin `25.3.0`) at implementation commit `b86ef9424`. A temporary native probe set two items; System Events found `MoUI Tray Probe, MoUI Tray Activate`, clicked the Activate item, opened the Probe menu, and selected Open. Output recorded `MOUI_TRAY_SET ok`, `MOUI_TRAY_ACTIVATE_SET ok`, `MOUI_TRAY_EVENT id=moui-tray-activate kind=0 action=-`, `MOUI_TRAY_EVENT id=moui-tray-probe kind=2 action=-`, and `MOUI_TRAY_EVENT id=moui-tray-probe kind=3 action=open`.
Reproduction commands were `moon build` on the temporary showcase tray probe package with `--target native`, running the generated native probe binary, and System Events clicks on menu bar 2; the temporary package was removed after the run, and the probe source plus command transcript are preserved under gitignored `artifacts/platform-evidence/macos/tray-l3-2026-12-06.md`. Icon-path loading/fallback remains L2-covered and was not part of this click run; CI or simulated clicks are not L3.

## Global Shortcuts
`global-shortcut.register`/`global-shortcut.unregister` use Carbon `RegisterEventHotKey`/`UnregisterEventHotKey` on the AppKit main thread. `app_environment()` stores the event callback eagerly because it runs before `NSApplication` exists; the shared `kEventClassKeyboard`/`kEventHotKeyPressed` handler is installed on the first registration, maps the Carbon hot-key id back to the stable application id, and publishes `GlobalShortcutEvent` through `GlobalShortcutEventSource`. Keys cover letters, digits, F1-F24, navigation/editing keys, and common punctuation; unknown keys return `-2`. Conflict (`eventHotKeyExistsErr`) returns `2` instead of overwriting another app's binding. Re-registering an id releases the old hot key first; if the new registration fails, the id has no active binding and the old binding is not restored. Matching-host L3 passed on 2026-12-06 on macOS 26.3 build `25D125` (Mac16,10 arm64) at implementation commit `e1c213b57`: a temporary native probe registered `Cmd+Shift+9` as `toggle`, a second id on the same chord returned `Conflict`, and two real System Events `key code 25 using {command down, shift down}` chords each produced `MOUI_GLOBAL_SHORTCUT_EVENT id=toggle`. The temporary probe was removed; its source and transcript are under gitignored `artifacts/platform-evidence/macos/global-shortcuts-l3-2026-12-06/`. CI or simulated in-app input is not L3.

## Login Autostart
`autostart.status` and `autostart.set` use `SMAppService.mainAppService` on macOS 13+ from the AppKit main thread; a bare binary or non-`.app` bundle, macOS 12, and non-main-thread calls return `Unavailable`, never a fabricated disabled state. `set(true)` calls `registerAndReturnError:` and re-queries native status, so a successful registration can truthfully report `requires-approval`; `set(false)` calls `unregisterAndReturnError:` and verifies `NotRegistered`. Matching-host L3 passed on 2026-12-06 on `zcdeMac-mini.local` with macOS 26.3 build `25D125` (arm64, Darwin `25.3.0`) at implementation commit `224a402a6`: in a `moui run macos` ad-hoc-signed development `.app`, `MOUI_AUTOSTART_STATUS0=disabled`, `MOUI_AUTOSTART_SET_TRUE=enabled`, `MOUI_AUTOSTART_SET_FALSE=disabled`, and final status was `disabled`; the matrix is `available` for this observed chain. Ad-hoc signing or missing user approval can still yield `RequiresApproval` or a system error, which must be surfaced rather than counted as success; `sfltool dumpbtm` was not used because it hung on this host.

## File Associations And URL Schemes
`association.file.register`/`association.protocol.register` use LaunchServices `LSSetDefaultRoleHandlerForContentType`/`LSSetDefaultHandlerForURLScheme` from the AppKit main thread and verify the new default with `LSCopyDefaultRoleHandlerForContentType`/`LSCopyDefaultHandlerForURLScheme`. Registration requires a bundled `.app` whose `Info.plist` already declares the extension/MIME under `CFBundleDocumentTypes` or the scheme under `CFBundleURLTypes`; otherwise it returns `Unavailable`. `moui run macos`/`moui package macos` write those sections from `moui.project.json`; a development bundle's identity is `<bundleId>.dev`, so L3 probes must use the actual development bundle id. Unregistration removes only the MoUI default, does not restore a previous default, and verifies the binding no longer points at the current bundle. Matching-host L3 passed on 2026-12-07 on `zcdeMac-mini.local` with macOS 26.3 build `25D125` (arm64) at implementation commit `bb22c43d9` (the association implementation is unchanged at association code commit `708262f3`; that commit only splits association services into a separate source file): `moui run macos` produced `_build/moui-run/Showcase.app` from a temporary showcase `moui.project.json` declaring file `moui-p2a` -> `text/plain` and scheme `moui-p2a` with handler `dev.example.moui-p2a.dev`; the probe printed `MOUI_P2A_FILE_REGISTER_OK`/`MOUI_P2A_PROTOCOL_REGISTER_OK`, both LaunchServices queries returned `dev.example.moui-p2a.dev`, explicit unregistration printed `MOUI_P2A_FILE_UNREGISTER_OK`/`MOUI_P2A_PROTOCOL_UNREGISTER_OK`, and LaunchServices recorded `none`. The baseline queries were `nil`; while the dev app remained the sole registered claimant LaunchServices still reported it, and after temporary `lsregister -u _build/moui-run/Showcase.app` both queries returned `nil`. Because `LSSetDefault...` rejects a `NULL` handler with `paramErr` on this macOS release, unregistration retries with LaunchServices' `none` sentinel; the matrix is `available` for this observed chain. The transcript and probe sources are under gitignored `artifacts/platform-evidence/macos/p2a-l3/`.
`share.open` uses `NSSharingServicePicker` on the AppKit main thread, anchored to the key or main window's content view; no visible window returns `Unavailable`. Non-empty `title` and `text` are separate string items in that order, then a valid `url` as `NSURL`; the session retains the picker/delegate until service choice or dismissal. Matching-host L3 passed on 2026-12-07 on `zcdeMac-mini.local` macOS 26.3 build `25D125` arm64 at feature head `e0e733d1d`: `MOUI_P2C_SHARE_OK` printed, System Events exposed the `example.test` picker popover with AirDrop/Messages/Notes/... buttons, Escape dismissed it, and the process stayed alive; evidence is under gitignored `artifacts/platform-evidence/macos/p2c-l3/`.
## Native Print
`print.document` uses an `NSTextView` backed by `NSPrintOperation` on the AppKit main thread with `showsPrintPanel=true` and `showsProgressPanel=true`; the operation is presented as a document-modal sheet on the key or main visible MoUI window, and no window returns `Unavailable`. Newlines are preserved, printable page width/height come from `NSPrintInfo` with 36pt margins, and the app view tree is not touched. Matching-host L3 passed on 2026-12-07 on `zcdeMac-mini.local` macOS 26.3 build `25D125` arm64 at implementation commit `d12790f5f` (pre-rebase observation `c205da1d2`; print files byte-identical): the real AXSheet contained Page 1/2 and Page 2/2 with Cancel/Print, Escape dismissed it and PID 65371 stayed alive with sheet count 0, and the user confirmed a virtual-printer PDF. A successful `ServiceTask` means the operation was presented/accepted; cancellation is normal and physical completion is not claimed. Evidence: gitignored `artifacts/platform-evidence/macos/p2d-l3/l3-evidence.txt`.
## Single Instance And Deep Links
`SingleInstanceOptions` is opt-in; the host acquires an `flock` lock under `NSTemporaryDirectory()` before window creation and installs a Unix-domain socket. A secondary forwards up to 8192 UTF-8 bytes, exits before creating a window or UI loop, and the primary dispatches accepted frames onto the AppKit main thread, activates the visible window, and publishes through the supplied `RouteSource`. `application:openURLs:`/`openFile:`/`openFiles:` are proxied without replacing any existing delegate; a plain reopen focuses the primary without inventing a route. Matching-host L3 passed on 2026-12-07 on macOS 26.3 build `25D125` arm64 using a temporary showcase dev bundle: initial argv, native URL/file opens, forced secondary forwards, reopen focus, and malformed/oversized frames were observed, with no second process or window. Limitations: AppKit may append a real `desktop-open-file` echo after a direct file-argv launch, and a forced quit can leave an empty `.sock` file; the lock is released and the next primary recreates the endpoint.
## Application Icon (Dock)

Unbundled macOS binaries (everything launched through `moon run`/`moon build`
output) would normally show the generic system gear in the Dock. The macOS
backend applies an application-wide icon automatically:

- Unbundled binaries get the embedded MoUI Moonbud icon (`moui/backend/macos/macos_branding_icon.mbt`, generated from `resource/branding/moonbud-mascot-100.png` by `scripts/generate-macos-branding-icon.mjs`).
- Bundled `.app` binaries with `CFBundleIconFile`/`CFBundleIconName` keep the bundle-declared icon, so `Info.plist` packaging is unaffected.
- Development bundles from `moui run macos` declare no icon, so they fall back to the embedded Moonbud icon instead of a generic Dock tile.

Pass `MacosHostAppOptions::new(dock_icon_path=Some(path))` at the composition root to use a custom image (anything `NSImage` decodes). The icon is applied from the `on_ready` hook after `did_finish_launching` because the launch policy switch re-registers the app with the Dock and would reset an earlier icon.

For runtime changes, call the `wzzc-dev/window/macos` main-thread APIs: `set_application_icon_path(path)` / `set_application_icon_data(bytes)` return false when AppKit is unavailable or the image cannot be decoded, `application_is_bundled()` reports the default policy, and loading failures print and leave the previous icon in place.

## Link Flags

macOS host frameworks are injected by `moui/build.mbtx` for
`wzzc-dev/moui/backend/macos`. Skia/Ganesh libraries and their required
frameworks are generated by `moui_skia/build.mbtx` and used in two distinct
places: `moui_skia/native/moon.pkg` for binding-local tests, and the renderer's
final-application `link_configs` entry.

`moui_skia_renderer/build.mbtx` reuses the binding's build variables and registers
the final-application entry once. The binding package flags do not propagate
through a renderer dependency to an `is-main` application, while registering
the renderer entry twice would append every static archive twice.

Example `macos_skia` entrypoints should not repeat AppKit/Metal/Skia paths.
They only need an empty `cc-link-flags` override so Moon disables `tcc -run`
and uses the system linker for the final binary:

```moonbit
link: {
  "native": {
    "cc-link-flags": "",
  },
},
```

The host and binding packages declare their own link flags for AppKit,
UserNotifications, CoreText, WebKit, and Skia symbols. Missing `_objc_msgSend`,
`___CFConstantStringClassReference`, `CAMetalLayer`, `UNUserNotificationCenter`,
or Skia Ganesh symbols usually means the prebuild `link_configs` did not apply
or `tcc -run` was not disabled.

Use `moon run <package> --target native --dry-run -v` to inspect the final
`cc` command and confirm AppKit/Metal/Skia flags are present. If `moon build`
works but `moon run` fails with `tcc: error: file 'AppKit' not found`, the
entrypoint is missing the empty `cc-link-flags` override.
