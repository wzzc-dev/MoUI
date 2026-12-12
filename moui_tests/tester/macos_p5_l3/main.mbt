///|
using @views {card, center, column, text}

///|
priv enum ProbeMode {
  SystemVolume
  SystemVolumeHold
  DisplayInfo
  Power
  Clipboard
  FileDialogOpen
  FileDialogSave
  FileDialogDirectory
  SystemMenu
  Tray
  Notifications
  Shortcuts
  Share
}

///|
priv struct ProbeState {
  mode : ProbeMode
  mut stage : Int32
  mut started : Bool
  mut armed : Bool
  mut deadline_ms : UInt64
  mut initial_level : Int32
  mut initial_muted : Bool
  mut done : Bool
  mut done_ms : UInt64
}

///|
fn probe_mode() -> ProbeMode {
  match @env.get_env_var("MOUI_P5_MODE") {
    Some("display_info") => DisplayInfo
    Some("power") => Power
    Some("system_volume_hold") => SystemVolumeHold
    Some("clipboard") => Clipboard
    Some("file_dialog_open") => FileDialogOpen
    Some("file_dialog_save") => FileDialogSave
    Some("file_dialog_directory") => FileDialogDirectory
    Some("system_menu") => SystemMenu
    Some("tray") => Tray
    Some("notifications") => Notifications
    Some("shortcuts") => Shortcuts
    Some("share") => Share
    _ => SystemVolume
  }
}

///|
fn mode_key(mode : ProbeMode) -> String {
  match mode {
    SystemVolume => "system_volume"
    SystemVolumeHold => "system_volume_hold"
    DisplayInfo => "display_info"
    Power => "power"
    Clipboard => "clipboard"
    FileDialogOpen => "file_dialog_open"
    FileDialogSave => "file_dialog_save"
    FileDialogDirectory => "file_dialog_directory"
    SystemMenu => "system_menu"
    Tray => "tray"
    Notifications => "notifications"
    Shortcuts => "shortcuts"
    Share => "share"
  }
}

///|
fn probe_program() -> @moui.Program[Int32, Unit] {
  @moui.Program::simple(init=0, update=(model, _msg) => model, view=_model => {
    center(card(column([text("MoUI macOS P5 L3 Probe")])))
  })
}

