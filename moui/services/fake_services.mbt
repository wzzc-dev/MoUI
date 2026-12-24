///|
/// Deterministic in-memory services for reducer and Program tests.
pub struct FakeAppServices {
  services_value : AppServices
  text_files : Map[String, String]
  settings_values : Map[String, String]
  system_color_scheme_value : Ref[@core.ColorScheme]
  clipboard_text_value : Ref[String]
  open_file_value : Ref[String?]
  save_file_value : Ref[String?]
  directory_value : Ref[String?]
  notifications : Map[String, NotificationRequest]
  tray_items : Map[String, TrayItem]
  global_shortcuts : Map[String, GlobalShortcut]
  autostart_enabled_value : Ref[Bool]
  permission_values : Map[PermissionKind, PermissionStatus]
  share_requests : Array[ShareRequest]
  print_requests : Array[PrintRequest]
  protocol_associations : Map[String, ProtocolRegistration]
  file_associations : Map[String, FileAssociation]
  window_states : Map[String, String]
  system_info_value : Ref[SystemInfo?]
  system_volume_value : Ref[SystemVolumeState]
  displays_value : Ref[Array[DisplayInfo]]
  power_status_value : Ref[PowerStatus]
  lifecycle_source : AppLifecycleSource
  notification_event_source : NotificationEventSource
  tray_event_source : TrayEventSource
  global_shortcut_event_source : GlobalShortcutEventSource
  clipboard_event_source : ClipboardChangeEventSource
  calls_value : Array[String]
}

