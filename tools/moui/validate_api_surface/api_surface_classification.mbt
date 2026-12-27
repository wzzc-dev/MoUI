///|
struct ApiSurfaceCategoryBudget {
  path : String
  category : String
  max_count : Int32
}

///|
fn api_surface_semantic_categories() -> Array[String] {
  [
    "app_constructor", "app_state_helper", "app_style", "advanced_core_protocol",
    "runtime_diagnostic", "host_contract", "renderer_contract", "required_protocol",
    "test_exposure", "migration_debt",
  ]
}

///|
fn api_surface_classification_paths() -> Array[String] {
  [
    "moui/core/pkg.generated.mbti", "moui/views/pkg.generated.mbti", "moui/runtime/pkg.generated.mbti",
    "moui/backend/pkg.generated.mbti", "moui/render/pkg.generated.mbti",
  ]
}

///|
fn api_surface_classification_budgets() -> Array[ApiSurfaceCategoryBudget] {
  [
    {
      path: "moui/core/pkg.generated.mbti",
      category: "advanced_core_protocol",
      // `View::on_secondary_tap_with_frame` (+1): the existing
      // `on_secondary_tap` carries a fixed message, which is enough to open a
      // context menu but not to open it *for the item under the cursor*.
      // Canvas surfaces that own their hit-testing (the MoUI Studio blocks
      // canvas) need the pointer point, exactly like `on_tap_with_frame`
      // already provides for primary taps. Adding it here keeps the
      // right-click path in core's event layer rather than duplicating
      // hit-testing in the app.
      // SemanticsFramePayload (TUI output path decision B, +11): the carrier
      // type for DrawFrame's opt-in `semantics` field — record, constructor,
      // five read accessors and three derived trait methods. It joins the other
      // cross-runtime semantics value types here; the projection work
      // (quantization, clipping, overlap repair) is the renderer's, not core's.
      // ProgramStateTransport / ProgramStatePersistence (+4): the state
      // handoff contract for state-preserving dev restarts (plan
      // dev-state-persistence) — closure records with the same shape as the
      // other cross-runtime protocol value types.
      // SpringSpec / SpringState / spring_progress (+19, including the
      // Debug/Eq/ToJson extend lines): plan spring-animation — spring motion
      // joins the cross-runtime animation protocol types.
      // TransitionSpec::presence_elapsed (+1): the elapsed-time counterpart of
      // `presence` so View::presence can run a spring exit without
      // re-applying the fixed easing curve; plan maturity-dev-loop W7.
      // ViewStateEntry / entries / from_entries (+5, including the Debug/Eq
      // extend lines): ADR 0068 exports opaque slot bytes for the dev-only
      // transient handoff; the type stays in core because it names the
      // runtime-owned slot storage.
      // GestureEvent / GestureKind / GesturePhase (+14, including the
      // Debug/Eq/ToJson/Show extend lines and View::on_gesture): plan §7 —
      // OS-recognized gesture samples are core event-protocol surface.
      // PinchGestureEvent / View::on_pinch (+5): plan §7 touch recognizer —
      // the two-finger sample DTO and observer modifier join the same
      // event-protocol surface.
      // Feature::with_view_key / Feature::runtime_view_cached /
      // ScopedFeature::view_cached (+3): RFC 0008 — the composition-boundary
      // facade over ADR 0057's explicit builder cache. The content-key
      // declaration travels with the Feature so each mount reuses one
      // reviewable dependency set; the cache itself stays caller-owned.
      // These are cross-runtime TEA composition protocol, the same family as
      // the rest of the Feature/ScopedFeature surface, and nothing is
      // re-exported from the root facade.
      // Desktop preset / LayoutScale (+14): ADR 0071 — the size-only layout
      // scale and its preset constructors are cross-runtime protocol data
      // (themes resolve in core, renderers consume), the same family as the
      // spacing/radius/typography scales.
      // FontFeature + FontSpec spacing/feature helpers (+8): the typography
      // slice of ADR 0071; text-shaping protocol data, same family as
      // FontVariation/FontSpec.
      // GradientStop / GradientAxis / StopsGradientSpec + helpers (+16):
      // V3 gradient primitives; renderer-neutral paint protocol data.
      // RgbaBuffer + helpers (+9): the one neutral writable RGBA8 pixel
      // buffer plus its public PNG encode entry; renderer-neutral paint
      // protocol data shared by framework app code and domain addons.
      // StrokeCap/StrokeJoin + PathSpec accessors (+8): explicit path stroke
      // styling for vector/creative canvases.
      // PathSpec::shape_bounds (+1): geometric clip bounds without stroke
      // inflation, paired with the PushPathClip command.
      // Re-accounted 2026-11-19 to the measured 1305: the p5 canvas
      // additions already itemized above landed without the ceiling
      // raise. W2 replaces the p5-shaped RgbaImage name with the neutral
      // RgbaBuffer and adds its PNG encode entry (+1 pub): measured 1306.
      // 0.9.0 adds View::on_context_menu_key (+1 pub), the keyboard entry
      // for the context menu: measured 1307.
      // Declarative in-app drag-and-drop (plan declarative-drag-and-drop):
      // the DragPayload/DragSource/DropTarget/DragDeclaration value types, the
      // DragPhase/ViewDragContext/ViewDragResult phase protocol, the
      // View::draggable/drop_target/drag_declaration/dispatch_drag channels,
      // and the ViewNode drag_declaration default. Cross-runtime pointer
      // protocol, no control vocabulary. Measured 1322.
      // P2 slot-owned springs add View::spring_offset/spring_opacity/
      // spring_scale and SpringState::with_velocity (+4): property-level
      // animation protocol that paint consumes through the cross-runtime
      // ViewPaintPlan, with the spring state stored in a node-scoped slot.
      // Measured 1326 before timeline animation.
      // Timeline animation (plan animation-timeline): EasingCurve and its
      // cubic-bezier/back constructors, Keyframe/ScalarTrack/PointTrack/
      // ColorTrack, Timeline/Sequence/Parallel/Stagger sampling, and
      // TimelinePlayer playback. This is renderer-neutral motion protocol,
      // the same family as Spring/Transition; property tracks reuse
      // animated_value/point/color. EventPhase and its derived methods (+13)
      // add capture/target/bubble dispatch phase protocol; no control
      // vocabulary. Measured 1385 after also merging event propagation.
      // ADR 0085: DamageRegion::area (+1) reports the summed sub-rect area
      // of a damage region; renderer-neutral damage protocol, the same
      // family as the DamageRegion accessors above.
      // Overlay motion opt-out adds View::overlay_child_fades and
      // View::with_overlay_child_fades (+2) as neutral protocol accessors, so
      // declared transitions can opt out of the runtime enter/exit fade.
      // Overlay transition support replaces the fade-only policy with
      // View::overlay_child_transition / View::with_overlay_child_transitions
      // and adds TransitionSpec::sample_exit and TransitionSpec::with_duration_ms
      // as neutral protocol, so declared transitions can animate and reverse in
      // the runtime.
      // Measured 1392.
      max_count: 1392,
    },
    {
      path: "moui/core/pkg.generated.mbti",
      category: "required_protocol",
      // Neutral accessibility DTOs are required cross-runtime protocol
      // surface, including their public enum/record shapes. The overlay
      // placement context and keyboard policy (ADR 0033) add two neutral
      // protocol records. Semantic path targeting adds the
      // SemanticsPathSegment step record plus the SemanticsTarget::ByPath
      // variant it travels in: +1.
      max_count: 190,
    },
    {
      path: "moui/core/pkg.generated.mbti",
      category: "test_exposure",
      max_count: 0,
    },
    {
      path: "moui/core/pkg.generated.mbti",
      category: "migration_debt",
      max_count: 0,
    },
    {
      path: "moui/views/pkg.generated.mbti",
      category: "app_constructor",
      // Variable list rendering and grid semantics add three view-returning
      // app entrypoints; the remaining data-grid API is state-helper surface.
      // 坐标舞台(M4):stage/place/Placed 构造面 +1。
      // flow/wrap 布局原语 +2，抵消旧 text/tooltip 签名扩展各 -1 后净 +1。
      // carousel +1：swipeable page surface 与 slider/range_slider 同属
      // app-facing 视图构造词汇。
      // refresh_indicator +1：pull-to-refresh surface 同上。
      // color_picker +2：token-grid picker 与默认色板 ramp 同上。
      // material + scroll_edge：V3 材质/滚动边缘的 app-facing 构造面。
      // inline_edit +1：0.9.1 的行内编辑器（label 与单行框共用一套状态），
      // 与 text_field 同属 app-facing 视图构造词汇。
      // switch / switch_control +2：`toggle` 改为委托真正的轨道+滑块开关，
      // 应用也能直接命名该控件，与 checkbox 同属 app-facing 构造词汇。
      // tree_view_virtualized +1：大树的固定行高窗口化入口，与 tree_view
      // 共享同一 row/navigation/semantics 实现，不引入第二份 Tree。
      // grid_template +1：响应式网格模板与 span/min/max 规格的 app-facing
      // 构造面；旧 grid 仍保持固定列行为，不替换也不重命名。
      // table_virtualized +1：大表固定行高窗口化入口，复用 table 的
      // header/row/semantics helper，与 table 同属 app-facing 构造词汇。
      max_count: 151,
    },
    {
      path: "moui/views/pkg.generated.mbti",
      category: "app_state_helper",
      max_count: 300,
    },
    {
      path: "moui/views/pkg.generated.mbti",
      category: "app_style",
      max_count: 223,
    },
    {
      path: "moui/views/pkg.generated.mbti",
      category: "advanced_core_protocol",
      max_count: 40,
    },
    {
      path: "moui/views/pkg.generated.mbti",
      category: "migration_debt",
      max_count: 0,
    },
    {
      path: "moui/views/pkg.generated.mbti",
      category: "test_exposure",
      max_count: 0,
    },
    {
      path: "moui/runtime/pkg.generated.mbti",
      category: "runtime_diagnostic",
      // AppRuntime::set_semantics_frames_enabled (+1): the host opt-in that
      // makes draw frames carry the committed semantics tree. It sits with the
      // other AppRuntime host controls; the projection itself lives in the
      // terminal renderer.
      // ADR 0059 moved the host pump to moui/apphost; the runtime diagnostic
      // surface is now the tree/state engine plus semantics DTOs.
      // Render error boundary (+5 public declarations): the typed render
      // error/failure surfaces, their accessors, and the checked draw entry
      // join the runtime diagnostic bucket so failures stay reportable instead
      // of aborting the frame.
      // The caller-owned timeline hook adds set/clear_timeline_driver and the
      // TimelineTick tri-state latch: it lets the runtime stop requesting
      // frames without owning or globally registering players. Measured 545
      // after also merging the render error boundary.
      // ADR 0085: RuntimeDirtyStateSummary::damage_area (+1) exposes the
      // summed rect area of the last damage region to DevTools, alongside
      // the existing damage_kind/damage_rect_count accessors. Measured 546.
      // ADR 0086: AppRuntime::bind_animation_element /
      // unbind_animation_element (+2) declare keyed clock-consumer ->
      // element bindings for consumers that never report `animating`.
      // Measured 548.
      max_count: 548,
    },
    {
      path: "moui/runtime/pkg.generated.mbti",
      category: "required_protocol",
      max_count: 35,
    },
    {
      path: "moui/runtime/pkg.generated.mbti",
      category: "test_exposure",
      max_count: 0,
    },
    {
      path: "moui/runtime/pkg.generated.mbti",
      category: "migration_debt",
      max_count: 0,
    },
    {
      path: "moui/backend/pkg.generated.mbti",
      category: "host_contract",
      // +1: WindowRequests::is_unavailable, the unwired-port marker backends
      // use to install their own request queue (see backend budget note).
      max_count: 269,
    },
    {
      path: "moui/backend/pkg.generated.mbti",
      category: "required_protocol",
      max_count: 44,
    },
    {
      path: "moui/backend/pkg.generated.mbti",
      category: "test_exposure",
      max_count: 0,
    },
    {
      path: "moui/backend/pkg.generated.mbti",
      category: "migration_debt",
      max_count: 0,
    },
    {
      path: "moui/render/pkg.generated.mbti",
      category: "renderer_contract",
      // SurfaceDamageCapability and the session negotiation accessor are
      // renderer-contract surface, not app API; so is
      // RendererSession::reset_caches (Phase 2C, ADR 0077).
      // PartialPresentCapability/PartialPresentFrameDecision keep
      // damaged-rect presentation in the same fail-closed renderer contract
      // family rather than creating an app-facing capability vocabulary.
      // PresentTarget's with_partial_present constructor plus the
      // supports_partial_present/present_partial accessors add three public
      // declarations here; measured 302.
      max_count: 302,
    },
    {
      path: "moui/render/pkg.generated.mbti",
      category: "required_protocol",
      max_count: 39,
    },
    {
      path: "moui/render/pkg.generated.mbti",
      category: "test_exposure",
      max_count: 0,
    },
    {
      path: "moui/render/pkg.generated.mbti",
      category: "migration_debt",
      max_count: 0,
    },
  ]
}

