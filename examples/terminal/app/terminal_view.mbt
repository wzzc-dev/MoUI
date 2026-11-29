///|
/// 终端渲染:屏幕行 → 等宽文本行,按颜色 run 分段着色。
/// 不引入自定义 ViewNode,全部由现有 views(text/mono/foreground)组合。

///|
/// ANSI 16 色标准调色板(dark 变体)。
fn ansi_base16() -> Array[@graphics.Color] {
  [
    @graphics.Color::rgba(r=0.0, g=0.0, b=0.0), // 0 black
    @graphics.Color::rgba(r=0.80, g=0.0, b=0.0), // 1 red
    @graphics.Color::rgba(r=0.0, g=0.80, b=0.0), // 2 green
    @graphics.Color::rgba(r=0.80, g=0.80, b=0.0), // 3 yellow
    @graphics.Color::rgba(r=0.0, g=0.0, b=0.93), // 4 blue
    @graphics.Color::rgba(r=0.80, g=0.0, b=0.80), // 5 magenta
    @graphics.Color::rgba(r=0.0, g=0.80, b=0.80), // 6 cyan
    @graphics.Color::rgba(r=0.90, g=0.90, b=0.90), // 7 white
    @graphics.Color::rgba(r=0.50, g=0.50, b=0.50), // 8 bright black
    @graphics.Color::rgba(r=1.0, g=0.0, b=0.0), // 9
    @graphics.Color::rgba(r=0.0, g=1.0, b=0.0), // 10
    @graphics.Color::rgba(r=1.0, g=1.0, b=0.0), // 11
    @graphics.Color::rgba(r=0.36, g=0.36, b=1.0), // 12
    @graphics.Color::rgba(r=1.0, g=0.0, b=1.0), // 13
    @graphics.Color::rgba(r=0.0, g=1.0, b=1.0), // 14
    @graphics.Color::rgba(r=1.0, g=1.0, b=1.0), // 15
  ]
}

///|
/// 256 色索引 → 颜色:0-15 基础色,16-231 6×6×6 立方体,232-255 灰度。
fn ansi256_color(n : Int32) -> @graphics.Color {
  if n < 16 {
    ansi_base16()[n]
  } else if n < 232 {
    let v = n - 16
    let r = v / 36
    let g = v / 6 % 6
    let b = v % 6
    let cube = fn(c : Int32) -> Double {
      if c == 0 {
        0.0
      } else {
        (55.0 + 40.0 * c.to_double()) / 255.0
      }
    }
    @graphics.Color::rgba(r=cube(r), g=cube(g), b=cube(b))
  } else {
    let level = 8.0 + 10.0 * (n - 232).to_double()
    let v = level / 255.0
    @graphics.Color::rgba(r=v, g=v, b=v)
  }
}

///|
/// 终端面板背景:跟随主题(深色主题=黑底,浅色主题=白底)。
pub fn terminal_background(theme : @moui.Theme) -> @graphics.Color {
  theme.palette.background
}

///|
/// 终端默认前景:跟随主题前景色(与背景保持可读对比)。
fn terminal_foreground(theme : @moui.Theme) -> @graphics.Color {
  theme.palette.foreground
}

///|
/// @terminal.TermColor → @graphics.Color。
/// 默认前景/背景跟随主题(与面板底色保持对比);ANSI 16 色与 RGB
/// 色板固定(与其它主流终端一致,深浅主题下保持一致)。
pub fn term_color_to_core(
  color : @terminal.TermColor,
  theme : @moui.Theme,
) -> @graphics.Color {
  match color {
    @terminal.TermColor::Default => terminal_foreground(theme)
    @terminal.TermColor::Indexed(n) =>
      if n < 0 || n > 255 {
        terminal_foreground(theme)
      } else {
        ansi256_color(n)
      }
    @terminal.TermColor::Rgb(r, g, b) =>
      @graphics.Color::rgba(
        r=r.clamp(min=0, max=255).to_double() / 255.0,
        g=g.clamp(min=0, max=255).to_double() / 255.0,
        b=b.clamp(min=0, max=255).to_double() / 255.0,
      )
  }
}

///|
/// 等宽单元格宽度:等宽字体 advance 为标准 0.6em,随主题字号推导。
///
/// 不能用固定像素常量:TextRole::Mono 字号取自 theme.typography.body.size
/// (默认 16px),实际字符宽 ≈ 0.6em = 9.6px;若像旧实现那样固定 8.4
/// (14px 字号的经验值),文本绘制宽度会大于节点 frame 宽度,渲染器按
/// frame 裁剪(clip_rect),表现为行尾字符——单词的最后一个字母丢失。
pub fn cell_width(theme : @moui.Theme) -> Double {
  theme.typography.body.size * 0.6
}

///|
/// 等宽单元格高度:行高按字号 1.25 倍(含行距)。
pub fn cell_height(theme : @moui.Theme) -> Double {
  theme.typography.body.size * 1.25
}

