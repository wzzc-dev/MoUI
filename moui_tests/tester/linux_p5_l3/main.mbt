///|
using @views {card, center, column, text}

///|
priv enum ProbeMode {
  Standard
  PrintProbe
  Cleanup
  WindowManagement
  Clipboard
  FileDialog
  AutostartHold
  WindowStateHold
  WindowStateRead
  VolumeHold
}

///|
fn probe_mode() -> ProbeMode {
  match @env.get_env_var("MOUI_P5_MODE") {
    Some("print") => PrintProbe
    Some("cleanup") => Cleanup
    Some("window_management") => WindowManagement
    Some("clipboard") => Clipboard
    Some("file_dialog") => FileDialog
    Some("autostart_hold") => AutostartHold
    Some("window_state_hold") => WindowStateHold
    Some("window_state_read") => WindowStateRead
    Some("volume_hold") => VolumeHold
    _ => Standard
  }
}

///|
fn mode_key(mode : ProbeMode) -> String {
  match mode {
    Standard => "standard"
    PrintProbe => "print"
    Cleanup => "cleanup"
    WindowManagement => "window_management"
    Clipboard => "clipboard"
    FileDialog => "file_dialog"
    AutostartHold => "autostart_hold"
    WindowStateHold => "window_state_hold"
    WindowStateRead => "window_state_read"
    VolumeHold => "volume_hold"
  }
}

///|
priv struct ProbeState {
  mode : ProbeMode
  mut stage : Int32
  mut armed : Bool
  mut deadline_ms : UInt64
  mut clipboard_token : String
}

///|
fn wait_for(state : ProbeState, millis : UInt64) -> Bool {
  if !state.armed {
    state.deadline_ms = @env.now() + millis
    state.armed = true
    return false
  }
  @env.now() >= state.deadline_ms
}

///|
fn enter_stage(state : ProbeState, stage : Int32) -> Unit {
  state.stage = stage
  state.armed = false
}

///|
fn probe_exit_ms(mode : ProbeMode) -> Int32 {
  match mode {
    WindowManagement => 22000
    Clipboard => 20000
    FileDialog => 30000
    AutostartHold => 18000
    WindowStateHold => 14000
    WindowStateRead => 8000
    VolumeHold => 18000
    PrintProbe => 20000
    _ => 12000
  }
}

///|
fn notification_kind_key(kind : @services.NotificationEventKind) -> String {
  match kind {
    Opened => "opened"
    Action => "action"
    Dismissed => "dismissed"
  }
}

///|
fn tray_kind_key(kind : @services.TrayEventKind) -> String {
  match kind {
    Activated => "activated"
    SecondaryActivated => "secondary_activated"
    MenuOpened => "menu_opened"
    Action => "action"
  }
}

///|
fn outcome(label : String, result : @services.ServiceTaskResult[Unit]) -> Unit {
  match result {
    @services.Success(_) => println("MOUI_P5_\{label}_OK")
    @services.Failure(error) =>
      println(
        "MOUI_P5_\{label}_FAILURE code=\{error.code} message=\{error.message}",
      )
    @services.Cancelled => println("MOUI_P5_\{label}_CANCELLED")
  }
}

///|
fn autostart_label(label : String, result : @services.ServiceTaskResult[
  @services.AutostartStatus,
]) -> Unit {
  match result {
    @services.Success(status) =>
      println("MOUI_P5_AUTOSTART_\{label} status=\{status.key()}")
    @services.Failure(error) =>
      println(
        "MOUI_P5_AUTOSTART_\{label}_FAILURE code=\{error.code} message=\{error.message}",
      )
    @services.Cancelled => println("MOUI_P5_AUTOSTART_\{label}_CANCELLED")
  }
}

