///|
fn default_shell() -> String {
  match @env.get_env_var("SHELL") {
    Some(shell) => shell
    None => "/bin/sh"
  }
}

///|
/// 输入队列工作项:文本写入 PTY,或关闭信号。
pub enum InputWork {
  Write(String)
  Shutdown
}

///|
/// 终端初始行列(与窗口画布尺寸、PTY 初始窗口尺寸保持一致)。
fn terminal_size() -> (Int32, Int32) {
  (90, 26)
}

///|
/// 当前主题的等宽单元格宽度缓存:(mono FontSpec, 实测宽度)。
/// 主题的字号/字体一变,FontSpec 不再相等,下一次构建视图就重新实测;
/// 未变化时直接复用,避免每帧重复排一次字形。
let mono_cell_width_cache : Ref[(@core.FontSpec, Double)?] = Ref(None)

///|
/// 按当前主题实测等宽单元格宽度。文本节点、光标覆盖层、选择命中都用它,
/// 所以主题切换(含字号变化)后网格会自动跟随,不需要重启或改 Model。
fn measured_cell_width(theme : @moui.Theme) -> Double {
  let font = @views.TextRole::Mono.font(theme)
  let width = match mono_cell_width_cache.val {
    Some((cached, width)) if cached == font => width
    _ => @app.mono_cell_width(@render_skia.skia_text_system(), theme)
  }
  mono_cell_width_cache.val = Some((font, width))
  width
}

///|
/// 主题偏好 → 菜单/命令共用的 ActionCommand。
/// 菜单安装与 Program commands 注册共用此构造,保证 dispatch 匹配
/// (ActionCommandMap 按全等比较)。
pub fn theme_command(pref : @app.ThemePreference) -> @core.ActionCommand {
  @core.ActionCommand::new(
    intent=Activate,
    label=pref.label(),
    group="Theme",
    description="Switch terminal theme to \{pref.label()}",
  )
}

///|
/// 系统菜单(安装到 macOS 菜单栏)。AppKit 会在启动完成时替换默认菜单,
/// 因此通过 `MacosHostAppOptions::on_ready` 在 `did_finish_launching` 之后安装。
pub fn theme_menus() -> Array[@services.ApplicationMenu] {
  [
    @services.ApplicationMenu::new(title="Terminal", items=[
      MenuCommand(theme_command(System)),
      MenuCommand(theme_command(Light)),
      MenuCommand(theme_command(Dark)),
    ]),
  ]
}

///|
/// 终端 Program 组装:
/// - init 阶段经 Effect::run 捕获 UI dispatch,供 PTY worker 注入 Feed;
/// - WriteInput 经 Effect::run 入队,由 worker 写入 PTY;
/// - view 用 addon 键盘透传节点,⌘+方向键滚动回看,其余按键编码透传。
pub fn terminal_program(
  _pty : @pty.Pty,
  dispatch_ref : Ref[((@app.Msg) -> Unit)?],
  input_queue : @async.Queue[InputWork],
  runtime_ref : Ref[@runtime.AppRuntime?],
) -> @moui.Program[@app.Model, @app.Msg] {
  let program = @moui.Program::new(
    init=() => {
      (
        @app.Model::new(terminal_size().0, terminal_size().1),
        @moui.Effect::run(
          key="capture-dispatch",
          kind="terminal",
          label="Capture UI dispatch",
          run=dispatch => dispatch_ref.val = Some(dispatch),
        ),
      )
    },
    update=(model, msg) => {
      match msg {
        WriteInput(text) =>
          (
            @app.update(model, msg),
            @moui.Effect::run(
              key="pty-write",
              kind="terminal",
              label="PTY input",
              run=_dispatch => {
                ignore(input_queue.try_put(Write(text)) catch { _ => false })
              },
            ),
          )
        Copy => {
          let text = model.selected_text()
          (
            @app.update(model, msg),
            if text.is_empty() {
              @moui.Effect::none()
            } else {
              @moui.Effect::run(
                key="terminal-copy",
                kind="terminal",
                label="Copy selection to clipboard",
                run=_dispatch => {
                  ignore(@macos_host.macos_clipboard_write_text(text))
                },
              )
            },
          )
        }
        SetTheme(pref) =>
          (
            @app.update(model, msg),
            @moui.Effect::run(
              key="theme-apply",
              kind="terminal",
              label="Apply theme preference",
              run=_dispatch => {
                match runtime_ref.val {
                  Some(runtime) =>
                    runtime.set_environment(
                      runtime
                      .environment()
                      .with_theme_spec(theme_spec_for(pref)),
                    )
                  None => ()
                }
              },
            ),
          )
        _ => (@app.update(model, msg), @moui.Effect::none())
      }
    },
    view=terminal_view_wrapped,
    subscriptions=_model => @moui.Subscription::none(),
  )
  program.with_commands(commands=_model => {
    let mk = fn(pref : @app.ThemePreference) -> @core.ProgramCommand[@app.Msg] {
      @core.ProgramCommand::new(
        command=theme_command(pref),
        message=SetTheme(pref),
      )
    }
    [mk(System), mk(Light), mk(Dark)]
  })
}

