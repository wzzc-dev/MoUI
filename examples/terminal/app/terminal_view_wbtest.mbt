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
