# Linux Platform Notes

`backend/linux` is a minimal native Linux host core with two windowing
backends — Wayland (xdg-shell, default) and X11 (Xlib) — sharing one API. It
uses the `wzzc-dev/window@0.5.4-0.2.13` Linux package for event-loop and window handles,
normalizes window/input events through the shared `Event` contract, and runs
the Showcase entrypoints through the same renderer/runtime boundary as macOS
and Windows. Application entrypoints supply ordered
`RendererProvider` values for concrete rendering.
`backend/linux` exposes the window package's `Window::present_rgba_pixels`
presenter, raw-byte image I/O, and opaque native surface/display handles; Skia
construction stays in `moui_skia_renderer`, while native WGPU construction lives
in the external `moui_wgpu_renderer` (`moui-mbt/moui_wgpu`).

The Wayland window path requests server-side decorations when the compositor
exposes `xdg-decoration`. If the compositor falls back to client-side
decorations, `backend/linux` reserves a small titlebar band above the MoUI
content, draws the window title and basic controls into the renderer command
stream, and translates input coordinates so application views still receive a
content-origin coordinate space.
The same adapter consumes the window package's Wayland key/modifier mapping and
current pointer coordinates: Linux backend tests cover modifier propagation into
shared keyboard events and button events using the position carried by the
window event rather than stale pointer state. The fork also exposes Wayland
data-device clipboard selection and file drag/drop events to MoUI; drag/drop
paths continue through `Event::DragDrop` before reaching `View::on_file_drop`.
Text-input focus state and IME requests are synchronized through the shared
`TextInputSession` path used by other native hosts. That session now records
`TextInputImeRequestDiagnostics` for each enabled/update request, including
grapheme-normalized cursor/anchor character positions, UTF-8 offsets for
surrounding text, the logical candidate-anchor caret rectangle, and whether
surrounding-text payloads fit the window package's IME contract.

## Windowing Backend Selection (Wayland / X11)
The window package selects its backend at startup before the MoUI host runs:

1. `MOUI_LINUX_WINDOWING=x11|wayland` forces one backend.
2. `auto` (default) prefers Wayland when `WAYLAND_DISPLAY` or
   `XDG_SESSION_TYPE=wayland` is set, uses X11 when only `DISPLAY` exists, and
   falls back to the other backend if the preferred one fails to connect.

The selection is logged to stderr as `moui windowing backend: <backend>`. On 2026-12-07 the packaged `Showcase` launched from an SSH tty printed `moui windowing backend: no display server available (tried wayland and x11)` and exited 134; no Wayland or X11 session existed, so no first frame or desktop-service L3 is claimed for that run. On 2026-12-10 the same `ubunutu2404` host had an interactive GNOME Shell 46.0/Xorg X11 `:1` session (`XDG_SESSION_TYPE=x11`, `XDG_CURRENT_DESKTOP=GNOME`, SSH access, `physicalDisplay=false` on QEMU Virtual-1), which supplied the P5 Linux 10 available / 5 degraded / 2 unsupported matching-host evidence.
`@window_linux.EventLoop::windowing_backend()` and
`Window::windowing_backend()` expose the active backend to the host:
`moui/backend/linux` uses it to skip client-side decorations (X11 uses
window-manager decorations) and to steer renderer resolution — the X11 host
binding omits the native display handle so the Skia hybrid provider rejects
GPU surfaces and the CPU raster route is used. The X11 backend presents CPU
raster frames through MIT-SHM (double-buffered) with an `XPutImage` fallback.

X11 slice limitations (matching `docs/plans/active/linux-x11-backend.md`): no
GPU surface route, no IME, no XDND drag-and-drop, and clipboard is limited to
the `CLIPBOARD` selection with `UTF8_STRING` targets. Clipboard change notifications are unavailable because this backend installs no compositor selection-change listener; apps must query `clipboard_events().availability()` and use the documented debounced foreground polling fallback in `docs/desktop-services.md` when it reports `Unavailable`.

On Wayland sessions without server-side decorations (GNOME mutter), the
backend adds client-side window management: edge/corner zones start an
interactive resize via `xdg_toplevel.resize`, and standard resize cursors are
rendered through `wp_cursor_shape_device_v1` when the compositor offers it.
macOS hosts running the app inside a VM/SPICE guest should align the guest's
`org.gnome.desktop.peripherals.mouse natural-scroll` with the host trackpad
feel, since the host client translates trackpad gestures into wheel button
events before the guest sees them.

## Notifications
`notification.send` and `notification.cancel` call `org.freedesktop.Notifications` over the session GDBus connection (`Notify` / `CloseNotification`) rather than shelling out to `gdbus`. The app name and desktop-entry hint come from `AppIdentity`; no session bus or missing notification service returns `Unavailable`, and malformed payloads fail closed. `ActionInvoked` maps `default` to `Opened` and other ids to `Action`; `NotificationClosed` maps to `Dismissed`, and both are queued through `g_idle_add` before entering the shared `NotificationEventSource`, so D-Bus callbacks never block the runtime. Linux has no notification permission prompt. Matching-host L3 passed on 2026-12-10 on `ubunutu2404` GNOME X11: dunst `1.9.2` displayed a real banner, D-Bus `Notify` supplied default and named `open` actions, external observation saw `ActionInvoked(default)` and `ActionInvoked(open)`, and the app emitted `opened`, `action action=open`, and `dismissed`; the matrix is `available`.