///|
/// 主题偏好 → ThemeSpec:System 用默认 spec(跟随宿主注入的系统外观),
/// Light/Dark 强制对应 scheme。
fn theme_spec_for(pref : @app.ThemePreference) -> @core.ThemeSpec {
  match pref {
    System => @core.ThemeSpec::default()
    Light => @core.ThemeSpec::minimal_light()
    Dark => @core.ThemeSpec::minimal_dark()
  }
}

///|
/// 键盘事件 → 消息:
/// - ⌘+C:复制选中文本(不发送给终端);
/// - ⌘+方向键:滚动回看;
/// - 其它按键:编码为终端输入。
fn keyboard_to_msg(event : @core.KeyboardEvent) -> @app.Msg? {
  if event.modifiers.meta {
    match event.key {
      "ArrowUp" => Some(ScrollBy(-3))
      "ArrowDown" => Some(ScrollBy(3))
      "Home" => Some(ScrollBy(-100000))
      "End" => Some(ScrollBy(100000))
      "c" => Some(Copy)
      _ => None
    }
  } else {
    @terminal.encode_key(event).map(text => WriteInput(text))
  }
}

///|
pub fn terminal_view_wrapped(model : @app.Model) -> @moui.View[@app.Msg] {
  let theme = @app.theme_for_pref(model.theme_pref)
  // 宽度按当前主题实测(带 FontSpec 缓存):主题字号/字体变化时自动重测,
  // 文本、光标覆盖层、选择命中三处共用同一个网格。
  let cell_width = measured_cell_width(theme)
  let screen = model.screen()
  let selection_view = @addon.terminal_selection_input(
    @app.view(model, cell_width~),
    (row, col) => Some(SelectionBegin(row, col)),
    (row, col) => Some(SelectionMove(row, col)),
    () => Some(SelectionEnd),
    cell_width~,
    cell_height=@app.cell_height(theme),
    scroll_offset=model.scroll_offset(),
    total_lines=screen.total_lines(),
    rows=screen.rows(),
    cols=screen.cols(),
  )
  @addon.keyboard_input(selection_view, keyboard_to_msg, text => {
    Some(WriteInput(text))
  })
}

///|
/// 关闭 PTY 的安全顺序:先发 SIGHUP 让 shell 退出,读循环因此读到 EOF;
/// 只有读到 EOF 后才 close master fd。
///
/// macOS 上 close(master) 与阻塞中的 read 并发会互等在内核里,进程变成
/// uninterruptible(SIGKILL 也不响应)。等不到 EOF 就不 close,把 fd 交给
/// 进程退出回收(进程退出会终结阻塞的读线程,不会卡住)。
async fn close_pty_after_reader(
  pty : @pty.Pty,
  reader_done : Ref[Bool],
  timeout_ms~ : Int32 = 2000,
) -> Unit {
  pty.signal(1) // SIGHUP:让 shell 正常退出
  let kill_at = timeout_ms / 2
  let mut killed = false
  let mut waited = 0
  while !reader_done.val && waited < timeout_ms {
    if !killed && waited >= kill_at {
      // 有的 shell(如无控制终端的 /bin/sh)不响应 HUP:兜底强杀,
      // 否则读循环永远等不到 EOF,close 只能跳过。
      pty.signal(9) // SIGKILL
      killed = true
    }
    @async.sleep(10)
    waited = waited + 10
  }
  if reader_done.val {
    pty.close()
  }
}