///|
fn api_surface_public_line(line : String) -> Bool {
  line.has_prefix("pub ") ||
  line.has_prefix("pub(open)") ||
  line.has_prefix("pub(all)") ||
  line.has_prefix("pub type ") ||
  line.has_prefix("type ")
}

///|
fn line_has_any_token(line : String, tokens : Array[String]) -> Bool {
  for token in tokens {
    if line.contains(token) {
      return true
    }
  }
  false
}

///|
fn line_has_any_prefix(line : String, prefixes : Array[String]) -> Bool {
  for prefix in prefixes {
    if line.has_prefix(prefix) {
      return true
    }
  }
  false
}

///|
fn core_api_surface_name_tokens() -> Array[String] {
  [
    "Accessibility", "ActionCommand", "Alignment", "Animation", "AppEvent", "Axis",
    "Controlled", "Badge", "Binding", "BlendMode", "Border", "Brush", "Button", "CachedLayer",
    "CheckMark", "ChoiceControl", "Color", "Command", "Component", "Composition",
    "Constraints", "ContentSize", "ControlState", "CrossAxis", "Cursor", "Custom",
    "Damage", "DateValue", "Declaration", "DerivedState", "Drag", "Draw", "Easing",
    "Effect", "Environment", "Feedback", "Feature", "Filter", "Focus", "Font", "FormValidationTheme",
    "Frame", "Gesture", "Image", "Insets", "InteractionState", "Key", "Keyboard",
    "Gradient", "Layer", "Layout", "LinearGradient", "MainAxis", "Motion", "Navigation",
    "Path", "PickerTheme", "PlatformView", "Point", "Pointer", "Program", "Progress",
    "RadialGradient", "Radius", "Rect", "Redraw", "RoundedRect", "Saveable", "Scroll",
    "Semantic", "Shader", "Shadow", "Size", "SliderTheme", "Spacing", "State", "Subscription",
    "Surface", "Text", "Theme", "Thumb", "Tone", "Transform", "Transition", "Typography",
    "View", "VisualStyle", "TaskScope", "CancelToken", "Spring", "StrokeCap", "StrokeJoin",
    "RgbaBuffer", "Timeline", "Keyframe", "Track",
  ]
}

