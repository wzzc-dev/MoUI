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
test "thin cursor geometry follows the shape" {
  let theme = @moui.Theme::neutral()
  let cw = cell_width(theme)
  let ch = cell_height(theme)
  let thickness = terminal_cursor_thickness(theme)
  assert_true(thickness >= 1.0)
  let bar = terminal_cursor_marker_rect(
    @terminal.TermCursorStyle::Bar,
    theme,
    2,
    1,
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
  )
  assert_true(underline.origin.x == 3.0 * cw)
  assert_true(underline.origin.y == ch - thickness)
  assert_true(underline.size.width == 2.0 * cw)
  assert_true(underline.size.height == thickness)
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
