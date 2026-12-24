///|
fn backend_common_package_budgets() -> Array[PackageBudget] {
  [
    {
      label: "backend common",
      path: "moui/backend/common/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/backend/common\"",
      // I1: DesktopSurfaceBinding[W] + DesktopNativeHostBackendCore[W, Extra]
      // moved the desktop backends' shared struct/construction surface here.
      // ADR 0059 adds the apphost import line (79) and forbids direct runtime.
      // Cursor projection adds the `wzzc-dev/window/core` import line, the
      // `cursor_icon_to_window` mapping table (+2 lines with its doc block) and
      // the two cursor sync workflows (+3): 79 -> 84 / 18 -> 21.
      // Window chrome controls (issue #24): apply_window_control_requests +
      // sync_window_controls (+2 declarations, +3 lines): 84 -> 87 / 21 -> 23.
      // Issue #173 quit intent adds install_quit_intent_handler (+1 declaration
      // and +2 lines): 87 -> 89 / 23 -> 24.
      max_lines: 89,
      max_pub_lines: 24,
      max_pub_all_lines: 2,
      required_tokens: [
        "\"wzzc-dev/moui/apphost\"", "pub fn attach_window_surface", "pub fn dispatch_host_event",
        "pub fn run_window_redraw", "pub fn dispose_window",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui_skia_renderer\"", "\"wzzc-dev/moui_wgpu_renderer\"", "SkiaRasterRenderer",
        "WindowCoordinator", "FrameCoordinator", "EmbeddedWindowCoordinator",
      ],
    },
    {
      label: "backend common lifecycle owner",
      path: "moui/backend/common/lifecycle/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/backend/common/lifecycle\"",
      // Issue #24 chrome controls: WindowSurfaceActions gains
      // set_maximized/set_fullscreen/set_decorations, the request queue and
      // command facade gain maximize/restore/fullscreen/decorations helpers,
      // the registry records observed maximized/fullscreen, and the lifecycle
      // exposes its request port: +11 lines / +11 pub.
      // +1 pub: effective_window_requests resolves the launch port against a
      // backend-owned fallback queue, the counterpart of the
      // WindowRequests::is_unavailable marker; P3b adds
      // record_observed_window_state (+1 pub, no new line).
      max_lines: 331,
      max_pub_lines: 183,
      max_pub_all_lines: 10,
      required_tokens: [
        "pub struct WindowLifecycle", "pub struct EmbeddedLifecycle", "pub struct WindowRegistry",
        "pub struct WindowRequestQueue",
      ],
      forbidden_tokens: [
        "RendererSession", "WindowFrameState", "WindowImageState",
      ],
    },
    {
      label: "backend common frame owner",
      path: "moui/backend/common/frame/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/backend/common/frame\"",
      max_lines: 64,
      max_pub_lines: 26,
      max_pub_all_lines: 0,
      required_tokens: [
        "pub struct WindowFrameState", "pub struct WindowFrameStates",
      ],
      forbidden_tokens: [
        "WindowLifecycle", "WindowImageState", "WindowServiceState",
      ],
    },
    {
      label: "backend common image owner",
      path: "moui/backend/common/image/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/backend/common/image\"",
      max_lines: 50,
      max_pub_lines: 25,
      max_pub_all_lines: 0,
      required_tokens: [
        "pub struct WindowImageTasks", "pub struct WindowImageTaskStates",
      ],
      forbidden_tokens: [
        "WindowLifecycle", "WindowFrameState", "WindowServiceState",
      ],
    },
    {
      label: "backend common input owner",
      path: "moui/backend/common/input/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/backend/common/input\"",
      // Cursor projection: CursorSession (+8 lines) and the three
      // WindowInputState cursor helpers (+5): 175 -> 186 / 61 -> 69.
      max_lines: 186,
      max_pub_lines: 69,
      max_pub_all_lines: 7,
      required_tokens: [
        "pub struct WindowInputState", "pub(all) struct TextInputSession", "pub fn transform_cross_platform_event",
      ],
      forbidden_tokens: [
        "RendererSession", "WindowLifecycle", "WindowServiceState",
      ],
    },
    {
      label: "backend common services owner",
      path: "moui/backend/common/services/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/backend/common/services\"",
      // Desktop capability diagnostics add one adjacent struct plus six
      // accessors/composition helpers while keeping the frozen host summary:
      // 49 -> 58 lines / 22 -> 29 pub.
      // Cross-platform tray payload decoding adds the fail-closed
      // decode_tray_item_payload, decode_tray_remove_payload, and
      // encode_tray_actions_blob helpers shared by all three native backends:
      // 58 -> 64 lines / 29 -> 32 pub.
      // Global shortcut platform-channel decoding adds the fail-closed
      // decode_global_shortcut_payload and
      // decode_global_shortcut_unregister_payload helpers shared by all three
      // native backends: 64 -> 68 lines / 32 -> 34 pub.
      // Login autostart adds the fail-closed decode_autostart_set_payload
      // helper shared by all three native backends: 68 -> 70 lines / 34 -> 35
      // pub.
      // File/URL association platform-channel decoding adds the fail-closed
      // decode_protocol_registration_payload, decode_file_association_payload,
      // decode_association_unregister_payload, and
      // association_handler_matches_identity helpers shared by all three
      // native backends: 70 -> 78 lines / 35 -> 39 pub.
      // P2b single-instance route intake adds DesktopRouteIntake,
      // DesktopRouteIntakeReport, argv/wire payload helpers, and source
      // labels shared by all three native backends: 78 -> 113 lines /
      // 39 -> 58 pub.
      // P2c native sharing adds the fail-closed share.open payload decoder
      // shared by all three native backends: 113 -> 115 lines / 58 -> 59 pub.
      // P2d native printing adds the fail-closed print.document payload
      // decoder shared by all three native backends: 115 -> 117 lines /
      // 59 -> 60 pub.
      // P2e window-state persistence adds the three fail-closed payload
      // decoders, the namespaced storage-key/identity helpers, and the shared
      // platform operation dispatcher used by all three native backends:
      // 117 -> 129 lines / 60 -> 66 pub.
      // P3a system-info adds the payload/response/native-byte decoders and
      // the fail-closed platform operation dispatcher shared by all three
      // native backends: 129 -> 137 lines / 66 -> 70 pub.
      // P5 desktop system extras adds the system-volume, display-info, and
      // power payload decoders and their fail-closed operation dispatchers
      // shared by all three native backends: 137 -> 161 lines / 70 -> 82 pub.
      max_lines: 161,
      max_pub_lines: 82,
      max_pub_all_lines: 0,
      required_tokens: [
        "pub fn app_services", "pub fn app_environment", "pub struct ServiceAsyncQueue",
        "pub struct WindowServiceState",
      ],
      forbidden_tokens: [
        "RendererSession", "WindowLifecycle", "WindowFrameState",
      ],
    },
  ]
}
