///|
test "external loop wakes on display ticks instead of blocking on vsync" {
  assert_true(macos_frame_clock(tick_wake=true) is TickWake)
  assert_true(macos_frame_clock(tick_wake=false) is VsyncWait)
}

///|
test "frame log reads the refresh rate from the active display clock" {
  assert_eq(
    macos_frame_clock_refresh_millihz_for(
      tick_wake=true,
      tick_refresh_millihz=100_000,
      vsync_refresh_millihz=60_000,
    ),
    100_000,
  )
  assert_eq(
    macos_frame_clock_refresh_millihz_for(
      tick_wake=false,
      tick_refresh_millihz=100_000,
      vsync_refresh_millihz=60_000,
    ),
    60_000,
  )
}

///|
test "frame pacing waits for vsync only when a frame is owed and the clock is live" {
  assert_true(
    macos_frame_wait_action(
      frame_owed=false,
      vsync_available=true,
      pacing_enabled=true,
    )
    is SleepIdle,
  )
  assert_true(
    macos_frame_wait_action(
      frame_owed=true,
      vsync_available=true,
      pacing_enabled=true,
    )
    is WaitForVsync,
  )
  assert_true(
    macos_frame_wait_action(
      frame_owed=true,
      vsync_available=true,
      pacing_enabled=false,
    )
    is SleepActive,
  )
  assert_true(
    macos_frame_wait_action(
      frame_owed=true,
      vsync_available=false,
      pacing_enabled=true,
    )
    is SleepActive,
  )
  assert_true(
    macos_frame_wait_action(
      frame_owed=false,
      vsync_available=false,
      pacing_enabled=false,
    )
    is SleepIdle,
  )
}
