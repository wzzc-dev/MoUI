///|
/// 回归:细光标覆盖层必须落在文本实际使用的单元格网格上。
///
/// 文本渲染器按字体自身 advance 摆放字形并量化到整像素(本机 mono
/// 16px 实测 10px/字),和 0.6em 理论值(9.6)不等。网格若用理论值,
/// 文本会逐字右移,光标列数越多偏得越多(29 列处约一格),表现为
/// 下划线/竖线比真实光标位置早一格。
async test "thin cursor marker sits on the measured cell grid" {
  let theme = @app.theme_for_pref(System)
  let cell_width = @app.mono_cell_width(@render_skia.skia_text_system(), theme)
  assert_true(cell_width > 0.0)
  let dispatch_ref : Ref[((@app.Msg) -> Unit)?] = Ref(None)
  let input_queue : @async.Queue[InputWork] = Queue(kind=Unbounded)
  let runtime_ref : Ref[@runtime.AppRuntime?] = Ref(None)
  let pty = match @pty.Pty::spawn("/bin/sh", 24, 6) {
    Some(value) => value
    None => return
  }
  let runtime = @runtime.AppRuntime::new_program(
    program=terminal_program(
      pty, dispatch_ref, input_queue, runtime_ref, cell_width~,
    ),
    size=@core.Size::new(
      width=90.0 * cell_width,
      height=26.0 * @app.cell_height(theme),
    ),
  )
  runtime_ref.val = Some(runtime)
  ignore(runtime.draw_commands())
  match dispatch_ref.val {
    Some(dispatch) => {
      dispatch(Feed(@utf8.encode("abcdef")))
      // DECSCUSR 4 = 稳定下划线光标
      dispatch(Feed(@utf8.encode("\u{1b}[4 q")))
    }
    None => fail("terminal program did not capture dispatch")
  }
  let commands = runtime.draw_commands()
  let mut marker_x = -1.0
  let mut marker_w = -1.0
  let mut row_text_w = -1.0
  for command in commands {
    match command {
      FillRect(rect, _) =>
        // 细光标覆盖层是唯一的高 2px 矩形(行背景由文本节点承担)。
        if rect.size.height < 3.0 {
          marker_x = rect.origin.x
          marker_w = rect.size.width
        }
      DrawText(run) =>
        if run.text == "abcdef" {
          row_text_w = run.frame.size.width
        }
      _ => ()
    }
  }
  // 光标在 "abcdef" 之后的第 6 列:覆盖层与文本共用同一个实测网格。
  assert_true(marker_x == 6.0 * cell_width)
  assert_true(marker_w == cell_width)
  // 文本行节点正好 90 格宽,字形不会被 frame 裁剪,也不会跑出网格。
  assert_true(row_text_w == 90.0 * cell_width)
  pty.close()
}
