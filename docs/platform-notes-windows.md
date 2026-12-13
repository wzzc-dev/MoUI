# Windows Platform Notes

Windows native examples use MSVC with Visual Studio C++ build tools and vcpkg
`zlib:x64-windows`. The Skia C++ stub is a prebuilt archive from MoUI's
`skia-stub-<skia-tag>` release, resolved by the `moui_skia` prebuild, which
owns `/std:c++20`; a regular `cl.exe`/`lib.exe` environment is enough, and
`MOUI_SKIA_STUB_CC` can still select `clang-cl.exe`. The
`MOUI_SKIA_DISABLE_PREBUILD_SKIA=1` hatch compiles a plain stub that reports
Skia unavailable, so keep it for build/link gates only. Real-Skia builds export
`MOUI_SKIA_SKIA_INCLUDE` / `MOUI_SKIA_SKIA_LIB_DIR` / `MOUI_SKIA_LINK_MODE` (or
`MOUI_SKIA_STUB_LIB`) instead of hand-editing `native/moon.pkg`.

WGPU diagnostic entrypoints use `wgpu_mbt` dynamic mode with the official
`wgpu-windows-x86_64-msvc-release.zip`. Its C stubs include `<stdatomic.h>`, so
`scripts/windows/msvc_env.ps1` provides `/experimental:c11atomics /utf-8` and
helpers add `/std:c11` only for WGPU importers; plain shells call
`Enable-MsvcGlobalC11ModeForCOnlyStubs` first.

`moui_webview` auto-detects WebView2 from `.tools/webview2/` (set up by
`scripts/windows/setup_msvc_deps.ps1 -InstallWebView2`); fallback builds report
`HostWebViewCapabilities.available=false`, while SDK builds parent controllers
to the app HWND, sync `DrawFrame.platform_views`, forward controlled
navigation/title/history/bridge events, and drain tasks after presentation.
Override with the `MOUI_WINDOWS_ENABLE_WEBVIEW2*` / `MOUI_WINDOWS_WEBVIEW2_*`
variables; the prebuild adds `-DMOUI_WINDOWS_ENABLE_WEBVIEW2` when resolved.

## Notifications

`notification.send` and `notification.cancel` use WinRT `ToastNotificationManager` / `CreateToastNotifierWithId` through the platform channel. The composition root must inject a registered `AppIdentity.windows_aumid`; a missing or empty AUMID returns `Unavailable`, and an invalid/unregistered AUMID fails closed instead of claiming delivery. Toast action buttons are rejected for now. Matching-host L3 on 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1 sent and cancelled a real toast with AUMID `dev.wzzc.moui.p4b`, but did not observe a click or action. The capability matrix therefore keeps notifications `degraded`; the remaining step is a packaged COM activator plus an observed real toast click/action. Windows has no OS notification permission prompt, so MoUI does not invent one.

## Tray
`tray.set` and `tray.remove` use `Shell_NotifyIconW` with a hidden Win32 message window. A stable `uID` per tray id makes same-id sets `NIM_MODIFY`; remove uses `NIM_DELETE` and clears menu/icon resources. Left and double-click emit `Activated`, middle-click `SecondaryActivated`, and right-click `MenuOpened` followed by `CreatePopupMenu`/`TrackPopupMenuEx` actions. Icons load through `LoadImageW(..., LR_LOADFROMFILE)`, fall back to shared `IDI_APPLICATION`, and only file-owned `HICON`s are destroyed. Tray calls and callbacks stay on the host message-pump thread; teardown removes every notification-area icon and window. Matching-host L3 on 2026-12-08 on build 10.0.26300.9974 x64 session 1 returned `TRAY_SET_OK` and `TRAY_REMOVE_OK`, but UI Automation found no notification-area icon or menu, so click/menu/action was not observed and the matrix stays `degraded`. The remaining step is to make the icon/menu observable and exercise it with real UIA.