///|
pub fn FakeAppServices::new() -> FakeAppServices {
  let text_files : Map[String, String] = Map([])
  let settings_values : Map[String, String] = Map([])
  let system_color_scheme_value = Ref(@core.ColorScheme::Light)
  let clipboard_text_value = Ref("")
  let open_file_value : Ref[String?] = Ref(None)
  let save_file_value : Ref[String?] = Ref(None)
  let directory_value : Ref[String?] = Ref(None)
  let notifications : Map[String, NotificationRequest] = Map([])
  let tray_items : Map[String, TrayItem] = Map([])
  let global_shortcuts : Map[String, GlobalShortcut] = Map([])
  let autostart_enabled_value : Ref[Bool] = Ref(false)
  let permission_values : Map[PermissionKind, PermissionStatus] = Map([])
  let share_requests : Array[ShareRequest] = []
  let print_requests : Array[PrintRequest] = []
  let protocol_associations : Map[String, ProtocolRegistration] = Map([])
  let file_associations : Map[String, FileAssociation] = Map([])
  let window_states : Map[String, String] = Map([])
  let system_info_value : Ref[SystemInfo?] = Ref(None)
  let system_volume_value : Ref[SystemVolumeState] = Ref(
    SystemVolumeState::new(level_percent=50, muted=false),
  )
  let displays_value : Ref[Array[DisplayInfo]] = Ref([
    DisplayInfo::new(
      id="fake-display",
      name="Fake Display",
      is_primary=true,
      width=1920,
      height=1080,
      scale_percent=100,
      refresh_millihz=60000,
      work_area=DisplayRect::new(x=0, y=0, width=1920, height=1080),
    ),
  ])
  let power_status_value : Ref[PowerStatus] = Ref(
    PowerStatus::new(on_ac=true, battery_percent=None, sleep_inhibited=false),
  )
  let lifecycle_source = AppLifecycleSource::new()
  let notification_event_source = NotificationEventSource::new()
  let tray_event_source = TrayEventSource::new()
  let global_shortcut_event_source = GlobalShortcutEventSource::new()
  let clipboard_event_source = ClipboardChangeEventSource::available()
  let calls_value : Array[String] = []
  let quit_intent = QuitIntentSource::new()
  ignore(quit_intent.install_host_handler(() => calls_value.push("quit:drain")))
  let files = FileServices::new(
    open_file=_options => {
      calls_value.push("file:open")
      match open_file_value.val {
        Some(path) => ServiceTask::succeed(key="fake:file:open", value=path)
        None => ServiceTask::cancelled(key="fake:file:open")
      }
    },
    save_file=_options => {
      calls_value.push("file:save")
      match save_file_value.val {
        Some(path) => ServiceTask::succeed(key="fake:file:save", value=path)
        None => ServiceTask::cancelled(key="fake:file:save")
      }
    },
    pick_directory=_options => {
      calls_value.push("file:pick-directory")
      match directory_value.val {
        Some(path) =>
          ServiceTask::succeed(key="fake:file:pick-directory", value=path)
        None => ServiceTask::cancelled(key="fake:file:pick-directory")
      }
    },
    read_text=path => {
      calls_value.push("file:read-text:" + path)
      match text_files.get(path) {
        Some(text) =>
          ServiceTask::succeed(key="fake:file:read-text:" + path, value=text)
        None =>
          ServiceTask::fail(
            key="fake:file:read-text:" + path,
            error=ServiceError::new(code="not-found", message=path),
          )
      }
    },
    write_text=(path, text) => {
      calls_value.push("file:write-text:" + path)
      text_files[path] = text
      ServiceTask::succeed(key="fake:file:write-text:" + path, value=())
    },
    list_directory=path => {
      calls_value.push("file:list-directory:" + path)
      ServiceTask::succeed(key="fake:file:list-directory:" + path, value=[])
    },
    delete_file=path => {
      calls_value.push("file:delete:" + path)
      let _ = text_files.remove(path)
      ServiceTask::succeed(key="fake:file:delete:" + path, value=())
    },
  )
  let clipboard = ClipboardServices::new(
    read_text=() => {
      calls_value.push("clipboard:read-text")
      ServiceTask::succeed(
        key="fake:clipboard:read-text",
        value=clipboard_text_value.val,
      )
    },
    write_text=text => {
      calls_value.push("clipboard:write-text")
      clipboard_text_value.val = text
      ServiceTask::succeed(key="fake:clipboard:write-text", value=())
    },
  )
  let urls = UrlServices::new(open=url => {
    calls_value.push("url:open:" + url)
    ServiceTask::succeed(key="fake:url:open", value=())
  })
  let settings = SettingsServices::new(
    read=key => {
      calls_value.push("settings:read:" + key)
      ServiceTask::succeed(
        key="fake:settings:read:" + key,
        value=settings_values.get(key),
      )
    },
    write=(key, value) => {
      calls_value.push("settings:write:" + key)
      settings_values[key] = value
      ServiceTask::succeed(key="fake:settings:write:" + key, value=())
    },
    remove=key => {
      calls_value.push("settings:remove:" + key)
      ignore(settings_values.remove(key))
      ServiceTask::succeed(key="fake:settings:remove:" + key, value=())
    },
  )
  let appearance = AppearanceServices::new(system_color_scheme=() => {
    calls_value.push("appearance:system-color-scheme")
    ServiceTask::succeed(
      key="fake:appearance:system-color-scheme",
      value=system_color_scheme_value.val,
    )
  })
  let menus = MenuServices::new(
    show_context=commands => {
      calls_value.push("menu:context")
      match commands {
        [command, ..] =>
          ServiceTask::succeed(key="fake:menu:context", value=command)
        [] => ServiceTask::cancelled(key="fake:menu:context")
      }
    },
    install_application=_menus => {
      calls_value.push("menu:application")
      ServiceTask::succeed(key="fake:menu:application", value=())
    },
  )
  let platform = PlatformServices::new(
    notifications=NotificationServices::new(
      notify=request => {
        calls_value.push("notification:send:" + request.id)
        notifications[request.id] = request
        ServiceTask::succeed(key="fake:notification:send", value=())
      },
      cancel=id => {
        calls_value.push("notification:cancel:" + id)
        ignore(notifications.remove(id))
        ServiceTask::succeed(key="fake:notification:cancel", value=())
      },
    ),
    tray=TrayServices::new(
      set=item => {
        calls_value.push("tray:set:" + item.id)
        tray_items[item.id] = item
        ServiceTask::succeed(key="fake:tray:set", value=())
      },
      remove=id => {
        calls_value.push("tray:remove:" + id)
        ignore(tray_items.remove(id))
        ServiceTask::succeed(key="fake:tray:remove", value=())
      },
    ),
    global_shortcuts=GlobalShortcutServices::new(
      register=shortcut => {
        calls_value.push("global-shortcut:register:" + shortcut.id)
        if !shortcut.is_valid() {
          ServiceTask::succeed(
            key="fake:global-shortcut:register",
            value=Rejected("global shortcut is invalid"),
          )
        } else {
          ignore(global_shortcuts.remove(shortcut.id))
          let mut conflict = false
          for _id, active in global_shortcuts {
            if active.shortcut == shortcut.shortcut {
              conflict = true
            }
          }
          if conflict {
            ServiceTask::succeed(
              key="fake:global-shortcut:register",
              value=Conflict,
            )
          } else {
            global_shortcuts[shortcut.id] = shortcut
            ServiceTask::succeed(
              key="fake:global-shortcut:register",
              value=Registered,
            )
          }
        }
      },
      unregister=id => {
        calls_value.push("global-shortcut:unregister:" + id)
        ignore(global_shortcuts.remove(id))
        ServiceTask::succeed(key="fake:global-shortcut:unregister", value=())
      },
    ),
    autostart=AutostartServices::new(
      status=() => {
        calls_value.push("autostart:status")
        ServiceTask::succeed(
          key="fake:autostart:status",
          value=if autostart_enabled_value.val { Enabled } else { Disabled },
        )
      },
      set=enabled => {
        calls_value.push(
          "autostart:set:" + (if enabled { "true" } else { "false" }),
        )
        autostart_enabled_value.val = enabled
        ServiceTask::succeed(
          key="fake:autostart:set",
          value=if enabled { Enabled } else { Disabled },
        )
      },
    ),
    permissions=PermissionServices::new(request=kind => {
      calls_value.push("permission:request")
      ServiceTask::succeed(
        key="fake:permission:request",
        value=permission_values.get(kind).unwrap_or(Denied),
      )
    }),
    sharing=ShareServices::new(share=request => {
      calls_value.push("share:open")
      share_requests.push(request)
      ServiceTask::succeed(key="fake:share:open", value=())
    }),
    printing=PrintServices::new(print=request => {
      calls_value.push("print:document")
      print_requests.push(request)
      ServiceTask::succeed(key="fake:print:document", value=())
    }),
    associations=AssociationServices::new(
      register_protocol=registration => {
        calls_value.push("association:protocol:" + registration.scheme)
        protocol_associations[registration.scheme] = registration
        ServiceTask::succeed(key="fake:association:protocol", value=())
      },
      register_file=association => {
        calls_value.push("association:file:" + association.extension)
        file_associations[association.extension] = association
        ServiceTask::succeed(key="fake:association:file", value=())
      },
      unregister=value => {
        calls_value.push("association:remove:" + value)
        if value.has_prefix("file:") {
          let extension = value[5:].to_owned()
          if !association_extension_valid(extension) {
            return ServiceTask::fail(
              key="fake:association:remove",
              error=ServiceError::new(
                code="association-request-rejected",
                message="association request rejected: invalid file extension",
              ),
            )
          }
          ignore(file_associations.remove(extension))
          ServiceTask::succeed(key="fake:association:remove", value=())
        } else if value.has_prefix("scheme:") {
          let scheme = value[7:].to_owned()
          if !association_scheme_valid(scheme) {
            return ServiceTask::fail(
              key="fake:association:remove",
              error=ServiceError::new(
                code="association-request-rejected",
                message="association request rejected: invalid scheme",
              ),
            )
          }
          ignore(protocol_associations.remove(scheme))
          ServiceTask::succeed(key="fake:association:remove", value=())
        } else {
          ServiceTask::fail(
            key="fake:association:remove",
            error=ServiceError::new(
              code="association-request-rejected",
              message="association request rejected: remove requires file: or scheme: prefix",
            ),
          )
        }
      },
      unregister_protocol=scheme => {
        calls_value.push("association:protocol:unregister:" + scheme)
        ignore(protocol_associations.remove(scheme))
        ServiceTask::succeed(
          key="fake:association:protocol:unregister",
          value=(),
        )
      },
      unregister_file=extension => {
        calls_value.push("association:file:unregister:" + extension)
        ignore(file_associations.remove(extension))
        ServiceTask::succeed(key="fake:association:file:unregister", value=())
      },
    ),
    window_state=WindowStateServices::new(
      read=window_id => {
        calls_value.push("window-state:read:" + window_id)
        ServiceTask::succeed(
          key="fake:window-state:read",
          value=window_states.get(window_id),
        )
      },
      write=(window_id, snapshot) => {
        calls_value.push("window-state:write:" + window_id)
        window_states[window_id] = snapshot
        ServiceTask::succeed(key="fake:window-state:write", value=())
      },
      remove=window_id => {
        calls_value.push("window-state:remove:" + window_id)
        ignore(window_states.remove(window_id))
        ServiceTask::succeed(key="fake:window-state:remove", value=())
      },
    ),
    system_info=SystemInfoServices::new(read=() => {
      calls_value.push("system-info:read")
      match system_info_value.val {
        Some(info) =>
          ServiceTask::succeed(key="fake:system-info:read", value=info)
        None =>
          ServiceTask::fail(
            key="fake:system-info:read",
            error=ServiceError::unavailable("system information is unavailable"),
          )
      }
    }),
    system_volume=SystemVolumeServices::new(
      get=() => {
        calls_value.push("system-volume:get")
        ServiceTask::succeed(
          key="fake:system-volume:get",
          value=system_volume_value.val,
        )
      },
      set_level=level_percent => {
        calls_value.push("system-volume:set-level:" + level_percent.to_string())
        if level_percent < 0 || level_percent > 100 {
          ServiceTask::fail(
            key="fake:system-volume:set-level",
            error=ServiceError::new(
              code="invalid-request",
              message="system volume level must be between 0 and 100",
            ),
          )
        } else {
          let current = system_volume_value.val
          system_volume_value.val = SystemVolumeState::new(
            level_percent~,
            muted=current.muted,
          )
          ServiceTask::succeed(
            key="fake:system-volume:set-level",
            value=system_volume_value.val,
          )
        }
      },
      set_muted=muted => {
        calls_value.push(
          "system-volume:set-muted:" + (if muted { "true" } else { "false" }),
        )
        let current = system_volume_value.val
        system_volume_value.val = SystemVolumeState::new(
          level_percent=current.level_percent,
          muted~,
        )
        ServiceTask::succeed(
          key="fake:system-volume:set-muted",
          value=system_volume_value.val,
        )
      },
    ),
    display_info=DisplayInfoServices::new(list=() => {
      calls_value.push("display-info:list")
      if displays_value.val.is_empty() {
        ServiceTask::fail(
          key="fake:display-info:list",
          error=ServiceError::unavailable("display information is unavailable"),
        )
      } else {
        ServiceTask::succeed(
          key="fake:display-info:list",
          value=displays_value.val.copy(),
        )
      }
    }),
    power=PowerServices::new(
      status=() => {
        calls_value.push("power:status")
        ServiceTask::succeed(
          key="fake:power:status",
          value=power_status_value.val,
        )
      },
      set_sleep_inhibited=inhibited => {
        calls_value.push(
          "power:set-sleep-inhibited:" +
          (if inhibited { "true" } else { "false" }),
        )
        let current = power_status_value.val
        power_status_value.val = PowerStatus::new(
          on_ac=current.on_ac,
          battery_percent=current.battery_percent,
          sleep_inhibited=inhibited,
        )
        ServiceTask::succeed(
          key="fake:power:set-sleep-inhibited",
          value=power_status_value.val,
        )
      },
    ),
    lifecycle=Some(lifecycle_source),
    notification_events=Some(notification_event_source),
    tray_events=Some(tray_event_source),
    global_shortcut_events=Some(global_shortcut_event_source),
    clipboard_events=clipboard_event_source,
    quit_intent~,
  )
  {
    services_value: AppServices::new(
      files~,
      clipboard~,
      urls~,
      settings~,
      appearance~,
      menus~,
      platform~,
    ),
    text_files,
    settings_values,
    system_color_scheme_value,
    clipboard_text_value,
    open_file_value,
    save_file_value,
    directory_value,
    notifications,
    tray_items,
    global_shortcuts,
    autostart_enabled_value,
    permission_values,
    share_requests,
    print_requests,
    protocol_associations,
    file_associations,
    window_states,
    system_info_value,
    system_volume_value,
    displays_value,
    power_status_value,
    lifecycle_source,
    notification_event_source,
    tray_event_source,
    global_shortcut_event_source,
    clipboard_event_source,
    calls_value,
  }
}

