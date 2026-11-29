///|
/// Renderer-independent VT parser, terminal emulator and text selection.
/// VT parser states. The parser writes directly into a cell screen so the
/// renderer can keep cursor movement, colors, erases and scrollback faithful
/// to the shell instead of showing raw escape sequences.
#derive(Eq, Debug)
pub(all) enum TerminalParseState {
  TerminalGround
  TerminalEscape
  TerminalCsi
  TerminalOsc
  TerminalOscEscape
}

///|
pub(all) struct TerminalVtParser {
  mut screen : TermScreen
  mut state : TerminalParseState
  mut params : Array[Int32]
  mut param_buf : String
  mut private_marker : Bool
  mut osc_bytes : Array[Byte]
  mut utf8_buf : Array[Byte]
  mut utf8_need : Int32
  mut ignore_next : Bool
  mut saved_screen : TermScreen?
  mut screen_epoch : Int32
  mut application_cursor : Bool
  mut bracketed_paste : Bool
  mut secondary_marker : Bool
  mut csi_intermediate : Int32
  mut responses : String
}

///|
pub fn TerminalVtParser::new(screen : TermScreen) -> TerminalVtParser {
  {
    screen,
    state: TerminalGround,
    params: [],
    param_buf: "",
    private_marker: false,
    osc_bytes: [],
    utf8_buf: [],
    utf8_need: 0,
    ignore_next: false,
    saved_screen: None,
    screen_epoch: 0,
    application_cursor: false,
    bracketed_paste: false,
    secondary_marker: false,
    csi_intermediate: 0,
    responses: "",
  }
}

///|
pub fn TerminalVtParser::feed(self : TerminalVtParser, text : String) -> Unit {
  self.feed_bytes(@utf8.encode(text))
}

///|
pub fn TerminalVtParser::feed_bytes(
  self : TerminalVtParser,
  bytes : Bytes,
) -> Unit {
  for i in 0..<bytes.length() {
    self.advance(bytes[i])
  }
}

///|
fn TerminalVtParser::advance(self : TerminalVtParser, byte : Byte) -> Unit {
  match self.state {
    TerminalGround => self.ground(byte)
    TerminalEscape => self.escape(byte)
    TerminalCsi => self.csi(byte)
    TerminalOsc => self.osc(byte)
    TerminalOscEscape =>
      if byte.to_int() == 0x5C {
        self.osc_finish()
        self.state = TerminalGround
      } else {
        self.state = TerminalGround
      }
  }
}

///|
fn TerminalVtParser::ground(self : TerminalVtParser, byte : Byte) -> Unit {
  if self.ignore_next {
    self.ignore_next = false
    return
  }
  let value = byte.to_int()
  if value == 0x1B {
    self.discard_utf8()
    self.state = TerminalEscape
  } else if value < 0x20 {
    self.discard_utf8()
    match value {
      0x07 => ()
      0x08 => self.screen.backspace()
      0x09 => self.screen.tab()
      0x0A | 0x0B | 0x0C => self.screen.linefeed()
      0x0D => self.screen.carriage_return()
      _ => ()
    }
  } else if value < 0x80 {
    self.screen.print_char(decode_utf8(Bytes::from_array([byte])), 1)
  } else {
    if !self.utf8_buf.is_empty() && utf8_sequence_length(byte) != 1 {
      self.discard_utf8()
    }
    self.utf8_push(byte)
  }
}

///|
fn TerminalVtParser::discard_utf8(self : TerminalVtParser) -> Unit {
  if !self.utf8_buf.is_empty() {
    self.utf8_buf = []
    self.utf8_need = 0
  }
}

///|
fn utf8_sequence_length(byte : Byte) -> Int32 {
  let value = byte.to_int()
  if value >= 0xC2 && value <= 0xDF {
    2
  } else if value >= 0xE0 && value <= 0xEF {
    3
  } else if value >= 0xF0 && value <= 0xF4 {
    4
  } else {
    1
  }
}

///|
fn TerminalVtParser::utf8_push(self : TerminalVtParser, byte : Byte) -> Unit {
  if self.utf8_buf.is_empty() {
    let need = utf8_sequence_length(byte)
    if need == 1 {
      return
    }
    self.utf8_need = need
  }
  self.utf8_buf.push(byte)
  if self.utf8_buf.length() == self.utf8_need {
    let ch = decode_utf8(Bytes::from_array(self.utf8_buf))
    self.utf8_buf = []
    self.utf8_need = 0
    if ch.length() > 0 {
      self.screen.print_char(ch, unicode_width(ch))
    }
  }
}