## Tray
`tray.set` and `tray.remove` register/unregister GDBus `org.kde.StatusNotifierItem` objects and call `org.kde.StatusNotifierWatcher.RegisterStatusNotifierItem` on the session bus. Properties include `Category`, `Id`, `Title`, `Status`, `IconName`, `IconPixmap`, `ToolTip`, and `Menu`; `Id` prefers `AppIdentity::stable_id(Linux)` and falls back to the tray id. `Activate`, `SecondaryActivate`, and `ContextMenu` are queued through `g_idle_add` before entering `TrayEventSource`, while same-id sets update the existing item. Icons accept a freedesktop `IconName`; an absolute path is explicitly `Unavailable`, and an empty icon falls back to `application-x-executable`.

Entries with actions publish a `com.canonical.dbusmenu` object at `<SNI object path>/Menu`; the SNI `Menu` property points to that object and remains `/` only when the entry has no actions. The minimal menu surface implements `GetLayout`, `GetGroupProperties`, `GetProperty`, `Event`, `EventGroup`, `AboutToShow`, `AboutToShowGroup`, `LayoutChanged`, and `ItemsPropertiesUpdated`. Root node id 0 and leaf ids 1..N follow action order; each leaf carries `label`, `enabled=true`, and `visible=true`. `Event("clicked", node_id, ...)` maps the node id back to the original action id and queues `TrayEventKind::Action` on the same `g_idle_add` path as SNI events. `EventGroup(a(isvu)) -> u` iterates the input events, returns the largest supplied timestamp (`0` when none), maps each clicked id that resolves to a current leaf back to its original action id and queues `TrayEventKind::Action` on the same `g_idle_add` path, ignores non-clicked and unknown ids, and deduplicates repeated clicked ids for one leaf; this covers the XFCE 4.18.4 physical-click transport path, which invokes `EventGroup(a(isvu)) -> u`. `AboutToShow` replies `true`; `AboutToShowGroup` reports empty update/error arrays. Both queue `MenuOpened` when the root is requested. Updating a tray entry rebuilds its menu and emits `LayoutChanged`; removing it unregisters both the SNI and dbusmenu objects. Malformed action blobs fail closed without publishing a partial menu. The action menu is L2-verified by `scripts/linux-tray-dbusmenu-smoke.sh --run`, which starts a native fixture under `dbus-run-session`, checks `Menu!=/`, `GetLayout` ids/labels, `GetGroupProperties`, `GetProperty`, empty and mixed `EventGroup` timestamp/action delivery with unknown-id and duplicate-leaf suppression, `Event` action delivery, and object removal, and stores its log under `artifacts/linux-tray-dbusmenu/`.

On 2026-12-10 the `ubunutu2404` GNOME X11 session registered SNI `:1.5023@/org/kde/StatusNotifierItem/moui_810252215` with `Title=MoUI P5`, `Id=dev.wzzc.moui.p5`, and `Menu=/` before this implementation, but no visible GNOME top-bar icon appeared (tray-on/off screenshots were identical). The isolated `dbus-run-session` smoke is L2 only and covers the XFCE transaction path without substituting a physical XFCE 4.18.4 desktop click; matching-host visibility and a real tray-shell click remain missing, so the matrix stays `degraded`. CI or simulated tray clicks do not count as L3.

## Global Shortcuts
`global-shortcut.register`/`global-shortcut.unregister` use the session GDBus `org.freedesktop.portal.GlobalShortcuts` portal. Registration calls `CreateSession`, waits for `org.freedesktop.portal.Request.Response`, then calls `BindShortcuts` with `description` and a `preferred_trigger` such as `CTRL+ALT+SHIFT+SUPER+SPACE`; `Activated` signals are matched by session and shortcut id, queued through `g_idle_add`, and published through `GlobalShortcutEventSource`. Missing portal/session bus/methods return `-1` (`Unavailable`); portal activation and IO timeouts return `-3`, name-has-no-owner returns `-4`, service activation failures return `-5`, and portal response timeouts return `-6`, all mapped to `Unavailable` with explicit activation-timeout, no-owner, activation-failed, or response-timeout reasons. Cancellation, unsupported keys, or a genuine portal binding rejection return `-2` (`Rejected`), and a duplicate chord within this app returns `2` (`Conflict`). Re-registering an id closes the old session first; failure leaves no active binding and does not restore the old one. Registration stays synchronous with bounded waits: each portal GDBus method call uses a 5s timeout and each `Request.Response` wait uses a 12s timeout, so a missing or activatable-but-ownerless portal cannot stall startup indefinitely; recovery is to ensure `xdg-desktop-portal` is installed and running or activatable, then retry registration. The portal may show an authorization/selection dialog; the synchronous classification preserves `Unavailable` vs `Rejected`/`Conflict`, so no async registration API is required for this fix (a later slice can use `ServiceAsyncQueue`). Cross-app conflict reporting depends on the portal and is not fabricated. On 2026-12-10 the `ubunutu2404` GNOME X11 session had no `org.freedesktop.portal.GlobalShortcuts` and the probe returned explicit `code=unavailable`, so the matrix stays `degraded`.

## Login Autostart
`autostart.status` and `autostart.set` write `$XDG_CONFIG_HOME/autostart/<stable-id>.desktop` (falling back to `~/.config` through GLib), preferring `AppIdentity.linux_desktop_id` and then `logical_id`; stable ids must match `[A-Za-z0-9._-]+`, reject empty/`/`/`..`/leading-dot values, and avoid duplicating a `.desktop` suffix. Entries contain `Type=Application`, `Name`, quoted and escaped `Exec` from `/proc/self/exe` with `%` doubled, `Terminal=false`, and `X-GNOME-Autostart-enabled=true`; writes are atomic with `0600`, while `Hidden=true` or `X-GNOME-Autostart-enabled=false` queries `Disabled`. `set(false)` deletes only the entry file and treats `ENOENT` as success; parse or missing-identity failures stay explicit errors rather than being guessed as disabled. Matching-host XDG L3 (write, query, remove) passed on 2026-12-10 on `ubunutu2404` GNOME X11: `disabled -> enabled -> enabled readback -> disabled`; external `.config/autostart/dev.wzzc.moui.p5.desktop` existed during the hold, had mode `0600`, and contained the exact current executable, while disable deleted it. Actual next-login launch was not observed, so login execution is not claimed; the matrix is `available` because the Windows precedent likewise proves registration/removal rather than login execution.