///|
pub fn FakeAppServices::set_permission_status(
  self : FakeAppServices,
  kind : PermissionKind,
  status : PermissionStatus,
) -> Unit {
  self.permission_values[kind] = status
}

///|
pub fn FakeAppServices::publish_lifecycle(
  self : FakeAppServices,
  event : AppLifecycleEvent,
) -> Int32 {
  self.calls_value.push("lifecycle:publish")
  self.lifecycle_source.publish(event)
}

///|
pub fn FakeAppServices::publish_notification_event(
  self : FakeAppServices,
  event : NotificationEvent,
) -> Int32 {
  self.calls_value.push("notification-event:publish")
  self.notification_event_source.publish(event)
}

///|
pub fn FakeAppServices::publish_tray_event(
  self : FakeAppServices,
  event : TrayEvent,
) -> Int32 {
  self.calls_value.push("tray-event:publish")
  self.tray_event_source.publish(event)
}

///|
pub fn FakeAppServices::publish_global_shortcut_event(
  self : FakeAppServices,
  event : GlobalShortcutEvent,
) -> Int32 {
  self.calls_value.push("global-shortcut-event:publish")
  self.global_shortcut_event_source.publish(event)
}

///|
pub fn FakeAppServices::publish_clipboard_change_event(
  self : FakeAppServices,
  event : ClipboardChangeEvent,
) -> Int32 {
  self.calls_value.push("clipboard-change-event:publish")
  self.clipboard_event_source.publish(event)
}