///|
/// 细光标(下划线/竖线)的笔画粗细:随正文字号缩放,至少 1px。
fn terminal_cursor_thickness(theme : @moui.Theme) -> Double {
  let thickness = theme.typography.body.size * 0.125
  if thickness < 1.0 {
    1.0
  } else {
    thickness
  }
}

///|
/// 光标所在格占的列数(宽字符=2);光标落在尾部空白时按 1 列算。
fn terminal_cursor_cell_cols(
  row : @terminal.TermRow,
  cursor_col : Int32,
) -> Int32 {
  let mut col = 0
  for cell in row.cells {
    if cell.width == 0 {
      continue
    }
    let cell_end = col + cell.width
    if cursor_col >= col && cursor_col < cell_end {
      return cell.width
    }
    col = cell_end
  }
  1
}

///|
/// 细光标在行内的矩形(相对行左上角):下划线横跨光标格列宽,竖线贴格左缘。
fn terminal_cursor_marker_rect(
  style : @terminal.TermCursorStyle,
  theme : @moui.Theme,
  cursor_col : Int32,
  cell_cols : Int32,
) -> @geometry.Rect {
  let cw = cell_width(theme)
  let ch = cell_height(theme)
  let thickness = terminal_cursor_thickness(theme)
  let x = cursor_col.to_double() * cw
  match style {
    @terminal.TermCursorStyle::Underline =>
      @geometry.Rect::new(
        x~,
        y=ch - thickness,
        width=cell_cols.to_double() * cw,
        height=thickness,
      )
    @terminal.TermCursorStyle::Bar =>
      @geometry.Rect::new(x~, y=0.0, width=thickness, height=ch)
    @terminal.TermCursorStyle::Block =>
      @geometry.Rect::new(
        x~,
        y=0.0,
        width=cell_cols.to_double() * cw,
        height=ch,
      )
  }
}

///|
/// 一个渲染段:文本、占列数、前景/背景色。
priv struct TerminalSegment {
  mut text : String
  mut width : Int32
  fg : @graphics.Color
  bg : @graphics.Color
}

///|
/// 相邻同色段合并,避免逐格建 view 节点。
fn terminal_segment_append(
  segments : Array[TerminalSegment],
  text : String,
  width : Int32,
  fg : @graphics.Color,
  bg : @graphics.Color,
) -> Unit {
  if segments.length() > 0 {
    let last = segments[segments.length() - 1]
    if last.fg == fg && last.bg == bg {
      last.text = last.text + text
      last.width = last.width + width
      return
    }
  }
  segments.push({ text, width, fg, bg, })
}

///|
/// 普通行:按 run 分段,末尾补背景段保持整行等宽。
fn terminal_run_segments(
  row : @terminal.TermRow,
  theme : @moui.Theme,
  cols : Int32,
  selection_range : (Int32, Int32)?,
) -> Array[TerminalSegment] {
  let sel_bg = theme.palette.primary_container
  let sel_fg = theme.palette.on_primary_container
  let segments : Array[TerminalSegment] = []
  let mut col = 0
  for run in row.runs() {
    let (text, width, attrs) = run
    let run_start = col
    let run_end = col + width
    let selected = match selection_range {
      Some((s, e)) => run_end > s && run_start < e
      None => false
    }
    let fg = if selected { sel_fg } else { term_color_to_core(attrs.fg, theme) }
    let bg = if selected {
      sel_bg
    } else if attrs.bg == @terminal.TermColor::Default {
      terminal_background(theme)
    } else {
      term_color_to_core(attrs.bg, theme)
    }
    terminal_segment_append(segments, text, width, fg, bg)
    col = run_end
  }
  if col < cols {
    let selected = match selection_range {
      Some((s, e)) => col < e && cols > s
      None => false
    }
    let gap_bg = if selected { sel_bg } else { terminal_background(theme) }
    terminal_segment_append(
      segments,
      "",
      cols - col,
      terminal_foreground(theme),
      gap_bg,
    )
  }
  segments
}

///|
/// 光标行:逐格取色,光标覆盖的整格(含宽字符两格)反白,
/// 再合并相邻同色格保持 view 节点数与 run 路径接近。
fn terminal_cursor_segments(
  row : @terminal.TermRow,
  theme : @moui.Theme,
  cols : Int32,
  selection_range : (Int32, Int32)?,
  cursor_col : Int32,
) -> Array[TerminalSegment] {
  let sel_bg = theme.palette.primary_container
  let sel_fg = theme.palette.on_primary_container
  let segments : Array[TerminalSegment] = []
  let mut col = 0
  for cell in row.cells {
    if cell.width == 0 {
      continue
    }
    let cell_end = col + cell.width
    let selected = match selection_range {
      Some((s, e)) => cell_end > s && col < e
      None => false
    }
    let fg = if selected {
      sel_fg
    } else {
      term_color_to_core(cell.attrs.fg, theme)
    }
    let bg = if selected {
      sel_bg
    } else if cell.attrs.bg == @terminal.TermColor::Default {
      terminal_background(theme)
    } else {
      term_color_to_core(cell.attrs.bg, theme)
    }
    let on_cursor = cursor_col >= col && cursor_col < cell_end
    let (seg_fg, seg_bg) = if on_cursor { (bg, fg) } else { (fg, bg) }
    terminal_segment_append(segments, cell.ch, cell.width, seg_fg, seg_bg)
    col = cell_end
  }
  if col < cols {
    terminal_segment_append(
      segments,
      "",
      cols - col,
      terminal_foreground(theme),
      terminal_background(theme),
    )
  }
  segments
}