///|
fn register_events(
  notifications : @services.NotificationEventSource,
  trays : @services.TrayEventSource,
  shortcuts : @services.GlobalShortcutEventSource,
) -> Unit {
  let notification_subscription = notifications.subscription(
    key="p5-notification-events",
    label="P5 notification events",
    map=event => {
      let action = match event.action_id {
        Some(id) => id
        None => ""
      }
      println(
        "MOUI_P5_NOTIFICATION_EVENT id=\{event.id} kind=\{notification_kind_key(event.kind)} action=\{action}",
      )
    },
  )
  ignore(notification_subscription.runtime_sources()[0].start(_ => ()))
  let tray_subscription = trays.subscription(
    key="p5-tray-events",
    label="P5 tray events",
    map=event => {
      let action = match event.action_id {
        Some(id) => id
        None => ""
      }
      println(
        "MOUI_P5_TRAY_EVENT id=\{event.id} kind=\{tray_kind_key(event.kind)} action=\{action}",
      )
    },
  )
  ignore(tray_subscription.runtime_sources()[0].start(_ => ()))
  let shortcut_subscription = shortcuts.subscription(
    key="p5-shortcut-events",
    label="P5 shortcut events",
    map=event => println("MOUI_P5_SHORTCUT_EVENT id=\{event.id}"),
  )
  ignore(shortcut_subscription.runtime_sources()[0].start(_ => ()))
}

///|
fn probe_system_info(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .system_info()
    .read()
    .start(result => {
      match result {
        @services.Success(info) =>
          println(
            "MOUI_P5_SYSTEM_INFO platform=\{info.platform.key()} os_name=\{info.os_name} os_version=\{info.os_version} architecture=\{info.architecture} locale=\{info.locale}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_SYSTEM_INFO_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_SYSTEM_INFO_CANCELLED")
      }
    }),
  )
}

///|
fn probe_window_state(environment : @services.AppEnvironment) -> Unit {
  let windows = environment.services().platform().window_state()
  ignore(
    windows
    .remove("p5-main")
    .start(result => outcome("WINDOW_STATE_BASELINE_REMOVE", result)),
  )
  ignore(
    windows
    .write("p5-main", "{\"x\":120,\"y\":80,\"width\":800,\"height\":600}")
    .start(result => outcome("WINDOW_STATE_WRITE", result)),
  )
  ignore(
    windows
    .read("p5-main")
    .start(result => {
      match result {
        @services.Success(Some(snapshot)) =>
          println("MOUI_P5_WINDOW_STATE_READ value=\{snapshot}")
        @services.Success(None) => println("MOUI_P5_WINDOW_STATE_READ_ABSENT")
        @services.Failure(error) =>
          println(
            "MOUI_P5_WINDOW_STATE_READ_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_WINDOW_STATE_READ_CANCELLED")
      }
    }),
  )
  ignore(
    windows
    .remove("p5-main")
    .start(result => outcome("WINDOW_STATE_REMOVE", result)),
  )
  ignore(
    windows
    .remove("p5-main")
    .start(result => outcome("WINDOW_STATE_REMOVE_IDEMPOTENT", result)),
  )
  ignore(
    windows
    .read("p5-main")
    .start(result => {
      match result {
        @services.Success(Some(snapshot)) =>
          println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE value=\{snapshot}")
        @services.Success(None) =>
          println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE_ABSENT")
        @services.Failure(error) =>
          println(
            "MOUI_P5_WINDOW_STATE_AFTER_REMOVE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE_CANCELLED")
      }
    }),
  )
}

///|
fn probe_window_state_restart_read(
  environment : @services.AppEnvironment,
) -> Unit {
  let windows = environment.services().platform().window_state()
  ignore(
    windows
    .read("p5-main")
    .start(result => {
      match result {
        @services.Success(Some(snapshot)) =>
          println(
            "MOUI_P5_WINDOW_STATE_RESTART_READ value=\{snapshot}",
          )
        @services.Success(None) =>
          println("MOUI_P5_WINDOW_STATE_RESTART_READ_ABSENT")
        @services.Failure(error) =>
          println(
            "MOUI_P5_WINDOW_STATE_RESTART_READ_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P5_WINDOW_STATE_RESTART_READ_CANCELLED")
      }
      println("MOUI_P5_WINDOW_STATE_RESTART_READ_DONE")
    }),
  )
}