///|
fn main {
  let mode = probe_mode()
  let identity = @services.AppIdentity::new(
    logical_id="dev.wzzc.moui.p5",
    macos_bundle_id=Some("dev.wzzc.moui.p5"),
  )
  let routes = @services.RouteSource::new()
  let shortcut_events = @services.GlobalShortcutEventSource::new()
  let shortcut_subscription = shortcut_events.subscription(
    key="p5-shortcut-probe",
    label="P5 shortcut probe",
    map=event => println("MOUI_P5_SHORTCUT_EVENT id=\{event.id}"),
  )
  ignore(shortcut_subscription.runtime_sources()[0].start(_ => ()))
  let tray_events = @services.TrayEventSource::new()
  let tray_subscription = tray_events.subscription(
    key="p5-tray-probe",
    label="P5 tray probe",
    map=event => {
      let action = match event.action_id {
        Some(id) => id
        None => ""
      }
      println(
        "MOUI_P5_TRAY_EVENT id=\{event.id} kind=\{tray_event_kind_key(event.kind)} action=\{action}",
      )
    },
  )
  ignore(tray_subscription.runtime_sources()[0].start(_ => ()))
  let environment = @macos_backend.app_environment(
    routes=Some(routes),
    tray_events=Some(tray_events),
    global_shortcut_events=Some(shortcut_events),
    identity=Some(identity),
  )
  let state = ProbeState::{
    mode,
    stage: 0,
    started: false,
    armed: false,
    deadline_ms: 0,
    initial_level: 0,
    initial_muted: false,
    done: false,
    done_ms: 0,
  }
  let runtime = @runtime.new_program_with_dimensions(
    program=probe_program(),
    width=960.0,
    height=640.0,
  )
  @apphost.run_app("MoUI macOS P5 L3 Probe", runtime)
  .render(@render_skia.gpu(platform=MacOS))
  .backend(
    @macos_backend.entry(
      options=@macos_backend.MacosHostAppOptions::new(
        routes=Some(routes),
        on_ready=Some(() => {
          let timer = @macos_backend.macos_timer_source()
          let subscription = timer.subscription(
            interval_ms=16.0,
            key="p5-probe",
            label="P5 desktop-services probe",
            map=_ => (),
          )
          ignore(
            subscription.runtime_sources()[0].start(_ => {
              if state.done {
                if state.done_ms == 0 {
                  state.done_ms = @env.now() + 1200
                } else if @env.now() >= state.done_ms {
                  @env.exit(0)
                }
              } else if drive_probe(state, environment) {
                state.done = true
                println("MOUI_P5_DONE mode=\{mode_key(state.mode)}")
                // Let service callbacks and the native runloop drain before exit.
                let grace_ms = match state.mode {
                  FileDialogOpen | FileDialogSave | FileDialogDirectory => 60_000UL
                  SystemMenu => 1000UL
                  _ => 1200UL
                }
                state.done_ms = @env.now() + grace_ms
              }
            }),
          )
        }),
      ),
    ),
  )
  .run()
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
fn drive_probe(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Bool {
  if !state.started {
    println("MOUI_P5_START mode=\{mode_key(state.mode)}")
    state.started = true
  }
  match state.mode {
    SystemVolume =>
      if wait_for(state, 1000) {
        run_system_volume(environment, state)
        return true
      }
    SystemVolumeHold =>
      match state.stage {
        0 =>
          if wait_for(state, 1000) {
            run_system_volume_hold(environment, state)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 20000) {
            run_system_volume_restore(environment, state)
            return true
          }
        _ => ()
      }
    DisplayInfo =>
      if wait_for(state, 1000) {
        run_display_info(environment)
        return true
      }
    Power =>
      match state.stage {
        0 =>
          if wait_for(state, 1000) {
            run_power_status(environment, "INITIAL")
            run_power_set(environment, true)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 800) {
            run_power_status(environment, "INHIBITED")
            run_power_set(environment, false)
            enter_stage(state, 2)
          }
        2 =>
          if wait_for(state, 800) {
            run_power_status(environment, "RELEASED")
            return true
          }
        _ => ()
      }
    Clipboard =>
      if wait_for(state, 1000) {
        run_clipboard(environment)
        return true
      }
    FileDialogOpen | FileDialogSave | FileDialogDirectory =>
      if wait_for(state, 1200) && state.stage == 0 {
        state.stage = 1
        run_file_dialog(environment, state.mode)
      }
    SystemMenu =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            run_system_menu(environment)
            enter_stage(state, 1)
          }
        1 => if wait_for(state, 15000) { return true }
        _ => ()
      }
    Tray =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            run_tray_set(environment)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 12000) {
            run_tray_remove(environment)
            return true
          }
        _ => ()
      }
    Notifications =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            run_notification_send(environment)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 9000) {
            run_notification_cancel(environment)
            return true
          }
        _ => ()
      }
    Shortcuts =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            run_shortcut_register(environment)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 12000) {
            run_shortcut_unregister(environment)
            return true
          }
        _ => ()
      }
    Share =>
      match state.stage {
        0 =>
          if wait_for(state, 1500) {
            run_share(environment)
            enter_stage(state, 1)
          }
        1 => if wait_for(state, 8000) { return true }
        _ => ()
      }
  }
  false
}

///|
fn tray_event_kind_key(kind : @services.TrayEventKind) -> String {
  match kind {
    Activated => "activated"
    SecondaryActivated => "secondary_activated"
    MenuOpened => "menu_opened"
    Action => "action"
  }
}

///|
fn run_system_volume(
  environment : @services.AppEnvironment,
  state : ProbeState,
) -> Unit {
  let volume = environment.services().platform().system_volume()
  let got = Ref(false)
  ignore(
    volume
    .get()
    .start(result => {
      match result {
        @services.Success(value) => {
          state.initial_level = value.level_percent
          state.initial_muted = value.muted
          got.val = true
          println(
            "MOUI_P5_VOLUME_INITIAL level=\{value.level_percent} muted=\{value.muted}",
          )
        }
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_GET_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_GET_CANCELLED")
      }
    }),
  )
  if !got.val {
    return
  }
  run_volume_set_level(volume, "SET_LEVEL", 40)
  run_volume_set_muted(volume, "SET_MUTED", true)
  run_volume_set_level(volume, "RESTORE_LEVEL", state.initial_level)
  run_volume_set_muted(volume, "RESTORE_MUTED", state.initial_muted)
}

