///|
/// 回归:宽字符之后的窄字必须落在自己的网格列起点。
///
/// 本机 mono 16px 的实测 advance:窄字 10px、宽字符 16px,而宽字符占两列
/// (20px)。宽字符和后续窄字若在同一个文本节点里排版,后续字形会按 16px
/// 前进,每经过一个宽字符就向左偏 4px。分段(宽字符单独成节点)后,后续
/// 文本节点从网格列起点开始排版,与光标覆盖层和选择命中一致。
async test "wide glyphs do not shift later glyphs off the grid" {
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
    program=terminal_program(pty, dispatch_ref, input_queue, runtime_ref),
    size=@core.Size::new(
      width=90.0 * cell_width,
      height=26.0 * @app.cell_height(theme),
    ),
  )
  runtime_ref.val = Some(runtime)
  ignore(runtime.draw_commands())
  match dispatch_ref.val {
    Some(dispatch) => {
      dispatch(Feed(@utf8.encode("a中b")))
      // DECSCUSR 4 = 稳定下划线光标(位于 "b" 之后,第 4 列)
      dispatch(Feed(@utf8.encode("\u{1b}[4 q")))
    }
    None => fail("terminal program did not capture dispatch")
  }
  let commands = runtime.draw_commands()
  let mut a_x = -1.0
  let mut wide_x = -1.0
  let mut wide_w = -1.0
  let mut b_x = -1.0
  let mut marker_x = -1.0
  for command in commands {
    match command {
      DrawText(run) =>
        match run.text {
          "a" => a_x = run.frame.origin.x
          "中" => {
            wide_x = run.frame.origin.x
            wide_w = run.frame.size.width
          }
          "b" => b_x = run.frame.origin.x
          _ => ()
        }
      FillRect(rect, _) =>
        // 细光标覆盖层是唯一的高 2px 矩形。
        if rect.size.height < 3.0 {
          marker_x = rect.origin.x
        }
      _ => ()
    }
  }
  assert_true(a_x == 0.0)
  // 宽字符占两列,它的节点宽 2×cell_width,但字体 advance 只有 16px;
  // 后续 "b" 必须从第 3 列开始,而不是按 16px 累积后落在 2.6 列处。
  assert_true(wide_x == cell_width)
  assert_true(wide_w == 2.0 * cell_width)
  assert_true(b_x == 3.0 * cell_width)
  assert_true(marker_x == 4.0 * cell_width)
  pty.close()
}

///|
/// 主题字号变化后,单元格宽度必须重新实测,不能沿用旧缓存。
test "measured cell width follows typography changes" {
  let base = @app.theme_for_pref(Light)
  let base_width = measured_cell_width(base)
  assert_true(base_width > 0.0)
  let larger = {
    ..base,
    typography: {
      ..base.typography,
      body: { ..base.typography.body, size: 24.0, },
    },
  }
  let larger_width = measured_cell_width(larger)
  assert_true(larger_width > base_width)
  // 回到原主题:重新按原 FontSpec 实测,值与首次一致。
  assert_true(measured_cell_width(base) == base_width)
}
