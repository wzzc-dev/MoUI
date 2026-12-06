///|
fn windows_global_shortcut_modifier_mask(
  modifiers : @core.KeyModifiers,
) -> Int32 {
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
/// Map the neutral shortcut key vocabulary to Win32 virtual-key codes. The
/// native bridge translates the shared modifier bit mask to Win32 MOD_* flags
/// and always adds MOD_NOREPEAT.
fn windows_global_shortcut_key_code(key : String) -> Int32? {
  let normalized = key.trim().to_owned().to_lower()
  match normalized {
    "a" => Some(0x41)
    "b" => Some(0x42)
    "c" => Some(0x43)
    "d" => Some(0x44)
    "e" => Some(0x45)
    "f" => Some(0x46)
    "g" => Some(0x47)
    "h" => Some(0x48)
    "i" => Some(0x49)
    "j" => Some(0x4A)
    "k" => Some(0x4B)
    "l" => Some(0x4C)
    "m" => Some(0x4D)
    "n" => Some(0x4E)
    "o" => Some(0x4F)
    "p" => Some(0x50)
    "q" => Some(0x51)
    "r" => Some(0x52)
    "s" => Some(0x53)
    "t" => Some(0x54)
    "u" => Some(0x55)
    "v" => Some(0x56)
    "w" => Some(0x57)
    "x" => Some(0x58)
    "y" => Some(0x59)
    "z" => Some(0x5A)
    "0" => Some(0x30)
    "1" => Some(0x31)
    "2" => Some(0x32)
    "3" => Some(0x33)
    "4" => Some(0x34)
    "5" => Some(0x35)
    "6" => Some(0x36)
    "7" => Some(0x37)
    "8" => Some(0x38)
    "9" => Some(0x39)
    "space" | " " => Some(0x20)
    "return" | "enter" => Some(0x0D)
    "escape" | "esc" => Some(0x1B)
    "tab" => Some(0x09)
    "backspace" => Some(0x08)
    "delete" | "del" => Some(0x2E)
    "insert" => Some(0x2D)
    "home" => Some(0x24)
    "end" => Some(0x23)
    "pageup" | "page_up" | "prior" => Some(0x21)
    "pagedown" | "page_down" | "next" => Some(0x22)
    "left" | "arrowleft" | "leftarrow" => Some(0x25)
    "up" | "arrowup" | "uparrow" => Some(0x26)
    "right" | "arrowright" | "rightarrow" => Some(0x27)
    "down" | "arrowdown" | "downarrow" => Some(0x28)
    "," | "comma" => Some(0xBC)
    "." | "period" | "dot" => Some(0xBE)
    "/" | "slash" => Some(0xBF)
    ";" | "semicolon" => Some(0xBA)
    "=" | "equal" => Some(0xBB)
    "-" | "minus" => Some(0xBD)
    "'" | "quote" | "apostrophe" => Some(0xDE)
    "\\" | "backslash" => Some(0xDC)
    "[" | "leftbracket" | "bracketleft" => Some(0xDB)
    "]" | "rightbracket" | "bracketright" => Some(0xDD)
    "`" | "grave" | "backquote" => Some(0xC0)
    "f1" => Some(0x70)
    "f2" => Some(0x71)
    "f3" => Some(0x72)
    "f4" => Some(0x73)
    "f5" => Some(0x74)
    "f6" => Some(0x75)
    "f7" => Some(0x76)
    "f8" => Some(0x77)
    "f9" => Some(0x78)
    "f10" => Some(0x79)
    "f11" => Some(0x7A)
    "f12" => Some(0x7B)
    "f13" => Some(0x7C)
    "f14" => Some(0x7D)
    "f15" => Some(0x7E)
    "f16" => Some(0x7F)
    "f17" => Some(0x80)
    "f18" => Some(0x81)
    "f19" => Some(0x82)
    "f20" => Some(0x83)
    "f21" => Some(0x84)
    "f22" => Some(0x85)
    "f23" => Some(0x86)
    "f24" => Some(0x87)
    _ => None
  }
}