///|
fn run_system_volume_hold(
  environment : @services.AppEnvironment,
  state : ProbeState,
) -> Unit {
  let volume = environment.services().platform().system_volume()
  let got = Ref(false)
  ignore(
    volume
    .get()
    .start(result => {
      match result {
        @services.Success(value) => {
          state.initial_level = value.level_percent
          state.initial_muted = value.muted
          got.val = true
          println(
            "MOUI_P5_VOLUME_HOLD_INITIAL level=\{value.level_percent} muted=\{value.muted}",
          )
        }
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_HOLD_GET_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_HOLD_GET_CANCELLED")
      }
    }),
  )
  if got.val {
    run_volume_set_level(volume, "HOLD_LEVEL", 40)
    run_volume_set_muted(volume, "HOLD_MUTED", true)
    println("MOUI_P5_VOLUME_HOLD_ACTIVE")
  }
}

///|
fn run_system_volume_restore(
  environment : @services.AppEnvironment,
  state : ProbeState,
) -> Unit {
  let volume = environment.services().platform().system_volume()
  run_volume_set_level(volume, "HOLD_RESTORE_LEVEL", state.initial_level)
  run_volume_set_muted(volume, "HOLD_RESTORE_MUTED", state.initial_muted)
  println("MOUI_P5_VOLUME_HOLD_RESTORED")
}

///|
fn run_volume_set_level(
  volume : @services.SystemVolumeServices,
  label : String,
  level : Int32,
) -> Unit {
  ignore(
    volume
    .set_level(level)
    .start(result => {
      match result {
        @services.Success(value) =>
          println(
            "MOUI_P5_VOLUME_\{label} requested=\{level} level=\{value.level_percent} muted=\{value.muted}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_\{label}_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_\{label}_CANCELLED")
      }
    }),
  )
}

///|
fn run_volume_set_muted(
  volume : @services.SystemVolumeServices,
  label : String,
  muted : Bool,
) -> Unit {
  ignore(
    volume
    .set_muted(muted)
    .start(result => {
      match result {
        @services.Success(value) =>
          println(
            "MOUI_P5_VOLUME_\{label} requested=\{muted} level=\{value.level_percent} muted=\{value.muted}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_VOLUME_\{label}_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_VOLUME_\{label}_CANCELLED")
      }
    }),
  )
}