///|
fn TerminalVtParser::escape(self : TerminalVtParser, byte : Byte) -> Unit {
  let value = byte.to_int()
  match value {
    0x5B => {
      self.params = []
      self.param_buf = ""
      self.private_marker = false
      self.secondary_marker = false
      self.csi_intermediate = 0
      self.state = TerminalCsi
    }
    0x5D => {
      self.osc_bytes = []
      self.state = TerminalOsc
    }
    0x37 => self.screen.save_cursor()
    0x38 => self.screen.restore_cursor()
    0x63 => {
      self.screen.reset()
      // RIS 清掉回看与选择:借 screen_epoch 让 feed 侧走统一的重置路径。
      self.screen_epoch = self.screen_epoch + 1
      self.application_cursor = false
      self.bracketed_paste = false
    }
    0x44 => self.screen.linefeed()
    0x45 => {
      self.screen.carriage_return()
      self.screen.linefeed()
    }
    0x4D => self.screen.reverse_index()
    0x3D | 0x3E => ()
    0x28 | 0x29 | 0x2A | 0x2B => self.ignore_next = true
    _ => ()
  }
  if value != 0x5B && value != 0x5D {
    self.state = TerminalGround
  }
}

///|
fn TerminalVtParser::push_param(self : TerminalVtParser) -> Unit {
  let value = if self.param_buf.is_empty() {
    0
  } else {
    parse_decimal(self.param_buf)
  }
  if self.params.length() < 64 {
    self.params.push(value)
  }
  self.param_buf = ""
}

///|
fn TerminalVtParser::param0(self : TerminalVtParser, default : Int32) -> Int32 {
  if self.params.length() > 0 {
    let value = self.params[0]
    if value == 0 {
      default
    } else {
      value
    }
  } else {
    default
  }
}

///|
fn TerminalVtParser::csi(self : TerminalVtParser, byte : Byte) -> Unit {
  let value = byte.to_int()
  if value >= 0x30 && value <= 0x39 {
    if self.param_buf.length() < 32 {
      self.param_buf = self.param_buf + decode_utf8(Bytes::from_array([byte]))
    }
  } else if value == 0x3B {
    self.push_param()
  } else if value == 0x3F {
    self.private_marker = true
  } else if value == 0x3E {
    self.secondary_marker = true
  } else if value >= 0x20 && value <= 0x2F {
    // 中间字节:目前只有 DECSCUSR 的 `SP q` 消费它,其余序列按最近一个中间字节处理。
    self.csi_intermediate = value
  } else if value >= 0x40 && value <= 0x7E {
    self.push_param()
    self.dispatch(value)
    self.state = TerminalGround
  } else if value == 0x1B {
    self.state = TerminalEscape
  } else {
    self.state = TerminalGround
  }
}