///|
fn probe_autostart(environment : @services.AppEnvironment) -> Unit {
  let autostart = environment.services().platform().autostart()
  ignore(
    autostart
    .status()
    .start(result => autostart_label("BASELINE", result)),
  )
  ignore(
    autostart
    .set(true)
    .start(result => autostart_label("ENABLE", result)),
  )
  ignore(
    autostart
    .status()
    .start(result => autostart_label("ENABLED_READBACK", result)),
  )
  ignore(
    autostart
    .set(true)
    .start(result => autostart_label("ENABLE_IDEMPOTENT", result)),
  )
  ignore(
    autostart
    .set(false)
    .start(result => autostart_label("DISABLE", result)),
  )
  ignore(
    autostart
    .status()
    .start(result => autostart_label("DISABLED_READBACK", result)),
  )
}

///|
fn probe_associations(environment : @services.AppEnvironment) -> Unit {
  let associations = environment.services().platform().associations()
  ignore(
    associations
    .unregister_file("mouip5")
    .start(result => outcome("ASSOC_FILE_BASELINE_REMOVE", result)),
  )
  ignore(
    associations
    .unregister_protocol("mouip5")
    .start(result => outcome("ASSOC_PROTOCOL_BASELINE_REMOVE", result)),
  )
  ignore(
    associations
    .register_file(
      @services.FileAssociation::new(
        extension="mouip5",
        mime_type="text/plain",
        handler="dev.wzzc.moui.p5",
      ),
    )
    .start(result => outcome("ASSOC_FILE_REGISTER", result)),
  )
  ignore(
    associations
    .register_protocol(
      @services.ProtocolRegistration::new(
        scheme="mouip5",
        handler="dev.wzzc.moui.p5",
      ),
    )
    .start(result => outcome("ASSOC_PROTOCOL_REGISTER", result)),
  )
  println("MOUI_P5_ASSOC_LEFTOVER_FOR_INSPECTION")
}

///|
fn probe_tray(environment : @services.AppEnvironment) -> Unit {
  let trays = environment.services().platform().tray()
  ignore(
    trays
    .set(
      @services.TrayItem::new(
        id="p5-tray-actions",
        label="MoUI P5 Actions",
        tooltip="Linux actions must fail closed",
        actions=[@services.TrayAction::new(id="open", label="Open")],
      ),
    )
    .start(result => outcome("TRAY_ACTIONS_REJECTED", result)),
  )
  ignore(
    trays
    .set(
      @services.TrayItem::new(
        id="p5-tray",
        label="MoUI P5",
        tooltip="MoUI P5 Linux tray",
        icon=Some("application-x-executable"),
      ),
    )
    .start(result => outcome("TRAY_SET", result)),
  )
  ignore(
    trays
    .remove("p5-tray")
    .start(result => outcome("TRAY_REMOVE", result)),
  )
  ignore(
    trays
    .set(
      @services.TrayItem::new(
        id="p5-tray",
        label="MoUI P5",
        tooltip="MoUI P5 Linux tray",
        icon=Some("application-x-executable"),
      ),
    )
    .start(result => outcome("TRAY_RESET", result)),
  )
  println("MOUI_P5_TRAY_LEFT_FOR_ACTIVATION id=p5-tray")
}

///|
fn probe_notification(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .notifications()
    .notify(
      @services.NotificationRequest::new(
        id="p5-notify",
        title="MoUI P5 Notification",
        body="Linux notification action probe",
        actions=[@services.NotificationAction::new(id="open", label="Open")],
      ),
    )
    .start(result => outcome("NOTIFICATION_SEND", result)),
  )
  println("MOUI_P5_NOTIFICATION_LEFT_FOR_ACTION id=p5-notify")
}

