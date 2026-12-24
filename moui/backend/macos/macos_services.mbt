///|
extern "C" fn macos_clipboard_has_text() -> Int32 = "moui_macos_clipboard_has_text"

///|
extern "C" fn macos_clipboard_read_text_bytes() -> Bytes = "moui_macos_clipboard_read_text"

///|
#borrow(text)
extern "C" fn macos_clipboard_write_text_bytes(text : Bytes) -> Int32 = "moui_macos_clipboard_write_text"

///|
/// 写入剪贴板文本(macOS NSPasteboard)。返回是否写入成功。
/// 宿主级便捷 API:供平台入口/示例直接复制文本,无需经过服务适配层。
pub fn macos_clipboard_write_text(text : String) -> Bool {
  macos_clipboard_write_text_bytes(@utf8.encode(text, bom=false)) != 0
}

///|
/// 读取剪贴板文本;剪贴板无文本时返回 None。
pub fn macos_clipboard_read_text() -> String? {
  if macos_clipboard_has_text() != 0 {
    Some(
      @utf8.decode_lossy(macos_clipboard_read_text_bytes()[:], ignore_bom=false),
    )
  } else {
    None
  }
}

//|

///|
extern "C" fn macos_clipboard_has_image() -> Int32 = "moui_macos_clipboard_has_image"

//|

///|
extern "C" fn macos_clipboard_read_image_bytes() -> Bytes = "moui_macos_clipboard_read_image"

//|

///|
#borrow(data)
extern "C" fn macos_clipboard_write_image_bytes(data : Bytes) -> Int32 = "moui_macos_clipboard_write_image"

///|
#borrow(url)
extern "C" fn macos_open_url_bytes(url : Bytes) -> Int32 = "moui_macos_open_url"

///|
extern "C" fn macos_system_theme_is_dark() -> Int32 = "moui_macos_system_theme_is_dark"

///|
extern "C" fn macos_accessibility_increase_contrast() -> Int32 = "moui_macos_accessibility_increase_contrast"

///|
extern "C" fn macos_accessibility_reduce_motion() -> Int32 = "moui_macos_accessibility_reduce_motion"

///|
#borrow(key)
extern "C" fn macos_settings_has_value(key : Bytes) -> Int32 = "moui_macos_settings_has_value"

///|
#borrow(key)
extern "C" fn macos_settings_read_bytes(key : Bytes) -> Bytes = "moui_macos_settings_read"

///|
#borrow(key, value)
extern "C" fn macos_settings_write_bytes(key : Bytes, value : Bytes) -> Int32 = "moui_macos_settings_write"

///|
#borrow(key)
extern "C" fn macos_settings_remove_bytes(key : Bytes) -> Int32 = "moui_macos_settings_remove"

///|
#borrow(title, filters, default_name)
extern "C" fn macos_file_dialog_bytes(
  kind : Int32,
  title : Bytes,
  filters : Bytes,
  default_name : Bytes,
) -> Bytes = "moui_macos_file_dialog"

///|
#borrow(commands)
extern "C" fn macos_show_menu_bytes(commands : Bytes) -> Int32 = "moui_macos_show_menu"

///|
#borrow(payload, call_closure)
#owned(callback)
extern "C" fn macos_install_application_menu_items(
  payload : Bytes,
  call_closure : FuncRef[((Int32) -> Unit, Int32) -> Unit],
  callback : (Int32) -> Unit,
) -> Int32 = "moui_macos_install_application_menu_items"

///|
#borrow(payload, call_closure, callback)
extern "C" fn macos_bind_menu_bar_items(
  payload : Bytes,
  call_closure : FuncRef[((Int32) -> Unit, Int32) -> Unit],
  callback : (Int32) -> Unit,
) -> Int32 = "moui_macos_bind_menu_bar_items"

///|
extern "C" fn macos_dispatch_first_responder_edit_action(
  action : Int32,
) -> Int32 = "moui_macos_dispatch_first_responder_edit_action"

///|
extern "C" fn macos_install_application_menu_key_equivalent_monitor() -> Int32 = "moui_macos_install_application_menu_key_equivalent_monitor"

///|

///|
pub fn backend_info() -> MacosBackendInfo {
  {
    host_info: @host.HostAppInfo::new(
      backend=Native,
      description="macOS AppKit window host with renderer providers",
    ),
    renderer_available: true,
    accessibility: macos_accessibility_bridge_info(),
    description: "macOS backend uses wzzc-dev/window/macos for AppKit events and delegates concrete rendering to platform renderer provider packages.",
  }
}

