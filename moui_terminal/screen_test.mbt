///|
test "terminal screen prints wide glyphs and marks dirty rows" {
  let screen = @moui_terminal.TermScreen::new(6, 2)
  screen.print_char("a", 1)
  screen.print_char("中", 2)
  screen.print_char("b", 1)
  inspect(screen.line_at(0).text(), content="a中b")
  inspect(screen.cursor_col(), content="4")
  inspect(screen.line_at(0).cells[2].width, content="0")
  let damage = screen.take_damage()
  inspect(damage.full, content="false")
  assert_eq(damage.rows, [0])
}

///|
test "terminal row runs merge identical attributes" {
  let screen = @moui_terminal.TermScreen::new(8, 1)
  let red = @moui_terminal.attrs_with_fg(
    @moui_terminal.CellAttrs::default(),
    @moui_terminal.TermColor::Indexed(1),
  )
  screen.set_current_attrs(red)
  screen.print_char("h", 1)
  screen.print_char("i", 1)
  screen.set_current_attrs(@moui_terminal.CellAttrs::default())
  screen.print_char(" ", 1)
  screen.print_char("x", 1)
  let runs = screen.line_at(0).runs()
  inspect(runs.length(), content="2")
  inspect(runs[0].0, content="hi")
  assert_eq(runs[0].2.fg, @moui_terminal.TermColor::Indexed(1))
  inspect(runs[1].0, content=" x")
}

///|
test "terminal scrollback and resize stay coherent" {
  let screen = @moui_terminal.TermScreen::new(4, 2)
  screen.print_char("a", 1)
  screen.carriage_return()
  screen.linefeed()
  screen.print_char("b", 1)
  screen.carriage_return()
  screen.linefeed()
  screen.print_char("c", 1)
  inspect(screen.total_lines(), content="3")
  screen.resize(6, 1)
  inspect(screen.cols(), content="6")
  inspect(screen.rows(), content="1")
  inspect(screen.line_at(0).text(), content="a")
  inspect(screen.line_at(1).text(), content="b")
  inspect(screen.line_at(2).text(), content="c")
}

///|
test "word boundaries keep ascii words, urls and cjk glyphs selectable" {
  let ascii = @moui_terminal.text_word_range_at("hello world", 2)
  inspect(ascii.start, content="0")
  inspect(ascii.end, content="5")
  let url = @moui_terminal.text_word_range_at("https://example.com/path", 9)
  inspect(url.start, content="8")
  inspect(url.end, content="15")
  let cjk = @moui_terminal.text_word_range_at("你好世界", 1)
  inspect(cjk.start, content="1")
  inspect(cjk.end, content="2")
}
