///|
#derive(Eq, Debug, ToJson)
pub(all) struct LinuxBackendInfo {
  host_info : @host.HostAppInfo
  window_backend_available : Bool
  renderer_available : Bool
  capabilities : LinuxBackendCapabilities
  accessibility : LinuxAccessibilityBridgeInfo
  services : @host.HostServiceCapabilities
  readiness : LinuxBackendReadiness
  description : String
}

///|
pub extend LinuxBackendInfo with Debug::{to_repr}

///|
pub extend LinuxBackendInfo with Eq::{not_equal, equal}

///|
pub extend LinuxBackendInfo with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct LinuxBackendCapabilities {
  window : Bool
  renderer : Bool
  titlebar : Bool
  pointer : Bool
  keyboard : Bool
  text_input : Bool
  ime : Bool
  clipboard : Bool
  drag_drop : Bool
  accessibility : Bool
  scale_factor : Bool
}

///|
pub extend LinuxBackendCapabilities with Debug::{to_repr}

///|
pub extend LinuxBackendCapabilities with Eq::{not_equal, equal}

///|
pub extend LinuxBackendCapabilities with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct LinuxBackendReadiness {
  ready : Bool
  blocked_by : Array[String]
  next_steps : Array[String]
}

///|
pub extend LinuxBackendReadiness with Debug::{to_repr}

///|
pub extend LinuxBackendReadiness with Eq::{not_equal, equal}

///|
pub extend LinuxBackendReadiness with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct LinuxAccessibilityBridgeInfo {
  kind : String
  semantics_bridge_available : Bool
  native_accessibility_bridge_available : Bool
  action_dispatch_available : Bool
  description : String
}

///|
pub extend LinuxAccessibilityBridgeInfo with Debug::{to_repr}

///|
pub extend LinuxAccessibilityBridgeInfo with Eq::{not_equal, equal}

///|
pub extend LinuxAccessibilityBridgeInfo with ToJson::{to_json}

///|
pub struct LinuxHostAppOptions {
  priv scene_resolver : @window_lifecycle.WindowSceneResolver
  priv event_sources : @apphost.HostPlatformEventSources?
  priv driver_hooks : @apphost.HostDriverHooks?
  priv platform_view_plugins : Array[@host.PlatformViewPlugin]
  priv transparent_titlebar : Bool
  priv platform_attributes : @window_core.PlatformWindowAttributes
  /// Monotonic milliseconds driving the runtime animation clock. Defaults to
  /// the host monotonic clock (`linux_frame_clock`), which keeps every motion
  /// duration in wall-clock time instead of one 16ms step per painted frame;
  /// pass `None` to restore the synthetic step for deterministic runs.
  priv frame_clock : (() -> Double)?
  /// App-facing window controls; `None` keeps control intents a no-op.
  priv window_controls : @services.WindowControlSource?
  /// Shared app-facing quit intent; pass the same source to `app_environment`.
  priv quit_intent : @services.QuitIntentSource?
  /// Must be the same route source passed to `app_environment(routes=...)`.
  priv routes : @services.RouteSource?
  priv single_instance : @services.SingleInstanceOptions
}

///|
pub struct LinuxHostSmokeOptions {
  priv first_frame_smoke_auto_exit : Bool
  /// Milliseconds after launch at which the host disposes its windows and
  /// exits. Zero keeps the ordinary application lifetime; accessibility
  /// evidence probes set a positive value so runtime lifecycle receipts come
  /// from a clean shutdown instead of a signal kill.
  priv accessibility_probe_exit_ms : Int32
}

///|
/// The Linux surface binding is the shared desktop binding specialized to
/// the Linux window type; see `@window_host.DesktopSurfaceBinding`.
type LinuxSurfaceBinding = @window_host.DesktopSurfaceBinding[
  @window_linux.Window,
]

