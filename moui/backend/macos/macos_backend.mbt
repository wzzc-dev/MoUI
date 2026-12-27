///|
#derive(Eq, Debug, ToJson)
pub(all) struct MacosBackendInfo {
  host_info : @host.HostAppInfo
  renderer_available : Bool
  accessibility : MacosAccessibilityBridgeInfo
  description : String
}

///|
pub extend MacosBackendInfo with Debug::{to_repr}

///|
pub extend MacosBackendInfo with Eq::{not_equal, equal}

///|
pub extend MacosBackendInfo with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MacosAccessibilityBridgeInfo {
  kind : String
  semantics_bridge_available : Bool
  native_accessibility_bridge_available : Bool
  action_dispatch_available : Bool
  description : String
}

///|
pub extend MacosAccessibilityBridgeInfo with Debug::{to_repr}

///|
pub extend MacosAccessibilityBridgeInfo with Eq::{not_equal, equal}

///|
pub extend MacosAccessibilityBridgeInfo with ToJson::{to_json}

///|
pub struct MacosHostAppOptions {
  priv scene_resolver : @window_lifecycle.WindowSceneResolver
  priv event_sources : @apphost.HostPlatformEventSources?
  priv driver_hooks : @apphost.HostDriverHooks?
  priv platform_view_plugins : Array[@host.PlatformViewPlugin]
  priv transparent_titlebar : Bool
  priv show_after_first_present : Bool
  priv platform_attributes : @window_core.PlatformWindowAttributes
  /// Optional callback invoked once after the primary window is created and
  /// the app has finished launching. This runs after the default macOS menu
  /// bar is installed, so it is the correct place to install a custom system
  /// menu via `@window_macos.set_system_menus` (installing earlier gets
  /// overwritten by the default menu during `did_finish_launching`).
  priv on_ready : (() -> Unit)?
  priv min_window_size : @dpi.LogicalSize?
  /// Optional monotonic clock used to profile runtime frame phases. Native
  /// apps leave this disabled; benchmark/devtools hosts may opt in.
  priv frame_clock : (() -> Double)?
  /// Optional app-declared drag band for self-drawn window chrome. Share the
  /// same source handed to `app_environment`; leave unset when the app draws a
  /// conventional title bar.
  priv window_drag : @services.WindowDragRegionSource?
  priv window_controls : @services.WindowControlSource?
  /// Shared app-facing quit intent; pass the same source to `app_environment`.
  priv quit_intent : @services.QuitIntentSource?
  /// Native window background applied before the window is shown, so the
  /// first frame never flashes AppKit's default white.
  priv window_background : @core.Color?
  /// File path of the icon shown in the Dock (and the About panel). `None`
  /// keeps the platform default: bundled `.app` binaries use their bundle
  /// icon, and unbundled binaries get the embedded MoUI Moonbud icon instead
  /// of the generic system icon. See `docs/platform-notes-macos.md`.
  priv dock_icon_path : String?
  /// Must be the same route source passed to `app_environment(routes=...)`.
  priv routes : @services.RouteSource?
  priv single_instance : @services.SingleInstanceOptions
}

///|
pub struct MacosHostSmokeOptions {
  priv first_frame_smoke_auto_exit : Bool
  priv native_ime_runtime_smoke : Bool
  /// Drive a synthetic slider drag (pointer down + move stream) and report
  /// present-to-present latency, so Sun and mainline-renderer interaction
  /// cadence is measured, not felt.
  priv slider_drag_smoke : Bool
  /// When > 0, keep presenting for this many milliseconds after warm-up and
  /// emit a performance summary line. Mutually exclusive with first-frame
  /// auto-exit in normal use; first-frame takes precedence if both are set.
  priv performance_smoke_duration_ms : Int32
  priv performance_smoke_warm_up_presents : Int32
  priv performance_smoke_refresh_hz : Int32
  /// When true, after the performance measure window also runs resize/fg-bg
  /// cycles and injects context-loss controls for remaining ADR 0006 gates.
  priv promotion_lifecycle_enabled : Bool
  priv promotion_surface_cycles : Int32
  priv promotion_fg_bg_cycles : Int32
  priv promotion_context_loss_count : Int32
}

///|
/// The macOS surface binding is the shared desktop binding specialized to
/// the macOS window type; see `@window_host.DesktopSurfaceBinding`.
type MacosSurfaceBinding = @window_host.DesktopSurfaceBinding[
  @window_macos.Window,
]

