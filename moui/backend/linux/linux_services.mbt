///|
#borrow(url)
extern "C" fn linux_open_url_bytes(url : Bytes, url_len : Int32) -> Int32 = "moui_linux_open_url"

///|
#borrow(title, filters, default_name)
extern "C" fn linux_file_dialog_bytes(
  kind : Int32,
  title : Bytes,
  title_len : Int32,
  filters : Bytes,
  filters_len : Int32,
  default_name : Bytes,
  default_name_len : Int32,
) -> Bytes = "moui_linux_file_dialog"

///|
#borrow(commands)
extern "C" fn linux_show_menu_bytes(commands : Bytes) -> Int32 = "moui_linux_show_menu"

///|
/// Clipboard image support (ReadImage / WriteImage).
/// Implementation in linux_service_host.c uses wl-clipboard (wl-paste/wl-copy)
/// with GTK fallback for broader compatibility.
#borrow(mime, data)
extern "C" fn linux_clipboard_write_image_bytes(
  mime : Bytes,
  data : Bytes,
) -> Int32 = "moui_linux_clipboard_write_image"

///|
extern "C" fn linux_clipboard_read_image_bytes() -> Bytes = "moui_linux_clipboard_read_image"

///|
#borrow(key)
extern "C" fn linux_settings_has_value(key : Bytes) -> Int32 = "moui_linux_settings_has_value"

///|
#borrow(key)
extern "C" fn linux_settings_read_bytes(key : Bytes) -> Bytes = "moui_linux_settings_read"

///|
#borrow(key, value)
extern "C" fn linux_settings_write_bytes(key : Bytes, value : Bytes) -> Int32 = "moui_linux_settings_write"

///|
#borrow(key)
extern "C" fn linux_settings_remove_bytes(key : Bytes) -> Int32 = "moui_linux_settings_remove"

///|
extern "C" fn linux_accessibility_high_contrast() -> Int32 = "moui_linux_accessibility_high_contrast"

///|
extern "C" fn linux_accessibility_reduce_motion() -> Int32 = "moui_linux_accessibility_reduce_motion"

///|
extern "C" fn linux_accessibility_text_scale() -> Double = "moui_linux_accessibility_text_scale"

///|
pub fn capability_matrix() -> LinuxBackendCapabilities {
  {
    window: true,
    renderer: true,
    titlebar: true,
    pointer: true,
    keyboard: true,
    text_input: true,
    ime: true,
    clipboard: true,
    drag_drop: true,
    accessibility: true,
    scale_factor: true,
  }
}

///|
pub fn service_capabilities() -> @host.HostServiceCapabilities {
  @host.HostServiceCapabilities::new(
    clipboard=true,
    file_dialogs=true,
    file_access=true,
    menus=true,
    open_url=true,
    system_theme=true,
    settings=true,
  )
}