///|
fn TerminalVtParser::dispatch(
  self : TerminalVtParser,
  final_byte : Int32,
) -> Unit {
  let screen = self.screen
  match final_byte {
    0x41 => screen.cursor_up(self.param0(1))
    0x42 => screen.cursor_down(self.param0(1))
    0x43 => screen.cursor_right(self.param0(1))
    0x44 => screen.cursor_left(self.param0(1))
    0x45 => {
      screen.cursor_down(self.param0(1))
      screen.carriage_return()
    }
    0x46 => {
      screen.cursor_up(self.param0(1))
      screen.carriage_return()
    }
    0x47 => screen.cursor_column(self.param0(1))
    0x48 | 0x66 => {
      let row = self.param0(1)
      let col = if self.params.length() > 1 { self.params[1] } else { 1 }
      screen.cursor_position(row, col)
    }
    0x64 => screen.cursor_line(self.param0(1))
    0x4A => screen.erase_in_display(self.param0(0))
    0x4B => screen.erase_in_line(self.param0(0))
    0x4C => screen.insert_lines(self.param0(1))
    0x4D => screen.delete_lines(self.param0(1))
    0x50 => screen.delete_chars(self.param0(1))
    0x40 => screen.insert_chars(self.param0(1))
    0x58 => screen.erase_chars(self.param0(1))
    0x53 => screen.scroll_up(self.param0(1))
    0x54 => screen.scroll_down(self.param0(1))
    0x72 => {
      let top = self.param0(1)
      let bottom = if self.params.length() > 1 {
        let value = self.params[1]
        if value == 0 {
          screen.rows()
        } else {
          value
        }
      } else {
        screen.rows()
      }
      screen.set_scroll_region(top, bottom)
    }
    0x6D => self.sgr()
    0x71 =>
      if self.csi_intermediate == 0x20 {
        // DECSCUSR `CSI Ps SP q`:0/1/2 方块、3/4 下划线、5/6 竖线。
        // 闪烁变体(1/3/5)按稳定形状落地——域模型不驱动重绘时钟。
        let ps = self.param0(0)
        if ps <= 2 {
          screen.set_cursor_style(TermCursorStyle::Block)
        } else if ps == 3 || ps == 4 {
          screen.set_cursor_style(TermCursorStyle::Underline)
        } else if ps == 5 || ps == 6 {
          screen.set_cursor_style(TermCursorStyle::Bar)
        }
      }
    0x68 | 0x6C =>
      if self.private_marker {
        let value = self.param0(0)
        let enabled = final_byte == 0x68
        if value == 1 {
          self.application_cursor = enabled
        } else if value == 7 {
          screen.set_auto_wrap(final_byte == 0x68)
        } else if value == 25 {
          screen.set_cursor_visible(final_byte == 0x68)
        } else if value == 47 || value == 1047 || value == 1049 {
          self.set_alternate_screen(enabled)
        } else if value == 2004 {
          self.bracketed_paste = enabled
        }
      }
    0x63 =>
      if self.secondary_marker {
        self.responses = self.responses + "\u{1b}[>0;95;0c"
      } else if !self.private_marker {
        self.responses = self.responses + "\u{1b}[?1;2c"
      }
    0x6E =>
      if self.params.length() > 0 {
        match self.params[0] {
          5 => self.responses = self.responses + "\u{1b}[0n"
          6 => {
            let row = screen.cursor_row() + 1
            let col = screen.cursor_col() + 1
            self.responses = self.responses +
              "\u{1b}[" +
              row.to_string() +
              ";" +
              col.to_string() +
              "R"
          }
          _ => ()
        }
      }
    0x73 => screen.save_cursor()
    0x75 => screen.restore_cursor()
    _ => ()
  }
}

///|
pub fn TerminalVtParser::take_responses(self : TerminalVtParser) -> String {
  let responses = self.responses
  self.responses = ""
  responses
}

///|
fn TerminalVtParser::set_alternate_screen(
  self : TerminalVtParser,
  active : Bool,
) -> Unit {
  if active {
    if self.saved_screen is None {
      let main = self.screen
      let alternate = TermScreen::new(main.cols(), main.rows())
      alternate.set_scrollback_limit(0)
      alternate.set_title(main.title())
      // DECSCUSR 是终端级偏好,切换备用屏时随屏幕状态一起带走。
      alternate.set_cursor_style(main.cursor_style())
      self.saved_screen = Some(main)
      self.screen = alternate
      self.screen_epoch = self.screen_epoch + 1
    }
  } else {
    match self.saved_screen {
      Some(main) => {
        main.set_title(self.screen.title())
        main.set_cursor_style(self.screen.cursor_style())
        self.screen = main
        self.saved_screen = None
        self.screen_epoch = self.screen_epoch + 1
      }
      None => ()
    }
  }
}

///|
fn terminal_resize_screen_preserving_cursor(
  screen : TermScreen,
  cols : Int32,
  rows : Int32,
) -> Unit {
  let previous_rows = screen.rows()
  let cursor_row = screen.cursor_row()
  let cursor_col = screen.cursor_col()
  screen.resize(cols, rows)
  // Shrinking removes the top rows into scrollback. Move the cursor by the
  // same amount so the caret stays on the line that is being edited instead
  // of drifting onto an unrelated blank row.
  let removed_top = (previous_rows - rows).max(0)
  let next_row = (cursor_row - removed_top).clamp(min=0, max=screen.rows() - 1)
  let next_col = cursor_col.clamp(min=0, max=screen.cols() - 1)
  screen.cursor_position(next_row + 1, next_col + 1)
}

