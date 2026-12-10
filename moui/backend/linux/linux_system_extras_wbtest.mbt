///|
fn linux_system_extras_test_bytes(text : String) -> Bytes {
  @utf8.encode(text[:], bom=false)
}

///|
test "Linux system-volume get validates exact native state" {
  let response = "{\"level_percent\":42,\"muted\":true}"
  match
    dispatch_linux_system_volume_operation_with(
      "system-volume.get",
      "{}",
      read=() => linux_system_extras_test_bytes(response),
      set_level=_ => 0,
      set_muted=_ => 0,
    ) {
    @host.PlatformChannelResponse::Ok(value) => assert_eq(value, response)
    _ => fail("expected validated Linux system-volume state")
  }
  match
    dispatch_linux_system_volume_operation_with(
      "system-volume.get",
      "{}",
      read=() => {
        linux_system_extras_test_bytes(
          "{\"level_percent\":42,\"muted\":true,\"extra\":1}",
        )
      },
      set_level=_ => 0,
      set_muted=_ => 0,
    ) {
    @host.PlatformChannelResponse::Error(message) =>
      assert_true(message.contains("exactly"))
    _ => fail("expected an extra native field to fail closed")
  }
}

///|
test "Linux system-volume setters read back the applied state" {
  let levels : Array[Int32] = []
  let mut current = "{\"level_percent\":40,\"muted\":false}"
  let response = dispatch_linux_system_volume_operation_with(
    "system-volume.set-level",
    "{\"level_percent\":63}",
    read=() => linux_system_extras_test_bytes(current),
    set_level=level => {
      levels.push(level)
      current = "{\"level_percent\":63,\"muted\":false}"
      1
    },
    set_muted=_ => 0,
  )
  assert_eq(levels.length(), 1)
  assert_eq(levels[0], 63)
  match response {
    @host.PlatformChannelResponse::Ok(value) =>
      assert_eq(value, "{\"level_percent\":63,\"muted\":false}")
    _ => fail("expected a successful native set and read-back")
  }
  let mute_values : Array[Bool] = []
  let mute_response = dispatch_linux_system_volume_operation_with(
    "system-volume.set-muted",
    "{\"muted\":true}",
    read=() => {
      linux_system_extras_test_bytes("{\"level_percent\":63,\"muted\":true}")
    },
    set_level=_ => 0,
    set_muted=muted => {
      mute_values.push(muted)
      1
    },
  )
  assert_eq(mute_values.length(), 1)
  assert_true(mute_values[0])
  match mute_response {
    @host.PlatformChannelResponse::Ok(value) =>
      assert_eq(value, "{\"level_percent\":63,\"muted\":true}")
    _ => fail("expected a successful mute set and read-back")
  }
}

///|
test "Linux system-volume unavailable and invalid paths fail closed" {
  let reads : Ref[Int32] = Ref(0)
  match
    dispatch_linux_system_volume_operation_with(
      "system-volume.set-level",
      "{\"level_percent\":55}",
      read=() => {
        reads.val = reads.val + 1
        linux_system_extras_test_bytes("{}")
      },
      set_level=_ => -1,
      set_muted=_ => -1,
    ) {
    @host.PlatformChannelResponse::Unavailable(message) =>
      assert_true(message.contains("PulseAudio-compatible"))
    _ => fail("expected a missing audio server to be unavailable")
  }
  assert_eq(reads.val, 0)
  match
    dispatch_linux_system_volume_operation_with(
      "system-volume.get",
      "{}",
      read=() => linux_system_extras_test_bytes(""),
      set_level=_ => 0,
      set_muted=_ => 0,
    ) {
    @host.PlatformChannelResponse::Unavailable(message) =>
      assert_true(message.contains("no native response"))
    _ => fail("expected an empty native volume response to be unavailable")
  }
  match
    dispatch_linux_system_volume_operation_with(
      "system-volume.set-level",
      "{\"level_percent\":101}",
      read=() => linux_system_extras_test_bytes("{}"),
      set_level=_ => 0,
      set_muted=_ => 0,
    ) {
    @host.PlatformChannelResponse::Error(message) =>
      assert_true(message.contains("0 to 100"))
    _ => fail("expected an invalid level payload to fail")
  }
}

///|
test "Linux display.list accepts real-shaped coordinates and rejects empty/malformed output" {
  let response = "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"Primary\",\"is_primary\":true,\"width\":2560,\"height\":1440,\"scale_percent\":150,\"refresh_millihz\":165000,\"work_area\":{\"x\":-1920,\"y\":0,\"width\":2560,\"height\":1400}}]}"
  match
    dispatch_linux_display_info_operation_with("{}", read=() => {
      linux_system_extras_test_bytes(response)
    }) {
    @host.PlatformChannelResponse::Ok(value) => assert_eq(value, response)
    _ => fail("expected a validated Linux display list")
  }
  match
    dispatch_linux_display_info_operation_with("{}", read=() => {
      linux_system_extras_test_bytes("")
    }) {
    @host.PlatformChannelResponse::Unavailable(message) =>
      assert_true(message.contains("Wayland or X11"))
    _ => fail("expected no display server to be unavailable")
  }
  match
    dispatch_linux_display_info_operation_with("{}", read=() => {
      linux_system_extras_test_bytes("{\"displays\":[]}")
    }) {
    @host.PlatformChannelResponse::Error(message) =>
      assert_true(message.contains("non-empty"))
    _ => fail("expected an empty display list to fail")
  }
  match
    dispatch_linux_display_info_operation_with("{\"extra\":1}", read=() => {
      linux_system_extras_test_bytes(response)
    }) {
    @host.PlatformChannelResponse::Error(message) =>
      assert_true(message.contains("no fields"))
    _ => fail("expected a non-empty display payload to fail")
  }
}