///|
fn[Msg] terminal_segments_view(
  segments : Array[TerminalSegment],
  theme : @moui.Theme,
) -> @moui.View[Msg] {
  let views : Array[@moui.View[Msg]] = []
  for segment in segments {
    views.push(
      @views.text(
        segment.text,
        role=Mono,
        width=segment.width.to_double() * cell_width(theme),
        height=cell_height(theme),
        align=TextStart,
      )
      .foreground(segment.fg)
      .background(segment.bg),
    )
  }
  @views.row(views, spacing=0.0, align=Stretch)
}

///|
/// 细光标覆盖层:画在文本之上,不改字符颜色;按整行尺寸测量以便与文本行叠放。
fn[Msg] terminal_cursor_marker_view(
  style : @terminal.TermCursorStyle,
  theme : @moui.Theme,
  cols : Int32,
  cursor_col : Int32,
  cell_cols : Int32,
) -> @moui.View[Msg] {
  let color = terminal_foreground(theme)
  let row_width = cols.to_double() * cell_width(theme)
  let row_height = cell_height(theme)
  @views.canvas(
    measure=fn(_constraints) {
      @geometry.Size::new(width=row_width, height=row_height)
    },
    draw=fn(ctx, _frame) {
      @views.fill_rect(
        ctx,
        terminal_cursor_marker_rect(style, theme, cursor_col, cell_cols),
        color,
      )
    },
  )
}

///|
/// 一行文本的渲染视图:普通行按 run 分段;光标行把光标所在的格反白。
fn[Msg] terminal_row_view(
  row : @terminal.TermRow,
  theme : @moui.Theme,
  cols : Int32,
  selection_range : (Int32, Int32)?,
  cursor_col : Int32?,
  cursor_style : @terminal.TermCursorStyle,
) -> @moui.View[Msg] {
  match cursor_col {
    Some(cursor) =>
      match cursor_style {
        @terminal.TermCursorStyle::Block => {
          let segments = terminal_cursor_segments(
            row, theme, cols, selection_range, cursor,
          )
          terminal_segments_view(segments, theme)
        }
        style =>
          @views.stack([
            terminal_segments_view(
              terminal_run_segments(row, theme, cols, selection_range),
              theme,
            ),
            terminal_cursor_marker_view(
              style,
              theme,
              cols,
              cursor,
              terminal_cursor_cell_cols(row, cursor),
            ),
          ])
      }
    None =>
      terminal_segments_view(
        terminal_run_segments(row, theme, cols, selection_range),
        theme,
      )
  }
}

///|
/// 光标只画在跟随最新输出的视图里;滚进回看或 DECTCEM 隐藏时返回 None。
fn terminal_live_cursor_row(
  screen : @terminal.TermScreen,
  scroll_offset : Int32,
) -> Int32? {
  if scroll_offset == 0 && screen.cursor_visible() {
    Some(screen.cursor_row())
  } else {
    None
  }
}

///|
/// 终端主视图:显示从回看偏移处起的可视行。
/// 光标只画在跟随最新输出的视图里(滚进回看时隐藏)。
pub fn[Msg] terminal_view(
  screen : @terminal.TermScreen,
  theme : @moui.Theme,
  scroll_offset~ : Int32 = 0,
  selection~ : @terminal.TerminalSelection? = None,
) -> @moui.View[Msg] {
  let rows : Array[@moui.View[Msg]] = []
  let cols = screen.cols()
  let start = screen.total_lines() - screen.rows() - scroll_offset
  let cursor_row = terminal_live_cursor_row(screen, scroll_offset)
  for r in 0..<screen.rows() {
    let row_idx = start + r
    let range = match selection {
      Some(sel) => sel.col_range_at(row_idx)
      None => None
    }
    let cursor_col = match cursor_row {
      Some(visible_row) =>
        if visible_row == r {
          Some(screen.cursor_col())
        } else {
          None
        }
      None => None
    }
    rows.push(
      terminal_row_view(
        screen.line_at(row_idx),
        theme,
        cols,
        range,
        cursor_col,
        screen.cursor_style(),
      ),
    )
  }
  @views.column(rows, spacing=0.0, align=Stretch)
}