///|
pub fn macos_accessibility_bridge_info() -> MacosAccessibilityBridgeInfo {
  {
    kind: "appkit",
    semantics_bridge_available: true,
    native_accessibility_bridge_available: true,
    action_dispatch_available: true,
    description: "macOS attaches NSAccessibility objects to the AppKit content view and routes actions through Latest-generation dispatch; availability was raised after the external AX L2 probe passed on a matching host (2026-11-07, 199 AX nodes, 18 native actions). VoiceOver screen-reader L3 is blocked/unverified and is not claimed; its owner-authorized manual path is scripts/macos-voiceover-evidence.md.",
  }
}

///|
pub fn macos_accessibility_bridge(
  driver : @apphost.HostRuntimeDriver,
) -> @accesskit_bridge.AccessKitBridge {
  @accesskit_bridge.AccessKitBridge::driver(diagnostic_name="appkit", driver~)
}

///|
pub fn macos_input_capabilities() -> @host.HostInputCapabilities {
  @host.HostInputCapabilities::new(
    pointer=true,
    scroll=true,
    keyboard=true,
    focus=true,
    text_input=true,
    ime=true,
    clipboard=true,
    drag_drop=true,
  )
}

///|
pub fn macos_capability_summary(
  services~ : @host.HostServiceCapabilities = macos_service_bridge().capabilities(),
) -> @host.HostCapabilitySummary {
  @host.HostCapabilitySummary::from_contracts(
    info=backend_info().host_info,
    services~,
    input=macos_input_capabilities(),
    label="macOS host",
    window_lifecycle=true,
    multi_window=true,
    text_input_available=true,
    ime_available=true,
    drag_drop_available=true,
    async_services=false,
    host_modal_available=true,
    native_accessibility_available=backend_info().accessibility.native_accessibility_bridge_available,
    web_view_available=true,
    web_view_description="macOS WKWebView native embedding is available.",
    description="AppKit host with clipboard, file dialog, URL, system theme, native context menu, text input, and file-drop contracts.",
  )
}

///|
pub fn macos_system_theme() -> @core.ColorScheme {
  if macos_system_theme_is_dark() != 0 {
    Dark
  } else {
    Light
  }
}

