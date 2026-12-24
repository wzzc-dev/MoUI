# Platform Host Contract

> This document describes the shared boundary contract of `moui/backend`. For an overview,
> see [Architecture](architecture.md).

Root `backend` defines platform-neutral protocols and DTOs: input capabilities,
coordinate policies, `Event`, `WindowId`, window requests, services, IME,
accessibility, and platform views. `SurfaceMetrics` lives in `core`. Per ADR
0059, `HostRuntimeDriver` and `RedrawScheduler` live in `moui/apphost`;
`HostWallClock` stays in `moui/runtime`. `backend/common` imports `apphost` for
the host pump and does not import `moui/runtime` directly.

`backend/common` implements the contract. It owns `WindowRegistry`,
`WindowRequestQueue`, the unique platform-window map, lifecycle/frame/input
state, text-input synchronization, and service adapters. It converts
already-neutral Close, Focus, resize/scale, redraw, and surface lifecycle facts
to `Event`, keeps surface lifecycle state, and normalizes logical
coordinates. It imports this contract but is not imported by it. Raw native
pointer, keyboard, IME, drag, and modifier decoding belongs to the concrete
platform backend; WeChat's direct Canvas2D callbacks remain a deliberately
non-window-hosted exception.

Pointer decoding preserves stream identity: `PointerEvent.id` carries the host
finger id, with `0` reserved for the primary stream (mouse, pen, trackpad, and
any host that reports no finger identity), and `PointerEvent.pressure` is
normalized to `0.0..=1.0` where `1.0` means the host gave no pressure signal.
Decoders must forward both fields when they rebase, replay, or synthesize an
event, because the runtime keys pointer capture and the frame-tick re-sample by
`PointerEvent.id` and treats hover and focus as owned by the primary stream.
Keyboard decoding keeps the logical `KeyboardEvent.key` and the DOM-style
physical `KeyboardEvent.code` separate; window-hosted backends derive `code`
from the platform `PhysicalKey` (`KeyA`, `Digit1`, `ArrowLeft`, …) and leave it
empty when the host reports no physical identity.

