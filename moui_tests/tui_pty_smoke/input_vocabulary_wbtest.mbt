///|
/// 编码器(`moui_terminal`)与解码器(`moui_tui_host`)的键名词表必须闭环:
/// `encode_key` 产出的字节重新解码后要还原同名按键。两侧各有一张词表,
/// 这个测试是解码器注释里「一一对应」的唯一执行证据。
fn decoded_key(encoded : String) -> @core.KeyboardEvent? {
  let decoder = @tui_host.TerminalDecoder::new()
  let events = decoder.feed_bytes(@utf8.encode(encoded))
  let mut decoded : @core.KeyboardEvent? = None
  for event in events {
    match event {
      @tui_host.Key(key) => if decoded is None { decoded = Some(key) }
      _ => ()
    }
  }
  // 裸 ESC 既可能是 Escape,也可能是组合键前缀,解码器等 flush 时才结算。
  if decoded is None {
    match decoder.flush() {
      Some(@tui_host.Key(key)) => decoded = Some(key)
      _ => ()
    }
  }
  decoded
}

///|
fn assert_roundtrip(key : String, modifiers : @core.KeyModifiers) -> Unit {
  let event = @core.KeyboardEvent::new(key~, modifiers~)
  let encoded = match @terminal.encode_key(event) {
    None => abort("encoder rejected \{key}")
    Some(value) => value
  }
  match decoded_key(encoded) {
    Some(decoded) => {
      if decoded.key != key {
        abort("decoded \{decoded.key}, expected \{key}")
      }
      if !decoded.pressed {
        abort("decoded \{key} as released")
      }
      if decoded.modifiers != modifiers {
        abort("decoded \{key} with different modifiers")
      }
    }
    None => abort("decoder produced no key for \{key}")
  }
}

///|
test "terminal encoder and tui decoder agree on named keys" {
  let keys = [
    "Enter", "Backspace", "Tab", "Escape", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight",
    "Home", "End", "PageUp", "PageDown", "Delete", "Insert", "F1", "F2", "F3", "F4",
    "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
  ]
  for key in keys {
    assert_roundtrip(key, @core.KeyModifiers::none())
  }
}

///|
test "terminal encoder and tui decoder agree on modifiers and text" {
  let ctrl = @core.KeyModifiers::new(control=true)
  let alt = @core.KeyModifiers::new(alt=true)
  assert_roundtrip("c", ctrl)
  assert_roundtrip("Space", ctrl)
  assert_roundtrip("a", alt)
  assert_roundtrip("中", @core.KeyModifiers::none())
}
