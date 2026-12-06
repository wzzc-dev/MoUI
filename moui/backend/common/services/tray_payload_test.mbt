///|
test "tray payload decoder accepts actions and icon" {
  let payload = "{\"id\":\"tray\",\"label\":\"MoUI\",\"tooltip\":\"Status\",\"actions\":[{\"id\":\"open\",\"label\":\"Open\"}],\"icon\":\"/tmp/moui.png\"}"
  match @services.decode_tray_item_payload(payload) {
    Ok(item) => {
      assert_eq(item.id, "tray")
      assert_eq(item.label, "MoUI")
      assert_eq(item.tooltip, "Status")
      assert_eq(item.actions.length(), 1)
      assert_eq(item.actions[0].id, "open")
      assert_eq(item.icon, Some("/tmp/moui.png"))
    }
    Err(message) => fail("expected valid tray payload: " + message)
  }
}

///|
test "tray payload decoder fails closed on malformed items" {
  let cases = [
    "{\"label\":\"MoUI\"}", "{\"id\":\"\",\"label\":\"MoUI\"}", "{\"id\":\"tray\",\"label\":\" \"}",
    "{\"id\":\"tray\",\"label\":\"MoUI\",\"actions\":[{\"id\":\"open\"}]}", "{\"id\":\"tray\",\"label\":\"MoUI\",\"actions\":[{\"id\":\"open\",\"label\":\"Open\"},{\"id\":\"open\",\"label\":\"Again\"}]}",
    "{\"id\":\"tray\",\"label\":\"MoUI\",\"actions\":[{\"id\":\" \",\"label\":\"Open\"}]}",
    "{\"id\":\"tray\",\"label\":\"MoUI\",\"icon\":42}", "{\"id\":\"tray\",\"label\":\"MoUI\",\"icon\":\" \"}",
    "{",
  ]
  for payload in cases {
    match @services.decode_tray_item_payload(payload) {
      Ok(_) => fail("expected tray payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
}

///|
test "tray remove decoder accepts only a non-empty id string" {
  match @services.decode_tray_remove_payload("\"tray\"") {
    Ok(id) => assert_eq(id, "tray")
    Err(message) => fail("expected tray id: " + message)
  }
  for payload in ["\"\"", "\" \"", "42", "{}", "{"] {
    match @services.decode_tray_remove_payload(payload) {
      Ok(_) => fail("expected tray remove payload to fail: " + payload)
      Err(message) => assert_true(message != "")
    }
  }
}