///|
fn probe_shortcuts(environment : @services.AppEnvironment) -> Unit {
  let shortcuts = environment.services().platform().global_shortcuts()
  let shortcut = @services.GlobalShortcut::new(
    id="p5-toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="9",
      modifiers=@core.KeyModifiers::new(control=true, shift=true),
    ),
  )
  ignore(
    shortcuts
    .register(shortcut)
    .start(result => {
      match result {
        @services.Success(@services.Registered) =>
          println("MOUI_P5_SHORTCUT_REGISTER_OK id=p5-toggle")
        @services.Success(@services.Conflict) =>
          println("MOUI_P5_SHORTCUT_CONFLICT id=p5-toggle")
        @services.Success(@services.Rejected(message)) =>
          println("MOUI_P5_SHORTCUT_REJECTED id=p5-toggle reason=\{message}")
        @services.Failure(error) =>
          println(
            "MOUI_P5_SHORTCUT_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_SHORTCUT_CANCELLED")
      }
    }),
  )
  ignore(
    shortcuts
    .unregister("p5-toggle")
    .start(result => outcome("SHORTCUT_UNREGISTER", result)),
  )
}

///|
fn probe_system_volume(environment : @services.AppEnvironment) -> Unit {
  let volume = environment.services().platform().system_volume()
  ignore(
    volume
    .get()
    .start(result => {
      match result {
        @services.Success(state) =>
          println(
            "MOUI_P5_VOLUME_GET level=\{state.level_percent} muted=\{state.muted}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_GET_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_GET_CANCELLED")
      }
    }),
  )
  ignore(
    volume
    .set_level(37)
    .start(result => {
      match result {
        @services.Success(state) =>
          println(
            "MOUI_P5_VOLUME_SET_LEVEL level=\{state.level_percent} muted=\{state.muted}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_SET_LEVEL_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_SET_LEVEL_CANCELLED")
      }
    }),
  )
  ignore(
    volume
    .set_muted(true)
    .start(result => {
      match result {
        @services.Success(state) =>
          println(
            "MOUI_P5_VOLUME_SET_MUTED level=\{state.level_percent} muted=\{state.muted}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_SET_MUTED_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_SET_MUTED_CANCELLED")
      }
    }),
  )
  ignore(
    volume
    .set_muted(false)
    .start(result => {
      match result {
        @services.Success(state) =>
          println(
            "MOUI_P5_VOLUME_SET_UNMUTED level=\{state.level_percent} muted=\{state.muted}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_SET_UNMUTED_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_SET_UNMUTED_CANCELLED")
      }
    }),
  )
}

///|
fn probe_display(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .display_info()
    .list()
    .start(result => {
      match result {
        @services.Success(displays) =>
          for display in displays {
            println(
              "MOUI_P5_DISPLAY id=\{display.id} name=\{display.name} primary=\{display.is_primary} width=\{display.width} height=\{display.height} scale=\{display.scale_percent} refresh_millihz=\{display.refresh_millihz} work=(\{display.work_area.x},\{display.work_area.y},\{display.work_area.width},\{display.work_area.height})",
            )
          }
        @services.Failure(error) =>
          println(
            "MOUI_P5_DISPLAY_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_DISPLAY_CANCELLED")
      }
    }),
  )
}

