///|
test "cursor inverts the cell under the cursor" {
  let theme = @moui.Theme::neutral()
  let screen = @terminal.TermScreen::new(4, 1)
  screen.print_char("a", 1)
  screen.print_char("b", 1)
  inspect(screen.cursor_col(), content="2")
  let segments = terminal_cursor_segments(
    screen.line_at(0),
    theme,
    4,
    None,
    screen.cursor_col(),
  )
  // "ab" 正常段 + 光标空格 + 末尾空格,共 3 段(相邻同色已合并)
  inspect(segments.length(), content="3")
  inspect(segments[0].text, content="ab")
  inspect(segments[0].bg == theme.palette.background, content="true")
  inspect(segments[1].text, content=" ")
  // 反白:背景=前景色,前景=背景色
  inspect(segments[1].bg == theme.palette.foreground, content="true")
  inspect(segments[1].fg == theme.palette.background, content="true")
}

///|
test "cursor covers both cells of a wide glyph" {
  let theme = @moui.Theme::neutral()
  let screen = @terminal.TermScreen::new(4, 1)
  screen.print_char("中", 2)
  screen.cursor_position(1, 1)
  let segments = terminal_cursor_segments(
    screen.line_at(0),
    theme,
    4,
    None,
    screen.cursor_col(),
  )
  inspect(segments[0].text, content="中")
  inspect(segments[0].width, content="2")
  inspect(segments[0].bg == theme.palette.foreground, content="true")
}

///|
test "cursor hides in scrollback and under DECTCEM" {
  let screen = @terminal.TermScreen::new(4, 1)
  inspect(terminal_live_cursor_row(screen, 0) is Some(_), content="true")
  inspect(terminal_live_cursor_row(screen, 1) is None, content="true")
  screen.set_cursor_visible(false)
  inspect(terminal_live_cursor_row(screen, 0) is None, content="true")
}

///|
test "thin cursor geometry follows the shape and the measured cell width" {
  let theme = @moui.Theme::neutral()
  // 用与主题估算(9.6)不同的实测宽度,证明几何取参数而不是内部估算。
  let cw = 10.0
  let ch = cell_height(theme)
  let thickness = terminal_cursor_thickness(theme)
  assert_true(thickness >= 1.0)
  let bar = terminal_cursor_marker_rect(
    @terminal.TermCursorStyle::Bar,
    theme,
    2,
    1,
    cw,
  )
  assert_true(bar.origin.x == 2.0 * cw)
  assert_true(bar.origin.y == 0.0)
  assert_true(bar.size.width == thickness)
  assert_true(bar.size.height == ch)
  let underline = terminal_cursor_marker_rect(
    @terminal.TermCursorStyle::Underline,
    theme,
    3,
    2,
    cw,
  )
  assert_true(underline.origin.x == 3.0 * cw)
  assert_true(underline.origin.y == ch - thickness)
  assert_true(underline.size.width == 2.0 * cw)
  assert_true(underline.size.height == thickness)
}

///|
test "mono_cell_width uses the host measurement and falls back to the estimate" {
  let theme = @moui.Theme::neutral()
  // 宿主实测 10px:即便主题估算(0.6em)是别的值,也以实测为准。
  let measured = @core.TextSystem::new(id="stub-measured", measure=_input => {
    size: @geometry.Size::new(width=10.0, height=20.0),
    baseline: 12.0,
    caret_positions: [0.0, 10.0],
  })
  assert_true(mono_cell_width(measured, theme) == 10.0)
  assert_true(mono_cell_width(measured, theme) != cell_width(theme))
  // 文本系统不可用(measured 0)时退回主题估算,不把 0 当网格宽度。
  let unavailable = @core.TextSystem::new(id="stub-unavailable", measure=_input => {
    size: @geometry.Size::new(width=0.0, height=20.0),
    baseline: 12.0,
    caret_positions: [],
  })
  assert_true(mono_cell_width(unavailable, theme) == cell_width(theme))
}

///|
test "wide glyphs are isolated so later text stays on the cell grid" {
  let theme = @moui.Theme::neutral()
  let screen = @terminal.TermScreen::new(6, 1)
  screen.print_char("a", 1)
  screen.print_char("中", 2)
  screen.print_char("b", 1)
  let segments = terminal_run_segments(screen.line_at(0), theme, 6, None)
  // "a" | "中"(宽字单独成段) | "b" + 尾部背景(空文本可并入)
  inspect(segments.length(), content="3")
  inspect(segments[0].text, content="a")
  inspect(segments[1].text, content="中")
  inspect(segments[1].width, content="2")
  inspect(segments[2].text, content="b")
  inspect(segments[2].width, content="3")
  // 光标行同样隔离宽字:后续窄字不会被排进宽字节点。
  let cursor_segments = terminal_cursor_segments(
    screen.line_at(0),
    theme,
    6,
    None,
    screen.cursor_col(),
  )
  inspect(cursor_segments[1].text, content="中")
  inspect(cursor_segments[1].width, content="2")
  inspect(cursor_segments[2].text, content="b")
}

///|
test "cursor cell span follows wide glyphs and blank tails" {
  let screen = @terminal.TermScreen::new(5, 1)
  screen.print_char("中", 2)
  let row = screen.line_at(0)
  assert_true(terminal_cursor_cell_cols(row, 0) == 2)
  assert_true(terminal_cursor_cell_cols(row, 1) == 2)
  assert_true(terminal_cursor_cell_cols(row, 4) == 1)
}