///|
pub fn macos_desktop_capability_matrix(
  identity~ : @services.AppIdentity? = None,
) -> @services.DesktopCapabilityMatrix {
  let _ = identity
  @services.DesktopCapabilityMatrix::new(entries=[
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Tray,
      reason=Some(
        "NSStatusItem + NSMenu set/remove and Activated/MenuOpened/Action events are wired. Matching-host L3 passed 2026-12-06 on macOS 26.3 build 25D125 arm64 at implementation commit b86ef9424: System Events clicked a text status item, opened its menu, and selected Open, producing Activated kind=0, MenuOpened kind=2, and Action kind=3 action=open. SecondaryActivated is unsupported by design; icon loading and fallback remain L2-covered.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Notifications,
      reason=Some(
        "UNUserNotificationCenter send/cancel, default click, action buttons, and dismiss delegate events are wired through PlatformChannel. Matching-host L3 passed 2026-12-16 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) with a packaged Showcase app at implementation commit 13d3a7bb3: the .app was copied to /Applications, ad-hoc signed, registered with lsregister -f, and launched with open -n. Permission was granted; a real banner was delivered; clicking the real notification produced Opened id=showcase-notification-5 and brought macos_skia frontmost; invoking the system close action produced Dismissed id=showcase-notification-9; clicking the Open action produced Action id=showcase-notification-10 action=open. Evidence: docs/evidence/macos-2026-12-16/p5/notifications.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::GlobalShortcuts,
      reason=Some(
        "Carbon RegisterEventHotKey/UnregisterEventHotKey registration, conflict reporting, and kEventHotKeyPressed delivery are wired through global-shortcut.register/unregister and GlobalShortcutEventSource. Matching-host L3 passed 2026-12-06 on macOS 26.3 build 25D125 arm64 (Mac16,10) at implementation commit e1c213b57: Cmd+Shift+9 fired GlobalShortcutEvent id=toggle via System Events, and a second id on the same chord returned Conflict.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Autostart,
      reason=Some(
        "SMAppService.mainAppService register/unregister/status is wired through autostart.status/set for macOS 13+ .app bundles. Matching-host L3 passed 2026-12-06 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) at implementation commit 224a402a6: status disabled -> set(true) enabled -> set(false) disabled in a moui run macos ad-hoc-signed dev .app. RequiresApproval remains a truthful state for unapproved registrations; non-.app bundles, macOS 12, and non-main-thread calls return Unavailable.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::FileAssociations,
      reason=Some(
        "LaunchServices file-handler registration/unregistration is wired through association.file.register/association.file.unregister and the packaged CFBundleDocumentTypes declaration path. Matching-host L3 passed 2026-12-07 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) at implementation commit bb22c43d9 (the association implementation is unchanged at association code commit 708262f3; that commit only splits association services into a separate source file): in _build/moui-run/Showcase.app generated by moui run macos from a showcase moui.project.json declaring moui-p2a -> text/plain with handler dev.example.moui-p2a.dev, LSCopyDefaultRoleHandlerForContentType returned dev.example.moui-p2a.dev after registration; explicit unregistration succeeded and LaunchServices then recorded all roles as none. The baseline was nil; after temporary lsregister -u of the dev bundle it returned nil again, so no prior default needed restoration. Registration requires a main-thread call from the current .app whose Info.plist declares the extension or MIME type; unregistration removes only the MoUI default and does not restore a previous handler. Evidence: artifacts/platform-evidence/macos/p2a-l3/l3-evidence.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::ProtocolHandler,
      reason=Some(
        "LaunchServices URL-scheme registration/unregistration is wired through association.protocol.register/association.protocol.unregister and the packaged CFBundleURLTypes declaration path. Matching-host L3 passed 2026-12-07 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) at implementation commit bb22c43d9 (the association implementation is unchanged at association code commit 708262f3; that commit only splits association services into a separate source file): the same moui run macos dev .app declared scheme moui-p2a with handler dev.example.moui-p2a.dev, and LSCopyDefaultHandlerForURLScheme returned dev.example.moui-p2a.dev after registration; explicit unregistration succeeded and LaunchServices recorded the URL handler preference as none. The baseline was nil; after temporary lsregister -u of the dev bundle it returned nil again, so no prior default needed restoration. Registration requires a main-thread call from the current .app whose Info.plist declares the scheme; unregistration removes only the MoUI default. Evidence: artifacts/platform-evidence/macos/p2a-l3/l3-evidence.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Share,
      reason=Some(
        "NSSharingServicePicker is wired through share.open with title, text, and URL items on the AppKit main thread; a key/main window with a visible content view is required. Matching-host L3 passed 2026-12-07 on macOS 26.3 (25D125) arm64 at feature head e0e733d1d: the real picker popover appeared with AirDrop/Messages/Notes/... services, Escape dismissed it without selecting a network service, and the app remained alive. Evidence: artifacts/platform-evidence/macos/p2c-l3/l3-evidence.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Print,
      reason=Some(
        "AppKit NSTextView + NSPrintOperation is wired through print.document with showsPrintPanel/showsProgressPanel and a document-modal sheet on the key/main window; no window returns Unavailable. Matching-host L3 passed 2026-12-07 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) at implementation commit d12790f5f (pre-rebase observation c205da1d2; print files byte-identical): AXSheet count 1 with Page 1 of 2 and Page 2 of 2 plus Cancel/Print, Escape dismissed the sheet and left PID 65371 alive with sheet count 0, and the user confirmed a virtual-printer PDF. Success means the print operation was presented/accepted, not that a physical page was produced. Evidence: artifacts/platform-evidence/macos/p2d-l3/l3-evidence.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::WindowState,
      reason=Some(
        "NSUserDefaults-backed window-state.read/write/remove is wired through the existing PlatformServices::window_state() path with shared fail-closed payload decoders and AppIdentity-namespaced keys. Missing keys return JSON null while existing empty snapshots remain distinguishable. Matching-host L3 passed 2026-12-07 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) at implementation commit 0e0115341: a real moui run macos dev .app wrote {\"x\":120,\"y\":80,\"width\":800,\"height\":600}, a fresh process read the same snapshot, a missing key read as absent, remove succeeded twice idempotently, and read-after-remove was absent; defaults read confirmed the exact key value and its removal. Evidence: artifacts/platform-evidence/macos/p2e-l3/l3-evidence.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::SystemInfo,
      reason=Some(
        "system-info.read is wired through SystemInfoServices with exactly platform/os_name/os_version/architecture/locale, using NSProcessInfo, NSLocale, and uname plus shared fail-closed decoding; a missing or empty native field fails the whole read. Matching-host macOS L3 passed 2026-12-07 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) at implementation commit ac3d419cc: a real moui run macos dev .app returned platform=macos, os_name=macOS, os_version=Version 26.3 (Build 25D125), architecture=arm64, locale=zh_CN, and sw_vers, uname -m, and defaults read -g AppleLocale matched. Evidence: artifacts/platform-evidence/macos/p3a-l3/l3-evidence.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::WindowManagement,
      reason=Some(
        "WindowControlSource intents flow through sync_window_controls and WindowRequest into AppKit set_minimized/set_maximized/set_fullscreen actions, while native is_maximized/is_fullscreen queries mirror AppKit- and user-driven transitions back through WindowLifecycle. The additive show intent maps WindowControlRequest::Show to ShowWindow (set_minimized(false) plus set_visible(true)) and publishes show=true; it is covered by workflow and capability tests, while matching-host show/unminimize L3 remains pending. Restore clears maximized/fullscreen only and never claims to clear minimized state. Matching-host L3 passed 2026-12-07 on macOS 26.3 build 25D125 arm64 for app minimize, maximize/restore, fullscreen enter/exit, and native green-button AXZoomWindow maximize/restore with observed revision changes. Decorations are deliberately not claimed: set_decorations(false) changed the native style-mask query but visual L3 still showed the titlebar and traffic lights, so macOS publishes decorations=false and drops that intent at the source. Evidence: artifacts/platform-evidence/macos/p3b-l3/l3-evidence.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Clipboard,
      reason=Some(
        "macOS NSPasteboard-backed clipboard text and image read/write are wired through the existing host clipboard bridge. Matching-host L3 passed 2026-12-12 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64, Mac16,10, Apple M4): a real native window probe wrote and read back text, wrote a 69-byte 1x1 PNG, read the image back after write (69 bytes, application/octet-stream), and restored the text token; external pbpaste confirmed the token. Evidence: native probe PR #110; matching-host logs PR #112, docs/evidence/macos-2026-12-12/p5/clipboard.txt. NSPasteboard exposes changeCount but no change notification API, so clipboard change events are unavailable on this host.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::FileDialog,
      reason=Some(
        "macOS AppKit NSOpenPanel/NSSavePanel and directory-picker dialogs are wired through the existing file-dialog bridge. Matching-host L3 passed 2026-12-12 on zcdeMac-mini.local (macOS 26.3 build 25D125 arm64): the native Open panel returned /private/tmp/p5-open-proof.txt, the native Save panel returned /private/tmp/p5-save-proof.txt, and the native directory picker returned /private/tmp; cancel paths for all three modes also returned a cancelled result. Save records the selected path; file creation is not claimed. Evidence: native probe PR #110; matching-host logs PR #112, docs/evidence/macos-2026-12-12/p5/file-dialog-*.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::SystemMenu,
      reason=Some(
        "macOS application-menu installation is wired through the native window backend. Matching-host evidence on 2026-12-12 at zcdeMac-mini.local (macOS 26.3 build 25D125 arm64) installed a real menu-bar item titled P5Probe; System Events read the item label [P5 Menu Action], AX-clicked it, and a screenshot shows the item highlighted. The probe does not print the app command dispatch, so this row does not claim that dispatch logging was observed. Evidence: native probe PR #110; matching-host logs and screenshot PR #112, docs/evidence/macos-2026-12-12/p5/system-menu.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::SystemVolume,
      reason=Some(
        "CoreAudio default output device scalar volume and mute get/set with post-write readback are wired through system-volume.get/set-level/set-muted and the shared fail-closed decoder. Missing default device or unreadable properties return Unavailable. Matching-host L3 passed 2026-12-12 on macOS 26.3 build 25D125 arm64 (Apple M4, Aqua) at implementation commit 23a671f58: initial 40/true, set-level readback 55/true, set-muted false readback 55/false, set-muted true readback 55/true, and an 8-second hold readback stayed 55/true; independent osascript get volume settings reported output volume:55 and output muted:true. Evidence: docs/evidence/macos-p5-l3/probe-standard.txt, docs/evidence/macos-p5-l3/probe-volume-hold.txt, docs/evidence/macos-p5-l3/volume-independent.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::DisplayInfo,
      reason=Some(
        "display.list enumerates active CoreGraphics/AppKit displays on the main thread with stable id, name, pixel and point size, scale, refresh when available, and usable work area. Matching-host L3 passed 2026-12-12 on macOS 26.3 build 25D125 arm64 (Apple M4, Aqua) at implementation commit 23a671f58: count=1, id=86238D1C-CB22-454D-B894-256DF75D0F85, name=27E1N5500LB, primary=true, 3840x2160 pixels, scale=200, refresh_millihz=100000, work=0,30,1920,986; system_profiler independently reported 3840 x 2160, UI 1920 x 1080 @ 100.00Hz, Main Display Yes. Negative virtual-desktop coordinates are accepted by the shared validation but were not observable on this single-display host; no active display fails closed with Unavailable. Evidence: docs/evidence/macos-p5-l3/probe-standard.txt, docs/evidence/macos-p5-l3/displays-independent.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::PowerManagement,
      reason=Some(
        "power.status reads IOKit AC/battery state and power.set-sleep-inhibited creates or releases an app-scoped IOPMAssertion with effective-state readback; unsupported sources or failed assertions return Unavailable. Matching-host L3 passed 2026-12-12 on macOS 26.3 build 25D125 arm64 (Apple M4, Aqua) at implementation commit 23a671f58: on_ac=true, battery_percent=null, sleep_inhibited=false -> true -> false with an 8-second hold readback true; pmset -g batt independently reported AC Power and pmset -g assertions observed NoIdleSleepAssertion named MoUI app sleep inhibition. This desktop host has no battery, so null is truthful and notebook battery reporting remains unexercised. Evidence: docs/evidence/macos-p5-l3/probe-standard.txt, docs/evidence/macos-p5-l3/probe-power-hold.txt, docs/evidence/macos-p5-l3/power-battery.txt, docs/evidence/macos-p5-l3/power-assertions.txt.",
      ),
    ),
  ])
}

///|
fn macos_environment_with_accessibility_settings(
  environment : @core.Environment,
) -> @core.Environment {
  let contrast = if macos_accessibility_increase_contrast() != 0 {
    @core.AccessibilityContrast::High
  } else {
    Standard
  }
  environment
  .with_accessibility_contrast(contrast)
  .with_reduced_motion(macos_accessibility_reduce_motion() != 0)
}

///|
pub fn macos_service_bridge(
  system_theme~ : @core.ColorScheme = macos_system_theme(),
  clipboard~ : (@host.HostClipboardRequest) -> @host.HostServiceResponse = dispatch_macos_clipboard,
  open_url~ : (String) -> Bool = dispatch_macos_open_url,
  file_dialog~ : (@host.HostFileDialogOptions) -> Array[String] = dispatch_macos_file_dialog,
  text_file~ : (@host.HostTextFileRequest) -> @host.HostServiceResponse = @host_services_native.dispatch_text_file,
  binary_file~ : (@host.HostBinaryFileRequest) -> @host.HostServiceResponse = @host_services_native.dispatch_binary_file,
  settings~ : (@host.HostSettingsRequest) -> @host.HostServiceResponse = dispatch_macos_settings,
  menu~ : (Array[@core.ActionCommand]) -> Int32 = dispatch_macos_menu,
  platform_channel~ : (@host.PlatformChannelRequest) -> @host.PlatformChannelResponse = request => {
    dispatch_macos_platform_channel(request)
  },
) -> @host.HostServiceBridge {
  @host_services_desktop.DesktopHostServices::new(
    capabilities=@host.HostServiceCapabilities::new(
      clipboard=true,
      file_dialogs=true,
      file_access=true,
      menus=true,
      open_url=true,
      system_theme=true,
      settings=true,
    ),
    system_theme~,
    clipboard~,
    open_url~,
    file_dialog~,
    text_file~,
    binary_file~,
    settings~,
    show_menu=commands => {
      @host_services_desktop.menu_command_response(commands, menu(commands))
    },
    set_application_menu=dispatch_macos_application_menu,
    platform_channel=Some(platform_channel),
  ).bridge()
}

///|
fn dispatch_macos_settings(
  request : @host.HostSettingsRequest,
) -> @host.HostServiceResponse {
  match request {
    Read(key) => {
      let key_bytes = @utf8.encode(key[:], bom=false)
      if macos_settings_has_value(key_bytes) == 0 {
        SettingValue(None)
      } else {
        SettingValue(
          Some(
            @utf8.decode_lossy(
              macos_settings_read_bytes(key_bytes)[:],
              ignore_bom=false,
            ),
          ),
        )
      }
    }
    Write(key, value) => {
      let key_bytes = @utf8.encode(key[:], bom=false)
      let value_bytes = @utf8.encode(value[:], bom=false)
      if macos_settings_write_bytes(key_bytes, value_bytes) != 0 {
        SettingWritten
      } else {
        Unavailable("settings write failed")
      }
    }
    Remove(key) => {
      let key_bytes = @utf8.encode(key[:], bom=false)
      if macos_settings_remove_bytes(key_bytes) != 0 {
        SettingRemoved
      } else {
        Unavailable("settings remove failed")
      }
    }
  }
}

///|
fn macos_clipboard_change_event_source(
  source : @services.ClipboardChangeEventSource?,
) -> @services.ClipboardChangeEventSource {
  let source = match source {
    Some(source) => source
    None => @services.ClipboardChangeEventSource::new()
  }
  source.set_availability(
    Unavailable(
      "macOS NSPasteboard exposes changeCount but no change notification API; clipboard change events are unavailable on this host",
    ),
  )
  source
}

///|
/// Build the app-facing environment for the macOS host.
///
/// Pass the same `window_drag` source to `MacosHostAppOptions::new` so the
/// host can apply the drag band the app declares for self-drawn window chrome.
/// Declarations made through an unwired source are simply never applied.
pub fn app_environment(
  window_drag~ : @services.WindowDragRegionSource? = None,
  quit_intent~ : @services.QuitIntentSource? = None,
  routes~ : @services.RouteSource? = None,
  remote_image~ : @services.RemoteImageService = @services.RemoteImageService::unavailable(),
  notification_events~ : @services.NotificationEventSource? = None,
  tray_events~ : @services.TrayEventSource? = None,
  global_shortcut_events~ : @services.GlobalShortcutEventSource? = None,
  clipboard_events~ : @services.ClipboardChangeEventSource? = None,
  autostart~ : @services.AutostartServices? = None,
  desktop_capabilities~ : @services.DesktopCapabilityMatrix = macos_desktop_capability_matrix(),
  identity~ : @services.AppIdentity? = None,
) -> @services.AppEnvironment {
  let notification_events = match notification_events {
    Some(source) => source
    None => @services.NotificationEventSource::new()
  }
  ignore(install_macos_notification_events(notification_events))
  let tray_events = match tray_events {
    Some(source) => source
    None => @services.TrayEventSource::new()
  }
  ignore(install_macos_tray_events(tray_events))
  let global_shortcut_events = match global_shortcut_events {
    Some(source) => source
    None => @services.GlobalShortcutEventSource::new()
  }
  ignore(install_macos_global_shortcut_events(global_shortcut_events))
  let clipboard_events = macos_clipboard_change_event_source(clipboard_events)
  @window_services.app_environment(
    bridge=macos_service_bridge(platform_channel=request => {
      dispatch_macos_platform_channel(request, identity~)
    }),
    timer=Some(macos_timer_source()),
    clock=Some(macos_perf_now_ms),
    window_drag~,
    quit_intent~,
    routes~,
    remote_image~,
    notification_events=Some(notification_events),
    tray_events=Some(tray_events),
    global_shortcut_events=Some(global_shortcut_events),
    clipboard_events=Some(clipboard_events),
    autostart~,
    desktop_capabilities~,
    identity~,
  )
}

///|
/// Build the callback installed through `MacosHostAppOptions::on_ready`.
/// AppKit replaces menus installed before launch completion, so the backend
/// owns both that timing rule and the native shortcut conversion.
pub fn application_menu_on_ready(
  menus : Array[@services.ApplicationMenu],
  runtime : @apphost.AppRuntime,
) -> () -> Unit {
  () => {
    let commands = macos_application_menu_commands(menus)
    let dispatch = fn(action_id : Int32) {
      match commands.get(action_id - 1) {
        Some(command) => dispatch_macos_application_command(runtime, command)
        None => ()
      }
    }
    @window_macos.set_system_menu_action_handler(dispatch)
    @window_macos.set_system_menus(macos_application_menu_descriptors(menus))
    ignore(
      bind_macos_menu_bar_items(
        macos_application_menu_bar_items(menus),
        dispatch,
      ),
    )
    ignore(
      install_macos_application_menu_items(
        macos_application_menu_items(menus),
        dispatch,
      ),
    )
    ignore(macos_install_application_menu_key_equivalent_monitor())
  }
}

///|
fn dispatch_macos_application_command(
  runtime : @apphost.AppRuntime,
  command : @core.ActionCommand,
) -> Unit {
  let focused_text = runtime.focused_text_input().focused
  if !focused_text && dispatch_macos_native_edit_command(command.intent) {
    return ()
  }
  if focused_text {
    match command.intent {
      Copy | Cut => {
        let result = runtime.dispatch_focused_text_command(command.intent)
        match result.clipboard_text {
          Some(text) => ignore(macos_clipboard_write_text(text))
          None => ()
        }
        return ()
      }
      Paste => {
        match macos_clipboard_read_text() {
          Some(text) =>
            ignore(
              runtime.dispatch_focused_text_command(
                Paste,
                paste_text=Some(text),
              ),
            )
          None => ()
        }
        return ()
      }
      Undo | Redo | SelectAll => {
        ignore(runtime.dispatch_command(command.intent))
        return ()
      }
      _ => ()
    }
  }
  ignore(runtime.dispatch_action_command(command))
}

///|
fn dispatch_macos_native_edit_command(intent : @core.CommandIntent) -> Bool {
  let action = match intent {
    Copy => Some(0)
    Cut => Some(1)
    Paste => Some(2)
    Undo => Some(3)
    Redo => Some(4)
    SelectAll => Some(5)
    _ => None
  }
  match action {
    Some(code) => macos_dispatch_first_responder_edit_action(code) != 0
    None => false
  }
}

///|
fn macos_application_menu_commands(
  menus : Array[@services.ApplicationMenu],
) -> Array[@core.ActionCommand] {
  let commands : Array[@core.ActionCommand] = []
  for menu in menus {
    for item in menu.items {
      match item {
        MenuCommand(command) => commands.push(command)
        MenuSeparator => ()
      }
    }
  }
  commands
}

///|
fn macos_application_menu_descriptors(
  menus : Array[@services.ApplicationMenu],
) -> Array[@window_macos.SystemMenuDescriptor] {
  let descriptors : Array[@window_macos.SystemMenuDescriptor] = []
  let next_action_id = Ref(1)
  for menu in menus {
    let in_menu_bar = menu.placement is MenuBar
    let items : Array[@window_macos.SystemMenuItemDescriptor] = []
    for item in menu.items {
      match item {
        MenuSeparator =>
          if in_menu_bar {
            items.push(
              @window_macos.SystemMenuItemDescriptor::new(
                title="",
                action_id=0,
                key_equivalent="",
                key_modifier_mask=-1,
                separator=true,
              ),
            )
          }
        MenuCommand(command) => {
          let action_id = next_action_id.val
          next_action_id.val = action_id + 1
          if in_menu_bar {
            let (key, modifiers) = macos_application_menu_shortcut(command)
            items.push(
              @window_macos.SystemMenuItemDescriptor::new(
                title=command.display_label(),
                action_id~,
                key_equivalent=key,
                key_modifier_mask=modifiers,
                separator=false,
              ),
            )
          }
        }
      }
    }
    if in_menu_bar {
      descriptors.push(
        @window_macos.SystemMenuDescriptor::new(title=menu.title, items~),
      )
    }
  }
  descriptors
}

///|
fn macos_application_menu_items(
  menus : Array[@services.ApplicationMenu],
) -> Array[@host.HostApplicationMenuItem] {
  let result : Array[@host.HostApplicationMenuItem] = []
  let next_action_id = Ref(1)
  for menu in menus {
    let in_application_menu = menu.placement is ApplicationMenu
    for item in menu.items {
      match item {
        MenuSeparator =>
          if in_application_menu {
            result.push(@host.HostApplicationMenuItem::separator())
          }
        MenuCommand(command) => {
          let action_id = next_action_id.val
          next_action_id.val = action_id + 1
          if in_application_menu {
            let (key, modifiers) = macos_application_menu_shortcut(command)
            result.push(
              @host.HostApplicationMenuItem::new(
                title=command.display_label(),
                action_id~,
                key_equivalent=key,
                key_modifier_mask=modifiers,
                enabled=command.enabled,
              ),
            )
          }
        }
      }
    }
  }
  result
}

///|
fn macos_application_menu_bar_items(
  menus : Array[@services.ApplicationMenu],
) -> Array[@host.HostApplicationMenu] {
  let result : Array[@host.HostApplicationMenu] = []
  let next_action_id = Ref(1)
  for menu in menus {
    let items : Array[@host.HostApplicationMenuItem] = []
    for item in menu.items {
      match item {
        MenuSeparator =>
          if menu.placement is MenuBar {
            items.push(@host.HostApplicationMenuItem::separator())
          }
        MenuCommand(command) => {
          let action_id = next_action_id.val
          next_action_id.val = action_id + 1
          if menu.placement is MenuBar {
            let (key, modifiers) = macos_application_menu_shortcut(command)
            items.push(
              @host.HostApplicationMenuItem::new(
                title=command.display_label(),
                action_id~,
                key_equivalent=key,
                key_modifier_mask=modifiers,
                enabled=command.enabled,
              ),
            )
          }
        }
      }
    }
    if menu.placement is MenuBar {
      result.push(
        @host.HostApplicationMenu::new(
          title=menu.title,
          items~,
          placement=MenuBar,
        ),
      )
    }
  }
  result
}

///|
fn bind_macos_menu_bar_items(
  menus : Array[@host.HostApplicationMenu],
  dispatch : (Int32) -> Unit,
) -> Bool {
  let text = (Json(menus) : Json).stringify()
  macos_bind_menu_bar_items(
    @utf8.encode(text[:], bom=false),
    fn(callback, action_id) { callback(action_id) },
    dispatch,
  ) !=
  0
}

///|
fn install_macos_application_menu_items(
  items : Array[@host.HostApplicationMenuItem],
  dispatch : (Int32) -> Unit,
) -> Bool {
  let text = (Json(items) : Json).stringify()
  macos_install_application_menu_items(
    @utf8.encode(text[:], bom=false),
    fn(callback, action_id) { callback(action_id) },
    dispatch,
  ) !=
  0
}

///|
fn macos_application_menu_shortcut(
  command : @core.ActionCommand,
) -> (String, Int32) {
  match command.shortcut {
    Some(shortcut) => {
      let mut mask = 0
      if shortcut.modifiers.shift {
        mask = mask + 131_072
      }
      if shortcut.modifiers.control {
        mask = mask + 262_144
      }
      if shortcut.modifiers.alt {
        mask = mask + 524_288
      }
      if shortcut.modifiers.meta {
        mask = mask + 1_048_576
      }
      (shortcut.key, mask)
    }
    None => ("", -1)
  }
}

///|
fn dispatch_macos_application_menu(
  menus : Array[@host.HostApplicationMenu],
) -> @host.HostServiceResponse {
  let descriptors : Array[@window_macos.SystemMenuDescriptor] = []
  let application_items : Array[@host.HostApplicationMenuItem] = []
  for menu in menus {
    match menu.placement {
      MenuBar => {
        let items : Array[@window_macos.SystemMenuItemDescriptor] = []
        for item in menu.items {
          items.push(
            @window_macos.SystemMenuItemDescriptor::new(
              title=item.title,
              action_id=item.action_id,
              key_equivalent=item.key_equivalent,
              key_modifier_mask=item.key_modifier_mask,
              separator=item.separator,
            ),
          )
        }
        descriptors.push(
          @window_macos.SystemMenuDescriptor::new(title=menu.title, items~),
        )
      }
      ApplicationMenu => application_items.append(menu.items)
    }
  }
  @window_macos.set_system_menus(descriptors)
  ignore(install_macos_application_menu_items(application_items, _ => ()))
  ApplicationMenuInstalled
}

///|
fn dispatch_macos_menu(commands : Array[@core.ActionCommand]) -> Int32 {
  macos_show_menu_bytes(@host_services_desktop.encode_menu_commands(commands))
}

///|
fn dispatch_macos_file_dialog(
  options : @host.HostFileDialogOptions,
) -> Array[String] {
  @host_services_desktop.decode_file_dialog_selection(
    macos_file_dialog_bytes(
      @host_services_desktop.host_file_dialog_kind_code(options.kind),
      @host_services_desktop.encode_host_string(options.title),
      @host_services_desktop.encode_host_filter_list(options.filters),
      @host_services_desktop.encode_host_string(
        options.default_name.unwrap_or(""),
      ),
    ),
  )
}

///|
fn dispatch_macos_open_url(url : String) -> Bool {
  let bytes = @utf8.encode(url[:], bom=false)
  macos_open_url_bytes(bytes) != 0
}

///|
fn dispatch_macos_clipboard(
  request : @host.HostClipboardRequest,
) -> @host.HostServiceResponse {
  match request {
    ReadText =>
      if macos_clipboard_has_text() != 0 {
        ClipboardText(
          @utf8.decode_lossy(
            macos_clipboard_read_text_bytes()[:],
            ignore_bom=false,
          ),
        )
      } else {
        Unavailable("clipboard does not contain text")
      }
    WriteText(text) => {
      let bytes = @utf8.encode(text[:], bom=false)
      if macos_clipboard_write_text_bytes(bytes) != 0 {
        ClipboardWritten
      } else {
        Unavailable("clipboard write failed")
      }
    }
    ReadImage =>
      if macos_clipboard_has_image() != 0 {
        ClipboardImage(macos_clipboard_read_image_bytes())
      } else {
        Unavailable("clipboard does not contain image")
      }
    WriteImage(_mime, bytes) =>
      if macos_clipboard_write_image_bytes(bytes) != 0 {
        ClipboardWritten
      } else {
        Unavailable("clipboard image write failed")
      }
  }
}
