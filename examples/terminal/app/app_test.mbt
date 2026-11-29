///|
test "scroll offset clamps to scrollback" {
  let m = @app.Model::new(4, 2)
  // 制造回看:写 3 行到 2 行屏幕
  let m = @app.update(m, Feed(@utf8.encode("a\r\nb\r\nc\r\nd\r\ne\r\nf")))
  inspect(m.screen().total_lines(), content="6")
  // 最大偏移 = total - rows = 4
  let m = @app.update(m, ScrollBy(10))
  inspect(m.scroll_offset(), content="4")
  let m = @app.update(m, ScrollBy(-100))
  inspect(m.scroll_offset(), content="0")
  let m = @app.update(m, ScrollBy(2))
  inspect(m.scroll_offset(), content="2")
}

///|
test "write input resets scroll to bottom" {
  let m = @app.Model::new(4, 2)
  let m = @app.update(m, Feed(@utf8.encode("a\r\nb\r\nc")))
  let m = @app.update(m, ScrollBy(1))
  inspect(m.scroll_offset(), content="1")
  let m = @app.update(m, WriteInput("ls"))
  inspect(m.scroll_offset(), content="0")
}

///|
test "feed keeps scroll position" {
  let m = @app.Model::new(4, 2)
  let m = @app.update(m, Feed(@utf8.encode("a\r\nb\r\nc")))
  // 第 3 行进回看:total=3,max offset=1
  let m = @app.update(m, ScrollBy(1))
  inspect(m.scroll_offset(), content="1")
  let m = @app.update(m, Feed(@utf8.encode("d")))
  inspect(m.scroll_offset(), content="1")
  inspect(m.screen().total_lines(), content="3")
}

///|
test "scroll offset re-clamped when scrollback shrinks" {
  let m = @app.Model::new(4, 2)
  let m = @app.update(m, Feed(@utf8.encode("a\r\nb\r\nc\r\nd\r\ne")))
  let m = @app.update(m, ScrollBy(10)) // 最大偏移 3
  inspect(m.scroll_offset(), content="3")
  // ESC c(RIS)清空回看与屏幕:偏移必须收敛,不能留下越界值
  let m = @app.update(m, Feed(@utf8.encode("\u{1b}c")))
  inspect(m.scroll_offset(), content="0")
  inspect(m.screen().total_lines(), content="2")
}

///|
test "cell metrics follow theme mono size" {
  let theme = @moui.Theme::neutral()
  // `cell_width` 只是无法实测时的 0.6em 兜底:行高 1.25em → 20px。
  // 真正的渲染网格由宿主文本系统的实测 advance 决定(`mono_cell_width`),
  // 因为字体 advance 会被量化到整像素(本机 mono 16px 实测 10px/字)。
  inspect(@app.cell_width(theme), content="9.6")
  inspect(@app.cell_height(theme), content="20")
  // 兜底估算也跟随字号缩放,度量不是魔法常量
  let t2 = theme.with_typography({
    ..theme.typography,
    body: @core.FontSpec::new(size=14.0, weight=400),
  })
  inspect(@app.cell_width(t2), content="8.4")
  inspect(@app.cell_height(t2), content="17.5")
}

///|
test "terminal colors follow theme" {
  // 面板背景跟随主题 palette(深色主题=黑底,浅色主题=白底)
  let light = @app.theme_for_pref(Light)
  inspect(
    @app.terminal_background(light) == light.palette.background,
    content="true",
  )
  let dark = @app.theme_for_pref(Dark)
  inspect(
    @app.terminal_background(dark) == dark.palette.background,
    content="true",
  )
  // 默认前景跟随主题前景色(与面板底色保持对比)
  inspect(
    @app.term_color_to_core(@terminal.TermColor::Default, light) ==
    light.palette.foreground,
    content="true",
  )
  inspect(
    @app.term_color_to_core(@terminal.TermColor::Default, dark) ==
    dark.palette.foreground,
    content="true",
  )
  // ANSI 16 色/256 色/RGB 色板固定,不随主题变化
  inspect(
    @app.term_color_to_core(@terminal.TermColor::Indexed(1), dark) ==
    @graphics.Color::rgba(r=0.80, g=0.0, b=0.0),
    content="true",
  )
  inspect(
    @app.term_color_to_core(@terminal.TermColor::Rgb(0, 128, 255), dark) ==
    @graphics.Color::rgba(r=0.0, g=128.0 / 255.0, b=1.0),
    content="true",
  )
}

///|
test "theme preference ids and labels" {
  inspect(@app.ThemePreference::System.id(), content="system")
  inspect(@app.ThemePreference::Light.id(), content="light")
  inspect(@app.ThemePreference::Dark.id(), content="dark")
  inspect(@app.ThemePreference::System.label(), content="System")
  inspect(@app.ThemePreference::Light.label(), content="Light")
  inspect(@app.ThemePreference::Dark.label(), content="Dark")
}

