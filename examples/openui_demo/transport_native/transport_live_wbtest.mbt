///|
struct LiveProgress {
  mut chunks : Int32
  mut retries : Int32
  mut last_retry_attempt : Int32
  mut last_retry_delay : Double
  mut connected : Bool
  mut complete : Bool
  mut failure : String?
  mut streaming_program : Bool
  mut turn : @openui.OpenUiSessionTurn?
}

///|
fn LiveProgress::new() -> LiveProgress {
  {
    chunks: 0,
    retries: 0,
    last_retry_attempt: 0,
    last_retry_delay: 0.0,
    connected: false,
    complete: false,
    failure: None,
    streaming_program: false,
    turn: None,
  }
}

///|
fn apply_live_event(
  progress : LiveProgress,
  session : @openui.OpenUiSession,
  event : @app.LiveEvent,
) -> Unit {
  match event {
    @app.LiveEvent::Connecting => ()
    @app.LiveEvent::Connected => progress.connected = true
    @app.LiveEvent::Chunk(chunk) => {
      session.feed_raw(chunk)
      progress.chunks += 1
      if !progress.complete && session.program().statements().length() > 0 {
        progress.streaming_program = true
      }
    }
    @app.LiveEvent::Retrying(attempt, delay_ms) => {
      session.reset_current_turn()
      progress.retries += 1
      progress.last_retry_attempt = attempt
      progress.last_retry_delay = delay_ms
    }
    @app.LiveEvent::Complete => {
      progress.turn = session.finish_turn()
      progress.complete = true
    }
    @app.LiveEvent::Failed(kind, message) => {
      session.mark_failed(kind, message)
      progress.failure = Some(message)
      progress.turn = session.finish_turn()
    }
  }
}

///|
fn start_live_turn(
  transport : NativeSseTransport,
  session : @openui.OpenUiSession,
  relay : @relay.MockRelay,
  prompt : String,
) -> Unit {
  ignore(session.begin_turn(prompt))
  let payload = session.request_json()
  let url = relay.stream_url() + "?payload=" + @percent.encode(payload)
  transport.start(@app.LiveRequest::new(url~, payload~))
}

///|
async fn wait_for_live_finish(
  transport : NativeSseTransport,
  session : @openui.OpenUiSession,
  progress : LiveProgress,
  timeout_ms : Int32,
) -> Unit {
  let deadline = @async.now() + timeout_ms.to_int64()
  while !progress.complete && progress.failure is None {
    for event in transport.poll_events() {
      apply_live_event(progress, session, event)
    }
    if @async.now() >= deadline {
      fail("real-socket SSE turn timed out after \{timeout_ms} ms")
    }
    @async.sleep(5)
  }
}

///|
async fn wait_for_chunks(
  transport : NativeSseTransport,
  session : @openui.OpenUiSession,
  progress : LiveProgress,
  target : Int32,
  timeout_ms : Int32,
) -> Unit {
  let deadline = @async.now() + timeout_ms.to_int64()
  while progress.chunks < target {
    for event in transport.poll_events() {
      apply_live_event(progress, session, event)
    }
    if @async.now() >= deadline {
      fail(
        "real-socket SSE abort test saw only \{progress.chunks} chunks before timeout",
      )
    }
    @async.sleep(5)
  }
}

///|
async fn wait_for_relay_abort(
  relay : @relay.MockRelay,
  timeout_ms : Int32,
) -> Bool {
  let deadline = @async.now() + timeout_ms.to_int64()
  while relay.stats().aborted == 0 {
    if @async.now() >= deadline {
      return false
    }
    @async.sleep(10)
  }
  true
}

///|
async test "real socket SSE streams incremental chunks and completes a turn" {
  @async.with_task_group() <| group => {
    let relay = @relay.MockRelay::start(
      @relay.RelayConfig::new(port=0, chunk_ms=8, chunk_chars=20),
    )
    defer relay.close()
    group.spawn_bg(no_wait=true) <| () => { relay.serve_forever() }
    let transport = NativeSseTransport::new()
    defer transport.cancel()
    group.spawn_bg(no_wait=true) <| () => { worker_loop(transport) }
    let session = @openui.OpenUiSession::new(model=Some("openui-demo"))
    let progress = LiveProgress::new()
    start_live_turn(transport, session, relay, "Build a mock dashboard")
    wait_for_live_finish(transport, session, progress, 5000)
    println(
      "real socket turn: chunks=\{progress.chunks} retries=\{progress.retries} connected=\{progress.connected}",
    )
    assert_true(progress.connected)
    assert_true(progress.complete)
    assert_true(progress.failure is None)
    assert_true(progress.chunks > 10)
    assert_true(progress.streaming_program)
    let turn = progress.turn.unwrap()
    assert_true(turn.ended)
    assert_true(turn.program.entry() is Some("root"))
    assert_true(turn.assistant_content.contains("Mock Relay Dashboard"))
    assert_true(
      turn.assistant_content.contains("@ToAssistant(\"Show the forecast\")"),
    )
    inspect(relay.stats().requests, content="1")
    inspect(relay.stats().completed, content="1")
  }
}