///|
pub fn FakeAppServices::notification(
  self : FakeAppServices,
  id : String,
) -> NotificationRequest? {
  self.notifications.get(id)
}

///|
pub fn FakeAppServices::protocol_association(
  self : FakeAppServices,
  scheme : String,
) -> ProtocolRegistration? {
  self.protocol_associations.get(scheme)
}

///|
pub fn FakeAppServices::file_association(
  self : FakeAppServices,
  extension : String,
) -> FileAssociation? {
  self.file_associations.get(extension)
}

///|
pub fn FakeAppServices::tray_item(
  self : FakeAppServices,
  id : String,
) -> TrayItem? {
  self.tray_items.get(id)
}

///|
pub fn FakeAppServices::global_shortcut(
  self : FakeAppServices,
  id : String,
) -> GlobalShortcut? {
  self.global_shortcuts.get(id)
}

///|
pub fn FakeAppServices::autostart_enabled(self : FakeAppServices) -> Bool {
  self.autostart_enabled_value.val
}

///|
pub fn FakeAppServices::system_info(self : FakeAppServices) -> SystemInfo? {
  self.system_info_value.val
}

///|
pub fn FakeAppServices::set_system_info(
  self : FakeAppServices,
  info : SystemInfo,
) -> Unit {
  self.system_info_value.val = Some(info)
}