///|
fn core_api_surface_function_prefixes() -> Array[String] {
  [
    "pub fn active_text_selection", "pub fn animated_", "pub fn cancel_component_effects",
    "pub fn clamp_int", "pub fn composition_", "pub fn default_text_commands", "pub fn delete_grapheme_range",
    "pub fn fallback_stabilize", "pub fn focus_scope_", "pub fn hit_test", "pub fn is_",
    "pub fn max_int", "pub fn min_int", "pub fn move_text", "pub fn normalize_",
    "pub fn optional_rect_union", "pub fn replace_text", "pub fn resolve_", "pub fn selected_text",
    "pub fn surrounding_", "pub fn spring_", "pub fn text_",
  ]
}

///|
fn views_style_tokens() -> Array[String] {
  [
    "Style", "Theme", "theme", "Color", "Typography", "ButtonVariant", "ContainerVariant",
    "TextRole", "TextFieldVariant", "Tone", "Token", "BadgeTone", "FeedbackTone",
    "PresenceStatus", "IconName", "CrossAlign", "MainAlign", "PopoverPlacement",
    "SegmentedControlSize", "SheetPresentationMode", "ChipVariant", "DatePickerMode",
  ]
}

///|
fn views_advanced_prefixes() -> Array[String] {
  [
    "pub fn clear(", "pub fn draw_", "pub fn fill_", "pub fn stroke_", "pub fn push_",
    "pub fn pop_", "pub fn[Msg] canvas(", "pub fn[Msg] custom_layout(", "pub fn[Msg] custom_children_layout(",
    "pub fn[Msg] component(",
  ]
}

