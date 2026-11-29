///|
/// 光标形状(DECSCUSR):方块、下划线、竖线。
/// 闪烁变体(1/3/5)按稳定形状处理——域模型不驱动重绘时钟。
#derive(Eq, Debug)
pub(all) enum TermCursorStyle {
  Block
  Underline
  Bar
}