Root `backend` exposes the closure-based `WindowRequests` port;
`backend/common` implements it with `WindowRequestQueue` so runtime or platform code can enqueue open, focus, close, resize, minimize, show, and primary-window
requests without embedding those requests in a platform backend. `ShowWindow` clears minimized state and makes the window visible; `RestoreWindow` clears only
maximized/fullscreen and never minimized state. At the app-facing chrome layer, `WindowControlSource::show()` queues `WindowControlRequest::Show` ->
`ShowWindow` only when hosted and `WindowControlCapabilities.show` is true; otherwise it returns typed `WindowControlShowOutcome::Unavailable` and queues nothing,
while `restore()` remains maximized/fullscreen-only and never an unminimize fallback. `OpenWindow` requests carry a platform-neutral scene id and payload alongside
title and metrics, so future multi-window hosts have enough app-level identity to choose the runtime/content for the new platform window. `WindowSceneResolver` is
the matching shared contract in `backend/common/lifecycle` for resolving those scene requests into new `AppRuntime` instances or explicit scene rejections before
a platform backend allocates a native window.
`HostEventSource` in `runtime` is the subscription adapter for app-owned
host-event fanout: platform code can publish normalized `Event` values,
while apps map selected events back into typed `Program` messages through
`Subscription::host_event`; cancellation removes the publisher handler so late
host events do not re-enter stale app state.
`HostWindowEventSource` is the matching host-layer subscription adapter for
window-scoped platform events: platform code can publish a `WindowId` plus
normalized `Event`, while apps map those `HostWindowEvent` values through
`Subscription::window_event`; cancellation removes the publisher handler so late
window events do not re-enter stale app state.
`HostPlatformEventSources` bundles the host-event and window-event sources for
platform runtimes. Web, macOS, Windows, and Linux app options can carry that
bundle; after a raw platform event is normalized and dispatched through the
matching `HostRuntimeDriver`, the backend publishes the same `Event` with
its `WindowId` so app-owned `Subscription::host_event` and
`Subscription::window_event` adapters can observe real runtime events without
moving platform event conversion into `core`.
`@services.TimerSource` and `@services.RouteSource` are the app-facing
subscription adapters. Platform schedulers and history/deep-link integrations
adapt into those sources at the composition edge; cancellation runs their
cleanup and stale callbacks cannot re-enter the Program. Opt-in
`SingleInstanceOptions` forwards native launch arguments and later URL/file
activations into the same `RouteSource`; secondaries exit before window
creation. `backend` exports no second timer or route model.
`backend/common.resolve_open_request` pairs a successful scene resolution
with the created registry record so the host can keep window id, scene metadata,
and runtime together. `WindowRuntimeSlot` then wraps that record with a
`HostRuntimeDriver`, giving future multi-window hosts a shared per-window
runtime/driver shape before platform-specific window and renderer handles are
attached. `WindowRuntimeSlots` is the matching collection for lookup,
primary/focused slot selection, record synchronization, and closed-window
cleanup, including shared helpers for inserting and syncing slots from
`WindowRegistry`, applying platform-neutral window requests, and applying
host lifecycle events while keeping the slot record aligned.
`PlatformWindowMap` binds platform window ids from `wzzc-dev/window` to
MoUI `WindowId` values so event dispatch can route through the host registry
instead of assuming one global window.
`HostWebViewCapabilities` is the capability contract for native platform
WebViews. The independent `moui_webview` addon owns `WebViewHost` and
`WebViewController`; hosts sync `DrawFrame.platform_views` to concrete WebView
objects, validate and dispatch `WebViewEvent` values, and drain controller tasks
at the platform edge. Browser Web wasm reports unavailable instead of creating
an iframe overlay. On macOS, the WKWebView host also consumes
`DrawFrame.overlay_bounds`: for a full-surface WebView it keeps the active
transparent Skia presenter above the WebView and excludes that sibling region
from WebView hit testing, so
already-rendered MoUI dialogs, sheets, and popovers remain visible and
interactive while the page stays visible underneath. Ordinary full-surface
platform-view frames clear transparently and pass presenter hit testing through
to WKWebView, so modal transitions do not reattach the WebView's remote layer.
This is currently macOS-only;
Web, Windows, and Linux do not expose MoUI overlays over native platform
views. The macOS WebView reserves a fixed 32-point top drag region. Blank
space there starts native window dragging, while interactive DOM controls and
elements marked `data-moui-no-drag` report no-drag rectangles and keep normal
WebView clicks.
Web, macOS, Windows, and Linux should convert their native window events into
`Event` and then let `AppRuntime` update state, rebuild, and emit
`DrawCommand` values.
The active Web, macOS, Windows, and Linux hosts all open a primary
`WindowRecord`, register the existing runtime/driver as a primary
`WindowRuntimeSlot`, bind the platform window id to the host id, route
incoming platform window events through that mapping, apply resize/focus/close
`Event` values through the registry, sync slot records after lifecycle
changes, and remove slot, platform binding, and record when a host window is
disposed. That makes multi-window lifecycle state a shared host concern instead
of a future platform-specific rewrite. Platform entries also accept a shared
`WindowRequestQueue` through `AppBuilder::window_requests` and drain
focus, close, resize, minimize, show, and set-primary requests at the platform
edge. The same queue records ordered request completions, making accepted
operations and explicit rejections observable. Active backends use the shared
queue drain helper so completion recording stays a host contract instead of a
platform-local loop.
`WindowCommands` is the higher-level command facade over the same queue for
app-facing open/focus/resize/minimize/show/close helpers and shared draining
into a registry or window runtime slots.
Every application entrypoint calls `@apphost.run_app`, supplies ordered
`RendererProvider` values, supplies one platform `entry`, and calls
`run`. Renderer-specific options and native-handle policy are captured by
renderer providers; platform-
specific options are captured by the platform entry. With a resolver, `OpenWindow`
requests resolve a scene into a new `AppRuntime`, create another platform
window, create an opaque `HostSurface`, bind the first accepting provider to a
`RendererSession`, register a per-window
`HostRuntimeDriver`, bind the platform id, and then route redraw, events,
context menus, service completions, IME sync, and disposal through
window-indexed slots. Without a resolver, hosts reject `OpenWindow` with the
shared unavailable-resolver message.