///|
fn probe_power(environment : @services.AppEnvironment) -> Unit {
  let power = environment.services().platform().power()
  ignore(
    power
    .status()
    .start(result => {
      match result {
        @services.Success(status) =>
          println(
            "MOUI_P5_POWER_STATUS on_ac=\{status.on_ac} battery=\{status.battery_percent} inhibited=\{status.sleep_inhibited}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_POWER_STATUS_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_POWER_STATUS_CANCELLED")
      }
    }),
  )
  ignore(
    power
    .set_sleep_inhibited(true)
    .start(result => {
      match result {
        @services.Success(status) =>
          println(
            "MOUI_P5_POWER_INHIBIT on_ac=\{status.on_ac} battery=\{status.battery_percent} inhibited=\{status.sleep_inhibited}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_POWER_INHIBIT_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_POWER_INHIBIT_CANCELLED")
      }
    }),
  )
  ignore(
    power
    .set_sleep_inhibited(false)
    .start(result => {
      match result {
        @services.Success(status) =>
          println(
            "MOUI_P5_POWER_RELEASE on_ac=\{status.on_ac} battery=\{status.battery_percent} inhibited=\{status.sleep_inhibited}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_POWER_RELEASE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_POWER_RELEASE_CANCELLED")
      }
    }),
  )
}

///|
fn probe_share(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .sharing()
    .share(
      @services.ShareRequest::new(
        title="MoUI P5 Share",
        text="Linux must fail closed for share",
        url=Some("https://example.test/moui-p5"),
      ),
    )
    .start(result => outcome("SHARE", result)),
  )
}

///|
fn probe_print(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .printing()
    .print(
      @services.PrintRequest::new(
        title="MoUI P5 Print",
        text="MoUI Linux P5 print probe.\nThis text is ASCII and suitable for portal Print.",
      ),
    )
    .start(result => outcome("PRINT", result)),
  )
  println("MOUI_P5_PRINT_CALL_RETURNED")
}

///|
fn probe_cleanup(environment : @services.AppEnvironment) -> Unit {
  let platform = environment.services().platform()
  ignore(
    platform
    .associations()
    .unregister_file("mouip5")
    .start(result => outcome("CLEANUP_ASSOC_FILE", result)),
  )
  ignore(
    platform
    .associations()
    .unregister_protocol("mouip5")
    .start(result => outcome("CLEANUP_ASSOC_PROTOCOL", result)),
  )
  ignore(
    platform
    .autostart()
    .set(false)
    .start(result => autostart_label("CLEANUP_DISABLE", result)),
  )
}

///|
fn drive_window_management(
  state : ProbeState,
  controls : @services.WindowControlSource,
) -> Unit {
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        println(
          "MOUI_P5_WINDOW_CAPS minimize=\{controls.capabilities().minimize} maximize=\{controls.capabilities().maximize} fullscreen=\{controls.capabilities().fullscreen} decorations=\{controls.capabilities().decorations}",
        )
        controls.maximize()
        println("MOUI_P5_WINDOW_MAXIMIZE_REQUEST")
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 2500) {
        println(
          "MOUI_P5_WINDOW_MAXIMIZE_OBSERVED observed_maximized=\{controls.maximized()}",
        )
        controls.restore()
        println("MOUI_P5_WINDOW_RESTORE_REQUEST")
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 2000) {
        println(
          "MOUI_P5_WINDOW_RESTORE_OBSERVED observed_maximized=\{controls.maximized()}",
        )
        controls.set_fullscreen(true)
        println("MOUI_P5_WINDOW_FULLSCREEN_ENTER_REQUEST")
        enter_stage(state, 3)
      }
    3 =>
      if wait_for(state, 3000) {
        println(
          "MOUI_P5_WINDOW_FULLSCREEN_ENTER_OBSERVED observed_fullscreen=\{controls.fullscreen()}",
        )
        controls.set_fullscreen(false)
        println("MOUI_P5_WINDOW_FULLSCREEN_EXIT_REQUEST")
        enter_stage(state, 4)
      }
    4 =>
      if wait_for(state, 2500) {
        println(
          "MOUI_P5_WINDOW_FULLSCREEN_EXIT_OBSERVED observed_fullscreen=\{controls.fullscreen()}",
        )
        controls.minimize()
        println("MOUI_P5_WINDOW_MINIMIZE_REQUEST")
        enter_stage(state, 5)
      }
    5 =>
      if wait_for(state, 1500) {
        println("MOUI_P5_WINDOW_MANAGEMENT_DONE")
        enter_stage(state, 6)
      }
    _ => ()
  }
}

