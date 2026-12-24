///|
pub fn windows_service_bridge(
  system_theme~ : @core.ColorScheme = windows_system_theme(),
  clipboard~ : (@host.HostClipboardRequest) -> @host.HostServiceResponse = dispatch_windows_clipboard,
  open_url~ : (String) -> Bool = dispatch_windows_open_url,
  file_dialog~ : (@host.HostFileDialogOptions) -> Array[String] = dispatch_windows_file_dialog,
  text_file~ : (@host.HostTextFileRequest) -> @host.HostServiceResponse = @host_services_native.dispatch_text_file,
  binary_file~ : (@host.HostBinaryFileRequest) -> @host.HostServiceResponse = @host_services_native.dispatch_binary_file,
  settings~ : (@host.HostSettingsRequest) -> @host.HostServiceResponse = dispatch_windows_settings,
  menu~ : (Array[@core.ActionCommand]) -> Int32 = dispatch_windows_menu,
  list_directory~ : (String) -> @host.HostServiceResponse = @host_services_native.dispatch_list_directory,
  identity~ : @services.AppIdentity? = None,
  platform_channel~ : ((@host.PlatformChannelRequest) -> @host.PlatformChannelResponse)? = None,
) -> @host.HostServiceBridge {
  let platform_channel = match platform_channel {
    Some(handler) => handler
    None => request => dispatch_windows_platform_channel(request, identity~)
  }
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
    list_directory~,
    platform_channel=Some(platform_channel),
  ).bridge()
}