///|
/// Native host backend: owns the macOS host runtime, native windows, and
/// event-loop integration rather than attaching a runtime to an embedder.
/// Shared lifecycle, frame, image, input, and service state is held through
/// `@window_host.DesktopNativeHostBackendCore`; only macOS accessibility,
/// chrome options, drag region, dock icon, and the IME/performance/promotion
/// smoke harnesses stay platform-local.
struct MacosNativeHostBackend {
  core : @window_host.DesktopNativeHostBackendCore[@window_macos.Window, Unit]
  accessibility_state : MacosAccessibilityState
  transparent_titlebar : Bool
  mut show_after_first_present : Bool
  platform_attributes : @window_core.PlatformWindowAttributes
  on_ready : (() -> Unit)?
  min_window_size : @dpi.LogicalSize?
  /// App-declared window drag band plus the revision already pushed to AppKit.
  /// `None` keeps hosts without a drag region free of native calls.
  window_drag : @services.WindowDragRegionSource?
  /// App-facing window controls; `None` keeps control intents a no-op.
  window_controls : @services.WindowControlSource?
  /// App-facing quit intent drained on host ticks; `None` fails closed.
  quit_intent : @services.QuitIntentSource?
  window_background : @core.Color?
  mut window_drag_applied : Int32?
  /// Surface the revision was pushed to. A drag band is per-surface state, so
  /// a different target window must receive its own push even when the
  /// declared revision has not changed.
  mut window_drag_window : @host.WindowId?
  /// Set while the external async loop drives AppKit: the runtime's redraw
  /// scheduler then defers frames to the next display tick instead of
  /// requesting them at once. Platform-initiated redraws stay immediate.
  mut frame_tick_pacing : Bool
  native_ime_runtime_smoke : Bool
  /// Re-entrancy guard: the smoke presents frames of its own, and every
  /// present re-enters `finish_presented_window`; without this guard a smoke
  /// phase recurses into itself and never completes.
  mut native_ime_runtime_smoke_in_present : Bool
  slider_drag_smoke : Bool
  mut slider_drag_smoke_done : Bool
  mut slider_drag_smoke_down_dispatched : Bool
  mut slider_drag_smoke_x : Double
  mut slider_drag_smoke_last_present_ms : Double
  slider_drag_smoke_intervals_ms : Array[Double]
  mut native_ime_runtime_smoke_done : Bool
  mut native_ime_runtime_smoke_phase : Int32
  mut native_ime_runtime_smoke_wait_redraws : Int32
  mut native_ime_runtime_smoke_before_commit_text : String
  performance_smoke_duration_ms : Int32
  performance_smoke_warm_up_presents : Int32
  performance_smoke_refresh_hz : Int32
  mut performance_smoke_active : Bool
  mut performance_smoke_presented : Int32
  mut performance_smoke_started_ms : Double
  mut performance_smoke_measure_started_ms : Double
  mut performance_smoke_last_present_ms : Double
  mut performance_smoke_last_checkpoint_ms : Double
  performance_smoke_intervals_ms : Array[Double]
  promotion_lifecycle_enabled : Bool
  promotion_surface_cycles_target : Int32
  promotion_fg_bg_cycles_target : Int32
  promotion_context_loss_target : Int32
  mut promotion_phase : Int32
  mut promotion_surface_cycles_done : Int32
  mut promotion_fg_bg_cycles_done : Int32
  mut promotion_context_loss_done : Int32
  mut promotion_context_loss_injected : Int32
  mut promotion_wait_presents : Int32
  mut promotion_mailbox_ok : Bool
  mut promotion_readback_eliminated : Bool
  mut promotion_runtime_preserved : Bool
  mut promotion_automatic_fallback : Bool
  mut promotion_recovered_within_vsyncs : Int32
  mut promotion_recovery_count_before : Int32
  mut promotion_recovery_count_after : Int32
  mut promotion_fallback_count : Int32
  route_intake : @window_services.DesktopRouteIntake?
}

///|
pub extend MacosNativeHostBackend with @wzzc-dev/window/macos.ApplicationHandler::{
  standard_key_binding,
  suspended,
  new_events,
  memory_warning,
  device_event,
  destroy_surfaces,
  can_create_surfaces,
  resumed,
  window_event,
  about_to_wait,
  proxy_wake_up,
}