///|
pub async fn run_terminal() -> Unit {
  let shell = default_shell()
  let pty = match @pty.Pty::spawn(shell, terminal_size().0, terminal_size().1) {
    Some(value) => value
    None => {
      println("Failed to spawn shell: \{shell}")
      return
    }
  }
  let dispatch_ref : Ref[((@app.Msg) -> Unit)?] = Ref(None)
  let input_queue : @async.Queue[InputWork] = Queue(kind=Unbounded)
  // 窗口画布尺寸与等宽单元格度量联动:列数 × cell_width × 行数 × cell_height
  // (构建期度量;终端文本/按钮渲染色由 runtime environment 驱动)。
  let theme = @app.theme_for_pref(System)
  // 单元格网格取渲染器实测 advance(0.6em 只是兜底估算):字形按字体自身
  // advance 摆放且量化到整像素,网格若用理论值,细光标会随列数累积错位。
  // 这里与 view 共用 `measured_cell_width`,保证首帧和后续帧同一网格。
  let cell_width = measured_cell_width(theme)
  let (cols, rows) = terminal_size()
  let runtime_ref : Ref[@runtime.AppRuntime?] = Ref(None)
  let runtime = @runtime.new_program_with_dimensions(
    program=terminal_program(pty, dispatch_ref, input_queue, runtime_ref),
    width=cols.to_double() * cell_width,
    height=rows.to_double() * @app.cell_height(theme),
  )
  runtime_ref.val = Some(runtime)
  // 读循环是否已自然结束(EOF/读错误)。关闭窗口时必须等它结束再 close
  // master fd,否则 close 与阻塞 read 并发会在内核里互相等待。
  let reader_done : Ref[Bool] = Ref(false)
  let window_task : async () -> Unit = async fn() {
    @apphost.run_app("MoUI Terminal", runtime)
    .render_all(@render_skia.from_env(platform=MacOS))
    .backend(
      @macos_host.entry(
        options=@macos_host.MacosHostAppOptions::new(
          on_ready=Some(() => {
            @macos_host.application_menu_on_ready(theme_menus(), runtime)()
            // 启动即聚焦终端键盘节点:无需先点击窗口即可输入
            // (键盘事件只派发给 focused 元素)
            ignore(runtime.focus_next())
          }),
        ),
      ),
    )
    .run_async_pump()
    // 窗口已关闭:PTY 按“SIGHUP → 读循环 EOF → close”顺序收尾
    close_pty_after_reader(pty, reader_done)
    // 通知 worker 退出;PTY 已在上面的顺序里收尾
    ignore(input_queue.try_put(Shutdown) catch { _ => false })
  }
  let worker_task : async () -> Unit = async fn() {
    // 等待 UI dispatch 就绪(init effect 执行)
    while dispatch_ref.val is None {
      @async.sleep(10)
    }
    let emit = fn(bytes : Bytes) -> Unit {
      match dispatch_ref.val {
        Some(dispatch) => dispatch(Feed(bytes))
        None => ()
      }
    }
    // 读循环与输入写入循环并行
    @async.with_task_group(group => {
      ignore(
        group.spawn(no_wait=true, allow_failure=true) <| () => {
          @pty.pty_read_loop(pty, emit) catch {
            _ => () // 读错误与 EOF 同样视为读循环结束
          }
          reader_done.val = true
        },
      )
      while true {
        let work = input_queue.get()
        match work {
          Write(text) =>
            ignore(pty.write_input(@utf8.encode(text)) catch { _ => 0 })
          Shutdown =>
            // PTY 的关闭顺序在 window_task 里(等读循环 EOF 后再 close)
            break
        }
      }
    })
  }
  // The PTY worker parks on `input_queue` until Shutdown arrives; the window
  // is primary, so closing it must cancel the worker instead of waiting.
  @macos_host.run_window_with_workers(window=window_task, workers=[worker_task])
}