///|
async test "real socket SSE abort closes the connection and drops trailing chunks" {
  @async.with_task_group() <| group => {
    let relay = @relay.MockRelay::start(
      @relay.RelayConfig::new(port=0, chunk_ms=15, chunk_chars=12),
    )
    defer relay.close()
    group.spawn_bg(no_wait=true) <| () => { relay.serve_forever() }
    let transport = NativeSseTransport::new()
    defer transport.cancel()
    group.spawn_bg(no_wait=true) <| () => { worker_loop(transport) }
    let session = @openui.OpenUiSession::new(model=Some("openui-demo"))
    let progress = LiveProgress::new()
    start_live_turn(transport, session, relay, "Build a mock dashboard")
    wait_for_chunks(transport, session, progress, 5, 5000)
    let chunks_before_abort = progress.chunks
    transport.cancel()
    session.abort("aborted by real-socket test")
    let deadline = @async.now() + 300
    let mut trailing = 0
    while @async.now() < deadline {
      for event in transport.poll_events() {
        match event {
          @app.LiveEvent::Chunk(_) => trailing += 1
          _ => ()
        }
      }
      @async.sleep(10)
    }
    let turn = session.finish_turn().unwrap()
    let relay_saw_abort = wait_for_relay_abort(relay, 2000) catch { _ => false }
    println(
      "real socket abort: chunks_before=\{chunks_before_abort} trailing=\{trailing} relay_aborted=\{relay.stats().aborted}",
    )
    inspect(trailing, content="0")
    assert_true(chunks_before_abort >= 5)
    assert_true(turn.aborted)
    assert_true(relay_saw_abort)
    assert_true(relay.stats().aborted >= 1)
    inspect(relay.stats().completed, content="0")
  }
}

///|
async test "real socket SSE retries once with backoff after HTTP 503" {
  @async.with_task_group() <| group => {
    let relay = @relay.MockRelay::start(
      @relay.RelayConfig::new(
        port=0,
        chunk_ms=5,
        chunk_chars=24,
        fail_first_requests=1,
      ),
    )
    defer relay.close()
    group.spawn_bg(no_wait=true) <| () => { relay.serve_forever() }
    let transport = NativeSseTransport::new(
      policy=@openui.OpenUiRetryPolicy::new(
        max_attempts=3,
        initial_delay_ms=40.0,
        max_delay_ms=40.0,
      ),
    )
    defer transport.cancel()
    group.spawn_bg(no_wait=true) <| () => { worker_loop(transport) }
    let session = @openui.OpenUiSession::new(model=Some("openui-demo"))
    let progress = LiveProgress::new()
    let started = @async.now()
    start_live_turn(transport, session, relay, "Build a mock dashboard")
    wait_for_live_finish(transport, session, progress, 5000)
    let elapsed = @async.now() - started
    println(
      "real socket retry: chunks=\{progress.chunks} retries=\{progress.retries} attempt=\{progress.last_retry_attempt} delay_ms=\{progress.last_retry_delay.to_int()} elapsed_ms=\{elapsed} requests=\{relay.stats().requests}",
    )
    inspect(progress.retries, content="1")
    inspect(progress.last_retry_attempt, content="2")
    inspect(progress.last_retry_delay, content="40")
    assert_true(elapsed >= 35)
    assert_true(progress.complete)
    assert_true(progress.failure is None)
    assert_true(progress.chunks > 5)
    inspect(relay.stats().requests, content="2")
    inspect(relay.stats().failed, content="1")
    assert_true(
      progress.turn.unwrap().assistant_content.contains("Mock Relay Dashboard"),
    )
  }
}

///|
async test "real socket SSE serves a second turn from @ToAssistant history" {
  @async.with_task_group() <| group => {
    let relay = @relay.MockRelay::start(
      @relay.RelayConfig::new(port=0, chunk_ms=4, chunk_chars=28),
    )
    defer relay.close()
    group.spawn_bg(no_wait=true) <| () => { relay.serve_forever() }
    let transport = NativeSseTransport::new()
    defer transport.cancel()
    group.spawn_bg(no_wait=true) <| () => { worker_loop(transport) }
    let session = @openui.OpenUiSession::new(model=Some("openui-demo"))
    let first = LiveProgress::new()
    start_live_turn(transport, session, relay, "Build a mock dashboard")
    wait_for_live_finish(transport, session, first, 5000)
    assert_true(first.complete)
    let first_turn = first.turn.unwrap()
    assert_true(first_turn.ended)
    assert_true(first_turn.assistant_content.contains("Mock Relay Dashboard"))
    let second = LiveProgress::new()
    start_live_turn(transport, session, relay, "Show the forecast")
    wait_for_live_finish(transport, session, second, 5000)
    let second_turn = second.turn.unwrap()
    println(
      "real socket multi-turn: first_chunks=\{first.chunks} second_chunks=\{second.chunks} history=\{session.turn_history().length()} last_user_messages=\{relay.stats().last_user_messages}",
    )
    assert_true(second.complete)
    assert_true(second_turn.ended)
    assert_true(second_turn.assistant_content.contains("Mock Relay Follow-up"))
    inspect(session.turn_history().length(), content="2")
    inspect(relay.stats().last_user_messages, content="2")
    inspect(relay.stats().completed, content="2")
  }
}
