///|
/// Runtime-owned diagnostic producers. All events go through the existing
/// `RuntimeState.diagnostics` sink; this file adds no second bus.
fn RuntimeState::record_frame_damage_diagnostic(
  self : RuntimeState,
  damage : DamageRegion,
) -> Unit {
  match damage {
    FullSurface(reason) => {
      let changed = match self.last_reported_full_damage_reason {
        Some(previous) => previous != reason
        None => true
      }
      self.last_reported_full_damage_reason = Some(reason)
      if changed {
        self.diagnostics.push(
          @diagnostics.DiagnosticEvent::new(
            code="runtime.frame.full_damage",
            severity=@diagnostics.DiagnosticSeverity::Info,
            domain=@diagnostics.DiagnosticDomain::Runtime,
            message="full-surface frame damage: " + reason,
            source="runtime",
            frame=Some(self.stats.draw_command_build_count.to_uint64()),
            detail=Some(
              "build=\{self.stats.draw_command_build_count} paint_pass=\{self.stats.paint_pass_count} damage=full",
            ),
          ),
        )
      }
    }
    _ => self.last_reported_full_damage_reason = None
  }
}

///|
fn runtime_semantics_error_kind(error : SemanticsActionDispatchError) -> String {
  match error {
    RuntimeClosed => "runtime_closed"
    StaleGeneration(_, _) => "stale_generation"
    TargetNotFound(_) => "target_not_found"
    TargetAmbiguous(_) => "target_ambiguous"
    TargetDisabled(_) => "target_disabled"
    ActionUnavailable(_, _) => "action_unavailable"
    HandlerRejected(_, _) => "handler_rejected"
    ReentrantDispatch => "reentrant_dispatch"
  }
}

///|
fn runtime_semantics_target_detail(target : SemanticsTarget) -> String {
  match target {
    BySemanticId(id) => "semantic_id:" + id.value()
    ByNodeId(id) => "node_id:" + id.to_wire()
    ByPath(path) => "path:" + path.length().to_string()
  }
}

///|
fn runtime_semantics_precondition_detail(
  precondition : SemanticsGenerationPrecondition,
) -> String {
  match precondition {
    Exact(generation) => "exact:" + generation.to_wire()
    Latest => "latest"
  }
}

///|
fn runtime_semantics_error_detail(
  request : PerformSemanticsActionRequest,
  error : SemanticsActionDispatchError,
) -> String {
  let kind = runtime_semantics_error_kind(error)
  let base = "kind=" +
    kind +
    " target=" +
    runtime_semantics_target_detail(request.target) +
    " action=" +
    Repr(request.action.kind()).to_string() +
    " precondition=" +
    runtime_semantics_precondition_detail(request.precondition)
  match error {
    StaleGeneration(expected, actual) =>
      base + " expected=" + expected.to_wire() + " actual=" + actual.to_wire()
    TargetAmbiguous(id) => base + " semantic_id=" + id.value()
    _ => base
  }
}

///|
fn RuntimeState::record_semantics_action_failure(
  self : RuntimeState,
  request : PerformSemanticsActionRequest,
  error : SemanticsActionDispatchError,
) -> Result[SemanticsActionReceipt, SemanticsActionDispatchError] {
  let generation = self.semantics.committed_semantics.generation.value()
  self.diagnostics.push(
    @diagnostics.DiagnosticEvent::new(
      code="runtime.semantics.action_failed",
      severity=@diagnostics.DiagnosticSeverity::Warning,
      domain=@diagnostics.DiagnosticDomain::Runtime,
      message="semantics action failed: " + runtime_semantics_error_kind(error),
      source="runtime",
      generation=Some(generation),
      detail=Some(runtime_semantics_error_detail(request, error)),
    ),
  )
  Err(error)
}

///|
fn effect_task_cancel_reason_detail(reason : EffectTaskCancelReason) -> String {
  match reason {
    EffectTaskKeyChanged => "key_changed"
    EffectTaskKindChanged => "kind_changed"
    EffectTaskRuntimeDestroyed => "runtime_destroyed"
  }
}

///|
fn effect_task_supersession_diagnostic(
  replaced : @core.EffectDescriptor,
  incoming : @core.EffectDescriptor,
  reason : EffectTaskCancelReason,
) -> @diagnostics.DiagnosticEvent {
  @diagnostics.DiagnosticEvent::new(
    code="runtime.effect.task_superseded",
    severity=@diagnostics.DiagnosticSeverity::Warning,
    domain=@diagnostics.DiagnosticDomain::Runtime,
    message="effect task superseded: " + replaced.key(),
    source="runtime",
    detail=Some(
      "key=" +
      replaced.key() +
      " kind=" +
      replaced.kind() +
      " label=" +
      replaced.label() +
      " incoming_kind=" +
      incoming.kind() +
      " incoming_label=" +
      incoming.label() +
      " reason=" +
      effect_task_cancel_reason_detail(reason),
    ),
  )
}

///|
fn ProgramRuntimeDiagnostics::attach_runtime_diagnostics(
  self : ProgramRuntimeDiagnostics,
  runtime : AppRuntime,
) -> AppRuntime {
  self.diagnostics_sink = Some(runtime.diagnostics_sink())
  runtime
}

///|
fn ProgramRuntimeDiagnostics::emit_effect_supersession(
  self : ProgramRuntimeDiagnostics,
  replaced : @core.EffectDescriptor,
  incoming : @core.EffectDescriptor,
  reason : EffectTaskCancelReason,
) -> Unit {
  match self.diagnostics_sink {
    Some(sink) =>
      sink.push(effect_task_supersession_diagnostic(replaced, incoming, reason))
    None => ()
  }
}