///|
/// Configure the macOS host. By default the primary window stays hidden until
/// its renderer reports a successful presentation, which prevents an
/// uninitialised native surface from flashing during slow startup. Pass
/// `show_after_first_present=false` only when creation-time visibility is
/// required.
pub fn MacosHostAppOptions::new(
  scene_resolver~ : @window_lifecycle.WindowSceneResolver = @window_lifecycle.WindowSceneResolver::unavailable(),
  event_sources~ : @apphost.HostPlatformEventSources? = None,
  driver_hooks~ : @apphost.HostDriverHooks? = None,
  platform_view_plugins~ : Array[@host.PlatformViewPlugin] = [],
  transparent_titlebar~ : Bool = false,
  show_after_first_present~ : Bool = true,
  platform_attributes~ : @window_core.PlatformWindowAttributes = @window_core.PlatformWindowAttributes::default(),
  on_ready~ : (() -> Unit)? = None,
  min_window_size~ : @dpi.LogicalSize? = None,
  frame_clock~ : (() -> Double)? = None,
  window_drag~ : @services.WindowDragRegionSource? = None,
  window_controls~ : @services.WindowControlSource? = None,
  quit_intent~ : @services.QuitIntentSource? = None,
  window_background~ : @core.Color? = None,
  dock_icon_path~ : String? = None,
  routes~ : @services.RouteSource? = None,
  single_instance~ : @services.SingleInstanceOptions = @services.SingleInstanceOptions::disabled(),
) -> MacosHostAppOptions {
  {
    scene_resolver,
    event_sources,
    driver_hooks,
    platform_view_plugins,
    transparent_titlebar,
    show_after_first_present,
    platform_attributes,
    on_ready,
    min_window_size,
    frame_clock,
    window_drag,
    window_controls,
    quit_intent,
    window_background,
    dock_icon_path,
    routes,
    single_instance,
  }
}

///|
pub fn MacosHostAppOptions::routes(
  self : MacosHostAppOptions,
) -> @services.RouteSource? {
  self.routes
}

///|
pub fn MacosHostAppOptions::single_instance(
  self : MacosHostAppOptions,
) -> @services.SingleInstanceOptions {
  self.single_instance
}

///|
pub fn MacosHostAppOptions::window_background(
  self : MacosHostAppOptions,
) -> @core.Color? {
  self.window_background
}

///|
pub fn MacosHostAppOptions::platform_view_plugins(
  self : MacosHostAppOptions,
) -> Array[@host.PlatformViewPlugin] {
  self.platform_view_plugins
}

///|
/// File path of the icon shown in the Dock, or `None` for the platform
/// default (bundle icon for bundled `.app` binaries, embedded MoUI Moonbud
/// icon for unbundled binaries).
pub fn MacosHostAppOptions::dock_icon_path(
  self : MacosHostAppOptions,
) -> String? {
  self.dock_icon_path
}

///|
pub fn MacosHostSmokeOptions::new(
  first_frame_smoke_auto_exit~ : Bool = false,
  native_ime_runtime_smoke~ : Bool = false,
  slider_drag_smoke~ : Bool = false,
  performance_smoke_duration_ms~ : Int32 = 0,
  performance_smoke_warm_up_presents~ : Int32 = 30,
  performance_smoke_refresh_hz~ : Int32 = 60,
  promotion_lifecycle_enabled~ : Bool = false,
  promotion_surface_cycles~ : Int32 = 100,
  promotion_fg_bg_cycles~ : Int32 = 100,
  promotion_context_loss_count~ : Int32 = 1,
) -> MacosHostSmokeOptions {
  {
    first_frame_smoke_auto_exit,
    native_ime_runtime_smoke,
    slider_drag_smoke,
    performance_smoke_duration_ms,
    performance_smoke_warm_up_presents,
    performance_smoke_refresh_hz,
    promotion_lifecycle_enabled,
    promotion_surface_cycles,
    promotion_fg_bg_cycles,
    promotion_context_loss_count,
  }
}

///|
pub fn MacosHostSmokeOptions::performance_enabled(
  self : MacosHostSmokeOptions,
) -> Bool {
  self.performance_smoke_duration_ms > 0
}

///|

///|
/// Platform utility: get the native content view handle from a macOS window.
/// Used by platform-view plugins' sync/dispose callbacks to pass the window
/// pointer to the platform-agnostic plugin.
pub fn macos_native_view_handle(window : @window_macos.Window) -> UInt64? {
  Some(window.content_view_handle()) catch {
    _ => None
  }
}
