///|
/// Terminal emulator parser, selection and mode tests.
test "VT parser renders SGR text without leaking escape sequences" {
  let emulator = @moui_terminal.TerminalEmulator::new(24, 3)
  emulator.feed("\u{1b}[31mred\u{1b}[0m plain")
  let line = emulator.screen().line_at(0)
  assert_eq(line.text(), "red plain")
  let runs = line.runs()
  assert_eq(runs[0].0, "red")
  assert_eq(runs[0].2.fg, @moui_terminal.TermColor::Indexed(1))
  assert_eq(runs[1].0, " plain")
}

///|
test "VT parser handles UTF-8, OSC titles and line erasure" {
  let emulator = @moui_terminal.TerminalEmulator::new(24, 3)
  emulator.feed("\u{1b}]0;monexus terminal\u{07}你好")
  assert_eq(emulator.screen().title(), "monexus terminal")
  assert_eq(emulator.screen().line_at(0).text(), "你好")
  assert_eq(emulator.screen().cursor_col(), 4)
  emulator.feed("\u{1b}[2K")
  assert_eq(emulator.screen().line_at(0).text(), "")
}

///|
test "VT parser keeps UTF-8 window titles from shells and editors" {
  let emulator = @moui_terminal.TerminalEmulator::new(24, 3)
  emulator.feed("\u{1b}]2;项目 · 终端\u{07}")
  assert_eq(emulator.screen().title(), "项目 · 终端")
}

///|
test "CRLF, cursor movement and scrollback stay coherent" {
  let emulator = @moui_terminal.TerminalEmulator::new(5, 2)
  emulator.feed("a\r\nb\r\nc")
  let screen = emulator.screen()
  assert_eq(screen.total_lines(), 3)
  assert_eq(screen.line_at(0).text(), "a")
  assert_eq(screen.line_at(1).text(), "b")
  assert_eq(screen.line_at(2).text(), "c")
  assert_eq(emulator.scroll_max(), 1)
  emulator.scroll_by(1)
  assert_eq(emulator.scroll_offset(), 1)
  emulator.scroll_to_bottom()
  assert_eq(emulator.scroll_offset(), 0)
}

///|
test "alternate screen preserves the shell buffer for full-screen apps" {
  let emulator = @moui_terminal.TerminalEmulator::new(20, 3)
  emulator.feed("shell output\r\n$ ")
  emulator.feed("\u{1b}[?1049h\u{1b}[2J\u{1b}[Heditor")
  assert_eq(emulator.screen().line_at(0).text(), "editor")
  emulator.feed("\u{1b}[?1049l")
  assert_eq(emulator.screen().line_at(0).text(), "shell output")
  assert_eq(emulator.screen().line_at(1).text(), "$")
}

///|
test "drag selection copies across rows and resize keeps content" {
  let emulator = @moui_terminal.TerminalEmulator::new(10, 2)
  emulator.feed("abc\r\ndef")
  emulator.begin_selection(0, 1)
  emulator.move_selection(1, 1)
  emulator.end_selection()
  assert_eq(emulator.selected_text(), "bc\nde")
  emulator.resize(14, 4)
  assert_eq(emulator.screen().cols(), 14)
  assert_eq(emulator.screen().rows(), 4)
  assert_eq(emulator.screen().line_at(0).text(), "abc")
  assert_eq(emulator.screen().line_at(1).text(), "def")
  assert_eq(emulator.selected_text(), "")
}

///|
test "shrinking rows keeps the cursor on the line being edited" {
  let emulator = @moui_terminal.TerminalEmulator::new(20, 6)
  emulator.feed("l0\r\nl1\r\nl2\r\nl3\r\nl4")
  assert_eq(emulator.screen().cursor_row(), 4)
  emulator.resize(20, 3)
  let screen = emulator.screen()
  assert_eq(screen.rows(), 3)
  assert_eq(screen.cursor_row(), 1)
  let cursor_line = screen.total_lines() - screen.rows() + screen.cursor_row()
  assert_eq(screen.line_at(cursor_line).text(), "l4")
}