///|
pub fn FakeAppServices::system_volume(
  self : FakeAppServices,
) -> SystemVolumeState {
  self.system_volume_value.val
}

///|
pub fn FakeAppServices::set_system_volume(
  self : FakeAppServices,
  state : SystemVolumeState,
) -> Unit {
  self.system_volume_value.val = state
}

///|
pub fn FakeAppServices::displays(self : FakeAppServices) -> Array[DisplayInfo] {
  self.displays_value.val.copy()
}

///|
pub fn FakeAppServices::set_displays(
  self : FakeAppServices,
  displays : Array[DisplayInfo],
) -> Unit {
  self.displays_value.val = displays.copy()
}

///|
pub fn FakeAppServices::power_status(self : FakeAppServices) -> PowerStatus {
  self.power_status_value.val
}

///|
pub fn FakeAppServices::set_power_status(
  self : FakeAppServices,
  status : PowerStatus,
) -> Unit {
  self.power_status_value.val = status
}

///|
pub fn FakeAppServices::share_requests(
  self : FakeAppServices,
) -> Array[ShareRequest] {
  self.share_requests.copy()
}

///|
pub fn FakeAppServices::print_requests(
  self : FakeAppServices,
) -> Array[PrintRequest] {
  self.print_requests.copy()
}

///|
pub fn FakeAppServices::set_system_color_scheme(
  self : FakeAppServices,
  scheme : @core.ColorScheme,
) -> Unit {
  self.system_color_scheme_value.val = scheme
}

///|
pub fn FakeAppServices::services(self : FakeAppServices) -> AppServices {
  self.services_value
}

///|
pub fn FakeAppServices::set_text_file(
  self : FakeAppServices,
  path : String,
  text : String,
) -> Unit {
  self.text_files[path] = text
}

///|
pub fn FakeAppServices::set_open_file_selection(
  self : FakeAppServices,
  path : String?,
) -> Unit {
  self.open_file_value.val = path
}

///|
pub fn FakeAppServices::set_save_file_selection(
  self : FakeAppServices,
  path : String?,
) -> Unit {
  self.save_file_value.val = path
}

///|
pub fn FakeAppServices::set_directory_selection(
  self : FakeAppServices,
  path : String?,
) -> Unit {
  self.directory_value.val = path
}

///|
pub fn FakeAppServices::clipboard_text(self : FakeAppServices) -> String {
  self.clipboard_text_value.val
}

///|
pub fn FakeAppServices::calls(self : FakeAppServices) -> Array[String] {
  self.calls_value.copy()
}