///|
fn TerminalVtParser::resize(
  self : TerminalVtParser,
  cols : Int32,
  rows : Int32,
) -> Unit {
  terminal_resize_screen_preserving_cursor(self.screen, cols, rows)
  match self.saved_screen {
    Some(main) => terminal_resize_screen_preserving_cursor(main, cols, rows)
    None => ()
  }
}

///|
fn TerminalVtParser::clear(self : TerminalVtParser) -> Unit {
  self.screen.clear_all()
  match self.saved_screen {
    Some(main) => main.clear_all()
    None => ()
  }
}

///|
fn TerminalVtParser::sgr(self : TerminalVtParser) -> Unit {
  let screen = self.screen
  let mut attrs = screen.current_attrs()
  let mut index = 0
  while index < self.params.length() {
    let param = self.params[index]
    match param {
      0 => attrs = CellAttrs::default()
      1 => attrs = attrs_with(attrs, bold=Some(true))
      2 => attrs = attrs_with(attrs, dim=Some(true))
      3 => attrs = attrs_with(attrs, italic=Some(true))
      4 => attrs = attrs_with(attrs, underline=Some(true))
      7 => attrs = attrs_with(attrs, reverse=Some(true))
      21 => attrs = attrs_with(attrs, underline=Some(true))
      22 => attrs = attrs_with(attrs, bold=Some(false), dim=Some(false))
      23 => attrs = attrs_with(attrs, italic=Some(false))
      24 => attrs = attrs_with(attrs, underline=Some(false))
      27 => attrs = attrs_with(attrs, reverse=Some(false))
      30..<=37 =>
        attrs = attrs_with(attrs, fg=Some(TermColor::Indexed(param - 30)))
      38 =>
        if index + 1 < self.params.length() &&
          self.params[index + 1] == 5 &&
          index + 2 < self.params.length() {
          attrs = attrs_with(
            attrs,
            fg=Some(TermColor::Indexed(self.params[index + 2])),
          )
          index = index + 2
        } else if index + 1 < self.params.length() &&
          self.params[index + 1] == 2 &&
          index + 4 < self.params.length() {
          attrs = attrs_with(
            attrs,
            fg=Some(
              TermColor::Rgb(
                self.params[index + 2],
                self.params[index + 3],
                self.params[index + 4],
              ),
            ),
          )
          index = index + 4
        }
      39 => attrs = attrs_with(attrs, fg=Some(TermColor::Default))
      40..<=47 =>
        attrs = attrs_with(attrs, bg=Some(TermColor::Indexed(param - 40)))
      48 =>
        if index + 1 < self.params.length() &&
          self.params[index + 1] == 5 &&
          index + 2 < self.params.length() {
          attrs = attrs_with(
            attrs,
            bg=Some(TermColor::Indexed(self.params[index + 2])),
          )
          index = index + 2
        } else if index + 1 < self.params.length() &&
          self.params[index + 1] == 2 &&
          index + 4 < self.params.length() {
          attrs = attrs_with(
            attrs,
            bg=Some(
              TermColor::Rgb(
                self.params[index + 2],
                self.params[index + 3],
                self.params[index + 4],
              ),
            ),
          )
          index = index + 4
        }
      49 => attrs = attrs_with(attrs, bg=Some(TermColor::Default))
      90..<=97 =>
        attrs = attrs_with(attrs, fg=Some(TermColor::Indexed(param - 90 + 8)))
      100..<=107 =>
        attrs = attrs_with(attrs, bg=Some(TermColor::Indexed(param - 100 + 8)))
      _ => ()
    }
    index = index + 1
  }
  screen.set_current_attrs(attrs)
}

///|
fn TerminalVtParser::osc(self : TerminalVtParser, byte : Byte) -> Unit {
  if byte.to_int() == 0x07 {
    self.osc_finish()
    self.state = TerminalGround
  } else if byte.to_int() == 0x1B {
    self.state = TerminalOscEscape
  } else if self.osc_bytes.length() < 8192 {
    self.osc_bytes.push(byte)
  }
}