///|
fn drive_clipboard(state : ProbeState, environment : @services.AppEnvironment) -> Unit {
  let clipboard = environment.services().clipboard()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        let token = "MOUI_P5_CLIPBOARD_\{@env.now()}"
        state.clipboard_token = token
        ignore(
          clipboard
          .write_text(token)
          .start(result => {
            match result {
              @services.Success(_) =>
                println("MOUI_P5_CLIPBOARD_WRITE_TEXT_OK text=\{token}")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_WRITE_TEXT_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_WRITE_TEXT_CANCELLED")
            }
          }),
        )
        let image : @services.ClipboardImage = {
          mime_type: "image/png",
          bytes: b"MOUI_P5_CLIPBOARD_IMAGE",
        }
        ignore(
          clipboard
          .write_image(image)
          .start(result => {
            match result {
              @services.Success(_) => println("MOUI_P5_CLIPBOARD_WRITE_IMAGE_OK")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_WRITE_IMAGE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_WRITE_IMAGE_CANCELLED")
            }
          }),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 600) {
        ignore(
          clipboard
          .read_text()
          .start(result => {
            match result {
              @services.Success(text) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_TEXT_OK match=\{text == state.clipboard_token} text=\{text}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_TEXT_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_READ_TEXT_CANCELLED")
            }
          }),
        )
        ignore(
          clipboard
          .read_image()
          .start(result => {
            match result {
              @services.Success(image) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_IMAGE_OK mime=\{image.mime_type} bytes=\{image.bytes.length()}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_IMAGE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_READ_IMAGE_CANCELLED")
            }
          }),
        )
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 8000) {
        println("MOUI_P5_CLIPBOARD_HOLD_DONE")
        enter_stage(state, 3)
      }
    3 =>
      if wait_for(state, 500) {
        println("MOUI_P5_CLIPBOARD_DONE")
        enter_stage(state, 4)
      }
    _ => ()
  }
}

///|
fn file_dialog_result(
  label : String,
  result : @services.ServiceTaskResult[String],
) -> Unit {
  match result {
    @services.Success(path) =>
      println("MOUI_P5_FILE_DIALOG_\{label}_OK path=\{path}")
    @services.Failure(error) =>
      println(
        "MOUI_P5_FILE_DIALOG_\{label}_FAILURE code=\{error.code} message=\{error.message}",
      )
    @services.Cancelled =>
      println("MOUI_P5_FILE_DIALOG_\{label}_CANCELLED")
  }
}

///|
fn drive_file_dialog(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        let default_name = @env.get_env_var("MOUI_P5_FILE")
        println("MOUI_P5_FILE_DIALOG_OPEN_BEGIN")
        ignore(
          environment
          .services()
          .files()
          .open_file(
            options=@services.FileDialogOptions::new(
              title="MoUI P5 Open",
              default_name~,
            ),
          )
          .start(result => file_dialog_result("OPEN", result)),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 1500) {
        println("MOUI_P5_FILE_DIALOG_DONE")
        enter_stage(state, 2)
      }
    _ => ()
  }
}

///|
fn drive_autostart_hold(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  let autostart = environment.services().platform().autostart()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        ignore(
          autostart.status().start(result => autostart_label("BASELINE", result)),
        )
        ignore(
          autostart.set(true).start(result => autostart_label("ENABLE", result)),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 2500) {
        ignore(
          autostart
          .status()
          .start(result => autostart_label("ENABLED_READBACK", result)),
        )
        println("MOUI_P5_AUTOSTART_HOLD_BEGIN")
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 8000) {
        ignore(
          autostart
          .status()
          .start(result => autostart_label("HOLD_READBACK", result)),
        )
        ignore(
          autostart
          .set(false)
          .start(result => autostart_label("DISABLE", result)),
        )
        enter_stage(state, 3)
      }
    3 =>
      if wait_for(state, 1500) {
        ignore(
          autostart
          .status()
          .start(result => autostart_label("DISABLED_READBACK", result)),
        )
        println("MOUI_P5_AUTOSTART_DONE")
        enter_stage(state, 4)
      }
    _ => ()
  }
}