///|
pub fn linux_input_capabilities() -> @host.HostInputCapabilities {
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
pub fn linux_capability_summary(
  services~ : @host.HostServiceCapabilities = service_capabilities(),
  web_view_available~ : Bool = false,
  web_view_description~ : String = "Native WebView is unavailable on this host.",
) -> @host.HostCapabilitySummary {
  @host.HostCapabilitySummary::from_contracts(
    info=backend_info().host_info,
    services~,
    input=linux_input_capabilities(),
    label="Linux host",
    window_lifecycle=true,
    multi_window=true,
    text_input_available=true,
    ime_available=true,
    drag_drop_available=true,
    async_services=false,
    native_accessibility_available=backend_info().accessibility.native_accessibility_bridge_available,
    web_view_available~,
    web_view_description~,
    description="Wayland host summary with renderer/window readiness, Linux clipboard/file dialog/text-file/open URL/menu services, text-input/IME requests, file drag/drop, and AT-SPI accessibility binding.",
  )
}

///|
pub fn readiness() -> LinuxBackendReadiness {
  {
    ready: true,
    blocked_by: [],
    next_steps: [
      "keep matching-host Linux Showcase and Markdown Editor first-frame observation current",
      "capture full IME and platform service runtime evidence on matching Wayland host",
    ],
  }
}

///|
pub fn backend_info() -> LinuxBackendInfo {
  {
    host_info: @host.HostAppInfo::new(
      backend=Native,
      description="Linux Wayland window host with renderer providers",
    ),
    window_backend_available: true,
    renderer_available: true,
    capabilities: capability_matrix(),
    accessibility: linux_accessibility_bridge_info(),
    services: service_capabilities(),
    readiness: readiness(),
    description: "Linux backend uses wzzc-dev/window/linux for Wayland events and delegates concrete rendering to platform renderer provider packages.",
  }
}

///|
pub fn linux_accessibility_bridge_info() -> LinuxAccessibilityBridgeInfo {
  {
    kind: "at-spi",
    semantics_bridge_available: true,
    native_accessibility_bridge_available: true,
    action_dispatch_available: true,
    description: "Linux publishes GDBus AT-SPI objects on org.a11y.Bus and routes AT-SPI actions through the committed runtime; availability was raised after the external AT-SPI L2 client probe passed on a matching host (2026-12-06, 12/12 Probe IDs, 14/14 actions, dialog open/dismiss, focus and live signals, clean lifecycle). Screen-reader navigation and spoken output remain separate L3 evidence.",
  }
}

///|
/// Read desktop accessibility preferences through the existing Environment
/// channel. The host helper is conservative when no desktop setting is known.
pub fn linux_environment_with_accessibility_settings(
  environment : @core.Environment,
) -> @core.Environment {
  let updated = environment
    .with_accessibility_contrast(
      if linux_accessibility_high_contrast() != 0 {
        High
      } else {
        Standard
      },
    )
    .with_reduced_motion(linux_accessibility_reduce_motion() != 0)
  let text_scale = linux_accessibility_text_scale()
  if text_scale > 0.0 {
    updated.with_text_scale(text_scale)
  } else {
    updated
  }
}

///|
pub fn linux_accessibility_bridge(
  driver : @apphost.HostRuntimeDriver,
) -> @accesskit_bridge.AccessKitBridge {
  let runtime_bridge = @accesskit_bridge.AccessKitBridge::driver(
    diagnostic_name="at-spi",
    driver~,
  )
  let binding = LinuxATSPIBinding::new(dispatch=request => {
    runtime_bridge.perform_action(request)
  })
  @accesskit_bridge.AccessKitBridge::new(
    diagnostic_name="at-spi",
    publish=read => {
      ignore(binding.publish_semantics(read))
      @accesskit_bridge.accesskit_update_from_semantics_read(read)
    },
    perform=request => binding.perform_action(request),
  )
}

///|
pub fn linux_desktop_capability_matrix(
  identity~ : @services.AppIdentity? = None,
) -> @services.DesktopCapabilityMatrix {
  let _ = identity
  @services.DesktopCapabilityMatrix::new(entries=[
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Tray,
      reason="GDBus org.kde.StatusNotifierItem set/remove plus Activated/SecondaryActivated/MenuOpened events are wired; entries with actions publish a com.canonical.dbusmenu object at <SNI object path>/Menu and expose GetLayout, GetGroupProperties, GetProperty, Event, EventGroup, AboutToShow, AboutToShowGroup, LayoutChanged, and ItemsPropertiesUpdated. Root id 0 and leaf ids 1..N follow action order; leaves carry label, enabled=true, and visible=true. Event(clicked) maps the node id back to the original action id and queues TrayEventKind::Action through the same g_idle_add path. EventGroup(a(isvu)) -> u returns the largest supplied timestamp (0 for an empty list), delivers one TrayEventKind::Action per clicked current leaf with the original action id through the same g_idle_add path, ignores non-clicked and unknown ids, and deduplicates repeated clicked ids for one leaf; this implements the XFCE 4.18.4 physical-click transport path. AboutToShow/AboutToShowGroup queue MenuOpened once. Updating an entry rebuilds its layout and emits LayoutChanged; removing it unregisters both SNI and dbusmenu objects. The action menu is L2-verified under an isolated dbus-run-session covering Menu!=/, GetLayout ids/labels, GetGroupProperties, GetProperty, empty and mixed EventGroup timestamp/action delivery with unknown-id and duplicate-leaf suppression, Event action delivery, and removal. On 2026-12-10 the ubunutu2404 GNOME X11 session registered SNI :1.5023@/org/kde/StatusNotifierItem/moui_810252215 with Title=MoUI P5, Id=dev.wzzc.moui.p5, and Menu=/ before this implementation, but no visible GNOME top-bar icon appeared (tray-on/off screenshots were identical); matching-host visibility/click evidence is still missing, so the row stays degraded.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Notifications,
      reason=Some(
        "freedesktop Notify/CloseNotification plus ActionInvoked/NotificationClosed GDBus delivery are wired. Matching-host L3 passed 2026-12-10 on ubunutu2404 (Ubuntu 24.04.3 LTS, GNOME Shell 46.0, Xorg X11 :1, XDG_SESSION_TYPE=x11, interactive SSH session, physicalDisplay=false on QEMU Virtual-1): dunst displayed a real banner, D-Bus Notify supplied default and named open actions, external observation saw ActionInvoked(default) and ActionInvoked(open), and the app emitted opened, action action=open, and dismissed.",
      ),
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::GlobalShortcuts,
      reason="org.freedesktop.portal.GlobalShortcuts CreateSession/BindShortcuts plus Activated delivery are wired through global-shortcut.register/unregister and GlobalShortcutEventSource. The portal may require a user authorization/selection dialog and registration is synchronous with bounded GDBus call (5s) and Request.Response (12s) waits; activation/IO timeouts, name-has-no-owner, activation failures, and response timeouts map to explicit code=unavailable reasons while genuine binding rejection stays rejected and duplicate chords stay conflict. On 2026-12-10 the ubunutu2404 GNOME X11 session had no org.freedesktop.portal.GlobalShortcuts and the probe returned explicit code=unavailable, so no authorization dialog or real trigger could be exercised and the row stays degraded.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Autostart,
      reason=Some(
        "XDG autostart desktop entries are wired through autostart.status/set under $XDG_CONFIG_HOME/autostart, with stable-id validation, Exec quoting, and atomic writes. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11: disabled -> enabled -> enabled readback -> disabled; external .config/autostart/dev.wzzc.moui.p5.desktop existed during the hold, had mode 0600, and contained the exact current executable, while disable deleted it. Actual next-login launch was not observed; the row is available because the Windows precedent likewise proves registration/removal rather than login execution.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::FileAssociations,
      reason=Some(
        "XDG desktop-entry MimeType merging plus GIO g_app_info_set_as_default_for_type is wired through association.file.register/association.file.unregister. The backend writes ~/.local/share/applications/<stable-id>.desktop with 0600 permissions, merges MIME entries, and removes mimeapps.list bindings on unregistration; it returns Unavailable without an XDG/desktop session. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11: gio mime text/plain returned dev.wzzc.moui.p5.desktop, and gio open on a real text file delivered MOUI_P5_ROUTE source=desktop-initial target=/tmp/macbot-p5-l3-new/p5.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::ProtocolHandler,
      reason=Some(
        "x-scheme-handler/<scheme> MIME merging plus GIO default registration is wired through association.protocol.register/association.protocol.unregister on the same XDG desktop entry. Unregistration removes the scheme from MimeType and clears matching mimeapps.list bindings; it returns Unavailable without an XDG/desktop session. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11: xdg-mime query default x-scheme-handler/mouip5 returned dev.wzzc.moui.p5.desktop, and gio open 'mouip5://open?from=p5' delivered MOUI_P5_ROUTE source=desktop-initial target=mouip5://open?from=p5.",
      ),
    ),
    @services.DesktopCapability::unsupported(
      @services.DesktopCapabilityKind::Share,
      reason="Linux xdg-desktop-portal exposes no standard general-purpose org.freedesktop.portal.Share share-sheet interface; share.open fails explicitly instead of substituting OpenURI, Email, mailto:, or clipboard. The 2026-12-10 ubunutu2404 GNOME X11 session still exposed no standard Share portal, so matching-host share UI L3 is not applicable and the row remains unsupported.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Print,
      reason=Some(
        "The session GDBus org.freedesktop.portal.Print path is wired through print.document with a self-generated PDF file descriptor; only WinAnsi text is accepted because no Unicode font embedding path is available. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11: a real org.freedesktop.portal.Print GTK dialog titled MoUI P5 Print (698x557) appeared, and the real CUPS-PDF queue PDF completed job PDF-1, producing Document_from-job_1.pdf (4891 bytes, 1 page). This is CUPS-PDF virtual output; no physical printer is claimed.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::WindowState,
      reason=Some(
        "The native XDG config path is wired for window-state.read/write/remove through shared fail-closed decoders and AppIdentity-namespaced keys, reusing the existing 0600 atomic settings write; missing keys return JSON null, existing empty snapshots remain distinguishable, and remove is idempotent. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11: a real app wrote {\"x\":120,\"y\":80,\"width\":800,\"height\":600}, read it, removed it twice idempotently, and read-after-remove was absent; a new process after kill read the same snapshot from the XDG settings file, which had mode 0600.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::SystemInfo,
      reason=Some(
        "system-info.read is wired through SystemInfoServices using uname and GLib g_get_language_names without an interactive shell or third-party package, with shared fail-closed decoding. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11: the app returned platform=linux os_name=Linux os_version=6.8.0-147-generic architecture=x86_64 locale=C.UTF-8, matching independent uname and locale.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::WindowManagement,
      reason=Some(
        "WindowControlSource minimize/maximize/restore/fullscreen intents are wired through sync_window_controls and WindowRequest into xdg-shell/X11 native requests; restore clears maximized/fullscreen only and never claims to clear minimized state. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11 with the pre-show capability snapshot minimize=true maximize=true fullscreen=true decorations=false: external xwininfo/xprop observed initial 988x706, maximize 1024x736 with _NET_WM_STATE_MAXIMIZED_HORZ/_VERT, restore 943x674, fullscreen 1024x768 with _NET_WM_STATE_FULLSCREEN, and minimize via _NET_WM_STATE_HIDDEN. The additive show intent maps WindowControlRequest::Show to ShowWindow (set_minimized(false) plus set_visible(true)); X11 publishes show=true because set_visible(true) maps and deiconifies the window, while Wayland publishes show=false because set_visible(true) only attaches a placeholder buffer and cannot clear compositor minimized state. show/unminimize matching-host L3 remains pending, and this record does not extend the bounded X11 observation into a Wayland, show/unminimize, or decorations claim.",
      ),
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Clipboard,
      reason="Wayland data-device selection and the X11 CLIPBOARD/UTF8_STRING path are wired through clipboard.read/write, with image read/write delegated to the native host helper. On 2026-12-10 the ubunutu2404 GNOME X11 session passed text write/read and external xclip saw the token, but image write and read both returned code=unavailable, so the row stays degraded. Clipboard change notifications are unavailable because this backend installs no compositor selection-change listener.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::FileDialog,
      reason=Some(
        "Open/save/folder dialogs use xdg-desktop-portal when available and fall back to zenity; missing portal/zenity returns cancellation with a diagnostic rather than fabricating a selection. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11: a real GTK portal window appeared, AT-SPI selected selected.txt and pressed Open, the portal emitted org.freedesktop.portal.Request.Response with uint32 0 and URI file:///tmp/macbot-p5-l3-new/selected.txt, and the app returned that path.",
      ),
    ),
    @services.DesktopCapability::unsupported(
      @services.DesktopCapabilityKind::SystemMenu,
      reason="Linux has no implemented standard application-menu export: this batch has no GTK/GApplication/GMenu integration and does not publish org.gtk.Menus, while DesktopHostServices::set_application_menu remains the default unavailable path. The tray-only com.canonical.dbusmenu implementation is an action-menu transport for StatusNotifierItem entries, not a system application-menu publisher. On 2026-12-10 the ubunutu2404 GNOME X11 session still had no system application-menu publisher and the implementation has no GTK bridge. The in-view menu_bar is not a system menu, so the capability is explicitly unsupported rather than substituting a view-local menu.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::SystemVolume,
      reason=Some(
        "system-volume.get/set-level/set-muted are wired through libpulse to the default PulseAudio-compatible sink, with exact level_percent/muted validation and setter read-back. Matching-host L3 passed 2026-12-10 on ubunutu2404 GNOME X11 against default sink macbot: initial 37/false, set-level 37, set-muted 37/true, independent pactl read 37% and Mute: yes, and restore Mute: no. The sink is module-null-sink; physical audio output is not claimed.",
      ),
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::DisplayInfo,
      reason="display.list is wired through Wayland wl_output and X11/XRandR, reporting connector/model, current-mode pixels, scale, refresh, and work area with negative coordinates allowed. On 2026-12-10 the ubunutu2404 GNOME X11 session returned Virtual-1, 1024x768, scale=100, refresh_millihz=74993, and work (0,32,1024,736), but physicalDisplay=false on QEMU Virtual-1 with no physical monitor, so the row stays degraded.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::PowerManagement,
      reason="power.status reads on_ac/battery_percent from /sys/class/power_supply, and power.set-sleep-inhibited holds a login1 Manager.Inhibit fd for this app only, closing it on release/exit. On 2026-12-10 the ubunutu2404 GNOME X11 session had an empty /sys/class/power_supply; status, inhibit, and release failed explicitly, so the row stays degraded.",
    ),
  ])
}

///|
fn dispatch_linux_menu(commands : Array[@core.ActionCommand]) -> Int32 {
  linux_show_menu_bytes(@host_services_desktop.encode_menu_commands(commands))
}

///|
pub fn linux_service_bridge(
  system_theme~ : @core.ColorScheme = Light,
  clipboard~ : (@host.HostClipboardRequest) -> @host.HostServiceResponse = dispatch_linux_clipboard,
  open_url~ : (String) -> Bool = dispatch_linux_open_url,
  file_dialog~ : (@host.HostFileDialogOptions) -> Array[String] = dispatch_linux_file_dialog,
  text_file~ : (@host.HostTextFileRequest) -> @host.HostServiceResponse = @host_services_native.dispatch_text_file,
  binary_file~ : (@host.HostBinaryFileRequest) -> @host.HostServiceResponse = @host_services_native.dispatch_binary_file,
  settings~ : (@host.HostSettingsRequest) -> @host.HostServiceResponse = dispatch_linux_settings,
  menu~ : (Array[@core.ActionCommand]) -> Int32 = dispatch_linux_menu,
  list_directory~ : (String) -> @host.HostServiceResponse = @host_services_native.dispatch_list_directory,
  identity~ : @services.AppIdentity? = None,
  platform_channel~ : ((@host.PlatformChannelRequest) -> @host.PlatformChannelResponse)? = None,
) -> @host.HostServiceBridge {
  let platform_channel = match platform_channel {
    Some(handler) => handler
    None => request => dispatch_linux_platform_channel(request, identity~)
  }
  @host_services_desktop.DesktopHostServices::new(
    capabilities=service_capabilities(),
    system_theme~,
    clipboard~,
    open_url~,
    file_dialog~,
    text_file~,
    binary_file~,
    settings~,
    show_menu=commands => {
      @host_services_desktop.menu_command_response_with_unavailable(
        commands,
        menu(commands),
      )
    },
    list_directory~,
    platform_channel=Some(platform_channel),
  ).bridge()
}

///|
fn dispatch_linux_settings(
  request : @host.HostSettingsRequest,
) -> @host.HostServiceResponse {
  match request {
    Read(key) => {
      let key_bytes = @utf8.encode(key[:], bom=false)
      if linux_settings_has_value(key_bytes) == 0 {
        SettingValue(None)
      } else {
        SettingValue(
          Some(
            @utf8.decode_lossy(
              linux_settings_read_bytes(key_bytes)[:],
              ignore_bom=false,
            ),
          ),
        )
      }
    }
    Write(key, value) => {
      let key_bytes = @utf8.encode(key[:], bom=false)
      let value_bytes = @utf8.encode(value[:], bom=false)
      if linux_settings_write_bytes(key_bytes, value_bytes) != 0 {
        SettingWritten
      } else {
        Unavailable("settings write failed")
      }
    }
    Remove(key) => {
      let key_bytes = @utf8.encode(key[:], bom=false)
      if linux_settings_remove_bytes(key_bytes) != 0 {
        SettingRemoved
      } else {
        Unavailable("settings remove failed")
      }
    }
  }
}

///|
fn linux_clipboard_change_event_source(
  source : @services.ClipboardChangeEventSource?,
) -> @services.ClipboardChangeEventSource {
  let source = match source {
    Some(source) => source
    None => @services.ClipboardChangeEventSource::new()
  }
  source.set_availability(
    Unavailable(
      "Linux clipboard change notifications are unavailable because this host backend installs no compositor selection-change listener",
    ),
  )
  source
}

///|
pub fn app_environment(
  routes~ : @services.RouteSource? = None,
  quit_intent~ : @services.QuitIntentSource? = None,
  notification_events~ : @services.NotificationEventSource? = None,
  tray_events~ : @services.TrayEventSource? = None,
  global_shortcut_events~ : @services.GlobalShortcutEventSource? = None,
  clipboard_events~ : @services.ClipboardChangeEventSource? = None,
  autostart~ : @services.AutostartServices? = None,
  desktop_capabilities~ : @services.DesktopCapabilityMatrix = linux_desktop_capability_matrix(),
  identity~ : @services.AppIdentity? = None,
) -> @services.AppEnvironment {
  let notification_events = match notification_events {
    Some(source) => source
    None => @services.NotificationEventSource::new()
  }
  ignore(install_linux_notification_events(notification_events))
  let tray_events = match tray_events {
    Some(source) => source
    None => @services.TrayEventSource::new()
  }
  ignore(install_linux_tray_events(tray_events))
  let global_shortcut_events = match global_shortcut_events {
    Some(source) => source
    None => @services.GlobalShortcutEventSource::new()
  }
  ignore(install_linux_global_shortcut_events(global_shortcut_events))
  let clipboard_events = linux_clipboard_change_event_source(clipboard_events)
  @window_services.app_environment(
    bridge=linux_service_bridge(identity~),
    timer=Some(linux_timer_source()),
    routes~,
    quit_intent~,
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
fn dispatch_linux_clipboard(
  request : @host.HostClipboardRequest,
) -> @host.HostServiceResponse {
  match request {
    ReadText =>
      match @window_linux.read_clipboard_text() {
        Some(text) => ClipboardText(text)
        None =>
          Unavailable(
            "clipboard does not contain text or Wayland selection is unavailable",
          )
      }
    WriteText(text) =>
      if @window_linux.write_clipboard_text(text) {
        ClipboardWritten
      } else {
        Unavailable(
          "clipboard write failed or Wayland selection is unavailable",
        )
      }
    ReadImage =>
      match linux_clipboard_read_image_bytes() {
        bytes if bytes.length() > 0 =>
          // The C implementation is expected to return a payload that can be
          // interpreted as a simple image (e.g., raw PNG bytes).
          // For a more robust solution, a structured format (mime + data) could be used.
          ClipboardImage(bytes)
        _ =>
          Unavailable("clipboard image read failed or no image data available")
      }
    WriteImage(mime_type, image_bytes) => {
      let mime_encoded = @host_services_desktop.encode_host_string(mime_type)
      if linux_clipboard_write_image_bytes(mime_encoded, image_bytes) != 0 {
        ClipboardWritten
      } else {
        Unavailable(
          "clipboard image write failed or Wayland selection is unavailable",
        )
      }
    }
  }
}

///|
fn dispatch_linux_open_url(url : String) -> Bool {
  let bytes = @host_services_desktop.encode_host_string(url)
  linux_open_url_bytes(bytes, bytes.length()) != 0
}

///|
fn dispatch_linux_file_dialog(
  options : @host.HostFileDialogOptions,
) -> Array[String] {
  let title = @host_services_desktop.encode_host_string(options.title)
  let filters = @host_services_desktop.encode_host_filter_list(options.filters)
  let default_name = @host_services_desktop.encode_host_string(
    options.default_name.unwrap_or(""),
  )
  let raw_bytes = linux_file_dialog_bytes(
    @host_services_desktop.host_file_dialog_kind_code(options.kind),
    title,
    title.length(),
    filters,
    filters.length(),
    default_name,
    default_name.length(),
  )
  let selection = @host_services_desktop.decode_file_dialog_selection(
    raw_bytes,
    trim_paths=true,
  )
  if selection.length() == 0 {
    // No paths returned — portal desktop and zenity both failed silently.
    // This usually means neither dialog tool is available in the current
    // environment. Install zenity: sudo apt-get install zenity
    println(
      "linux file dialog: " +
      options.title +
      " returned empty selection (portal+zenity unavailable)",
    )
  }
  selection
}

///|
