///|
/// Renderer-worker protocol lifecycle. This value-level model exercises queue,
/// generation, and recovery behavior; it does not prove a platform present.
/// It is a same-thread model: submitted frames are held by reference and never
/// mutated or consumed here, so no per-frame command copy is made (the real
/// handoff copies happen in the platform worker, if any).
#derive(Eq, Debug, ToJson)
pub(all) enum GpuRenderWorkerState {
  Idle
  Lost
  Recovering
  Recovered
  FallbackToRaster
  Shutdown
}

///|
pub extend GpuRenderWorkerState with Debug::{to_repr}

///|
pub extend GpuRenderWorkerState with Eq::{not_equal, equal}

///|
pub extend GpuRenderWorkerState with ToJson::{to_json}

///|
#derive(Debug)
pub(all) struct GpuRenderWorkerFrame {
  token : @render.FrameToken
  submitted_at_ms : Double
  input : @render.RenderFrameInput
}

///|
pub extend GpuRenderWorkerFrame with Debug::{to_repr}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct GpuRenderWorkerDiagnostics {
  state : GpuRenderWorkerState
  submitted : Int32
  started : Int32
  completed : Int32
  dropped : Int32
  replaced_pending : Int32
  rejected_generation : Int32
  surface_generation : Int32
  gpu_context_generation : Int32
  recovery_count : Int32
  recovery_failures : Int32
  readback_count : Int32
  resource_cache_bytes : Int64
  in_flight : Bool
  pending : Bool
  control_pending : Int32
  worker_thread_id : Int32
}

///|
pub extend GpuRenderWorkerDiagnostics with Debug::{to_repr}

///|
pub extend GpuRenderWorkerDiagnostics with Eq::{not_equal, equal}

///|
pub extend GpuRenderWorkerDiagnostics with ToJson::{to_json}

///|
pub struct GpuRenderWorker {
  mut state : GpuRenderWorkerState
  mut surface_generation : Int32
  mut gpu_context_generation : Int32
  mut next_sequence : Int32
  mut in_flight : GpuRenderWorkerFrame?
  mut pending : GpuRenderWorkerFrame?
  priv mut scope : @core.TaskScope
  priv mut in_flight_scope_token : @core.CancelToken?
  priv mut pending_scope_token : @core.CancelToken?
  controls : Array[@render.RendererControlMessage]
  completions : Array[@render.RenderPresentCompletion]
  mut submitted : Int32
  mut started : Int32
  mut completed : Int32
  mut dropped : Int32
  mut replaced_pending : Int32
  mut rejected_generation : Int32
  mut recovery_count : Int32
  mut recovery_failures : Int32
  readback_count : Int32
  resource_cache_bytes : Int64
  worker_thread_id : Int32
  mut fail_next_recovery : Bool
}

///|
pub fn GpuRenderWorker::new(
  surface_generation~ : Int32 = 1,
  worker_thread_id~ : Int32 = 0,
) -> GpuRenderWorker {
  {
    state: Idle,
    surface_generation: surface_generation.max(1),
    gpu_context_generation: 1,
    next_sequence: 1,
    in_flight: None,
    pending: None,
    scope: @core.TaskScope::new(),
    in_flight_scope_token: None,
    pending_scope_token: None,
    controls: [],
    completions: [],
    submitted: 0,
    started: 0,
    completed: 0,
    dropped: 0,
    replaced_pending: 0,
    rejected_generation: 0,
    recovery_count: 0,
    recovery_failures: 0,
    readback_count: 0,
    resource_cache_bytes: 0L,
    worker_thread_id,
    fail_next_recovery: false,
  }
}

///|
pub fn GpuRenderWorker::state(self : GpuRenderWorker) -> GpuRenderWorkerState {
  self.state
}

///|
pub fn GpuRenderWorker::surface_generation(self : GpuRenderWorker) -> Int32 {
  self.surface_generation
}

///|
pub fn GpuRenderWorker::gpu_context_generation(self : GpuRenderWorker) -> Int32 {
  self.gpu_context_generation
}

///|
pub fn GpuRenderWorker::submit_control(
  self : GpuRenderWorker,
  control : @render.RendererControlMessage,
) -> Int32 {
  if self.state is Shutdown {
    return self.controls.length()
  }
  self.controls.push(control)
  self.controls.length()
}

///|
/// Make the next context recreation fail. This is intentionally test-only in
/// spirit but public so platform providers can model a failed native probe.
pub fn GpuRenderWorker::fail_next_context_recovery(
  self : GpuRenderWorker,
) -> Unit {
  self.fail_next_recovery = true
}

///|
pub fn GpuRenderWorker::submit(
  self : GpuRenderWorker,
  input : @render.RenderFrameInput,
  token? : @render.FrameToken,
  submitted_at_ms~ : Double = 0.0,
) -> @render.RenderFrameResult {
  if self.state is Shutdown || self.state is FallbackToRaster {
    self.dropped = self.dropped + 1
    return @render.RenderFrameResult::new(presented=false, queued=false)
  }
  let resolved_token = token.unwrap_or(
    @render.FrameToken::new(
      surface_generation=self.surface_generation,
      sequence=self.next_sequence,
    ),
  )
  let frame = { token: resolved_token, submitted_at_ms, input, }
  let scope_token = self.scope.token()
  self.next_sequence = self.next_sequence + 1
  self.submitted = self.submitted + 1
  match self.pending {
    Some(_) => {
      self.replaced_pending = self.replaced_pending + 1
      self.dropped = self.dropped + 1
    }
    None => ()
  }
  self.pending = Some(frame)
  self.pending_scope_token = Some(scope_token)
  @render.RenderFrameResult::new(presented=false, queued=true)
}