///|
#derive(Eq, Debug, ToJson)
pub(all) struct LinuxClientDecorationState {
  active : Bool
  titlebar_height : Double
  /// System color scheme the CSD palette follows; frozen at window creation
  /// (runtime theme switches refreshing the band are a recorded follow-up).
  scheme : @core.ColorScheme
}

///|
pub extend LinuxClientDecorationState with Debug::{to_repr}

///|
pub extend LinuxClientDecorationState with Eq::{not_equal, equal}

///|
pub extend LinuxClientDecorationState with ToJson::{to_json}

///|
/// Native host backend: owns the Linux host runtime, native windows, and
/// event-loop integration rather than attaching a runtime to an embedder.
/// Shared lifecycle, frame, image, input, and service state is held through
/// its matching backend/common owner.
struct LinuxNativeHostBackend {
  core : @window_host.DesktopNativeHostBackendCore[
    @window_linux.Window,
    LinuxClientDecorationState,
  ]
  atspi_state : LinuxAtspiHostState
  /// Absolute monotonic deadline used by matching-host accessibility probes.
  /// `None` keeps the normal application lifetime.
  mut accessibility_probe_exit_at_ms : Double?
  transparent_titlebar : Bool
  platform_attributes : @window_core.PlatformWindowAttributes
  window_controls : @services.WindowControlSource?
  quit_intent : @services.QuitIntentSource?
  /// Titlebar button pressed on the CSD band, waiting for its release.
  mut titlebar_press : LinuxTitlebarButton?
  /// Titlebar button under the pointer, for hover feedback.
  mut titlebar_hover : LinuxTitlebarButton?
  route_intake : @window_services.DesktopRouteIntake?
}

///|
pub extend LinuxNativeHostBackend with @wzzc-dev/window/linux.ApplicationHandler::{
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
pub fn LinuxHostAppOptions::new(
  scene_resolver~ : @window_lifecycle.WindowSceneResolver = @window_lifecycle.WindowSceneResolver::unavailable(),
  event_sources~ : @apphost.HostPlatformEventSources? = None,
  driver_hooks~ : @apphost.HostDriverHooks? = None,
  platform_view_plugins~ : Array[@host.PlatformViewPlugin] = [],
  transparent_titlebar~ : Bool = false,
  platform_attributes~ : @window_core.PlatformWindowAttributes = @window_core.PlatformWindowAttributes::default(),
  frame_clock~ : (() -> Double)? = Some(linux_frame_clock()),
  window_controls~ : @services.WindowControlSource? = None,
  quit_intent~ : @services.QuitIntentSource? = None,
  routes~ : @services.RouteSource? = None,
  single_instance~ : @services.SingleInstanceOptions = @services.SingleInstanceOptions::disabled(),
) -> LinuxHostAppOptions {
  {
    scene_resolver,
    event_sources,
    driver_hooks,
    platform_view_plugins,
    transparent_titlebar,
    platform_attributes,
    frame_clock,
    window_controls,
    quit_intent,
    routes,
    single_instance,
  }
}

///|
pub fn LinuxHostAppOptions::routes(
  self : LinuxHostAppOptions,
) -> @services.RouteSource? {
  self.routes
}

///|
pub fn LinuxHostAppOptions::single_instance(
  self : LinuxHostAppOptions,
) -> @services.SingleInstanceOptions {
  self.single_instance
}

///|
pub fn LinuxHostSmokeOptions::new(
  first_frame_smoke_auto_exit~ : Bool = false,
  accessibility_probe_exit_ms~ : Int32 = 0,
) -> LinuxHostSmokeOptions {
  { first_frame_smoke_auto_exit, accessibility_probe_exit_ms, }
}

///|
pub fn LinuxClientDecorationState::new(
  active~ : Bool,
  titlebar_height~ : Double = linux_client_titlebar_height,
  scheme~ : @core.ColorScheme = @core.ColorScheme::Light,
) -> LinuxClientDecorationState {
  {
    active,
    titlebar_height: if active {
      titlebar_height
    } else {
      0.0
    },
    scheme,
  }
}

///|
let linux_client_titlebar_height : Double = 32.0