///|
fn TerminalVtParser::osc_finish(self : TerminalVtParser) -> Unit {
  let osc = decode_utf8(Bytes::from_array(self.osc_bytes))
  let parts = osc.split(";").to_array()
  if parts.length() >= 2 && (parts[0] == "0" || parts[0] == "2") {
    let mut title = parts[1].to_owned()
    for i in 2..<parts.length() {
      title = title + ";" + parts[i].to_owned()
    }
    self.screen.set_title(title)
  }
  self.osc_bytes = []
}

///|
fn decode_utf8(bytes : Bytes) -> String {
  @utf8.decode_lossy(bytes.exact_view())
}

///|
fn parse_decimal(text : String) -> Int32 {
  let mut value = 0
  for i in 0..<text.length() {
    let digit = text[i].to_int() - '0'.to_int()
    if digit < 0 || digit > 9 {
      return value
    }
    if value > 1000000 {
      return value
    }
    value = value * 10 + digit
  }
  value
}

///|
/// Terminal text selection, in global screen-cell coordinates. The active
/// endpoint may be before the anchor; normalization keeps rendering and copy
/// independent of drag direction.
pub(all) struct TerminalSelection {
  anchor_row : Int32
  anchor_col : Int32
  active_row : Int32
  active_col : Int32
}

///|
pub fn TerminalSelection::new(
  anchor_row : Int32,
  anchor_col : Int32,
  active_row : Int32,
  active_col : Int32,
) -> TerminalSelection {
  { anchor_row, anchor_col, active_row, active_col, }
}

///|
pub fn TerminalSelection::normalized(
  self : TerminalSelection,
) -> (Int32, Int32, Int32, Int32) {
  let top = self.anchor_row.min(self.active_row)
  let bottom = self.anchor_row.max(self.active_row)
  let left = if self.anchor_row < self.active_row {
    self.anchor_col
  } else if self.anchor_row > self.active_row {
    self.active_col
  } else {
    self.anchor_col.min(self.active_col)
  }
  let right = if self.anchor_row < self.active_row {
    self.active_col
  } else if self.anchor_row > self.active_row {
    self.anchor_col
  } else {
    self.anchor_col.max(self.active_col)
  }
  (top, left, bottom, right)
}

///|
pub fn TerminalSelection::col_range_at(
  self : TerminalSelection,
  row : Int32,
) -> (Int32, Int32)? {
  let (top, left, bottom, right) = self.normalized()
  if row < top || row > bottom {
    return None
  }
  let start = if row == top { left } else { 0 }
  let end = if row == bottom { right + 1 } else { 2147483647 }
  Some((start, end))
}

///|
/// Owns the terminal viewport and read-navigation state. The raw transcript
/// and protocol cursor remain in the application model; this object is the
/// faithful terminal viewport used by the screen renderer.
pub(all) struct TerminalEmulator {
  priv parser : TerminalVtParser
  priv mut scroll_offset : Int32
  priv mut selection : TerminalSelection?
  priv mut selection_dragging : Bool
  priv mut selection_anchor : (Int32, Int32)?
}

///|
pub fn TerminalEmulator::new(cols : Int32, rows : Int32) -> TerminalEmulator {
  let cols = cols.max(1)
  let rows = rows.max(1)
  let screen = TermScreen::new(cols, rows)
  screen.set_scrollback_limit(5000)
  {
    parser: TerminalVtParser::new(screen),
    scroll_offset: 0,
    selection: None,
    selection_dragging: false,
    selection_anchor: None,
  }
}

///|
pub fn TerminalEmulator::screen(self : TerminalEmulator) -> TermScreen {
  self.parser.screen
}

///|
pub fn TerminalEmulator::scroll_offset(self : TerminalEmulator) -> Int32 {
  self.scroll_offset
}

///|
pub fn TerminalEmulator::selection(
  self : TerminalEmulator,
) -> TerminalSelection? {
  self.selection
}

///|
pub fn TerminalEmulator::selection_dragging(self : TerminalEmulator) -> Bool {
  self.selection_dragging
}

///|
pub fn TerminalEmulator::take_responses(self : TerminalEmulator) -> String {
  self.parser.take_responses()
}

///|
pub fn TerminalEmulator::application_cursor_mode(
  self : TerminalEmulator,
) -> Bool {
  self.parser.application_cursor
}

///|
pub fn TerminalEmulator::bracketed_paste_mode(self : TerminalEmulator) -> Bool {
  self.parser.bracketed_paste
}