## File Associations And URL Schemes
`association.file.register`/`association.protocol.register` write or merge `~/.local/share/applications/<stable-id>.desktop` through GLib (`g_get_user_data_dir()`), with `Type=Application`, `Name`, quoted `Exec=<quoted exe> %U`, `Terminal=false`, and a merged `MimeType` list containing `type/subtype` or `x-scheme-handler/<scheme>`. They call `g_desktop_app_info_new_from_filename` and `g_app_info_set_as_default_for_type` to set the default. Writes are atomic with `0600`, ids are validated against traversal, and `Exec` follows desktop-entry quoting rules. Unregistration removes the MIME/scheme from the desktop entry and from `~/.config/mimeapps.list`, deleting the desktop file when empty; missing bindings are idempotent success. Without an XDG/desktop session or resolvable `/proc/self/exe`, registration returns `Unavailable`. Matching-host L3 passed on 2026-12-10 on `ubunutu2404` GNOME X11: `gio mime text/plain` returned `dev.wzzc.moui.p5.desktop`, `gio open` on a real text file delivered `MOUI_P5_ROUTE source=desktop-initial target=/tmp/macbot-p5-l3-new/p5.txt`, `xdg-mime query default x-scheme-handler/mouip5` returned the same app, and `gio open 'mouip5://open?from=p5'` delivered `MOUI_P5_ROUTE source=desktop-initial target=mouip5://open?from=p5`; both file associations and protocol handler are `available`.
`share.open` validates the payload then returns `Unavailable`: xdg-desktop-portal has no standard general-purpose `org.freedesktop.portal.Share` share-sheet interface, so MoUI does not invent a D-Bus name or substitute `OpenURI`, `Email`, `mailto:`, or clipboard. The 2026-12-10 `ubunutu2404` GNOME X11 session still exposed no standard Share portal, so matching-host Linux share UI L3 is not applicable and the matrix is `unsupported`.
## Native Print
`print.document` calls `org.freedesktop.portal.Print` through the session GLib/GDBus connection with a self-generated `%PDF-1.4` file descriptor, `modal=true`, and an empty parent string because no usable `parent_window` identifier is available; missing portal, locked-down portal, or document-generation failure returns `Unavailable`/explicit failure instead of `xdg-open` or a file-write fallback. The PDF text path accepts only WinAnsi-compatible text because no Unicode font embedding path is available; unsupported Unicode fails explicitly rather than emitting mojibake. The portal request is asynchronous: a successful `ServiceTask` means the request was accepted, not that a physical print job completed. Matching-host L3 passed on 2026-12-10 on `ubunutu2404` GNOME X11: the real `org.freedesktop.portal.Print` GTK dialog titled `MoUI P5 Print` was observed at `698x557`, and the real CUPS-PDF queue `PDF` completed job `PDF-1`, producing `Document_from-job_1.pdf` (4891 bytes, 1 page). This is CUPS-PDF virtual output; no physical printer is claimed and the matrix is `available`.
## Single Instance And Deep Links
`SingleInstanceOptions` claims the session-bus name `dev.moui.SingleInstance.<hash>` through GLib/GDBus and exports `dev.moui.SingleInstance.Activate((ay))`; the primary publishes accepted URL/file/argv frames in order on the GLib main loop through the supplied `RouteSource`. A secondary calls `Activate` with a bounded frame and exits without creating a window. Missing session bus, registration failure, or a held name that cannot be activated returns an explicit unavailable/failed result and falls back to normal multi-instance startup; no single-instance guarantee is claimed there. Matching-host Linux L3 remains explicitly pending; CI only proves compile/contract behavior.
## System Volume
`system-volume.get`/`set-level`/`set-muted` use libpulse to resolve the default PulseAudio-compatible sink, read its normalized average volume as `level_percent` 0..100 plus `muted`, set the sink volume/mute, and read the exact state back; a missing server, default sink, or failed operation returns `Unavailable`/explicit failure and never a fixed value. Matching-host L3 passed on 2026-12-10 on `ubunutu2404` GNOME X11 against default sink `macbot`: initial `37/false`, set-level `37`, set-muted `37/true`, independent `pactl` read `37%` and `Mute: yes`, and restore `Mute: no`. The sink is `module-null-sink`; physical audio output is not claimed and the matrix is `available`.
## Display Information
`display.list` enumerates Wayland `wl_output` (geometry, name/description, current mode, refresh, scale) or X11/XRandR connected outputs and intersects X11 `_NET_WORKAREA` with the CRTC geometry; Wayland reports the full output as work area because no standard work-area protocol exists, and `is_primary` is false because `wl_output` has no primary concept. Empty/invalid displays or a missing display server fail closed, negative secondary coordinates are preserved. On 2026-12-10 the `ubunutu2404` GNOME X11 session returned `Virtual-1`, `1024x768`, `scale=100`, `refresh_millihz=74993`, and work `(0,32,1024,736)`, but `physicalDisplay=false` on QEMU Virtual-1 with no physical monitor, so the matrix stays `degraded`.
## Power Management
`power.status` reads `on_ac`, `battery_percent`, and app-local `sleep_inhibited` from `/sys/class/power_supply`; `power.set-sleep-inhibited` calls `org.freedesktop.login1.Manager.Inhibit`, holds the returned fd, reports only this app's inhibition, and closes the fd on release/exit. Missing sysfs entries, no D-Bus/system login1, or a denied Inhibit fail explicitly. On 2026-12-10 the `ubunutu2404` GNOME X11 session had an empty `/sys/class/power_supply`; status, inhibit, and release failed explicitly, so the matrix stays `degraded`.
## System Menu
`MenuServices.install_application` is not backed by a Linux system application-menu implementation in this batch: there is no GTK/GApplication/GMenu bridge and no `org.gtk.Menus` application-menu publisher, and `DesktopHostServices::set_application_menu` remains default-unavailable. The tray-only `com.canonical.dbusmenu` implementation is an action-menu transport for `StatusNotifierItem` entries, not a system application-menu publisher. The in-view `menu_bar` is not a system menu; on 2026-12-10 the `ubunutu2404` GNOME X11 session still had no system application-menu publisher and the implementation has no GTK bridge, so the capability is explicitly `unsupported` rather than substituting a view-local menu.
## Runtime Requirements
Linux runtime requirements are intentionally native:

- On a Debian-family host, `scripts/set_linux_deps.sh` installs the package
  sets below in one step. The default set covers the Wayland window core,
  GLib/zlib link libraries, Weston for headless compositor checks, zenity,
  and the Skia renderer stack. `--minimal` restricts the install to the core
  Wayland build/runtime set, `--wayland` installs only the MoonBit toolchain
  plus the Wayland prebuild set (no X11, smoke, Skia, or runtime extras; use it
  on hosts that only run validators and tool tests), `--with-webview` adds
  WebKitGTK development packages for native WebView support, and
  `--print-packages` shows the exact apt list for the selected set before
  installing:
  ```sh
  sh scripts/set_linux_deps.sh                 # full default set (Skia included)
  sh scripts/set_linux_deps.sh --minimal       # core Wayland build/runtime only
  sh scripts/set_linux_deps.sh --wayland       # toolchain + Wayland prebuild only
  sh scripts/set_linux_deps.sh --with-webview  # + WebKitGTK native WebView
  sh scripts/set_linux_deps.sh --check         # verify the installed set
  ```
  The `wzzc-dev/window` prebuild generates the Wayland protocol bindings on
  Linux, and every MoonBit-backed repository tool resolves that module, so even
  a validator-only host needs `--wayland` (this is why the ubuntu PR static
  guards job installs it).
  The individual requirements below describe what each package set provides
  and how the MoUI prebuilds consume them.

- A Wayland compositor, or an X server (desktop Xorg, Xvfb, or XWayland) when
  forcing or falling back to the X11 backend. For repeatable headless checks,
  run Weston with the headless backend and point `WAYLAND_DISPLAY` at its
  socket, or run `Xvfb` and point `DISPLAY` at it.
- The Vulkan loader development symlink (`libvulkan-dev` on Debian/Ubuntu) for
  every native Skia link. `moui_skia/build.mbtx` appends `-lvulkan`, so the
  linker needs `/usr/lib/<arch>-linux-gnu/libvulkan.so`; a runtime-only
  `libvulkan.so.1` is not enough and fails with `cannot find -lvulkan` even for
  CPU-only raster tests. Install it with `sh scripts/set_linux_deps.sh` or
  `sudo apt-get install -y libvulkan-dev`, and use
  `LIBRARY_PATH=<dir-with-libvulkan.so>` only as a documented no-root
  developer fallback. A usable Vulkan device is still required only when
  running WGPU diagnostics; headless software validation can use Mesa llvmpipe
  through `vulkan-swrast`/Lavapipe when hardware Vulkan is not available.
- Wayland development headers and generated xdg-shell protocol sources, plus
  X11 development headers (`libx11-dev`, `libxext-dev`, `libxrandr-dev`) for
  the `wzzc-dev/window@0.5.4-0.2.13` native stubs.
- `wl_data_device_manager` from the compositor for native clipboard selection
  and file drag/drop runtime behavior.
- XDG desktop integration for Linux services: OpenURI goes through
  xdg-desktop-portal when available and falls back to the desktop opener;
  file-dialog selections use xdg-desktop-portal with `zenity` as the fallback
  dialog provider. Install `zenity` if portal is not available:
  ```sh
  sudo apt-get install zenity
  ```
  When neither portal nor zenity is available, file and folder selection
  silently returns cancelled, and the app prints a diagnostic message to stdout.
- zlib / pthread / fontconfig system libraries for the final native link.
  `moui/build.mbtx` owns the `backend/linux` zlib entry,
  `moui_skia/build.mbtx` owns the Skia binding's pthread/fontconfig stack, and
  `moui_text_providers/build.mbtx` owns `moui_text_providers/fontconfig`. Linux example entrypoints
  should not repeat `-lz` or fontconfig stacks; they only need an empty
  `cc-link-flags` override so Moon disables `tcc -run` when required.
- glib-2.0 development headers and runtime library. `backend/linux`
  drives `@services.TimerSource` subscriptions through GLib timeout sources
  (`g_timeout_add` / `g_source_remove`). The window loop polls X11/Wayland
  directly, so the backend's wait hook pumps the GLib default context and sets
  the next `WaitUntil` deadline from the earliest pending GLib timeout. The
  `moui` prebuild resolves `glib-2.0` through `pkg-config` and feeds the
  resulting `-I` include flags into `stub-cc-flags` and merges the libs into
  the `backend/linux` `link_configs` entry. On hosts where `pkg-config` cannot
  find `glib-2.0`, both resolve to empty (the C stub body is guarded by
  `#ifdef __linux__` and only matters on Linux). Distro-specific setups can
  override the resolved flags with `MOUI_LINUX_GLIB_STUB_CC_FLAGS` and
  `MOUI_LINUX_GLIB_CC_LINK_FLAGS`.