///|
fn run_display_info(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .display_info()
    .list()
    .start(result => {
      match result {
        @services.Success(displays) => {
          println("MOUI_P5_DISPLAY_COUNT count=\{displays.length()}")
          for index in 0..<displays.length() {
            let display = displays[index]
            println(
              "MOUI_P5_DISPLAY index=\{index} id=\{display.id} name=\{display.name} primary=\{display.is_primary} width=\{display.width} height=\{display.height} scale=\{display.scale_percent} refresh=\{display.refresh_millihz} work=\{display.work_area.x},\{display.work_area.y},\{display.work_area.width},\{display.work_area.height}",
            )
          }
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
fn run_power_status(
  environment : @services.AppEnvironment,
  label : String,
) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .power()
    .status()
    .start(result => {
      match result {
        @services.Success(status) => {
          let battery = match status.battery_percent {
            Some(value) => value.to_string()
            None => "null"
          }
          println(
            "MOUI_P5_POWER_STATUS label=\{label} on_ac=\{status.on_ac} battery=\{battery} sleep_inhibited=\{status.sleep_inhibited}",
          )
        }
        @services.Failure(error) =>
          println(
            "MOUI_P5_POWER_STATUS_FAILURE label=\{label} code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P5_POWER_STATUS_CANCELLED label=\{label}")
      }
    }),
  )
}

///|
fn run_power_set(
  environment : @services.AppEnvironment,
  inhibited : Bool,
) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .power()
    .set_sleep_inhibited(inhibited)
    .start(result => {
      match result {
        @services.Success(status) =>
          println(
            "MOUI_P5_POWER_SET requested=\{inhibited} sleep_inhibited=\{status.sleep_inhibited}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_POWER_SET_FAILURE requested=\{inhibited} code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P5_POWER_SET_CANCELLED requested=\{inhibited}")
      }
    }),
  )
}

///|
fn run_clipboard(environment : @services.AppEnvironment) -> Unit {
  let clipboard = environment.services().clipboard()
  let token = "MOUI_P5_CLIPBOARD_\{@env.now()}"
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
        @services.Cancelled => println("MOUI_P5_CLIPBOARD_WRITE_TEXT_CANCELLED")
      }
    }),
  )
  ignore(
    clipboard
    .read_text()
    .start(result => {
      match result {
        @services.Success(text) =>
          println("MOUI_P5_CLIPBOARD_READ_TEXT_OK text=\{text}")
        @services.Failure(error) =>
          println(
            "MOUI_P5_CLIPBOARD_READ_TEXT_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_CLIPBOARD_READ_TEXT_CANCELLED")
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
        @services.Cancelled => println("MOUI_P5_CLIPBOARD_READ_IMAGE_CANCELLED")
      }
    }),
  )
  let png = @base64.decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC",
    ignore_whitespace=true,
  ) catch {
    _ => b""
  }
  let image : @services.ClipboardImage = {
    mime_type: "image/png",
    bytes: png,
  }
  ignore(
    clipboard
    .write_image(image)
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P5_CLIPBOARD_WRITE_IMAGE_OK bytes=\{png.length()}")
        @services.Failure(error) =>
          println(
            "MOUI_P5_CLIPBOARD_WRITE_IMAGE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P5_CLIPBOARD_WRITE_IMAGE_CANCELLED")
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
            "MOUI_P5_CLIPBOARD_READ_IMAGE_AFTER_WRITE_OK mime=\{image.mime_type} bytes=\{image.bytes.length()}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P5_CLIPBOARD_READ_IMAGE_AFTER_WRITE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P5_CLIPBOARD_READ_IMAGE_AFTER_WRITE_CANCELLED")
      }
    }),
  )
  ignore(
    clipboard
    .write_text(token)
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P5_CLIPBOARD_WRITE_TEXT_FINAL_OK text=\{token}")
        @services.Failure(error) =>
          println(
            "MOUI_P5_CLIPBOARD_WRITE_TEXT_FINAL_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P5_CLIPBOARD_WRITE_TEXT_FINAL_CANCELLED")
      }
    }),
  )
}

///|
fn run_file_dialog(
  environment : @services.AppEnvironment,
  mode : ProbeMode,
) -> Unit {
  let files = environment.services().files()
  match mode {
    FileDialogOpen => {
      let default_name = @env.get_env_var("MOUI_P5_OPEN_PATH")
      ignore(
        files
        .open_file(
          options=@services.FileDialogOptions::new(
            title="MoUI P5 Open",
            default_name~,
          ),
        )
        .start(result => file_dialog_result("OPEN", result)),
      )
    }
    FileDialogSave => {
      let default_name = match @env.get_env_var("MOUI_P5_SAVE_PATH") {
        Some(value) => value
        None => "p5-save-proof.txt"
      }
      ignore(
        files
        .save_file(
          options=@services.FileDialogOptions::new(
            title="MoUI P5 Save",
            default_name=Some(default_name),
          ),
        )
        .start(result => file_dialog_result("SAVE", result)),
      )
    }
    FileDialogDirectory =>
      ignore(
        files
        .pick_directory(
          options=@services.FileDialogOptions::new(title="MoUI P5 Directory"),
        )
        .start(result => file_dialog_result("DIRECTORY", result)),
      )
    _ => println("MOUI_P5_FILE_DIALOG_UNEXPECTED_MODE mode=\{mode_key(mode)}")
  }
}

///|
fn file_dialog_result(
  label : String,
  result : @services.ServiceTaskResult[String],
) -> Unit {
  match result {
    @services.Success(path) =>
      {
        println("MOUI_P5_FILE_DIALOG_\{label}_OK path=\{path}")
        @env.exit(0)
      }
    @services.Failure(error) =>
      {
        println(
          "MOUI_P5_FILE_DIALOG_\{label}_FAILURE code=\{error.code} message=\{error.message}",
        )
        @env.exit(0)
      }
    @services.Cancelled =>
      {
        println("MOUI_P5_FILE_DIALOG_\{label}_CANCELLED")
        @env.exit(0)
      }
  }
}