///|
test "a plain click does not leave a one-cell terminal selection" {
  let emulator = @moui_terminal.TerminalEmulator::new(20, 3)
  emulator.feed("hello")
  emulator.begin_selection(0, 2)
  emulator.end_selection()
  assert_eq(emulator.selected_text(), "")
  emulator.begin_selection(0, 1)
  emulator.move_selection(0, 3)
  assert_eq(emulator.selected_text(), "ell")
}

///|
test "selection copies a whole wide glyph even from its continuation cell" {
  let emulator = @moui_terminal.TerminalEmulator::new(20, 3)
  emulator.feed("中文 abc")
  emulator.begin_selection(0, 2)
  emulator.move_selection(0, 3)
  emulator.end_selection()
  assert_eq(emulator.selected_text(), "文")
}

///|
test "terminal answers cursor and device status queries" {
  let emulator = @moui_terminal.TerminalEmulator::new(20, 3)
  emulator.feed("abc\u{1b}[6n\u{1b}[5n\u{1b}[c")
  assert_eq(emulator.take_responses(), "\u{1b}[1;4R\u{1b}[0n\u{1b}[?1;2c")
  assert_eq(emulator.take_responses(), "")
}

///|
test "application cursor and bracketed paste modes follow DEC private modes" {
  let emulator = @moui_terminal.TerminalEmulator::new(20, 3)
  assert_false(emulator.application_cursor_mode())
  assert_false(emulator.bracketed_paste_mode())
  emulator.feed("\u{1b}[?1h\u{1b}[?2004h")
  assert_true(emulator.application_cursor_mode())
  assert_true(emulator.bracketed_paste_mode())
  emulator.feed("\u{1b}[?1l\u{1b}[?2004l")
  assert_false(emulator.application_cursor_mode())
  assert_false(emulator.bracketed_paste_mode())
}

///|
test "RIS clears scrollback scroll and selection" {
  let emulator = @moui_terminal.TerminalEmulator::new(6, 2)
  emulator.feed("a\r\nb\r\nc\r\nd")
  emulator.scroll_by(2)
  emulator.begin_selection(0, 0)
  emulator.move_selection(1, 1)
  emulator.end_selection()
  assert_true(emulator.scroll_offset() > 0)
  assert_true(emulator.selected_text() != "")
  emulator.feed("\u{1b}c")
  assert_eq(emulator.scroll_offset(), 0)
  assert_eq(emulator.selected_text(), "")
  assert_eq(emulator.screen().total_lines(), 2)
}

///|
test "DECSCUSR maps cursor shapes and survives alternate screen switches" {
  let emulator = @moui_terminal.TerminalEmulator::new(10, 2)
  assert_eq(
    emulator.screen().cursor_style(),
    @moui_terminal.TermCursorStyle::Block,
  )
  emulator.feed("\u{1b}[4 q")
  assert_eq(
    emulator.screen().cursor_style(),
    @moui_terminal.TermCursorStyle::Underline,
  )
  // 备用屏继承终端级光标偏好,屏内改形状在回到主屏后保留。
  emulator.feed("\u{1b}[?1049h")
  assert_eq(
    emulator.screen().cursor_style(),
    @moui_terminal.TermCursorStyle::Underline,
  )
  emulator.feed("\u{1b}[6 q")
  assert_eq(
    emulator.screen().cursor_style(),
    @moui_terminal.TermCursorStyle::Bar,
  )
  emulator.feed("\u{1b}[?1049l")
  assert_eq(
    emulator.screen().cursor_style(),
    @moui_terminal.TermCursorStyle::Bar,
  )
  // 省略参数(0)回到默认方块;RIS 也回到默认。
  emulator.feed("\u{1b}[ q")
  assert_eq(
    emulator.screen().cursor_style(),
    @moui_terminal.TermCursorStyle::Block,
  )
  emulator.feed("\u{1b}[4 q\u{1b}c")
  assert_eq(
    emulator.screen().cursor_style(),
    @moui_terminal.TermCursorStyle::Block,
  )
}