///|
test "model defaults to system theme and SetTheme updates it" {
  let model = @app.Model::new(20, 5)
  inspect(model.theme_pref.id(), content="system")
  let dark = @app.update(model, SetTheme(Dark))
  inspect(dark.theme_pref.id(), content="dark")
  let light = @app.update(dark, SetTheme(Light))
  inspect(light.theme_pref.id(), content="light")
}

///|
test "theme_for_pref resolves the matching scheme" {
  inspect(@app.theme_for_pref(Light).scheme == Light, content="true")
  inspect(@app.theme_for_pref(Dark).scheme == Dark, content="true")
}

///|

///|
test "selection normalized and column ranges" {
  let sel = @terminal.TerminalSelection::new(5, 10, 3, 2)
  let (top, left, bottom, right) = sel.normalized()
  inspect(top, content="3")
  inspect(left, content="2")
  inspect(bottom, content="5")
  inspect(right, content="10")
  // 首行从 left 开始,末行到 right(含);中间整行,区间外无范围
  let (s1, e1) = match sel.col_range_at(3) {
    Some(range) => range
    None => fail("expected range")
  }
  inspect(s1, content="2")
  inspect(e1, content="2147483647")
  let (s2, e2) = match sel.col_range_at(5) {
    Some(range) => range
    None => fail("expected range")
  }
  inspect(s2, content="0")
  inspect(e2, content="11")
  match sel.col_range_at(2) {
    Some(_) => fail("out of range row")
    None => ()
  }
}

///|
test "selection text extraction" {
  let model = @app.Model::new(20, 3)
  model.emulator.feed_bytes(@utf8.encode("hello world\r\nsecond\r\nthird"))
  // 选择第一行第 6..10 列(world)
  let m = @app.update(model, SelectionBegin(0, 6))
  let m = @app.update(m, SelectionMove(0, 10))
  let m = @app.update(m, SelectionEnd)
  inspect(m.selected_text(), content="world")
  // 跨行:第 0 行从 anchor 到行尾 + 第 1 行 0..5
  let m = @app.update(m, SelectionBegin(0, 0))
  let m = @app.update(m, SelectionMove(1, 5))
  let m = @app.update(m, SelectionEnd)
  inspect(m.selected_text(), content="hello world\nsecond")
  // 全选第二行
  let m = @app.update(m, SelectionBegin(1, 0))
  let m = @app.update(m, SelectionMove(1, 9))
  let m = @app.update(m, SelectionEnd)
  inspect(m.selected_text(), content="second")
  // 无选择
  inspect(@app.Model::new(20, 3).selected_text(), content="")
}

///|
test "selection messages update model" {
  let model = @app.Model::new(10, 3)
  let m1 = @app.update(model, SelectionBegin(2, 4))
  // 按下只记锚点,拖动后才产生区间
  inspect(m1.selection() is None, content="true")
  inspect(m1.emulator.selection_dragging(), content="true")
  let m2 = @app.update(m1, SelectionMove(5, 8))
  match m2.selection() {
    Some(sel) => {
      inspect(sel.active_row, content="5")
      inspect(sel.active_col, content="8")
      // anchor 保持
      inspect(sel.anchor_row, content="2")
    }
    None => fail("selection should exist")
  }
  // Copy 不改模型
  let m3 = @app.update(m2, Copy)
  match m3.selection() {
    Some(sel) => inspect(sel.active_col, content="8")
    None => fail("copy keeps selection")
  }
}

///|
test "selection text preserves leading spaces" {
  let model = @app.Model::new(20, 2)
  model.emulator.feed_bytes(@utf8.encode("  indented\r\n"))
  let m = @app.update(model, SelectionBegin(0, 0))
  let m = @app.update(m, SelectionMove(0, 11))
  let m = @app.update(m, SelectionEnd)
  inspect(m.selected_text(), content="  indented")
  // 行尾空格裁剪
  let model2 = @app.Model::new(20, 2)
  model2.emulator.feed_bytes(@utf8.encode("trail   \r\n"))
  let m2 = @app.update(model2, SelectionBegin(0, 0))
  let m2 = @app.update(m2, SelectionMove(0, 9))
  let m2 = @app.update(m2, SelectionEnd)
  inspect(m2.selected_text(), content="trail")
}

///|
test "wide characters in selection text" {
  let model = @app.Model::new(12, 2)
  // "中" 占 2 列
  model.emulator.feed_bytes(@utf8.encode("ab中c\r\n"))
  let m = @app.update(model, SelectionBegin(0, 0))
  let m = @app.update(m, SelectionMove(0, 11))
  let m = @app.update(m, SelectionEnd)
  inspect(m.selected_text(), content="ab中c")
  // 选中第 2..3 列(中)
  let m = @app.update(m, SelectionBegin(0, 2))
  let m = @app.update(m, SelectionMove(0, 3))
  let m = @app.update(m, SelectionEnd)
  inspect(m.selected_text(), content="中")
}