`RendererSession` is the renderer-neutral live handle used by native host
cores. Its stable constructor core contains resize, frame rendering,
present-completion drain, text-system access, present-count diagnostics, and
disposal. Image decoding, resource status, cache, and retained-layer residency
belong exclusively to the session. Host cores depend on `core`,
`runtime`, `backend`, the neutral `render` contract, and the platform
`window` package. They do not import `moui_skia_renderer`, `moui_skia`,
`wgpu_mbt`, the out-of-tree `moui_wgpu_renderer`, or another concrete renderer.
Platform backends own native window
handles, neutral CPU presenters, opaque native surface/display handles, and
lifecycle/I/O callbacks.
`render/common` owns provider negotiation and shared algorithms; renderer
modules own decode, native bindings, platform route policy, and renderer
diagnostics. Rejection leaves no persistent resources; a bound session is the
sole owner of accepted renderer/native-surface resources and disposes them
idempotently.

Renderer image work is event-driven. A session emits an opaque
`RendererImageLoadRequest` with a source and token through `RendererEvent`.
`backend/common/image` stores only cancellable I/O tasks, reads bytes from
`HostImageSource`, and sends an `ImageResourceLoadCompletion` with the same
token back to `RendererSession::apply_image_load_completion`. The session
returns whether the completion was applied; stale, duplicate, or disposed
tokens are inert and only an applied change requests redraw. Platform backends
never store renderer resource status or revisions. Each renderer provider
supplies a `RendererImageDecoder` that owns format detection, decode, and
resource cache updates. The host source and scheduler do not decode images,
mutate renderer caches, or live in `core`.

`RendererDescriptor` and `RendererSelection` remain renderer facade reporting tools:
they describe static capability identity and matching, not native host runtime
assembly. `View` still describes UI declaration trees only, and
`ControlledValue[T, Msg]` is the immutable TEA/control value bridge; it has no
setter path into an application model.

## Shell Embedding Bridge

`moui/backend` is the only owner of the neutral `HostServiceRequest`,
`HostServiceResponse`, `HostServiceCapabilities`, `HostServiceBridge`, request-id,
and completion contracts. The internal implementations are deliberately
asymmetric where the hosts are asymmetric:

- `backend/common/services/desktop` owns the synchronous desktop router. macOS, Windows,
  and Linux provide native clipboard, URL, dialog, menu, and settings closures;
  the package routes shared text/binary file and directory implementations from
  `backend/common/services/native`.
- `backend/common/services/native` owns native `@fs` service I/O shared by
  desktop and embedded backends. `backend/common/image/native` owns the
  renderer-neutral raw-byte `HostImageSource`.
- `backend/common/services/embedded` owns the callback queue. Clipboard and platform
  channel requests return `Pending(id)` in FIFO order, complete at most once,
  reject duplicate/late responses, and are cancelled during dispose. Other
  desktop-only requests return `Unavailable` synchronously.

`EmbeddedRuntimeHostBridge` is the private Android/iOS/HarmonyOS runtime
aggregation boundary and composes `backend/common/services/embedded`. It
coalesces `EmbeddedImeRequest` updates, transports runtime-owned full/delta
semantics commits with `SemanticsNodeId` and `SemanticsGeneration`, synchronizes
platform-view placements/events, and maps pending service requests to the
unchanged native wire schema. Its cursor suppresses unchanged transport without
becoming a second revision authority. A disposed bridge cancels outstanding
services and rejects late responses.

## Window Host Owners

Platform backends hold narrow owners directly instead of delegating all state
to an aggregate coordinator:

- `common/lifecycle` owns records, runtime slots, requests, platform-window
  maps, logical phase/surface generation, re-entry blocking, exit intent, and
  exactly-once close;
- `common/frame` owns each live `RendererSession`, pending/present completion,
  redraw/resize, and IME frame hooks;
- `common/image` owns cancellable loader tasks, tokenized completion delivery,
  callback detach, and cancellation. It does not store renderer resource
  status, cache residency, repaint revisions, or a backend repaint tracker;
- `common/input` owns neutral conversion and pointer/text/IME session state;
- `common/services` owns the service facade, async completion, and bridge
  lifetime.

Platforms contribute `WindowSurfaceActions` for native operations. Root
`backend/common` exposes stateless workflows that take the relevant owners and
actions explicitly; it retains no window state and is not another aggregate
coordinator. Close order is fixed: block lifecycle re-entry; detach image
callbacks and cancel work; close embedded and service channels; dispose the
renderer session; dispose platform views/native host resources; clear
mappings/runtime/registry; finish close.