///|
fn drive_window_state_hold(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  let windows = environment.services().platform().window_state()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        ignore(
          windows
          .remove("p5-main")
          .start(result => outcome("WINDOW_STATE_BASELINE_REMOVE", result)),
        )
        ignore(
          windows
          .write("p5-main", "{\"x\":120,\"y\":80,\"width\":800,\"height\":600}")
          .start(result => outcome("WINDOW_STATE_WRITE", result)),
        )
        ignore(
          windows
          .read("p5-main")
          .start(result => {
            match result {
              @services.Success(Some(snapshot)) =>
                println("MOUI_P5_WINDOW_STATE_READ value=\{snapshot}")
              @services.Success(None) =>
                println("MOUI_P5_WINDOW_STATE_READ_ABSENT")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_WINDOW_STATE_READ_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_WINDOW_STATE_READ_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_WINDOW_STATE_HOLD_BEGIN")
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 6000) {
        ignore(
          windows
          .read("p5-main")
          .start(result => {
            match result {
              @services.Success(Some(snapshot)) =>
                println("MOUI_P5_WINDOW_STATE_HOLD_READ value=\{snapshot}")
              @services.Success(None) =>
                println("MOUI_P5_WINDOW_STATE_HOLD_READ_ABSENT")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_WINDOW_STATE_HOLD_READ_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_WINDOW_STATE_HOLD_READ_CANCELLED")
            }
          }),
        )
        ignore(
          windows
          .remove("p5-main")
          .start(result => outcome("WINDOW_STATE_REMOVE", result)),
        )
        ignore(
          windows
          .remove("p5-main")
          .start(result => outcome("WINDOW_STATE_REMOVE_IDEMPOTENT", result)),
        )
        ignore(
          windows
          .read("p5-main")
          .start(result => {
            match result {
              @services.Success(Some(snapshot)) =>
                println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE value=\{snapshot}")
              @services.Success(None) =>
                println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE_ABSENT")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_WINDOW_STATE_AFTER_REMOVE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_WINDOW_STATE_DONE")
        enter_stage(state, 2)
      }
    _ => ()
  }
}

///|
fn drive_volume_hold(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  let volume = environment.services().platform().system_volume()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        ignore(
          volume
          .get()
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_INITIAL level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_INITIAL_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled => println("MOUI_P5_VOLUME_INITIAL_CANCELLED")
            }
          }),
        )
        ignore(
          volume
          .set_level(37)
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_SET_LEVEL level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_SET_LEVEL_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_VOLUME_SET_LEVEL_CANCELLED")
            }
          }),
        )
        ignore(
          volume
          .set_muted(true)
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_SET_MUTED level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_SET_MUTED_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_VOLUME_SET_MUTED_CANCELLED")
            }
          }),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 2000) {
        ignore(
          volume
          .get()
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_HOLD_READ level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_HOLD_READ_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_VOLUME_HOLD_READ_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_VOLUME_HOLD_BEGIN")
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 8000) {
        ignore(
          volume
          .set_muted(false)
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_RESTORE level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_RESTORE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_VOLUME_RESTORE_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_VOLUME_DONE")
        enter_stage(state, 3)
      }
    _ => ()
  }
}

///|
fn drive_frame_probe(
  state : ProbeState,
  environment : @services.AppEnvironment,
  controls : @services.WindowControlSource,
) -> Unit {
  match state.mode {
    WindowManagement => drive_window_management(state, controls)
    Clipboard => drive_clipboard(state, environment)
    FileDialog => drive_file_dialog(state, environment)
    AutostartHold => drive_autostart_hold(state, environment)
    WindowStateHold => drive_window_state_hold(state, environment)
    VolumeHold => drive_volume_hold(state, environment)
    _ => ()
  }
}

