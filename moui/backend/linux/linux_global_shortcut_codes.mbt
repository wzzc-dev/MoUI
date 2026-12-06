///|
fn linux_global_shortcut_modifier_mask(modifiers : @core.KeyModifiers) -> Int32 {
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
fn linux_global_shortcut_trigger_key(key : String) -> String? {
  let normalized = key.trim().to_owned().to_lower()
  match normalized {
    "a" => Some("A")
    "b" => Some("B")
    "c" => Some("C")
    "d" => Some("D")
    "e" => Some("E")
    "f" => Some("F")
    "g" => Some("G")
    "h" => Some("H")
    "i" => Some("I")
    "j" => Some("J")
    "k" => Some("K")
    "l" => Some("L")
    "m" => Some("M")
    "n" => Some("N")
    "o" => Some("O")
    "p" => Some("P")
    "q" => Some("Q")
    "r" => Some("R")
    "s" => Some("S")
    "t" => Some("T")
    "u" => Some("U")
    "v" => Some("V")
    "w" => Some("W")
    "x" => Some("X")
    "y" => Some("Y")
    "z" => Some("Z")
    "0" => Some("0")
    "1" => Some("1")
    "2" => Some("2")
    "3" => Some("3")
    "4" => Some("4")
    "5" => Some("5")
    "6" => Some("6")
    "7" => Some("7")
    "8" => Some("8")
    "9" => Some("9")
    "space" | " " => Some("SPACE")
    "return" | "enter" => Some("ENTER")
    "escape" | "esc" => Some("ESCAPE")
    "tab" => Some("TAB")
    "backspace" => Some("BACKSPACE")
    "delete" | "del" | "forwarddelete" => Some("DELETE")
    "insert" => Some("INSERT")
    "home" => Some("HOME")
    "end" => Some("END")
    "pageup" | "page_up" | "prior" => Some("PAGEUP")
    "pagedown" | "page_down" | "next" => Some("PAGEDOWN")
    "left" | "arrowleft" | "leftarrow" => Some("LEFT")
    "up" | "arrowup" | "uparrow" => Some("UP")
    "right" | "arrowright" | "rightarrow" => Some("RIGHT")
    "down" | "arrowdown" | "downarrow" => Some("DOWN")
    "," | "comma" => Some("COMMA")
    "." | "period" | "dot" => Some("PERIOD")
    "/" | "slash" => Some("SLASH")
    ";" | "semicolon" => Some("SEMICOLON")
    "=" | "equal" => Some("EQUAL")
    "-" | "minus" => Some("MINUS")
    "'" | "quote" | "apostrophe" => Some("APOSTROPHE")
    "\\" | "backslash" => Some("BACKSLASH")
    "[" | "leftbracket" | "bracketleft" => Some("BRACKETLEFT")
    "]" | "rightbracket" | "bracketright" => Some("BRACKETRIGHT")
    "`" | "grave" | "backquote" => Some("GRAVE")
    "f1" => Some("F1")
    "f2" => Some("F2")
    "f3" => Some("F3")
    "f4" => Some("F4")
    "f5" => Some("F5")
    "f6" => Some("F6")
    "f7" => Some("F7")
    "f8" => Some("F8")
    "f9" => Some("F9")
    "f10" => Some("F10")
    "f11" => Some("F11")
    "f12" => Some("F12")
    "f13" => Some("F13")
    "f14" => Some("F14")
    "f15" => Some("F15")
    "f16" => Some("F16")
    "f17" => Some("F17")
    "f18" => Some("F18")
    "f19" => Some("F19")
    "f20" => Some("F20")
    "f21" => Some("F21")
    "f22" => Some("F22")
    "f23" => Some("F23")
    "f24" => Some("F24")
    _ => None
  }
}

///|
/// Build a portal `preferred_trigger` string. Modifier order follows the
/// portal convention CTRL, ALT, SHIFT, SUPER, followed by the keysym token.
fn linux_global_shortcut_trigger(
  shortcut : @services.GlobalShortcut,
) -> String? {
  if !shortcut.is_valid() {
    return None
  }
  if linux_global_shortcut_modifier_mask(shortcut.shortcut.modifiers) == 0 {
    return None
  }
  let key = match linux_global_shortcut_trigger_key(shortcut.shortcut.key) {
    Some(value) => value
    None => return None
  }
  let parts : Array[String] = []
  let modifiers = shortcut.shortcut.modifiers
  if modifiers.control {
    parts.push("CTRL")
  }
  if modifiers.alt {
    parts.push("ALT")
  }
  if modifiers.shift {
    parts.push("SHIFT")
  }
  if modifiers.meta {
    parts.push("SUPER")
  }
  if parts.length() == 0 {
    return None
  }
  parts.push(key)
  Some(parts.join("+"))
}