Embedded-runtime backends share `moui/backend/common/embedded`
(`HostedWindowBackend`, `HostedWindow` projection closures, `HostedRuntimeSession`).
Android/iOS/HarmonyOS `window_hosted.mbt` are thin shells (platform window
creation, surface handles, six `ApplicationHandler` slots, host simulation
pump, IME sink injection) around that shared shell. Their `HostCmd` values are
decoded by the stateless `wzzc-dev/window/internal/embedded_dispatch` adapter.
`common/lifecycle::EmbeddedLifecycle` uniquely owns logical phase, surface
generation, primary-window routing, detach, and exit intent. `EmbeddedSession`
composes it with frame/image/input/services owners plus renderer, IME,
semantics, platform-view, and transport capabilities; it does not own another
phase or frame loop. Web stores the narrow owners directly and uses the same
stateless workflows; browser DOM routing stays in `moui/backend/web`.

`TextInputEvent::ReplaceText` and `SetSelection` preserve arbitrary native IME
replacement and UTF-16 selection updates. Mobile requests include text,
selection, composition, caret, and candidate rectangle without changing the
desktop `window_core.ImeRequest` contract.

Accessibility actions enter through
`AppRuntime::perform_semantics_action(PerformSemanticsActionRequest)`. Requests
carry a `SemanticsNodeId`, typed `SemanticsAction`, and exact runtime generation.
The runtime owns stale-generation, removed-node, enabled, capability, and
handler validation. Host adapters only transport the request and receipt; they
must not repeat validation or convert an action back into screen-coordinate
input. Web semantics-only commits are synchronized independently of redraw.

Typed wire services live on the same boundary. `HostServiceBridge` exposes capability-checked dispatch for clipboard, file dialogs, menus, open-URL, system-theme, and `PlatformChannel` requests. `@services.PlatformServices` keeps the app-facing desktop contracts; their status matrix and `AppIdentity` boundary are documented in [Desktop services](desktop-services.md). The `PlatformChannel` (`channel="moui.platform"`) path keeps platform types out of apps; macOS owns the best-effort notification/permission slice, while Web and Android own their notification paths. `HostCapabilitySummary` remains a high-level report, and `HostServiceBridge`/platform setup remain behavioral sources of truth.
Apps use `@backend_common.app_services(...)` and `app_environment(...)`; `PlatformServices::unavailable()` stays the default, with `ServiceError::unavailable` for absent OS permission or capability. `PlatformChannel` also carries `tray.set` with a JSON `TrayItem` payload (`id`, `label`, optional `tooltip`/`actions`/`icon`) and `tray.remove` with a JSON string id; backends fail closed on malformed payloads, and native results map to success `1`, general error `0`, host unavailable `-1`, and unsupported requested capability `-2`.
Tray events use `0 Activated`, `1 SecondaryActivated`, `2 MenuOpened`, and `3 Action`; Action events carry the original action id. `global-shortcut.register` takes a JSON `GlobalShortcut` (`id` plus `shortcut.key`/`modifiers`) and `global-shortcut.unregister` takes a JSON string id; missing/empty fields, all-false modifiers, and wrong shapes fail closed.
Native `1` maps to `Ok("registered")`, `2` to `Ok("conflict")`, `-2` to `Error("global shortcut registration rejected: ...")`, `-1`, `-3`, `-4`, `-5`, and `-6` to `Unavailable` (generic portal, portal activation timeout, name has no owner, activation failed, and request-response timeout respectively), and `0` to `Error("global shortcut registration failed")`; unregister success is `Ok("")`, unknown ids are idempotent, and event bridges publish stable ids through `GlobalShortcutEventSource`.
`autostart.status` takes an empty JSON object and returns `Ok("enabled")`, `Ok("disabled")`, or `Ok("requires-approval")`; `autostart.set` accepts exactly `{"enabled": true|false}` and rejects missing, non-boolean, or extra-shape payloads. Native `1/0/2` map to those strings, `-1` to `Unavailable`, `-2` to `Error("autostart request rejected: ...")`, and other codes to `Error("autostart ... failed")`; the app adapter maps unknown strings to `invalid-platform-response`.
`association.protocol.register` takes a `ProtocolRegistration` object (`scheme`, `handler`) and `association.file.register` takes a `FileAssociation` object (`extension`, `mimeType`/`mime_type`, `handler`); both validate before dispatch and require the handler to match the current `AppIdentity` platform or logical id. `association.protocol.unregister`/`association.file.unregister` take a JSON string scheme/extension and succeed idempotently when absent; `association.remove` remains the compatibility operation and accepts only `"file:<extension>"` or `"scheme:<scheme>"`, rejecting unprefixed values. Success is `Ok("")`, invalid declarations/identity mismatches are `Error("association request rejected: ...")`, unavailability is `Unavailable`, and other native failures are `Error("association ... failed")`.
`AppLifecycleSource` follows route-source ownership, and Program closures
capture the environment without storing it in business `Model` data.
Services that cannot finish synchronously, especially browser clipboard reads
and picker callbacks, return `HostServiceResponse::Pending` through
`@backend_common.ServiceAsyncQueue`; the host drains and completes them with the
original request. Apps see `ServiceTaskResult` through the typed message loop,
while request ids and stale-dispatch checks stay host/runtime-owned.
The Web backend wires that queue to browser host imports and exported wasm
completion callbacks for clipboard reads and file pickers.
Web, macOS, and Windows entrypoints install the startup light/dark scheme before
the first layout/redraw pass, so initial view builds see it through
`ViewEnvironment`. `ThemeChanged` events become `Event::ThemeChanged`, which
`HostRuntimeDriver` applies without leaking platform types into app code.