///|
fn GpuRenderWorker::scope_token_is_current(
  self : GpuRenderWorker,
  token : @core.CancelToken?,
) -> Bool {
  match token {
    Some(token) => token.is_current(self.scope)
    None => false
  }
}

///|
fn GpuRenderWorker::cancel_frames(
  self : GpuRenderWorker,
  rotate : Bool,
) -> Unit {
  if self.in_flight is Some(_) {
    self.dropped = self.dropped + 1
  }
  if self.pending is Some(_) {
    self.dropped = self.dropped + 1
  }
  self.in_flight = None
  self.in_flight_scope_token = None
  self.pending = None
  self.pending_scope_token = None
  self.scope.cancel()
  if rotate {
    self.scope = @core.TaskScope::new()
  }
}

///|
fn GpuRenderWorker::apply_control(
  self : GpuRenderWorker,
  control : @render.RendererControlMessage,
) -> Bool {
  match control {
    Resize(_) => {
      self.surface_generation = self.surface_generation + 1
      self.in_flight = None
      self.in_flight_scope_token = None
      true
    }
    Detach => {
      self.cancel_frames(true)
      true
    }
    ContextLoss(_) => {
      if self.state is FallbackToRaster {
        ()
      } else {
        self.state = Lost
      }
      self.cancel_frames(true)
      true
    }
    Shutdown => {
      self.state = Shutdown
      self.cancel_frames(false)
      false
    }
  }
}

///|
fn GpuRenderWorker::recover_if_needed(self : GpuRenderWorker) -> Unit {
  match self.state {
    Lost => self.state = Recovering
    Recovering =>
      if self.fail_next_recovery {
        self.fail_next_recovery = false
        self.recovery_failures = self.recovery_failures + 1
        if self.recovery_failures >= 2 {
          self.state = FallbackToRaster
          self.completions.push(
            @render.RenderPresentCompletion::new(
              token=@render.FrameToken::new(
                surface_generation=self.surface_generation,
                sequence=0,
              ),
              submitted_at_ms=0.0,
              completed_at_ms=0.0,
              presented_at_ms=0.0,
              status=FallbackToRaster,
              gpu_context_generation=self.gpu_context_generation,
            ),
          )
        } else {
          self.state = Lost
        }
      } else {
        self.gpu_context_generation = self.gpu_context_generation + 1
        self.recovery_count = self.recovery_count + 1
        self.state = Recovered
        self.recovery_failures = 0
      }
    Recovered => self.state = Idle
    _ => ()
  }
}

///|
/// Process controls first, then at most one frame. Native workers call this
/// from their event loop; fallback-safe providers call it from the host tick.
pub fn GpuRenderWorker::poll(
  self : GpuRenderWorker,
  completed_at_ms~ : Double = 0.0,
) -> Unit {
  while !self.controls.is_empty() {
    let control = self.controls.remove(0)
    if !self.apply_control(control) {
      return ()
    }
  }
  self.recover_if_needed()
  if self.state is Lost ||
    self.state is Recovering ||
    self.state is FallbackToRaster ||
    self.state is Shutdown {
    return ()
  }
  if self.in_flight is None {
    match self.pending {
      Some(frame) => {
        self.pending = None
        let pending_scope_token = self.pending_scope_token
        self.pending_scope_token = None
        if !self.scope_token_is_current(pending_scope_token) {
          self.dropped = self.dropped + 1
        } else if frame.token.surface_generation() != self.surface_generation {
          self.rejected_generation = self.rejected_generation + 1
          self.dropped = self.dropped + 1
        } else {
          self.in_flight = Some(frame)
          self.in_flight_scope_token = pending_scope_token
          self.started = self.started + 1
        }
      }
      None => ()
    }
  }
  match self.in_flight {
    Some(frame) => {
      self.in_flight = None
      let in_flight_scope_token = self.in_flight_scope_token
      self.in_flight_scope_token = None
      if self.scope_token_is_current(in_flight_scope_token) {
        self.completed = self.completed + 1
        self.completions.push(
          @render.RenderPresentCompletion::new(
            token=frame.token,
            submitted_at_ms=frame.submitted_at_ms,
            completed_at_ms~,
            presented_at_ms=0.0,
            status=Recorded,
            gpu_context_generation=self.gpu_context_generation,
          ),
        )
        self.state = Idle
      } else {
        self.dropped = self.dropped + 1
      }
    }
    None => ()
  }
}

///|
pub fn GpuRenderWorker::drain_present_completions(
  self : GpuRenderWorker,
) -> Array[@render.RenderPresentCompletion] {
  let result = self.completions.copy()
  self.completions.clear()
  result
}

///|
pub fn GpuRenderWorker::diagnostics(
  self : GpuRenderWorker,
) -> GpuRenderWorkerDiagnostics {
  {
    state: self.state,
    submitted: self.submitted,
    started: self.started,
    completed: self.completed,
    dropped: self.dropped,
    replaced_pending: self.replaced_pending,
    rejected_generation: self.rejected_generation,
    surface_generation: self.surface_generation,
    gpu_context_generation: self.gpu_context_generation,
    recovery_count: self.recovery_count,
    recovery_failures: self.recovery_failures,
    readback_count: self.readback_count,
    resource_cache_bytes: self.resource_cache_bytes,
    in_flight: self.in_flight is Some(_),
    pending: self.pending is Some(_),
    control_pending: self.controls.length(),
    worker_thread_id: self.worker_thread_id,
  }
}