///|
fn classify_api_surface_line(path : String, line : String) -> String? {
  if !api_surface_public_line(line) {
    return None
  }
  if line.has_prefix("pub(all)") {
    if path == "moui/views/pkg.generated.mbti" {
      // pub(all) enum is the only way to expose enum variants for external
      // construction in MoonBit. Views also owns externally constructed
      // control-theme records, so classify those as styles rather than debt.
      if line.has_prefix("pub(all) enum") {
        // Fall through to semantic classification below
      } else if line.contains("Placed") {
        // 坐标舞台的放置记录(M4):place()/stage() 构造面的配套数据类型,
        // 与 app_constructor 同属视图构造表面,不是迁移债。
        return Some("app_constructor")
      } else if line.contains("Presentation") {
        // Presentation declarations are app-owned state/configuration, not a
        // migration shim or control theme token.
        return Some("app_state_helper")
      } else if line_has_any_token(line, views_style_tokens()) {
        return Some("app_style")
      } else {
        return Some("migration_debt")
      }
    } else {
      return Some("required_protocol")
    }
  }
  if path == "moui/core/pkg.generated.mbti" {
    if line_has_any_token(line, core_api_surface_name_tokens()) ||
      line_has_any_prefix(line, core_api_surface_function_prefixes()) ||
      line.contains("EventPhase") ||
      line.contains("to_any_modifier") ||
      line.contains("noop_modifier") {
      return Some("advanced_core_protocol")
    }
    return None
  }
  if path == "moui/views/pkg.generated.mbti" {
    if line.contains("PaintContext") ||
      line_has_any_prefix(line, views_advanced_prefixes()) {
      return Some("advanced_core_protocol")
    }
    if line.contains("-> @core.View[Msg]") {
      return Some("app_constructor")
    }
    if line_has_any_token(line, views_style_tokens()) {
      return Some("app_style")
    }
    return Some("app_state_helper")
  }
  if path == "moui/runtime/pkg.generated.mbti" {
    return Some("runtime_diagnostic")
  }
  if path == "moui/backend/pkg.generated.mbti" {
    return Some("host_contract")
  }
  if path == "moui/render/pkg.generated.mbti" {
    return Some("renderer_contract")
  }
  None
}

