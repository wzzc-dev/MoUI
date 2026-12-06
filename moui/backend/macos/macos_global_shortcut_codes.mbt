///|
fn macos_global_shortcut_modifier_mask(modifiers : @core.KeyModifiers) -> Int32 {
  let mut mask = 0
  if modifiers.shift {
    mask = mask | 1
  }
  if modifiers.control {
    mask = mask | 2
  }
  if modifiers.alt {
    mask = mask | 4
  }
  if modifiers.meta {
    mask = mask | 8
  }
  mask
}

///|
/// Map the neutral shortcut key vocabulary to Carbon virtual key codes.
/// Carbon has no named constants for F21-F24, so those four use the reserved
/// high codes reported by some external keyboards.
fn macos_global_shortcut_key_code(key : String) -> Int32? {
  let normalized = key.trim().to_owned().to_lower()
  match normalized {
    "a" => Some(0x00)
    "s" => Some(0x01)
    "d" => Some(0x02)
    "f" => Some(0x03)
    "h" => Some(0x04)
    "g" => Some(0x05)
    "z" => Some(0x06)
    "x" => Some(0x07)
    "c" => Some(0x08)
    "v" => Some(0x09)
    "b" => Some(0x0B)
    "q" => Some(0x0C)
    "w" => Some(0x0D)
    "e" => Some(0x0E)
    "r" => Some(0x0F)
    "y" => Some(0x10)
    "t" => Some(0x11)
    "1" => Some(0x12)
    "2" => Some(0x13)
    "3" => Some(0x14)
    "4" => Some(0x15)
    "6" => Some(0x16)
    "5" => Some(0x17)
    "9" => Some(0x19)
    "7" => Some(0x1A)
    "8" => Some(0x1C)
    "0" => Some(0x1D)
    "]" | "rightbracket" | "bracketright" => Some(0x1E)
    "o" => Some(0x1F)
    "u" => Some(0x20)
    "[" | "leftbracket" | "bracketleft" => Some(0x21)
    "i" => Some(0x22)
    "p" => Some(0x23)
    "return" | "enter" => Some(0x24)
    "l" => Some(0x25)
    "j" => Some(0x26)
    "'" | "quote" | "apostrophe" => Some(0x27)
    "k" => Some(0x28)
    ";" | "semicolon" => Some(0x29)
    "\\" | "backslash" => Some(0x2A)
    "," | "comma" => Some(0x2B)
    "/" | "slash" => Some(0x2C)
    "n" => Some(0x2D)
    "m" => Some(0x2E)
    "." | "period" | "dot" => Some(0x2F)
    "tab" => Some(0x30)
    " " | "space" => Some(0x31)
    "backspace" => Some(0x33)
    "escape" | "esc" => Some(0x35)
    "insert" | "help" => Some(0x72)
    "f17" => Some(0x40)
    "f18" => Some(0x4F)
    "f19" => Some(0x50)
    "f20" => Some(0x5A)
    "f5" => Some(0x60)
    "f6" => Some(0x61)
    "f7" => Some(0x62)
    "f3" => Some(0x63)
    "f8" => Some(0x64)
    "f9" => Some(0x65)
    "f11" => Some(0x67)
    "f13" => Some(0x69)
    "f16" => Some(0x6A)
    "f14" => Some(0x6B)
    "f10" => Some(0x6D)
    "f12" => Some(0x6F)
    "f15" => Some(0x6E)
    "home" => Some(0x73)
    "pageup" | "page_up" | "prior" => Some(0x74)
    "delete" | "del" | "forwarddelete" => Some(0x75)
    "end" => Some(0x77)
    "pagedown" | "page_down" | "next" => Some(0x79)
    "f1" => Some(0x7A)
    "f2" => Some(0x78)
    "f4" => Some(0x76)
    "left" | "arrowleft" | "leftarrow" => Some(0x7B)
    "right" | "arrowright" | "rightarrow" => Some(0x7C)
    "down" | "arrowdown" | "downarrow" => Some(0x7D)
    "up" | "arrowup" | "uparrow" => Some(0x7E)
    "`" | "grave" | "backquote" => Some(0x32)
    "=" | "equal" => Some(0x18)
    "-" | "minus" => Some(0x1B)
    "f21" => Some(0x90)
    "f22" => Some(0x91)
    "f23" => Some(0x92)
    "f24" => Some(0x93)
    _ => None
  }
}