///|
fn run_system_menu(environment : @services.AppEnvironment) -> Unit {
  let command = @core.ActionCommand::new(intent=Activate, label="P5 Menu Action")
  let menu = @services.ApplicationMenu::new(
    title="P5Probe",
    items=[@services.MenuCommand(command)],
  )
  ignore(
    environment
    .services()
    .menus()
    .install_application([menu])
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P5_SYSTEM_MENU_INSTALL_OK title=P5Probe")
        @services.Failure(error) =>
          println(
            "MOUI_P5_SYSTEM_MENU_INSTALL_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_SYSTEM_MENU_INSTALL_CANCELLED")
      }
    }),
  )
}

///|
fn run_tray_set(environment : @services.AppEnvironment) -> Unit {
  let item = @services.TrayItem::new(
    id="p5-tray",
    label="MoUI P5",
    tooltip="MoUI P5 tray",
    actions=[@services.TrayAction::new(id="open", label="Open")],
    icon=None,
  )
  ignore(
    environment
    .services()
    .platform()
    .tray()
    .set(item)
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P5_TRAY_SET_OK id=p5-tray")
        @services.Failure(error) =>
          println(
            "MOUI_P5_TRAY_SET_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_TRAY_SET_CANCELLED")
      }
    }),
  )
}

///|
fn run_tray_remove(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .tray()
    .remove("p5-tray")
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P5_TRAY_REMOVE_OK id=p5-tray")
        @services.Failure(error) =>
          println(
            "MOUI_P5_TRAY_REMOVE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_TRAY_REMOVE_CANCELLED")
      }
    }),
  )
}

///|
fn run_notification_send(environment : @services.AppEnvironment) -> Unit {
  let request = @services.NotificationRequest::new(
    id="p5-notify",
    title="MoUI P5",
    body="P5 notification L3",
    actions=[@services.NotificationAction::new(id="open", label="Open")],
  )
  ignore(
    environment
    .services()
    .platform()
    .notifications()
    .notify(request)
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P5_NOTIFICATION_SEND_OK id=p5-notify")
        @services.Failure(error) =>
          println(
            "MOUI_P5_NOTIFICATION_SEND_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_NOTIFICATION_SEND_CANCELLED")
      }
    }),
  )
}

///|
fn run_notification_cancel(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .notifications()
    .cancel("p5-notify")
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P5_NOTIFICATION_CANCEL_OK id=p5-notify")
        @services.Failure(error) =>
          println(
            "MOUI_P5_NOTIFICATION_CANCEL_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_NOTIFICATION_CANCEL_CANCELLED")
      }
    }),
  )
}

///|
fn run_shortcut_register(environment : @services.AppEnvironment) -> Unit {
  let shortcut = @services.GlobalShortcut::new(
    id="p5-toggle",
    shortcut=@core.KeyboardShortcut::new(
      key="9",
      modifiers=@core.KeyModifiers::new(control=true, shift=true),
    ),
  )
  ignore(
    environment
    .services()
    .platform()
    .global_shortcuts()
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
            "MOUI_P5_SHORTCUT_REGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_SHORTCUT_REGISTER_CANCELLED")
      }
    }),
  )
}

///|
fn run_shortcut_unregister(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .global_shortcuts()
    .unregister("p5-toggle")
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P5_SHORTCUT_UNREGISTER_OK id=p5-toggle")
        @services.Failure(error) =>
          println(
            "MOUI_P5_SHORTCUT_UNREGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_SHORTCUT_UNREGISTER_CANCELLED")
      }
    }),
  )
}

///|
fn run_share(environment : @services.AppEnvironment) -> Unit {
  let request = @services.ShareRequest::new(
    title="MoUI P5 Share",
    text="P5 share L3",
    url=None,
  )
  ignore(
    environment
    .services()
    .platform()
    .sharing()
    .share(request)
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P5_SHARE_OPEN_OK title=MoUI P5 Share")
        @services.Failure(error) =>
          println(
            "MOUI_P5_SHARE_OPEN_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P5_SHARE_OPEN_CANCELLED")
      }
    }),
  )
}