///|
pub fn TerminalEmulator::feed(self : TerminalEmulator, text : String) -> Unit {
  let previous_total = self.parser.screen.total_lines()
  let previous_offset = self.scroll_offset
  let previous_epoch = self.parser.screen_epoch
  self.parser.feed(text)
  if self.parser.screen_epoch != previous_epoch {
    self.scroll_offset = 0
    self.selection = None
    self.selection_dragging = false
    self.selection_anchor = None
    return
  }
  if previous_offset > 0 {
    let added = (self.parser.screen.total_lines() - previous_total).max(0)
    self.scroll_offset = previous_offset + added
  }
  self.clamp_scroll()
}

///|
pub fn TerminalEmulator::feed_bytes(
  self : TerminalEmulator,
  bytes : Bytes,
) -> Unit {
  let previous_total = self.parser.screen.total_lines()
  let previous_offset = self.scroll_offset
  let previous_epoch = self.parser.screen_epoch
  self.parser.feed_bytes(bytes)
  if self.parser.screen_epoch != previous_epoch {
    self.scroll_offset = 0
    self.selection = None
    self.selection_dragging = false
    self.selection_anchor = None
    return
  }
  if previous_offset > 0 {
    let added = (self.parser.screen.total_lines() - previous_total).max(0)
    self.scroll_offset = previous_offset + added
  }
  self.clamp_scroll()
}

///|
pub fn TerminalEmulator::resize(
  self : TerminalEmulator,
  cols : Int32,
  rows : Int32,
) -> Unit {
  self.parser.resize(cols.max(1), rows.max(1))
  self.clamp_scroll()
  self.selection = None
  self.selection_dragging = false
  self.selection_anchor = None
}

///|
pub fn TerminalEmulator::clear(self : TerminalEmulator) -> Unit {
  self.parser.clear()
  self.scroll_offset = 0
  self.selection = None
  self.selection_dragging = false
  self.selection_anchor = None
}

///|
pub fn TerminalEmulator::scroll_max(self : TerminalEmulator) -> Int32 {
  (self.parser.screen.total_lines() - self.parser.screen.rows()).max(0)
}

///|
fn TerminalEmulator::clamp_scroll(self : TerminalEmulator) -> Unit {
  let max = self.scroll_max()
  if self.scroll_offset > max {
    self.scroll_offset = max
  }
  if self.scroll_offset < 0 {
    self.scroll_offset = 0
  }
}

///|
pub fn TerminalEmulator::scroll_by(
  self : TerminalEmulator,
  delta : Int32,
) -> Unit {
  self.scroll_offset = (self.scroll_offset + delta).clamp(
    min=0,
    max=self.scroll_max(),
  )
}

///|
pub fn TerminalEmulator::scroll_to_bottom(self : TerminalEmulator) -> Unit {
  self.scroll_offset = 0
}

///|
pub fn TerminalEmulator::begin_selection(
  self : TerminalEmulator,
  row : Int32,
  col : Int32,
) -> Unit {
  self.selection = None
  self.selection_dragging = true
  self.selection_anchor = Some((row, col))
}

///|
pub fn TerminalEmulator::move_selection(
  self : TerminalEmulator,
  row : Int32,
  col : Int32,
) -> Unit {
  if self.selection_dragging {
    match self.selection_anchor {
      Some((anchor_row, anchor_col)) =>
        self.selection = Some(
          TerminalSelection::new(anchor_row, anchor_col, row, col),
        )
      None => self.selection = None
    }
  }
}

///|
pub fn TerminalEmulator::end_selection(self : TerminalEmulator) -> Unit {
  self.selection_dragging = false
  self.selection_anchor = None
  match self.selection {
    Some(selection) =>
      if selection.anchor_row == selection.active_row &&
        selection.anchor_col == selection.active_col {
        self.selection = None
      }
    None => ()
  }
}

///|
pub fn TerminalEmulator::clear_selection(self : TerminalEmulator) -> Unit {
  self.selection = None
  self.selection_dragging = false
  self.selection_anchor = None
}

///|
pub fn TerminalEmulator::select_all(self : TerminalEmulator) -> Unit {
  let screen = self.parser.screen
  let last_row = (screen.total_lines() - 1).max(0)
  let last_col = (screen.cols() - 1).max(0)
  self.selection = Some(TerminalSelection::new(0, 0, last_row, last_col))
  self.selection_dragging = false
  self.selection_anchor = None
}