Keyboard shortcuts, menus, and host command responses share the
`ActionCommand`/`CommandIntent` model. `ActionCommandMap` is the platform-neutral
dispatcher for matching shortcuts and invoking enabled command handlers.
Application-facing command metadata aliases are exported from `moui/views`
alongside the command palette and menu constructors; lower-level runtime and
host integration can still use the `core` contract directly.
The `views` package also provides view-level menu helpers over the same
metadata: `menu_bar`, `command_menu`, and `context_menu_region` render buttons,
rows, surfaces, and overlays as ordinary `View[Msg]` values. They are fallback
or app-authored menu UI, not platform menu services.
Copy, cut, and paste shortcuts are routed through `HostRuntimeDriver` with the
active `HostServiceBridge` so focused text controls use the platform clipboard
when that service is available, while app-level command handlers still run when
no text command handles the intent.
Plain Ctrl+C maps to `Interrupt`, not `Copy`; `Cmd+C`, `Ctrl+Shift+C`, and
`Ctrl+Insert` are the copy chords. Focused text controls leave `Interrupt`
unhandled so the app's command table can bind terminal/cancel behavior.
Secondary-button context-menu requests are recognized by the host event layer:
platform backends skip ordinary pointer dispatch for those events, then native
menu-capable hosts ask `HostServiceBridge::ShowMenu` to present the current
runtime action commands and dispatch the selected intent back through
`HostRuntimeDriver`.
Application menus (L2) use `@services.MenuServices::install_application` with
`ApplicationMenu` descriptors derived from the same typed Program command
declarations. `ApplicationMenuPlacement::MenuBar` is the default and creates a
top-level menu. `ApplicationMenu::application(items=...)` selects
`ApplicationMenuPlacement::ApplicationMenu`; on macOS those commands are
inserted into the standard application menu after About and before Services,
without replacing Services, Hide, or Quit. macOS owns the AppKit target/action
bridge and retains the installed MoonBit callback until the menu is replaced.
Windows, Linux, and Web currently return `Unavailable`. Selection delivery for
top-level menus still uses the platform action handler installed by the
entrypoint (for example `@window_macos.set_system_menu_action_handler`). See
[Non-render cookbook](non-render-component-cookbook.md) and
Showcase's Platform workspace (`examples/showcase/app/platform`).
App-facing multi-window lifecycle requests go through `WindowActions`
(`open`, `close`, `focus`, `set_primary`, `resize`, `minimize`, `show`) on the
shared `WindowRequestQueue`. Each resolved scene remains an independent
`AppRuntime`; shared state is app-owned. See `examples/multi_window`.
File drop targets use the `View::on_file_drop` modifier; hosts normalize native
file drag/drop positions and paths before the runtime dispatches typed messages
to the hit view. `views.drop_zone` and `views.file_import_panel` are view-level
workflow shells over that modifier; their browse action remains an app message,
so effect-capable app code can call `AppServices::files().open_file(...)` and
return its typed `ServiceTask::effect`. Web file import may
expose browser-selected file names or handles rather than native filesystem
paths, while native hosts can return platform paths through the same selection
array.

See [Platform notes](platform-notes.md) for setup, backend-specific constraints,
and validation commands.