///|
test "Linux power status and local sleep inhibition preserve read-back state" {
  let response = "{\"on_ac\":false,\"battery_percent\":64,\"sleep_inhibited\":false}"
  match
    dispatch_linux_power_operation_with(
      "power.status",
      "{}",
      read=() => linux_system_extras_test_bytes(response),
      set_sleep_inhibited=_ => 0,
    ) {
    @host.PlatformChannelResponse::Ok(value) => assert_eq(value, response)
    _ => fail("expected a validated Linux power status")
  }
  let requests : Array[Bool] = []
  let mut current = "{\"on_ac\":false,\"battery_percent\":64,\"sleep_inhibited\":false}"
  let set_response = dispatch_linux_power_operation_with(
    "power.set-sleep-inhibited",
    "{\"inhibited\":true}",
    read=() => linux_system_extras_test_bytes(current),
    set_sleep_inhibited=inhibited => {
      requests.push(inhibited)
      current = "{\"on_ac\":false,\"battery_percent\":64,\"sleep_inhibited\":true}"
      1
    },
  )
  assert_eq(requests.length(), 1)
  assert_true(requests[0])
  match set_response {
    @host.PlatformChannelResponse::Ok(value) =>
      assert_eq(
        value, "{\"on_ac\":false,\"battery_percent\":64,\"sleep_inhibited\":true}",
      )
    _ => fail("expected a successful inhibit and read-back")
  }
}

///|
test "Linux power unavailable, read-back mismatch, and malformed states fail closed" {
  match
    dispatch_linux_power_operation_with(
      "power.status",
      "{}",
      read=() => linux_system_extras_test_bytes(""),
      set_sleep_inhibited=_ => 0,
    ) {
    @host.PlatformChannelResponse::Unavailable(message) =>
      assert_true(message.contains("/sys/class/power_supply"))
    _ => fail("expected missing power supply data to be unavailable")
  }
  match
    dispatch_linux_power_operation_with(
      "power.set-sleep-inhibited",
      "{\"inhibited\":true}",
      read=() => {
        linux_system_extras_test_bytes(
          "{\"on_ac\":false,\"battery_percent\":64,\"sleep_inhibited\":false}",
        )
      },
      set_sleep_inhibited=_ => 1,
    ) {
    @host.PlatformChannelResponse::Unavailable(message) =>
      assert_true(message.contains("read-back"))
    _ => fail("expected a local inhibition read-back mismatch to fail")
  }
  match
    dispatch_linux_power_operation_with(
      "power.set-sleep-inhibited",
      "{\"inhibited\":1}",
      read=() => linux_system_extras_test_bytes("{}"),
      set_sleep_inhibited=_ => 1,
    ) {
    @host.PlatformChannelResponse::Error(message) =>
      assert_true(message.contains("boolean"))
    _ => fail("expected an invalid inhibition payload to fail")
  }
  match
    dispatch_linux_power_operation_with(
      "power.set-sleep-inhibited",
      "{\"inhibited\":true}",
      read=() => linux_system_extras_test_bytes("{}"),
      set_sleep_inhibited=_ => -1,
    ) {
    @host.PlatformChannelResponse::Unavailable(message) =>
      assert_true(message.contains("login1"))
    _ => fail("expected a missing login1 Inhibit path to be unavailable")
  }
}

///|
test "Linux desktop capability matrix is complete and explicit" {
  let matrix = linux_desktop_capability_matrix()
  assert_true(matrix.is_complete())
  assert_eq(matrix.entries().length(), 17)
  for
    kind in [
      @services.DesktopCapabilityKind::Clipboard,
      @services.DesktopCapabilityKind::DisplayInfo,
      @services.DesktopCapabilityKind::PowerManagement,
    ] {
    match matrix.get(kind) {
      Some(entry) =>
        assert_true(entry.status == @services.DesktopCapabilityStatus::Degraded)
      None => fail("expected a Linux desktop capability row for " + kind.key())
    }
  }
  for
    kind in [
      @services.DesktopCapabilityKind::FileDialog,
      @services.DesktopCapabilityKind::SystemVolume,
    ] {
    match matrix.get(kind) {
      Some(entry) =>
        assert_true(
          entry.status == @services.DesktopCapabilityStatus::Available,
        )
      None => fail("expected a Linux desktop capability row for " + kind.key())
    }
  }
  match matrix.get(@services.DesktopCapabilityKind::SystemMenu) {
    Some(entry) =>
      assert_true(
        entry.status == @services.DesktopCapabilityStatus::Unsupported,
      )
    None => fail("expected a Linux system-menu capability row")
  }
  match matrix.get(@services.DesktopCapabilityKind::Share) {
    Some(entry) =>
      assert_true(
        entry.status == @services.DesktopCapabilityStatus::Unsupported,
      )
    None => fail("expected a Linux share capability row")
  }
}