- WebKitGTK development packages (`libwebkit2gtk-4.1-dev` or `4.0`) for native
  WebView support. The `moui_webview` prebuild auto-detects
  `gtk+-3.0` with `webkit2gtk-4.1` or `webkit2gtk-4.0` through `pkg-config`;
  if found, it enables the native bridge. Fallback builds do not link WebKitGTK
  and report WebView unavailable. Distro-specific setups can override the
  detection with `MOUI_LINUX_WEBKITGTK_STUB_CC_FLAGS` and
  `MOUI_LINUX_WEBKITGTK_CC_LINK_FLAGS`.

## Linux RISC-V64 Cross-build
MoUI's first Linux RISC-V64 path is an experimental architecture variant of
the canonical `linux/skia` route. It targets `riscv64-linux-gnu` (glibc/LP64D)
and deliberately selects Skia Raster with static linking. Vulkan, WGPU,
WebView, and matching-device Wayland runtime claims are outside this first
slice.

The fixture is locked to Ubuntu Base 24.04.4 RISC-V64 and Zig 0.16.0 in
`checks/toolchains/linux-riscv64.json`. On a Linux host with
`qemu-user-static`, prepare the sysroot and run the L0-L2 helper:

```sh
bash scripts/prepare-linux-riscv64-sysroot.sh \
  --output .cache/moui/riscv64/sysroot/ubuntu-24.04.4-riscv64
bash scripts/linux-riscv64-cross-build.sh \
  --sysroot .cache/moui/riscv64/sysroot/ubuntu-24.04.4-riscv64 \
  --run-qemu
```

The helper sets `MOON_CC`/`MOON_AR` to Zig wrappers, redirects `pkg-config` to
the target sysroot, builds `examples/showcase/linux_skia` and the offscreen
Skia renderer/text smokes in Moon Release mode, then verifies ELF64, the RISC-V
machine, the LP64D glibc interpreter, static Skia, and the absence of a Vulkan
dependency. The evidence directory includes the complete target package list,
the sysroot file-checksum manifest, ELF reports, executable checksums, and smoke
logs. `--run-qemu` chroots into the target rootfs for dynamic libraries,
fontconfig, and fonts, and executes only renderer-owned offscreen smokes; it
does not prove a Wayland compositor, input, IME, clipboard, or desktop service.

Cross-build details worth knowing when touching this route:

- The Zig wrapper links against the sysroot `libstdc++` (the Skia release
  archive is built with libstdc++, not zig's bundled libc++) and drops
  `-lstdc++`/`-lc++` from link inputs so zig does not substitute its own
  libc++. It also strips the `--sysroot` prefix from absolute `-L` paths
  (zig re-adds it) and maps host-absolute library dirs (e.g. the Skia
  release cache) into the sysroot via stable symlinks.
- moon links host-prebuilt x86_64 runtime objects (`simdutf.o`,
  `moonbit_simdutf.o`, `libbacktrace.a`) from the toolchain lib dir. The
  helper hides the simdutf objects and substitutes a small riscv64
  libbacktrace implementation
  (`scripts/moui-riscv64-libbacktrace-stub.c`) for the duration of the
  cross build, restoring everything afterwards.
- QEMU smokes run under a pseudo-terminal so MoonBit's buffered stdout is
  flushed per line; otherwise failure details printed immediately before
  `fail_smoke`'s `abort()` are lost.
- Set `MOUI_RISCV64_QEMU_GDB=1` (and install `gdb-multiarch`) to run the
  text-emoji smoke under gdb via QEMU's gdbstub and print a backtrace at
  SIGABRT.
- The locked sysroot includes `fonts-noto-cjk`: the text/emoji smoke
  renders CJK composition text, and without a CJK font fontconfig cannot
  fall back, leaving the composed line without dark pixels.

The helper self-test requires no downloaded sysroot and pins the explicit
failure diagnostics for the wrong architecture/ABI, missing target `.pc`
files, and accidental Vulkan enablement:

```sh
bash scripts/test-linux-riscv64-cross-build.sh
```

The architecture evidence contract lives in
`checks/architecture-evidence/linux-skia-riscv64.json`. Keep its `ready=false`
and `runtimeL3.status=pending` until a real RISC-V64 Wayland device produces
matching-host evidence. A device run uses the existing Linux Showcase command
and remains a separate L3 promotion step. Copy the cross-built Showcase ELF to
the matching RISC-V64 Wayland device, then collect first-frame, input, IME,
clipboard, and service logs with:

```sh
MOUI_SKIA_RENDERER=skia-raster ./linux_skia.exe
```

## Running
Useful focused commands on a configured Linux host:

```sh
moon test moui/backend/linux --target native
moon build examples/showcase/linux_skia --target native
moon run examples/showcase/linux_skia --target native
```

The ordinary Linux Skia entrypoints are interactive app entrypoints. Keep
matching-host first-frame smoke in tester/backend smoke runners and store those
logs under ignored `artifacts/` paths when they are needed for release notes.

When validating from a Linux VM mounted over the same checkout as a macOS or
Windows host, keep native build output isolated. Either run `moon clean` before
switching hosts or copy the checkout to a Linux-local temporary directory
without `_build`; the native archive and MoonDB files are host-specific and can
be corrupted by cross-host reuse.

## WGPU Diagnostics (external)
Native WGPU diagnostics moved to
[`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu); this checkout no
longer contains the renderer module or a `linux_wgpu` showcase entrypoint. That
repository's WGPU diagnostic factory composes the Linux
`moui_text_providers/fontconfig` provider with the shared Moon Cosmic fallback:
fontconfig family resolution, FreeType rasterization, HarfBuzz shaping,
embedded-font registration, and a narrow color-emoji path. Use the external
repository and its own tests/CI when working on WGPU diagnostics; use
`linux_skia` here for the mainline renderer path.

## Skia Renderer
Select the native mainline Skia renderer by importing
`wzzc-dev/moui_skia_renderer`, adding
`@render_skia.from_env(platform=@render_skia.NativeGpuPlatform::Linux)` to the
app builder, and capturing `LinuxHostAppOptions` in `@linux.entry`. The
provider binds a `RendererSession` backed by `@render_skia.SkiaRasterRenderer`
and presents the CPU pixel
frame through a narrow API exposed by
`wzzc-dev/window/linux`. That window package owns the Wayland objects and
provides `Window::present_rgba_pixels`, implemented with reusable `wl_shm`
buffers, buffer-release tracking, `wl_surface_attach`, damage, commit, and
display flush. Keeping the `wl_shm` presenter in the window backend avoids
duplicating Wayland registry and buffer ownership in MoUI.
Linux native WebView support is auto-detected via `pkg-config`. When
WebKitGTK development packages are installed, the host syncs placements from
`DrawFrame.platform_views` using the Wayland surface handle, offsets placement
below client decorations when needed, pumps the GTK main context from the Linux
event-loop wait path, forwards validated navigation/title/history/bridge events
through the `WebViewHost`, and drains `WebViewController` tasks after frame
rendering. macOS, Windows, and Linux native bridges enforce the shared
`WebViewSecurityPolicy` before committing a navigation; blocked URLs produce a
`NavigationFailed` event. Matching-host smoke is still required before
promoting Linux WebView runtime observation beyond package-level compile coverage.
The Linux host loop drains `RendererEvent` image requests, keeps only
cancellable byte-I/O tasks, and returns token-matched completions to the
selected session. Linux reads local files into `HostImageSource` bytes; the
selected renderer owns decode, resource caches, and completion diagnostics.
Applied completions request redraw for the matching Wayland window, while stale
or disposed tokens are ignored. Package tests cover the host route from a
loading first-frame request through completion, repaint request, and second
presented frame. The required
async second-frame runtime artifact remains matching-host pending until a
Wayland run records it from a Skia composition root. Package tests do not prove
a real Wayland compositor presented Showcase frames;
those claims still require matching-host runtime runs and smoke logs
manifest entries.

## Runtime Evidence
X11 backend validation runs the window-module smoke natively on a Linux host
or the UTM Ubuntu VM (`scripts/linux-x11-vm-smoke.sh`): the X11 forced leg,
the `auto`-selection leg (DISPLAY-only), and the Wayland regression leg
(headless Weston). Sentinel evidence lands in `artifacts/linux-x11-vm/`.
Skia first-frame evidence below is recorded on the matching Wayland host; the
X11 slice is CPU raster only.

### X11 acceptance evidence (2026-12-13)

The full smoke passed on the x86_64 `ubunutu2404` host (Ubuntu 24.04.3 LTS,
kernel `6.8.0-147-generic`, Xvfb 21.1.12, Weston 13.0.0; the SSH tty had no
`DISPLAY` or `WAYLAND_DISPLAY`). The run used baseline `origin/main`
`3f4ccdd4a93f6c16657713e5d0a72beb23b0f69e`:

| Check | Command | Result |
|---|---|---|
| Full smoke | `bash scripts/linux-x11-vm-smoke.sh` | exit 0; forced X11, DISPLAY-only `auto` → X11, and headless-Weston Wayland legs all passed |
| Native backend tests | `dbus-run-session -- moon test moui/backend/linux --target native` | 77/77 passed |
| Window Linux tests | `moon test window/modules/window/linux --target native` | 16/16 passed |

The smoke's X11 leg printed `moui windowing backend: x11
(MOUI_LINUX_WINDOWING)`, `MOUILinuxSmoke: present result=0`, the Xlib-style
handles (`xdg_surface=0x0`, `xdg_toplevel=0x0`), and the full `ready` →
`destroy requested` → `destroyed` → `finished` chain. The `auto` leg printed
`moui windowing backend: x11 (auto)` with `DISPLAY` set and no Wayland
variables; it also completed the same chain. For the regression direction,
`MOUI_LINUX_WINDOWING=wayland` and `MOUI_LINUX_WINDOWING=auto` with
`WAYLAND_DISPLAY` set (and `DISPLAY` unset for `auto`) both printed
`moui windowing backend: wayland ...` and completed the chain under Weston
13.0.0. Headless Xvfb reports pointer/keyboard as `pending` because no
operator input exists; that is not an input failure.

One forced-Wayland retry initially printed `moui windowing backend: wayland
requested but connection failed` because the compositor and client used
different `XDG_RUNTIME_DIR` values. Re-running with both on the same runtime
directory passed; this is a harness setup caveat, not an X11 or Wayland
regression.

The plain `moon test moui/backend/linux --target native` invocation inherited
an unhealthy ambient session `xdg-desktop-portal` and returned 75/77 because
the global-shortcut and print portal paths reported generic errors instead of
`Unavailable`. Re-running the same suite in an isolated `dbus-run-session`
passed 77/77; no X11 test failed. The isolated run is the portable command
above. Raw logs and the host/tool/blocker probe are in
`artifacts/linux-x11-vm/` (`full-smoke-console.log`, `x11-smoke.log`,
`auto-smoke.log`, `wayland-smoke.log`, `build.log`, `weston.log`,
`moui-backend-linux-test-dbus-run-session.log`, `window-linux-test.log`,
`host-identity.log`, and the `selection-*.log` files).

This is x86_64 Xvfb/Weston evidence only. It does not claim a matching
physical display, an arm64 binary, or the UTM arm64 VM route. The current host
has no UTM `utmctl`, no `qemu-system-aarch64`/`qemu-aarch64`, no `zig`, and no
aarch64 sysroot, so the cross-built arm64 acceptance item remains blocked.

For Linux Skia runtime evidence, first run the fail-closed host gate:

```sh
bash scripts/linux-platform-evidence.sh --host-check-only \
  --log-dir artifacts/platform-evidence/linux
```
It requires `/dev/dri/renderD*`, live Wayland under `XDG_RUNTIME_DIR`, and a
non-CPU `vulkaninfo --summary` device; otherwise it records
`host_check_status=failed`, `gpu_first_frame_status=blocked`, and
`route_status=unverified` without building. After it passes, record logs with
`MOUI_FIRST_FRAME_EXIT=1 moon run examples/showcase/linux_skia --target native`
and `scripts/run-window-package-smoke.sh linux --run`; the Showcase log needs
the first-frame marker and the `skia-hybrid` / `vulkan-gpu` / `surface_gpu=true` /
`host-gpu-surface` route line via `scripts/verify-linux-route-markers.mjs`.

The window package carries a consumer-style Linux smoke for this dependency
surface. On a matching Wayland host, run
`scripts/run-window-package-smoke.sh linux --run` to exercise
surface creation, public Wayland handles, `Window::present_rgba_pixels`, resize,
redraw, IME request state, and clean shutdown. Add `--require-input` or
`WINDOW_MOUI_LINUX_REQUIRE_INPUT=1` only when representative pointer/keyboard
input is observed. Linux clipboard selection, file dialogs, text-file reads and
writes, desktop URL opening, IME composition/cursor geometry, and file
drag/drop are implemented host-service/input paths, but they remain
matching-host runtime evidence boundaries: cite only logs that exercised the
actual desktop/compositor service, not the package preflight summary alone.
Record dependency-level facts from the `wzzc-dev/window@0.5.4-0.2.13`
package smoke artifacts; keep the MoUI Showcase `linux_skia` run as the
mainline application observation. Native WGPU diagnostics are external
(`moui-mbt/moui_wgpu`) and are not observed through this checkout.

Linux WebView runtime evidence belongs to a matching-host tester/backend probe.
Package tests cover pure event/command mapping and fallback capability paths,
but cannot prove that a real WebKitGTK view was presented.

`examples/showcase/linux_skia` selects the canonical Linux Skia provider route.
Configure real Skia link flags before relying on native Skia-rendered pixels.
The default JetBrains Linux provider links fontconfig, FreeType, and HarfBuzz;
with those libraries available, `moui_skia` builds a system `FontMgr` through
fontconfig and falls back to common font directories such as `/usr/share/fonts`
when fontconfig reports no families. Missing CJK or emoji glyph coverage still
depends on installed system fonts, and full mixed-script fallback runs remain a
text-system follow-up rather than a Linux backend responsibility.

Linux native context menus use the shared `HostServiceBridge::ShowMenu`
contract. The backend encodes enabled command rows for a desktop menu picker,
dispatches the selected `ActionCommand` through `HostRuntimeDriver`, and reports
an unavailable response when the configured desktop menu tool is absent.

Linux AT-SPI accessibility stays behind `backend/linux`: committed snapshots/deltas publish through GDBus, actions return through the shared runtime entrypoint, and windows tear down cleanly. On matching host `ubunutu2404` (Ubuntu 24.04.5 LTS, kernel `6.8.0-147-generic`, x86_64; Weston 13.0.0 headless, isolated `dbus-run-session`, libatspi 2.52.0), `dbus-run-session -- node scripts/record-linux-accessibility-evidence.mjs --require-passed --skip-build` then `node scripts/validate-linux-accessibility-evidence.mjs` passed L2 at commit `0931366ad9ced42a21785333a68e58dcc6e587c5` with 12/12 IDs, 14/14 actions, real dialog open/dismiss, focus/live signals, generation-tracked runtime receipts, clean disposal, and hashed host/commit artifact provenance; tree, action, focus, dialog, lifecycle, host, commit, or artifact drift fails closed. The L2 manifest sha256 is `dac6a40c2e41acf14f0b095ec51dc7b905d313036a12932af30831132fd5f228`; the separately kept Showcase build log is `artifacts/accessibility/linux/build-host-0931366.log` (`2640ec1d93c0aa3bc7afcf86ba996e77a0798df9814915b9dcfc7da6edf8183c`).

The Linux CSD titlebar is host-painted chrome, so it publishes an additive
synthetic AT-SPI subtree rather than fabricated ViewNodes. Attached
client-decorated windows link a "Window controls" panel under the committed
window root with Close, Minimize, and Maximize/Restore `push button` children;
the reserved high ID range is stable across rebuilds and maximize/restore,
frames come from `linux_titlebar_button_slot_rect`, and disabled or hidden
buttons are not published as actionable. Full/delta commits relink the panel,
unchanged fingerprints avoid duplicate nodes, and dispose removes every
synthetic node. AT-SPI `DoAction(0)` enters `activate_titlebar_button`, the
same `WindowRequest` path as pointer release; ordinary view nodes remain on the
generation-checked runtime semantics path. On 2026-12-12,
`dbus-run-session -- node scripts/record-linux-csd-titlebar-evidence.mjs
--require-passed --skip-build` passed L2 on `ubunutu2404` (Ubuntu 24.04.3 LTS,
kernel `6.8.0-147-generic`, x86_64; Weston 13 headless, libatspi 2.52.0) at
commit `0d6c9fff05fb`, observing all three buttons plus Maximize→Restore→
Maximize, minimize `ICONIFIED`, close bus disappearance, and clean lifecycle
disposal. The manifest is `artifacts/accessibility/linux-csd-titlebar/manifest.json`
(sha256 `980d910376a7d9168acdb886dcf95c22ef9fd75f0cdd0641e55a9db0ee347eb1`),
and `scripts/record-linux-accessibility-evidence.mjs` still passes unchanged.
This is L2 AT-SPI client evidence, not screen-reader L3.

This raises only L2 AT-SPI client capability, so `native_accessibility_bridge_available=true` means a real client can query and operate the Probe tree. The L2 record itself does not claim a physical desktop session, screen-reader navigation, spoken output, keyboard focus traversal, the optional libatspi action cache, or Vulkan/GPU; session-bus object export and package tests alone remain insufficient matching-host evidence. Linux screen-reader L3 is a separate fail-closed lane, and the L2 record is not rewritten or promoted. On 2026-12-07 an owner-authorized (`wzzc-dev`, `owner-authorized-assisted`) interactive GNOME X11 session on the same host/OS/architecture and commit ran system `/usr/bin/orca` 46.1 (`46.1-1ubuntu1`, PID `3946833`) with speech-dispatcher 0.12.0~rc2 (`0.12.0~rc2-2build3`, PID `3946806`) over PulseAudio/PipeWire sink `alsa_output.pci-0000_00_03.0.analog-stereo` on `/dev/snd/pcmC0D0p`. The producer was launched inside the GNOME session (VNC operator display), not from SSH: `session.ssh=false`, `session.interactive=true`, `session.headless=false`, and `screenReaderControlAutomationUsed=false`. Real Orca navigation observed all 11 navigable Probe controls with the exact commands recorded in the manifest and captured the actual speech-log output; `a11y.separator` remains structural native evidence, not a navigation/speech event. The Showcase binary built from the same commit has sha256 `43b36f168a39a6d77cfcc469e98e757acf0c769b3d7866efc9512a5d757096e7`. The passed L3 manifest sha256 is `8f1d7048b3e88f2bc1dc110e66ba8cb1a124e14f51c356c1dc34f78e89761ef4`; the Orca speech log sha256 is `902bb47309f0ed3974ee00420187c97369ed62ba81aea222b58cb77e9a6babf7`. `node scripts/validate-linux-orca-evidence.mjs --manifest artifacts/accessibility/linux/orca-full/manifest.json --require-passed` passed on the recording host. Headless Weston/Xvfb, SSH ttys, Orca-CLI substitutes, missing audio, partial records, and placeholders are rejected; physical display, exhaustive control/state parity, and future desktop versions remain unverified. See `scripts/linux-orca-evidence.md`.

### Remaining Gaps

Remaining Linux gaps stay visible in `backend/linux.readiness()`:

- Linux P5 on 2026-12-10 GNOME X11 now covers text clipboard plus external
  xclip, file-dialog, associations, protocol handling, and open URL; image
  clipboard remains unavailable, and IME/file drag/drop still need matching-host
  Wayland/desktop-service observation rather than package preflight alone.

#### WSL2 Verification Progress (2026-07-11)

On 2026-07-11, an end-to-end runtime evidence capture was completed on WSL2 + WSLg (Debian 13 on Windows):

```sh
bash window/scripts/capture_moui_runtime_evidence.sh linux \
  --log artifacts/platform-evidence/linux/moui-linux-runtime.log
```

**Passed:**
- ✅ Wayland surface/handles/present/cursor/resize/redraw — all working correctly
- ✅ **IME probe: all 8 fields passed** (`enabled`, `hint`, `surrounding`, `cursor`, `updated`, `updated_hint`, `updated_cursor`, `disabled` all `true`)
- ✅ Clipboard data device: `clipboard=true clipboard_roundtrip=true drag_drop=true`
- ✅ `check_ci.sh` CI check passed

**Still requires a real Wayland desktop:**
- ❌ Interactive pointer/keyboard input (cannot be sent automatically in WSL2)
- ❌ Complete destroy sequence (requires focused window interaction)

The IME protocol functionality has been verified via WSL2. Full L3 runtime
pass requires running `WINDOW_MOUI_LINUX_REQUIRE_INPUT=1` mode on a real Wayland
desktop (Ubuntu 24.04+) with actual keyboard presses and mouse clicks.

## MoUI Studio (linux_skia)

The external Studio repo's `linux_skia` is the Linux Skia entrypoint,
following the external MoMark template: `@linux_backend.app_environment()` +
`entry(smoke_options=...)` + `@render_skia.from_env(platform=Linux)`, wired to
the same `@studio_app.program` composition root as the macOS and Web entries.
The `MOUI_FIRST_FRAME_EXIT=1` smoke convention is supported for headless
evidence.

Capability parity: the provider worker (async `@http`), compile track
(`moon` subprocess), project/workspace persistence (`x/fs`), full-text search,
and MCP agent stdio transport are shared cross-platform. Explicitly absent on
this platform (each degrades with a structured message, never a crash):

- PTY terminal (macOS-only `pty.c` stub); the Teaching terminal chip is not
  rendered.
- WebView live preview (macOS-only WKWebView); Frame preview remains
  available.
- Wall-clock FFI (macOS-only); timestamps fall back to the constant clock.
- Immersive titlebar and window drag (macOS-only window frame integration).

File dialogs (`pick_directory`) depend on the Linux service bridge's
`file_dialog` capability; when the host does not provide one, import/export
actions grey out with an explanatory notice.

Evidence: `scripts/run-window-package-smoke.sh linux --run` or
`MOUI_FIRST_FRAME_EXIT=1 moon run linux_skia --target native` (from the Studio checkout).