## Global Shortcuts
`global-shortcut.register`/`global-shortcut.unregister` use Win32 `RegisterHotKey`/`UnregisterHotKey` with a hidden message window created on the host message-pump thread. `WM_HOTKEY` maps the internal hot-key id back to the stable application id and publishes `GlobalShortcutEvent`; all register/unregister calls reject other threads with `Unavailable`. `MOD_NOREPEAT` is always set, modifiers map shift/control/alt/meta to `MOD_SHIFT`/`MOD_CONTROL`/`MOD_ALT`/`MOD_WIN`, and `ERROR_HOTKEY_ALREADY_REGISTERED` returns `2`. Keys cover letters, digits, F1-F24, navigation/editing keys, and common punctuation; unsupported keys return `-2`. Re-registering an id releases the old binding first and never restores it if the replacement fails. Process teardown and explicit unregister remove every registered hot key. Matching-host L3 on 2026-12-08 on build 10.0.26300.9974 x64 session 1 registered `p4b-toggle`, reported the same-chord conflict, and delivered two `GlobalShortcutEvent id=p4b-toggle` after a `SendInput`-injected `Ctrl+Shift+9`; because simulated input is not physical trigger evidence, the matrix stays `degraded` pending a real key chord.

## Login Autostart
`autostart.status` and `autostart.set` use the current-user `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` key with a `REG_SZ` value named by `AppIdentity.windows_aumid`, falling back to `logical_id`; missing or blank identity is `Unavailable`. `set(true)` writes the quoted executable path from `GetModuleFileNameW(NULL, ...)`, normalizes a `\\?\` prefix, and re-queries the value; `set(false)` uses `RegDeleteKeyValueW` and treats a missing value as idempotent success. Only the current-user Run key is touched, no administrator rights or message pump are required, and malformed paths or registry failures return explicit errors instead of `Disabled`. Matching-host L3 on 2026-12-08 on build 10.0.26300.9974 x64 session 1 passed the Run-key sequence `disabled -> enabled -> enabled -> enabled -> disabled`; `reg query` showed the exact quoted executable while enabled and no value after disable, so the matrix is `available`.

## File Associations And URL Schemes
`association.file.register` writes a per-extension ProgID `<stable-id>.<extension>` under `HKCU\Software\Classes`, points the extension key at it, and sets `shell\open\command` to the quoted current executable plus `"%1"`; `association.protocol.register` writes `HKCU\Software\Classes\<scheme>` with `URL Protocol=""` and the same command. Values are `REG_SZ`, created with `RegCreateKeyExW`/`RegSetValueExW`, and read back before success; `GetModuleFileNameW(NULL, ...)` supplies the executable and malformed paths are rejected. MoUI deliberately does not write `UserChoice`: Windows 10/11 hashes it and rejects external writes, so the app is registered as an available handler and does not claim to force the system default; users choose it in Settings. Matching-host L3 on 2026-12-08 on build 10.0.26300.9974 x64 session 1 registered `.mouip4b`/ProgID and `mouip4b` scheme, `reg query` read back the exact command, launching a real file and URL delivered route events, and unregistration removed the keys; both file associations and protocol handler are `available`.
`share.open` uses WinRT `DataTransferManager` through `IDataTransferManagerInterop::GetForWindow`/`ShowShareUIForWindow` for a visible same-thread MoUI `HWND`; `Title`, `Text`, and `WebLink` come from the decoded request, WinRT MTA is initialized once per process, and `DataRequested` runs on the message-pump thread without touching the MoonBit runtime. Missing windows, failed activation, or missing interop return `Unavailable`; there is no clipboard, `mailto:`, or other fallback. Repeated requests reuse one COM handler per window; the window-destruction path removes it. Matching-host L3 on 2026-12-08 on build 10.0.26300.9974 x64 session 1 returned `SHARE_OPEN_OK`, but UI Automation did not observe the DataTransferManager flyout or picker, so the matrix stays `degraded` pending an observable real share UI.
## Native Print
`print.document` uses `PrintDlgExW` with `PD_RETURNDC` and GDI `StartDocW`/`TextOutW`, always opening a print dialog and only drawing after the user selects Print; the active visible same-process/same-message-pump MoUI `HWND` is the dialog owner, and missing window, printer, or DC returns `Unavailable`. Multiline text is split deterministically, wrapped with `GetTextExtentExPointW`, paginated by `StartPage`/`EndPage`, and cancel returns an explicit cancelled/unavailable result; GDI handles and DCs are released on every path. Matching-host L3 on 2026-12-08 on build 10.0.26300.9974 x64 session 1 observed the real `PrintDlgExW` dialog with Microsoft Print to PDF, found and invoked the enabled `PrintButton` through UIA, and entered the blocking print path; this proves acceptance, not physical or PDF completion, and the matrix is `available` only on that bounded meaning.
## Single Instance And Deep Links
`SingleInstanceOptions` uses `Local\MoUI.SingleInstance.<hash>` named-mutex ownership plus a message-only endpoint window and length-bounded `WM_COPYDATA` frames. The primary installs the endpoint on the host message-pump thread and publishes URL/file/argv targets through the supplied `RouteSource`; a secondary retries endpoint discovery briefly, forwards its initial target with `SendMessageTimeoutW` under a 2 s bound, attempts foreground activation, and exits without creating a window. Missing endpoints, stale mutex/endpoint races, malformed or oversized payloads fail closed without hanging or cross-thread MoonBit runtime mutation. Matching-host L3 on 2026-12-08 on build 10.0.26300.9974 x64 session 1 launched the primary with no target arguments (`argc=1`), then launched URL and file secondaries; both forwarded through `WM_COPYDATA` and surfaced in the primary as `desktop-initial` route events (secondary argv is forwarded as initial targets by design), only one primary `MBWWindowClass` stayed visible, and a malformed frame was rejected.
## MSVC Setup

```powershell
winget install --id Microsoft.VisualStudio.2022.BuildTools -e
powershell -ExecutionPolicy Bypass -File .\\scripts\\windows\\setup_msvc_deps.ps1 -InstallZlib
powershell -ExecutionPolicy Bypass -File .\\scripts\\windows\\build_windows_msvc.ps1 `
  -Package examples/showcase/windows_skia `
  -BuildOnly