///|
pub fn TerminalEmulator::select_range(
  self : TerminalEmulator,
  anchor_row : Int32,
  anchor_col : Int32,
  active_row : Int32,
  active_col : Int32,
) -> Unit {
  self.selection = Some(
    TerminalSelection::new(anchor_row, anchor_col, active_row, active_col),
  )
  self.selection_dragging = false
  self.selection_anchor = None
}

///|
fn terminal_col_after_text_index(row : TermRow, index : Int32) -> Int32 {
  let mut chars = 0
  let mut col = 0
  for cell in row.cells {
    if chars >= index {
      break
    }
    if cell.width > 0 {
      chars = chars + cell.ch.char_length()
      col = col + cell.width
    }
  }
  col
}

///|
fn terminal_text_index_at_col(row : TermRow, col : Int32) -> Int32 {
  let mut chars = 0
  let mut cell_col = 0
  for cell in row.cells {
    if cell.width == 0 {
      continue
    }
    if cell_col + cell.width > col {
      break
    }
    chars = chars + cell.ch.char_length()
    cell_col = cell_col + cell.width
  }
  chars
}

///|
/// The word a double-click selects on one terminal row, in screen-cell
/// columns. Word boundaries come from the shared text editing rules so ASCII
/// identifiers, URLs and CJK runs behave like the other MoUI text surfaces.
pub fn TerminalEmulator::word_range_at(
  self : TerminalEmulator,
  row : Int32,
  col : Int32,
) -> (Int32, Int32)? {
  let screen = self.parser.screen
  if row < 0 || row >= screen.total_lines() || col < 0 {
    return None
  }
  let line = screen.line_at(row)
  let text = line.text()
  if text == "" {
    return None
  }
  let index = terminal_text_index_at_col(line, col)
  if index >= text.char_length() {
    return None
  }
  let range = text_word_range_at(text, index)
  if range.start == range.end {
    return None
  }
  let start_col = terminal_col_after_text_index(line, range.start)
  let end_col = terminal_col_after_text_index(line, range.end) - 1
  Some((start_col, end_col.max(start_col)))
}

///|
/// The visible text of one terminal row, without its trailing blank cells.
pub fn TerminalEmulator::line_range_at(
  self : TerminalEmulator,
  row : Int32,
) -> (Int32, Int32)? {
  let screen = self.parser.screen
  if row < 0 || row >= screen.total_lines() {
    return None
  }
  let line = screen.line_at(row)
  let text = line.text()
  if text == "" {
    return None
  }
  let end_col = terminal_col_after_text_index(line, text.char_length()) - 1
  Some((0, end_col.max(0)))
}

///|
pub fn TerminalEmulator::selected_text(self : TerminalEmulator) -> String {
  match self.selection {
    None => ""
    Some(selection) => {
      let screen = self.parser.screen
      let (top, _, bottom, _) = selection.normalized()
      let lines : Array[String] = []
      for row in top..<(bottom + 1) {
        if row < 0 || row >= screen.total_lines() {
          continue
        }
        lines.push(
          terminal_selection_line_text(screen.line_at(row), selection, row),
        )
      }
      // A select-all selection reaches the empty tail of the visible screen.
      // Copying those unused rows as blank lines would make every copy much
      // larger than the shell text the owner actually selected.
      let mut line_count = lines.length()
      while line_count > 0 && lines[line_count - 1] == "" {
        line_count = line_count - 1
      }
      let mut output = ""
      for index in 0..<line_count {
        if index > 0 {
          output = output + "\n"
        }
        output = output + lines[index]
      }
      output
    }
  }
}

///|
fn terminal_selection_line_text(
  row : TermRow,
  selection : TerminalSelection,
  row_index : Int32,
) -> String {
  let (start, end) = match selection.col_range_at(row_index) {
    Some(range) => range
    None => return ""
  }
  let mut text = ""
  let mut col = 0
  for cell in row.cells {
    if cell.width == 0 {
      continue
    }
    if col >= end {
      break
    }
    // Select the whole wide glyph when any part of its two-cell span is in
    // the selection, matching the painted highlight instead of slicing a
    // CJK/emoji character in half.
    if col + cell.width > start {
      text = text + cell.ch
    }
    col = col + cell.width
  }
  trim_trailing_spaces(text)
}
