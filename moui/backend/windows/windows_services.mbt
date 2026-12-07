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
      reason="Shell_NotifyIconW + hidden message window set/remove, Activated/SecondaryActivated/MenuOpened/Action events, and TrackPopupMenu actions are wired; matching-host L3 click/menu evidence remains pending.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Notifications,
      reason="WinRT ToastNotificationManager send/cancel is wired through notification.send/cancel with an AppIdentity AUMID; default click and action activation remain unsupported until a matching Windows activation-path L3 run.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::GlobalShortcuts,
      reason="RegisterHotKey/UnregisterHotKey registration and WM_HOTKEY delivery are wired through a hidden message window on the host pump thread with MOD_NOREPEAT and explicit conflict reporting; matching-host L3 trigger evidence remains pending.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Autostart,
      reason="HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run REG_SZ registration and removal are wired through autostart.status/set, using the current executable path with AppIdentity.windows_aumid or logical_id. Matching-host Run-key L3 verification remains pending; only the current-user Run key is modified and no administrator rights are required.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::FileAssociations,
      reason="HKCU\\Software\\Classes ProgID registration is wired through association.file.register/association.file.unregister with shell\\open\\command and read-back verification. It registers an available handler but does not write UserChoice or force a default; unregistration removes only the MoUI ProgID and its extension indirection. Matching-host L3 evidence remains pending.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::ProtocolHandler,
      reason="HKCU\\Software\\Classes\\<scheme> URL-protocol registration is wired through association.protocol.register/association.protocol.unregister with URL Protocol, shell\\open\\command, and read-back verification. It registers an available handler without claiming to force the system default; matching-host L3 evidence remains pending.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Share,
      reason="WinRT DataTransferManager/IDataTransferManagerInterop ShowShareUIForWindow is wired through share.open with Title, Text, and WebLink. Presentation requires a visible same-thread MoUI HWND and a compatible WinRT apartment; matching-host L3 observing the real Windows share UI remains pending.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::Print,
      reason="PrintDlgExW with GDI text drawing is wired through print.document on the host message-pump/UI thread, with deterministic wrapping and pagination plus explicit cancel/unavailable results; matching-host L3 observing the real Windows print dialog remains pending.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::WindowState,
      reason="The native HKCU Software\\MoUI REG_SZ path is wired for window-state.read/write/remove through shared fail-closed decoders and AppIdentity-namespaced keys; missing keys return JSON null and existing empty snapshots remain distinguishable, while remove is idempotent. Matching-host Windows L3 (write, process-restart read, missing, idempotent remove) remains pending; focused tests are L2 only.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::SystemInfo,
      reason="system-info.read is wired through SystemInfoServices and native Win32 APIs (RtlGetVersion, GetNativeSystemInfo, GetUserDefaultLocaleName) without a shell, with shared fail-closed decoding; matching-host Windows L3 is pending, so this capability stays degraded.",
    ),
    @services.DesktopCapability::degraded(
      @services.DesktopCapabilityKind::WindowManagement,
      reason="WindowControlSource intents are wired through sync_window_controls and WindowRequest into Win32 ShowWindow(SW_MINIMIZE/SW_MAXIMIZE/SW_RESTORE), SetWindowLong style changes, and the fullscreen path. Native IsZoomed observation mirrors user/system maximize and restore; fullscreen remains app-tracked because the window wrapper exposes no native transition query. Matching-host Windows L3 is pending, so the capability row stays degraded.",
    ),
  ])
}

///|
pub fn app_environment(
  routes~ : @services.RouteSource? = None,
  notification_events~ : @services.NotificationEventSource? = None,
  tray_events~ : @services.TrayEventSource? = None,
  global_shortcut_events~ : @services.GlobalShortcutEventSource? = None,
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
  @window_services.app_environment(
    bridge=windows_service_bridge(identity~),
    timer=Some(windows_timer_source()),
    routes~,
    notification_events~,
    tray_events=Some(tray_events),
    global_shortcut_events=Some(global_shortcut_events),
    autostart~,
    desktop_capabilities~,
    identity~,
  )
}