///|
pub fn windows_desktop_capability_matrix(
  identity~ : @services.AppIdentity? = None,
) -> @services.DesktopCapabilityMatrix {
  let _ = identity
  @services.DesktopCapabilityMatrix::new(entries=[
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Tray,
      reason="Shell_NotifyIconW + hidden message window set/remove, Activated/SecondaryActivated/MenuOpened/Action events, and TrackPopupMenu actions are wired. Matching-host L3 on 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1 returned TRAY_SET_OK and TRAY_REMOVE_OK, but UI Automation found no notification-area icon or menu, so click/menu/action was not observed; the row remains degraded until the icon and menu can be exercised with real UIA.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Notifications,
      reason="WinRT ToastNotificationManager send/cancel is wired through notification.send/cancel with an AppIdentity AUMID. Matching-host L3 on 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1 sent and cancelled a real toast with AUMID dev.wzzc.moui.p4b, but click/action activation was not observed; the row remains degraded pending a packaged COM activator and an observed real toast click/action.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::GlobalShortcuts,
      reason="RegisterHotKey/UnregisterHotKey registration and WM_HOTKEY delivery are wired through a hidden message window on the host pump thread with MOD_NOREPEAT and explicit conflict reporting. Matching-host L3 on 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1 registered p4b-toggle, reported a same-chord conflict, and received two GlobalShortcutEvent id=p4b-toggle after a SendInput-injected Ctrl+Shift+9; because that trigger used simulated input it is not L3 trigger evidence, so the row remains degraded pending a real physical key chord.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Autostart,
      reason=Some(
        "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run REG_SZ registration and removal are wired through autostart.status/set, using the current executable path with AppIdentity.windows_aumid or logical_id. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: status disabled -> set(true) enabled -> query enabled -> set(true) again enabled -> set(false) disabled, with reg query showing the exact quoted current executable in the Run key and no value after disable. Only the current-user Run key is modified and no administrator rights are required.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::FileAssociations,
      reason=Some(
        "HKCU\\Software\\Classes ProgID registration is wired through association.file.register/association.file.unregister with shell\\open\\command and read-back verification. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: the .mouip4b extension and dev.wzzc.moui.p4b.mouip4b ProgID were registered, reg query confirmed the exact command, launching a real .mouip4b file delivered a desktop-initial route event, and unregistration removed both keys. It registers an available handler but does not write UserChoice or force a default.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::ProtocolHandler,
      reason=Some(
        "HKCU\\Software\\Classes\\<scheme> URL-protocol registration is wired through association.protocol.register/association.protocol.unregister with URL Protocol, shell\\open\\command, and read-back verification. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: the mouip4b scheme registered with URL Protocol and the exact command, reg query read it back, launching mouip4b://open?from=p4b delivered a desktop-initial route event, and unregistration removed the scheme. It registers an available handler without claiming to force the system default.",
      ),
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Share,
      reason="WinRT DataTransferManager/IDataTransferManagerInterop ShowShareUIForWindow is wired through share.open with Title, Text, and WebLink. Presentation requires a visible same-thread MoUI HWND and a compatible WinRT apartment. Matching-host L3 on 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1 returned SHARE_OPEN_OK, but UI Automation found no DataTransferManager share flyout or picker, so the row remains degraded pending an observable real share UI.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::Print,
      reason=Some(
        "PrintDlgExW with GDI text drawing is wired through print.document on the host message-pump/UI thread, with deterministic wrapping and pagination plus explicit cancel/unavailable results. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: the real Windows print dialog appeared with Microsoft Print to PDF, UI Automation found the enabled PrintButton, and invoking it entered the blocking print path. Success means the dialog/print operation was accepted, not that a physical or PDF job completed; no physical completion is claimed.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::WindowState,
      reason=Some(
        "The native HKCU Software\\MoUI REG_SZ path is wired for window-state.read/write/remove through shared fail-closed decoders and AppIdentity-namespaced keys; missing keys return JSON null and existing empty snapshots remain distinguishable, while remove is idempotent. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: a real app wrote {\"x\":120,\"y\":80,\"width\":800,\"height\":600}, a fresh process read the same snapshot, remove succeeded twice idempotently, and read-after-remove was absent.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::SystemInfo,
      reason=Some(
        "system-info.read is wired through SystemInfoServices and native Win32 APIs (RtlGetVersion, GetNativeSystemInfo, GetUserDefaultLocaleName) without a shell, with shared fail-closed decoding. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: a real MoUI app returned platform=windows, os_name=Windows, os_version=10.0.26300, architecture=x86_64, locale=zh-CN, and host facts independently reported RtlGetVersion 10.0.26300, GetNativeSystemInfo x86_64, and GetUserDefaultLocaleName zh-CN.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::WindowManagement,
      reason=Some(
        "WindowControlSource intents are wired through sync_window_controls and WindowRequest into Win32 ShowWindow(SW_MINIMIZE/SW_MAXIMIZE/SW_RESTORE), SetWindowLong style changes, and the fullscreen path. The additive show intent maps WindowControlRequest::Show to ShowWindow (set_minimized(false) -> SW_RESTORE plus set_visible(true) -> SW_SHOWNORMAL) and publishes show=true; it is covered by workflow and capability tests, while matching-host show/unminimize L3 remains pending. Restore clears maximized/fullscreen only and never claims to clear minimized state. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: IsIconic=True after minimize, IsZoomed=True after maximize and after an external ShowWindow(SW_MAXIMIZE), restore returned IsZoomed=False, fullscreen enter/exit reached 0,0,2560,1440 and restored, and decoration styles changed 0x14CF0000 -> 0x04CF0000 -> 0x14CF0000. Fullscreen remains app-tracked because the window wrapper exposes no native transition query.",
      ),
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Clipboard,
      reason="Win32 clipboard text read/write is implemented through the existing host clipboard path. Matching-host L3 on 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1 wrote and read back the same token, but image read and write both returned code=unavailable with 'clipboard image ... is unavailable'; independent Get-Clipboard returned the same text. The row remains degraded because the image clipboard is not implemented. An AddClipboardFormatListener event path is wired, but matching-host clipboard-change event observation remains pending.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::FileDialog,
      reason=Some(
        "Win32 GetOpenFileNameW/GetSaveFileNameW and the directory picker path are implemented. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: the Open and Save dialogs were observed with dialog_observed=true, filename_native_set=ok, and button_native_command=sent; PickDirectory issued tree_selection_native and returned C:\\Users\\chuang\\Desktop. Evidence is artifacts/platform-evidence/windows/p5-l3/file_dialog_open, file_dialog_save, and file_dialog_directory (stdout.log, uia.log, dialog.png). Save records the selected path; file creation is not claimed.",
      ),
    ),
    @services.DesktopCapability::unsupported(
      @services.DesktopCapabilityKind::SystemMenu,
      reason="MenuServices::install_application is not wired to a native Windows HMENU. windows_service_bridge has no set_application_menu callback, so the shared HostServiceBridge returns Unavailable; the bridge is constructed before the main HWND exists, and the only native message hook is owned by the accessibility host, so there is no WM_COMMAND path into the existing action/command dispatcher. The in-view menu_bar is not a system menu and is not counted. This row stays unsupported until a real HWND-bound HMENU plus an observed command dispatch exist.",
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::SystemVolume,
      reason=Some(
        "Core Audio IAudioEndpointVolume default-render-endpoint get/set-level/set-muted is implemented. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: initial level=50 muted=true, set-level 40 returned 40, set-muted true returned true, and the 20-second hold was read independently as 40/True before restore to 50/True. Evidence is artifacts/platform-evidence/windows/p5-l3/system_volume_hold/readback-active.txt, readback-restored.txt, and stdout.log.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::DisplayInfo,
      reason=Some(
        "EnumDisplayMonitors/GetMonitorInfoW/EnumDisplaySettingsW/GetDpiForMonitor is implemented with real monitor geometry and negative virtual-desktop coordinates. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: count=1, id=\\\\.\\DISPLAY6, name=Generic PnP Monitor, primary=true, 3840x2160, scale=150, refresh=144000, work=0,0,3840,2088; independent System.Windows.Forms.Screen reported 2560x1440 bounds and 2560x1392 work, consistent with the 150% scale. Evidence is artifacts/platform-evidence/windows/p5-l3/display_info/stdout.log and display-independent.txt.",
      ),
    ),
    @services.DesktopCapability::available(
      @services.DesktopCapabilityKind::PowerManagement,
      reason=Some(
        "GetSystemPowerStatus plus an app-scoped SetThreadExecutionState sleep-inhibition path is implemented. Matching-host L3 passed 2026-12-08 on Windows 11 Pro build 10.0.26300.9974 x64 session 1: initial on_ac=true, battery=68, sleep_inhibited=false; set(true) returned true, set(false) returned false; independent SystemInformation.PowerStatus reported Online and 0.68. The flag is only the request held by this process on the host message-pump thread, not a system-wide sleep policy. Evidence is artifacts/platform-evidence/windows/p5-l3/power/stdout.log and power-independent.txt.",
      ),
    ),
  ])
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
  desktop_capabilities~ : @services.DesktopCapabilityMatrix = windows_desktop_capability_matrix(),
  identity~ : @services.AppIdentity? = None,
) -> @services.AppEnvironment {
  let tray_events = match tray_events {
    Some(source) => source
    None => @services.TrayEventSource::new()
  }
  ignore(install_windows_tray_events(tray_events))
  let global_shortcut_events = match global_shortcut_events {
    Some(source) => source
    None => @services.GlobalShortcutEventSource::new()
  }
  ignore(install_windows_global_shortcut_events(global_shortcut_events))
  let clipboard_events = windows_clipboard_change_event_source(clipboard_events)
  ignore(install_windows_clipboard_events(clipboard_events))
  @window_services.app_environment(
    bridge=windows_service_bridge(identity~),
    timer=Some(windows_timer_source()),
    routes~,
    quit_intent~,
    notification_events~,
    tray_events=Some(tray_events),
    global_shortcut_events=Some(global_shortcut_events),
    clipboard_events=Some(clipboard_events),
    autostart~,
    desktop_capabilities~,
    identity~,
  )
}