powershell -ExecutionPolicy Bypass -File .\\scripts\\windows\\package_windows_app_msvc.ps1 `
  -Package examples/showcase/windows_skia `
  -AppName MoUIShowcase
```

The MSVC helper imports `vcvarsall.bat` through `vswhere`, leaves `MOON_CC`
unset, points `CC`/`CXX` at `cl.exe` for vcvars-based tools, and applies shared
`CL`/`LINK` flags for MoonBit native stubs. It
detects whether the selected package imports the WGPU provider. Skia packages
do not download or package `wgpu_native.dll`; WGPU diagnostic packages set
`MBT_WGPU_LINK_MODE=dynamic` and point `MBT_WGPU_NATIVE_ROOT` at the extracted
MSVC WGPU release. `moui_skia` no longer emits C++ stub flags into the `mbt`
compile: the stub is the prebuilt release archive and the prebuild passes
`/std:c++20` to its own `cl.exe` invocation (override with
`MOUI_SKIA_STUB_CC`, for example `clang-cl.exe`). Packaged MSVC apps use the vcpkg
`zlib:x64-windows` runtime for native image decoding. When the
Visual Studio-bundled vcpkg rejects direct classic installs, run
`setup_msvc_deps.ps1 -InstallZlib` so the dependency is installed with an
ignored repository-local manifest workspace under `.tools\\vcpkg-msvc`; the
manifest pins its own `builtin-baseline` so `zlib:x64-windows` resolves the same
port on every machine instead of tracking the latest vcpkg registry revision. Packaged
apps should be launched through the generated `run.cmd`; WGPU diagnostic
packages use that wrapper so the bundled WGPU release metadata is visible to
the dynamic loader.

To run an entrypoint directly after setup:

```powershell
powershell -ExecutionPolicy Bypass -Command "& { . .\\scripts\\windows\\msvc_env.ps1; moon run examples/showcase/windows_skia --target native }"
powershell -ExecutionPolicy Bypass -Command "& { . .\\scripts\\windows\\msvc_env.ps1; Enable-MsvcGlobalC11ModeForCOnlyStubs; moon run examples/showcase/windows_wgpu --target native }"
```

The Showcase Windows Skia route is an interactive app entrypoint. Keep
matching-host first-frame smoke in tester/backend smoke runners rather than
adding auto-exit flags to the composition root.

## Link Flags

Windows Skia/Ganesh link flags are generated by `moui_skia/build.mbtx` (from
`MOUI_SKIA_CC_LINK_FLAGS`): `moui_skia/native/moon.pkg` uses them for
binding-local tests, while `moui_skia_renderer/build.mbtx` re-emits them as one
final application `link_configs` entry. The first entry in that flag string is
the prebuilt stub archive (`MoUISkiaStub-<tag>-<platform>-<config>-<arch>.zip`
in MoUI's `skia-stub-<skia-tag>` release), so it always precedes the Skia
archives on the link line.
Every path in that string uses forward slashes: Moon tokenizes `cc-link-flags`
with shell-style escaping, so a `D:\a\MoUI\...` value reaches `link.exe` as
`D:aMoUIMoUI...` and fails with `LNK1181: cannot open input file`.
`build.mbtx` normalizes the module root and every stub/Skia path it emits.
Publishing a new stub is automated: `.github/workflows/moui-skia-stub-release.yml`
runs on pushes that touch `moui_skia/native/*.cpp|*.h`, `build.mbtx`, or the
publish script. It rebuilds every stale leg on its own runner, uploads each
archive with `GITHUB_TOKEN` to the MoUI release `skia-stub-<skia-tag>`, verifies
the asset digest and URL, and commits the refreshed
`providers.release.stub_libraries` entries. The job starts with
`publish-stub-library.sh --check`, which compares `sources_sha256` and the build
recipe's `recipe_sha256` (release workflow, `build.mbtx`, publish script); both
normalize CRLF to LF, so a Windows checkout is not mistaken for a source change,
and a recipe-only edit republishes every leg. Entries without `recipe_sha256`
fail once and migrate with one rebuild; `workflow_dispatch` with `force=true` is
an exceptional recovery hatch.
`moui_skia/scripts/publish-stub-library.sh` remains the manual path: it prints
the `gh release upload` command and the lock entry instead of touching the
release. Until MoonBit ships a `stub-cxx-flags` c/cpp split, a stale released
stub is the main risk; the `--check` mode fails when either digest does not
match a fresh local build, which is the detector. Win32 system libraries for
the window host come from `window/windows` prebuild `link_configs`. DirectWrite WGPU text uses
`moui_text_providers/directwrite` link_configs (`-lz`).

Example `windows_skia` / `windows_wgpu` entrypoints should not repeat Skia or
Win32 link flags. They only need an empty `cc-link-flags` override so Moon
disables `tcc -run` when required:

```moonbit
link: { "native": { "cc-link-flags": "" } },
```

WebView2 flags remain owned by `moui_webview/build.mbtx` `link_configs` for
`backend/windows` when the SDK is detected.

## Host Architecture

The Windows host follows the same `Event` and `HostRuntimeDriver` path as
macOS, with platform-specific ownership limited to Win32 window handles,
services, lifecycle, resize handling, text-input session synchronization, and
redraw requests. Concrete rendering is injected through
ordered `RendererProvider` values at the application entrypoint.
`backend/windows` supplies an opaque `HostSurface` with native handles, a GDI CPU presenter,
and raw-byte `HostImageSource`; concrete Skia/WGPU construction stays in
`moui_skia_renderer` and `moui_wgpu_renderer`. Text
clipboard text requests use the Win32 `CF_UNICODETEXT` API and normalize to UTF-8;
P5 L3 passed text write/read but image read/write returned unavailable, so clipboard stays degraded.
File dialogs use GetOpenFileNameW/GetSaveFileNameW and SHBrowseForFolder; P5 L3
observed Open/Save/PickDirectory with UIA and returned selected paths; URLs use
ShellExecuteW, text files use the shared UTF-8 contract, and command menus use
TrackPopupMenu. System volume uses Core Audio IAudioEndpointVolume; display info uses
EnumDisplayMonitors/GetMonitorInfoW/EnumDisplaySettingsW/GetDpiForMonitor; power uses
GetSystemPowerStatus plus app-scoped SetThreadExecutionState; theme uses AppsUseLightTheme; system menu stays unsupported (no HWND-bound HMENU/WM_COMMAND).
The native app entrypoint applies that reported theme to the runtime environment
before creating the host driver, matching the macOS startup path. Windows
theme-change events use the shared `Event::ThemeChanged` runtime path when
emitted by the local window backend.
The UI Automation bridge in `backend/windows` is a native adapter. It consumes
committed semantics snapshots/deltas, creates fragment providers, and returns
UIA actions through the runtime action entrypoint using the latest committed
node state.
It depends on the narrow `mbw_install_native_message_hook` API in
`wzzc-dev/window/windows` so the window-owned WndProc can delegate
`WM_GETOBJECT` without subclassing the HWND. Matching-host UIA L2 passed on
2026-12-05 (12/12 identifiers, eight actions, modal dialog, focus, live events,
receipts); `native_accessibility_bridge_available` is true for L2 only.
NVDA L3 passed on 2026-12-06 (11/11 navigable speech plus structural separator at
`cbb0d1ca594`); Narrator L3 is partial on 2026-12-07 (10/11 navigable speech,
`a11y.grid` blocked); text selection, slider changes, and tree patterns remain unverified. L2 stays under `artifacts/accessibility/windows/`; L3 uses
`scripts/windows-screenreader-evidence.ps1` for NVDA and `scripts/windows-narrator-evidence.ps1` for Narrator.
Right-click context-menu requests use the same `TrackPopupMenu` path and dispatch
the selected `ActionCommand` back through `HostRuntimeDriver`.
File drag/drop events emitted by the local `window/windows` backend are
normalized through `Event::DragDrop` and dispatched to
`View::on_file_drop` targets, matching the macOS host path.
The `@render_wgpu.native(...)` diagnostic factory installs the
`moui_text_providers/directwrite` provider
through the same renderer/runtime boundary used by macOS CoreText and composes
it with `moui_text_providers/cosmic_text` as fallback. Native measurement now
uses the system `IDWriteFontCollection`, `IDWriteFont::CreateFontFace`, and an
`IDWriteTextLayout` at `size_key / 64` to emit shaped cluster carets through
`moui_text_providers/text_protocol`; Windows no longer falls back to Cosmic
for native measurement. Run layout uses `IDWriteTextAnalyzer` to shape
positioned glyph placements, and alpha raster uses `IDWriteGlyphRunAnalysis`
to return a single-channel `AlphaMask`. Unsupported bidi or newline cases,
missing family coverage, color fonts, and failed DirectWrite calls return empty
payloads so the composed Cosmic fallback handles them. The provider still
validates but does not install embedded-font registration data, and native IME
remains outside this text-provider slice, so this is not a full native IME or
color-emoji completion claim. Raster glyph bytes still route through the shared
single-channel raster parser. Choose `MoonCosmic` through the factory's
`text_engine` argument.
The canonical `examples/showcase/windows_wgpu` entrypoint remains a WGPU
diagnostic; it selects the DirectWrite measurement provider with Moon Cosmic
as its internal fallback. `examples/showcase/windows_skia` is the Windows Skia
mainline and evidence application.

## DirectWrite CI And Host Boundary

The Windows-native CI job runs
`moon test moui_text_providers/directwrite --target native` and
`moon test moui_tests/text_conformance/native --target native --filter '*directwrite*'`.
The DirectWrite layout/raster tests are `#cfg(platform="windows")` gated;
non-Windows builds keep the fail-closed stubs and do not link the Windows
conformance binary. A Linux or macOS checkout therefore reports that link
limitation as an environment boundary, while Windows CI is the authoritative
execution for this slice. The provider resolves only the system DirectWrite
font collection; it does not install embedded fonts and does not claim color
emoji RGBA rasterization.

## Skia Renderer

Select Skia by importing `wzzc-dev/moui_skia_renderer`, adding
`@render_skia.from_env(platform=@render_skia.NativeGpuPlatform::Windows)` to
the app builder, and capturing `WindowsHostAppOptions` in `@windows.entry`.
The default provider order tries `skia-hybrid` on the `direct3d-gpu` surface
first and keeps `skia-raster` through the Win32 CPU presenter as recovery.
GPU attach or runtime failure switches to that CPU presenter, whose C blit
copies RGBA premultiplied readback into a top-down BGRA DIB with `StretchDIBits`;
fallback-only `moui_skia/native` rejects renderer creation instead of opening
an empty HWND.
After the first presented frame the session prints the live route; run 47370389850
recorded `presenter_route=skia-hybrid`, `surface_route=direct3d-gpu`, and `present_kind=host-gpu-surface`.
`scripts/verify-windows-route-markers.mjs` fails with expected/observed values,
source, and reproduce command `bash scripts/windows-platform-evidence.sh --skia-provider release --link-mode static`;
`route=examples/showcase/windows_skia` is not evidence, and both the script and workflow fail without the marker.
The Windows host loop drains `RendererEvent` image requests, keeps only
cancellable byte-I/O tasks, and returns token-matched completions to the
selected session. Skia or WGPU owns decode, resource caches, and completion
diagnostics; `backend/windows` keeps no image revision or cache-residency
mirror. Applied completions request redraw for the matching HWND, while stale
or disposed tokens are ignored. The required async second-frame artifact
remains matching-host pending until a Windows/MSVC run records it from a Skia
composition root.
Run 47370389850 supplies the matching-host first-frame and product-route
observation. The runtime transcript and async second-frame artifact remain
separate evidence items; non-Windows Win32 stub compile failures are host limits.

To use a preseeded local `wgpu-native` release for WGPU diagnostics instead of
the helper-managed copy, set `MBT_WGPU_NATIVE_ROOT` to the extracted MSVC
release root or pass that path as `-WgpuNativeRoot` to the Windows helper
script. MSVC dynamic roots should contain `lib\\wgpu_native.dll` and
`wgpu-native-meta\\wgpu-native-git-tag`.

## MoUI Studio (windows_skia)

The external Studio repo's `windows_skia` is the Windows Skia entrypoint,
mirroring the momark `windows_skia` template: `@windows_backend.app_environment()`
+ `entry(smoke_options=...)` + `@render_skia.from_env(platform=Windows)`, wired
to the same `@studio_app.program` composition root. `MOUI_FIRST_FRAME_EXIT=1`
enables the headless first-frame smoke.

Capability parity matches the Linux entrypoint: provider worker, compile track,
persistence, full-text search, and MCP agent transport are cross-platform;
PTY terminal, WebView preview, wall-clock FFI, and immersive titlebar are
absent with explicit degradation. File dialogs depend on the Windows service
bridge's `file_dialog` capability.

Evidence: `scripts/run-window-package-smoke.sh windows --run` or
`MOUI_FIRST_FRAME_EXIT=1 moon run windows_skia --target native` (from the Studio checkout).