///|
fn api_surface_category_budget_exists(path : String, category : String) -> Bool {
  for budget in api_surface_classification_budgets() {
    if budget.path == path && budget.category == category {
      return true
    }
  }
  false
}

///|
fn api_surface_category_known(category : String) -> Bool {
  for known in api_surface_semantic_categories() {
    if known == category {
      return true
    }
  }
  false
}

///|
fn count_api_surface_category(
  path : String,
  text : String,
  category : String,
) -> Int32 {
  let mut count = 0
  for line_view in text.split("\n") {
    let line = line_view.to_owned()
    if api_surface_public_line(line) {
      match classify_api_surface_line(path, line) {
        Some(found) => if found == category { count += 1 }
        None => ()
      }
    }
  }
  count
}

///|
fn validate_api_surface_classification_text(
  path : String,
  text : String,
  failures : Array[String],
) -> Unit {
  for line_view in text.split("\n") {
    let line = line_view.to_owned()
    if api_surface_public_line(line) {
      match classify_api_surface_line(path, line) {
        Some(category) =>
          if !api_surface_category_budget_exists(path, category) {
            failures.push(
              path +
              ": classification category '" +
              category +
              "' has no budget for public API line '" +
              line +
              "'",
            )
          }
        None =>
          failures.push(
            path +
            ": unclassified public API line '" +
            line +
            "'; add classification or move API to owning package",
          )
      }
    }
  }
}

///|
fn validate_api_surface_classification_budgets(
  path : String,
  text : String,
  failures : Array[String],
) -> Unit {
  for budget in api_surface_classification_budgets() {
    if budget.path == path {
      if !api_surface_category_known(budget.category) {
        failures.push(
          path +
          ": unknown API surface category budget '" +
          budget.category +
          "'",
        )
      }
      let count = count_api_surface_category(path, text, budget.category)
      println(
        "api surface classification: " +
        path +
        " " +
        budget.category +
        "=\{count}/\{budget.max_count}",
      )
      if count > budget.max_count {
        failures.push(
          path +
          ": " +
          budget.category +
          " public API count=\{count}, above classification budget \{budget.max_count}; add classification review or move API to owning package",
        )
      }
    }
  }
}

///|
fn validate_api_surface_classifications(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  for path in api_surface_classification_paths() {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    validate_api_surface_classification_text(path, text, failures)
    validate_api_surface_classification_budgets(path, text, failures)
  }
}