///|
fn run_probe(mode : ProbeMode, environment : @services.AppEnvironment) -> Unit {
  println("MOUI_P5_START mode=\{mode_key(mode)} pid=\{@env.now()}")
  match mode {
    Cleanup => probe_cleanup(environment)
    PrintProbe => probe_print(environment)
    WindowManagement | Clipboard | FileDialog | AutostartHold |
    WindowStateHold | VolumeHold =>
      ()
    WindowStateRead => probe_window_state_restart_read(environment)
    Standard => {
      probe_system_info(environment)
      probe_window_state(environment)
      probe_autostart(environment)
      probe_associations(environment)
      probe_tray(environment)
      probe_notification(environment)
      probe_shortcuts(environment)
      probe_system_volume(environment)
      probe_display(environment)
      probe_power(environment)
      probe_share(environment)
      println("MOUI_P5_STANDARD_DONE")
    }
  }
}

///|
fn probe_program() -> @moui.Program[Int32, Unit] {
  @moui.Program::simple(init=0, update=(model, _msg) => model, view=_model => {
    center(card(column([text("MoUI Linux P5 L3 Probe")])))
  })
}

///|
async fn main {
  let mode = probe_mode()
  let identity = @services.AppIdentity::new(
    logical_id="dev.wzzc.moui.p5",
    linux_desktop_id=Some("dev.wzzc.moui.p5"),
  )
  let routes = @services.RouteSource::new()
  let route_subscription = routes.subscription(
    key="p5-route-probe",
    label="P5 route probe",
    map=event => {
      println("MOUI_P5_ROUTE source=\{event.source} target=\{event.route()}")
      Some(event)
    },
  )
  ignore(route_subscription.runtime_sources()[0].start(_ => ()))
  let shortcut_events = @services.GlobalShortcutEventSource::new()
  let tray_events = @services.TrayEventSource::new()
  let notification_events = @services.NotificationEventSource::new()
  register_events(notification_events, tray_events, shortcut_events)
  let environment = @linux_backend.app_environment(
    routes=Some(routes),
    notification_events=Some(notification_events),
    tray_events=Some(tray_events),
    global_shortcut_events=Some(shortcut_events),
    identity=Some(identity),
  )
  let state = ProbeState::{
    mode,
    stage: 0,
    armed: false,
    deadline_ms: 0,
    clipboard_token: "",
  }
  let window_controls = @services.WindowControlSource::new()
  let driver_hooks = @apphost.HostDriverHooks::new(
    read_semantics=None,
    perform_semantics_action=None,
    focused_text_input=None,
    augment_frame=None,
  )
  run_probe(mode, environment)
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, async fn() {
      while true {
        @async.sleep(50)
        drive_frame_probe(state, environment, window_controls)
      }
    })
    let runtime = @runtime.new_program_with_dimensions(
      program=probe_program(),
      width=960.0,
      height=640.0,
    )
    @apphost.run_app("MoUI Linux P5 Probe", runtime)
    .render_all(@render_skia.from_env(platform=Linux))
    .backend(
      @linux_backend.entry(
        options=@linux_backend.LinuxHostAppOptions::new(
          driver_hooks=Some(driver_hooks),
          window_controls=Some(window_controls),
          routes=Some(routes),
          single_instance=@services.SingleInstanceOptions::enabled(
            key="dev.wzzc.moui.p5",
          ),
        ),
        smoke_options=@linux_backend.LinuxHostSmokeOptions::new(
          accessibility_probe_exit_ms=probe_exit_ms(mode),
        ),
      ),
    )
    .run_async_pump(frame_interval_ms=8)
    group.return_immediately(())
  })
}
