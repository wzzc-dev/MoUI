///|
/// 终端应用模型:终端模拟器(屏幕/解析/回看/选择)+ 主题偏好。
/// 终端域状态全部由 `@terminal.TerminalEmulator` 持有,app 只做消息映射。
///
/// 单元格宽度不放在 Model 里:它必须跟随主题(字号/字体)的当前值,
/// 由组合根在构建视图时实测并传入(`mono_cell_width`),避免主题切换后
/// 沿用启动时的冻结宽度。
pub(all) struct Model {
  emulator : @terminal.TerminalEmulator
  mut theme_pref : ThemePreference
}

///|
pub(all) enum Msg {
  Feed(Bytes)
  Resize(Int32, Int32)
  WriteInput(String)
  ScrollBy(Int32)
  SetTheme(ThemePreference)
  SelectionBegin(Int32, Int32)
  SelectionMove(Int32, Int32)
  SelectionEnd
  Copy
}

///|
pub fn Model::new(cols : Int32, rows : Int32) -> Model {
  { emulator: @terminal.TerminalEmulator::new(cols, rows), theme_pref: System, }
}

///|
pub fn Model::screen(self : Model) -> @terminal.TermScreen {
  self.emulator.screen()
}

///|
pub fn Model::scroll_offset(self : Model) -> Int32 {
  self.emulator.scroll_offset()
}

///|
pub fn Model::theme_pref(self : Model) -> ThemePreference {
  self.theme_pref
}

///|
pub fn Model::selection(self : Model) -> @terminal.TerminalSelection? {
  self.emulator.selection()
}

///|
/// 选中文本(宿主复制用)。
pub fn Model::selected_text(self : Model) -> String {
  self.emulator.selected_text()
}

///|
pub fn update(model : Model, msg : Msg) -> Model {
  match msg {
    Feed(bytes) => {
      model.emulator.feed_bytes(bytes)
      model
    }
    Resize(cols, rows) => {
      model.emulator.resize(cols, rows)
      model
    }
    WriteInput(_) => {
      // 输入时回到最新输出(滚动回底部)
      model.emulator.scroll_to_bottom()
      model
    }
    ScrollBy(delta) => {
      model.emulator.scroll_by(delta)
      model
    }
    SetTheme(pref) => {
      model.theme_pref = pref
      model
    }
    SelectionBegin(row, col) => {
      model.emulator.begin_selection(row, col)
      model
    }
    SelectionMove(row, col) => {
      model.emulator.move_selection(row, col)
      model
    }
    SelectionEnd => {
      model.emulator.end_selection()
      model
    }
    Copy => model // 复制动作由宿主(平台)处理,app 只提供 selected_text
  }
}

///|
/// 组合根在构建视图时传入当前主题的实测单元格宽度:主题(字号/字体)一变,
/// 文本、光标覆盖层和选择命中就一起换网格,不会沿用冻结值。
pub fn view(model : Model, cell_width~ : Double) -> @moui.View[Msg] {
  let theme = theme_for_pref(model.theme_pref)
  terminal_view(
    model.emulator.screen(),
    theme,
    scroll_offset=model.emulator.scroll_offset(),
    selection=model.emulator.selection(),
    cell_width~,
  )
}
