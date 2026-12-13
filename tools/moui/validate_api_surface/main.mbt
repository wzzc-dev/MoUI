///|
struct CliOptions {
  repo_root : String
  report_path : String
  help : Bool
}

///|
struct PackageBudget {
  label : String
  path : String
  package_token : String
  max_lines : Int32
  max_pub_lines : Int32
  max_pub_all_lines : Int32
  required_tokens : Array[String]
  forbidden_tokens : Array[String]
}

///|
struct ViewReturnRule {
  name : String
  signature_prefix : String
  return_token : String
}

///|
struct LegacyCoreFamilyBudget {
  label : String
  tokens : Array[String]
  max_occurrences : Int32
  target_occurrences : Int32
}

///|
fn usage() -> String {
  let text =
    #|Usage: tools/moui/validate_api_surface [--repo-root PATH] [--report PATH]
    #|
    #|Audits generated pkg.generated.mbti files for MoUI API-surface guardrails:
    #|package size budgets, root facade boundaries, and app-facing view return
    #|types. Run moon info before this check when public API may have changed.
    #|
    #|Options:
    #|  --repo-root PATH   Repository root used to resolve paths. Defaults to cwd.
    #|  --report PATH      Write a schema v1 JSON package-count report.
    #|  -h, --help         Show this help.
    #|
  text
}

///|
fn parse_cli(args : Array[String]) -> Result[CliOptions, String] {
  let repo_root = Ref(@env.current_dir().unwrap_or(""))
  let report_path = Ref("")
  let help = Ref(false)
  let mut index = 0
  while index < args.length() {
    match args[index] {
      "--repo-root" => {
        if index + 1 >= args.length() {
          return Err("missing value for --repo-root")
        }
        repo_root.val = args[index + 1]
        index += 2
      }
      "--report" => {
        if index + 1 >= args.length() {
          return Err("missing value for --report")
        }
        report_path.val = args[index + 1]
        index += 2
      }
      "-h" | "--help" => {
        help.val = true
        index += 1
      }
      other => return Err("unknown argument: " + other)
    }
  }
  Ok({ repo_root: repo_root.val, report_path: report_path.val, help: help.val, })
}

///|
/// App-loop types forwarded by root `wzzc-dev/moui` (not a subpackage).
fn root_app_shape_tokens() -> Array[String] {
  [
    "View", "Program", "ProgramCommand", "Feature", "ScopedFeature", "Effect", "Subscription",
    "Theme", "Environment", "ViewEnvironment", "SemanticId", "ControlledValue", "ScrollRequest",
    "FocusRequest",
  ]
}

///|
fn root_facade_required_tokens() -> Array[String] {
  sugar_required_tokens(root_app_shape_tokens())
}

///|
/// Types forwarded by the `moui/geometry` domain sugar package.
fn sugar_geometry_tokens() -> Array[String] {
  [
    "Point", "Size", "Rect", "Insets", "Constraints", "Axis", "Alignment", "MainAxisAlignment",
    "CrossAxisAlignment",
  ]
}

///|
/// Types forwarded by the `moui/graphics` domain sugar package.
fn sugar_graphics_tokens() -> Array[String] {
  [
    "Color", "Brush", "BorderStyle", "ShadowStyle", "RoundedRect", "PathSpec", "PathVerb",
    "ImageRun", "ImageFit", "BlendMode", "LayerSpec", "LayerMask", "FilterEffect",
    "ShadowSpec", "Transform2D", "ShaderEffectSpec",
  ]
}

///|
/// Types forwarded by the `moui/animation` domain facade package.
fn sugar_animation_tokens() -> Array[String] {
  ["Easing", "TransitionSpec", "TransitionStyle"]
}

///|
/// Types forwarded by the `moui/text` domain sugar package.
fn sugar_text_tokens() -> Array[String] {
  [
    "FontSpec", "FontFamily", "TextRange", "TextAlign", "FontFamilyStack", "TextRun",
  ]
}

///|
/// Types forwarded by the `moui/state` domain sugar package.
fn sugar_state_tokens() -> Array[String] {
  ["ColorScheme", "LayoutDirection", "FocusScope", "FocusScopeItem"]
}

///|
fn sugar_required_tokens(type_names : Array[String]) -> Array[String] {
  let tokens = ["\"wzzc-dev/moui/core\""]
  for type_name in type_names {
    tokens.push("pub using @core {type \{type_name}}")
  }
  tokens
}

///|
/// Returns `pub using @core {type X}` forbidden tokens for a sugar package:
/// every type forwarded by the *other* four sugar packages plus the
/// intentionally-unsugared low-frequency tokens (`CommandIntent`,
/// `FontFamilyStack`, `AccessibilityContrast`, ...). This prevents a sugar
/// package from leaking a type that belongs to a different domain or that the
/// policy leaves on `@core` direct.
fn sugar_cross_domain_forbidden_tokens(
  own_tokens : Array[String],
) -> Array[String] {
  let all = [
    "View", "Program", "Effect", "Subscription", "Feature", "ScopedFeature", "Theme",
    "Environment", "ViewEnvironment", "Point", "Size", "Rect", "Insets", "Constraints",
    "Axis", "Alignment", "MainAxisAlignment", "CrossAxisAlignment", "Color", "Brush",
    "BorderStyle", "ShadowStyle", "RoundedRect", "PathSpec", "PathVerb", "ImageRun",
    "ImageFit", "BlendMode", "LayerSpec", "LayerMask", "FilterEffect", "ShadowSpec",
    "Transform2D", "ShaderEffectSpec", "Easing", "TransitionSpec", "TransitionStyle",
    "FontSpec", "FontFamily", "TextRange", "TextAlign", "State", "Binding", "DerivedState",
    "ScrollState", "FocusState", "NavigationState", "ColorScheme", "LayoutDirection",
    "FocusScope", "FocusScopeItem", "CommandIntent", "KeyboardShortcut", "KeyModifiers",
    "DateValue", "FontFamilyStack", "AccessibilityContrast", "ContentSizeCategory",
    "ActionCommand", "ActionCommandMap", "CommandBinding", "ComponentContext", "ElementId",
    "SemanticsRole", "SemanticId",
  ]
  let forbidden : Array[String] = []
  for type_name in all {
    if !own_tokens.contains(type_name) {
      forbidden.push("pub using @core {type \{type_name}}")
    }
  }
  forbidden
}

///|
fn views_facade_core_alias_tokens() -> Array[String] {
  [
    // Control/command/theme workflow surface only — not domain value types.
    "ActionCommand", "ActionCommandMap", "CommandBinding", "CommandIntent", "KeyModifiers",
    "KeyboardShortcut", "ColorPalette", "TypographyScale",
  ]
}

///|
fn views_facade_host_alias_tokens() -> Array[String] {
  []
}

///|
fn views_facade_required_tokens() -> Array[String] {
  let tokens = [
    "\"wzzc-dev/moui/core\"", "pub fn[Msg] button(", "pub fn[Msg] column(", "pub using @style {type ButtonStyle}",
    "pub fn[Msg] checkbox_control(", "pub fn[Msg] navigation_stack_selected(", "pub using @style {type DatePickerMode}",
    "pub fn default_theme()", "pub fn light_theme()", "pub fn dark_theme()", "pub fn[Msg] text(",
    "pub fn[Msg] empty()", "pub fn[Msg] spacer(", "pub fn[Msg] picker(", "pub fn picker_item(",
    "pub fn[Msg] datepicker(", "pub fn[Msg] custom_layout(", "pub fn[Msg] custom_children_layout(",
    "pub fn[Msg] row(",
  ]
  for type_name in views_facade_core_alias_tokens() {
    tokens.push("pub using @core {type \{type_name}}")
  }
  for type_name in views_facade_host_alias_tokens() {
    tokens.push("pub using @host {type \{type_name}}")
  }
  tokens
}

///|
fn package_budgets() -> Array[PackageBudget] {
  // MoonBit 0.10.20 emits `@json.Json`/`@debug.Debug` qualifications and
  // `#derive(...)` attributes in `.mbti` output. The declaration counts below
  // are unchanged by that migration; only the line budgets are raised to the
  // formatter's new baseline.
  let budgets = [
    {
      label: "root facade (app-loop sugar)",
      path: "moui/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui\"",
      // Feature/ScopedFeature type forwards join the app-loop kernel set
      // (feature-scope-composition plan): +2 type lines, +2 declarations.
      max_lines: 43,
      max_pub_lines: 14,
      max_pub_all_lines: 0,
      required_tokens: root_facade_required_tokens(),
      forbidden_tokens: sugar_cross_domain_forbidden_tokens(
        root_app_shape_tokens(),
      ),
    },
    {
      label: "geometry sugar",
      path: "moui/geometry/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/geometry\"",
      max_lines: 40,
      max_pub_lines: 12,
      max_pub_all_lines: 0,
      required_tokens: sugar_required_tokens(sugar_geometry_tokens()),
      forbidden_tokens: sugar_cross_domain_forbidden_tokens(
        sugar_geometry_tokens(),
      ),
    },
    {
      label: "graphics sugar",
      path: "moui/graphics/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/graphics\"",
      max_lines: 80,
      max_pub_lines: 20,
      max_pub_all_lines: 0,
      required_tokens: sugar_required_tokens(sugar_graphics_tokens()),
      forbidden_tokens: sugar_cross_domain_forbidden_tokens(
        sugar_graphics_tokens(),
      ),
    },
    {
      label: "animation sugar",
      path: "moui/animation/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/animation\"",
      // SpringSpec / SpringState re-exports: plan spring-animation forwards
      // the spring value types next to the easing/transition sugars.
      max_lines: 27,
      max_pub_lines: 6,
      max_pub_all_lines: 0,
      required_tokens: sugar_required_tokens(sugar_animation_tokens()),
      forbidden_tokens: sugar_cross_domain_forbidden_tokens(
        sugar_animation_tokens(),
      ),
    },
    {
      label: "text sugar",
      path: "moui/text/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/text\"",
      max_lines: 30,
      max_pub_lines: 8,
      max_pub_all_lines: 0,
      required_tokens: sugar_required_tokens(sugar_text_tokens()),
      forbidden_tokens: sugar_cross_domain_forbidden_tokens(sugar_text_tokens()),
    },
    {
      label: "state sugar",
      path: "moui/state/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/state\"",
      max_lines: 28,
      max_pub_lines: 5,
      max_pub_all_lines: 0,
      required_tokens: sugar_required_tokens(sugar_state_tokens()),
      forbidden_tokens: sugar_cross_domain_forbidden_tokens(
        sugar_state_tokens(),
      ),
    },
    {
      label: "runtime facade",
      path: "moui/runtime/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/runtime\"",
      // ADR 0059 moved AppBuilder, PlatformEntry, AppLaunchRequest,
      // HostRuntimeDriver, and the host event adapters to moui/apphost.
      // Runtime keeps only the tree/state engine plus the semantics DTOs; its
      // production interface must not import backend, render, or apphost.
      // AppRuntime::capture_dev_transient / restore_dev_transient (+2 lines):
      // ADR 0068 transient handoff is a dev-only runtime capability; no new
      // type or production dependency joins the facade.
      // AppRuntime::set_devtools_sample_observer (+1 line): the dev-only
      // DevTools sampler hook; the publisher and its transport stay in the
      // `moui_devtools` addon.
      // AppRuntime::diagnostics_sink / push_diagnostics / drain_diagnostics
      // (+4 lines): the bounded renderer-frame diagnostics sink and its reader;
      // DevTools providers read snapshot() without owning the runtime.
      // Cursor projection: AppRuntime::pointer_cursor (+1 line) forwards the
      // runtime-resolved pointer style to the host pump.
      // Host overlay layer (+6 lines): the host-owned layer the driver mounts
      // for the view-level context menu — `pub struct HostOverlay` (with its
      // `// private fields` marker), `HostOverlay::from_view`,
      // `AppRuntime::set_host_overlay`, and the separator blank line.
      // Focused-text selection (+3 lines): select-all / caret placement /
      // explicit selection, so a host can pre-fill and position a prompt
      // without synthesizing a Ctrl/Cmd+A.
      // AppRuntime::pointer_position (+1 line): the anchor for that layer's
      // context menu comes from the runtime's own last pointer sample.
      // SemanticsSnapshot::from_frame_payload (+1 line): the dev hot bridge
      // host rebuilds a runtime snapshot from a transported
      // SemanticsFramePayload; the projection rules stay in the runtime.
      // SemanticsInspectorEntry::semantic_id / description (+2 lines): the
      // offline agent report exposes the app-authored address and description
      // already present on the committed node.
      // AppRuntime::needs_presentation (+1 line): the host pump asks the
      // runtime engine whether a frame still owes visible work; the decision
      // stays shared instead of being re-derived by each renderer.
      // Render error boundary (+15 lines, +4 pub, +2 pub(all)):
      // RuntimeRenderError / RuntimeRenderFailure plus the typed accessors and
      // AppRuntime::draw_frame_checked keep recoverable layout failures in the
      // runtime diagnostic surface instead of aborting the process.
      // Measured 824 / 539 / 21 before timeline animation.
      // Timeline hook (+13 lines, +4 pub, +1 pub(all)): set/clear_timeline_driver
      // and the TimelineTick tri-state let a caller-owned player hold or
      // release the redraw latch; TimelineTick's enum and derived trait lines
      // account for the pub(all) growth. Measured 837 / 545 / 22 after also
      // merging the render error boundary.
      max_lines: 837,
      max_pub_lines: 545,
      max_pub_all_lines: 22,
      required_tokens: [
        "\"wzzc-dev/moui/core\"", "pub struct AppRuntime", "pub fn[Model, Msg] new_program(",
        "pub fn[Model, Msg] new_program_with_dimensions(", "pub fn[Msg] new_view(",
        "pub fn[Model, Msg] AppRuntime::new_program(", "pub fn[Msg] AppRuntime::new_view(",
        "pub fn AppRuntime::draw_frame(", "pub fn AppRuntime::inspector_snapshot(Self) -> InspectorSnapshot",
        "pub fn AppRuntime::set_semantics_frames_enabled(", "pub fn AppRuntime::program_runtime_snapshot(Self) -> ProgramRuntimeSnapshot",
        "pub fn AppRuntime::read_semantics(", "pub fn AppRuntime::perform_semantics_action(",
        "pub struct SemanticsSnapshot", "pub struct SemanticsDelta", "pub(all) enum SemanticsActionDispatchError",
        "pub struct InspectorSnapshot", "pub struct ProgramRuntimeSnapshot", "pub struct RuntimeInspectorSnapshot",
        "pub struct RenderInspectorSnapshot", "pub struct ViewTreeInspectorSnapshot",
        "pub(all) enum EffectTaskCancelReason", "pub(all) enum SubscriptionCancelReason",
        "pub struct EffectPlanSummary", "pub struct SubscriptionPlanSummary", "pub fn InspectorSnapshot::runtime(Self)",
        "pub fn ProgramRuntimeSnapshot::dispatched_count(Self)", "pub fn[Msg] effect_plan_summary(",
        "pub fn[Msg] subscription_plan_summary(",
      ],
      forbidden_tokens: [
        "moui_theme", "RuntimeState", "ViewNode", "VirtualNode", "ErasedViewNode",
        "ViewSpec", "pub using @core {type AppRuntime}", "inner : @core.AppRuntime",
        "core_inspector_snapshot", "core_program_runtime_snapshot", "@core.InspectorSnapshot",
        "@core.ProgramRuntimeSnapshot", "\"wzzc-dev/moui/backend\"", "\"wzzc-dev/moui/render\"",
        "\"wzzc-dev/moui/apphost\"",
      ],
    },
    {
      label: "apphost facade",
      path: "moui/apphost/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/apphost\"",
      // ADR 0059: the single host orchestration seam. It may know runtime,
      // backend, and render; runtime/backend/render must not import it.
      // HostRuntimeDriver::diagnostics_sink (+2 lines) forwards the
      // runtime-owned sink to window frame hooks.
      // Cursor projection: HostRuntimeDriver::pointer_cursor (+1 line) is the
      // driver-owned read the window workflows use.
      // The view-level context menu lives in a `priv` driver field, so the
      // generated facade gains only the `// private fields` marker (+1 line):
      // no menu type or command table enters the public surface.
      // HostDriverHooks (+8 lines, +1 pub(all)): the opt-in seam a dev bridge
      // host passes through MacosHostAppOptions/LinuxHostAppOptions to override
      // semantics reads/actions, focused text input and frame augmentation.
      // Production host paths keep the defaults.
      // Shared idle-frame gate (+4 lines, +4 pub declarations): the driver
      // owns the request generations and scheduler cancellation that the
      // desktop and embedded host workflows share, so no renderer needs a
      // private copy of the clean-tick policy.
      // Apphost error boundary (+24 lines, +10 pub, +2 pub(all)):
      // AppHostError / AppHostFailure, the checked session resolver, and the
      // checked/non-zero launch entries make composition failures observable
      // at CLI and platform host boundaries.
      max_lines: 229,
      max_pub_lines: 111,
      max_pub_all_lines: 8,
      required_tokens: [
        "\"wzzc-dev/moui/core\"", "\"wzzc-dev/moui/runtime\"", "\"wzzc-dev/moui/backend\"",
        "\"wzzc-dev/moui/render\"", "pub struct AppBuilder", "pub struct AppLaunchRequest",
        "pub struct PlatformEntry", "pub fn run_app(", "pub(all) struct HostRuntimeDriver",
        "pub struct HostPlatformEventSources", "RedrawScheduler",
      ],
      forbidden_tokens: ["moui_theme", "RuntimeState", "ViewNode", "ViewSpec"],
    },
    {
      label: "core",
      path: "moui/core/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/core\"",
      // SurfaceMetrics is the single backend/render-neutral surface DTO.
      // Semantics DTO expansion adds roles, relations, ranges, text metadata,
      // live announcements, and typed actions in one intentional migration.
      // The keystroke-path text-edit primitive replace_text_range_edit adds
      // one signature line. The pointer-selection-origin field docs add two.
      // Feature composition (feature-scope-composition plan) adds the
      // Feature five-tuple factories/runtime accessors, Feature::scope, the
      // ScopedFeature handle, and Program::from_feature: +19 lines, +12 pub.
      // Semantic path targeting (semantic-id-ergonomics-and-path-targeting
      // plan) adds SemanticsPathSegment, the SemanticsTarget::ByPath variant,
      // and SemanticId::new: +14 lines, +5 pub, +1 pub(all); View::on_tap_with_frame +1 line, +1 pub; View::on_hover +1 line, +1 pub.
      // ViewSemanticsInfo::overlaying (modifier semantics overlay merge)
      // adds +1 line, +1 pub.
      // View::on_secondary_tap_with_frame (MoUI Studio blocks context menu)
      // adds +1 line, +1 pub: `on_secondary_tap` carries a fixed message,
      // which opens a menu but cannot say *which* item it is for; canvas
      // surfaces that own their hit-testing need the pointer point, exactly
      // like `on_tap_with_frame` already provides for primary taps.
      // SemanticsFramePayload (TUI output path decision B): DrawFrame gains an
      // opt-in `semantics` field so a non-pixel renderer projects the committed
      // tree from the frame it already receives, instead of reaching back into
      // the runtime mid-paint. It is a carrier only — quantization, clipping and
      // overlap repair stay in the consuming renderer — and pixel hosts never
      // build it. +6 lines, +11 pub.
      // Modifier descriptor structs are package-private: -248 lines, -49 pub,
      // -49 pub(all).
      // Inert modifier APIs removed: `spacing`, `layout_priority`,
      // `main_axis_alignment`, `cross_axis_alignment`, `intrinsic_width`,
      // `intrinsic_height` (-7 lines, -6 pub). `ChildLayoutInfo.priority` was
      // never populated and is removed with them.
      // Pointer-input parity: +2 lines, +1 pub. `text_word_range_at` is the
      // word-boundary subset double-click selection needs, and
      // `TextControlStateContext.reveal` is the rect a text view publishes so a
      // scrolling ancestor can bring a caret back into view. `PointerEvent.time_ms`
      // was removed with them: only Linux ever filled it, so gesture timing read
      // zero on macOS, Windows and Web while `ctx.now_ms` was already the
      // runtime's single clock.
      // Multi-pointer transport adds +2 lines, +0 pub: `PointerEvent.id` and
      // `pressure` are fields of an existing `pub(all)` struct, defaulted in
      // `PointerEvent::new` so no call site changes. They are transport-only
      // until §7; the runtime keys capture and the frame-tick re-sample by id.
      // RTL mirroring adds +3 lines, +2 pub: `Rect::mirrored_x` and
      // `Insets::mirrored` are the one copy of the mirror formula, so the views
      // helpers that each subpackage used to keep can be deleted instead of
      // duplicated; `direction` labels on `AlignmentGuideSet::from_size` and
      // `ChildLayoutInfo::new` and `OverlayPlacementContext.layout_direction`
      // are existing surfaces widened, not new ones.
      // Atlas source window adds +2 lines, +1 pub: `ImageRun.src_rect` is a
      // field of an existing `pub(all)` struct, defaulted to `None` in
      // `ImageRun::new` so no call site changes semantics. Without it a sprite
      // or tile atlas cell cannot be named at all — `fit` derives the source
      // crop from the whole image, so the only workaround was clip plus a
      // negative frame offset, which breaks hit testing and damage bounds.
      // is_copy_shortcut / is_cut_shortcut / is_paste_shortcut complete the
      // shortcut predicate set: select-all, undo and redo existed but the
      // clipboard chords did not, so Ctrl+C / Ctrl+X / Ctrl+V had no matcher on
      // any platform. +6 lines, +3 pub.
      // effective_theme on ViewLayoutContext / ViewPaintContext /
      // ViewEventContext is the single ambient-theme resolution point
      // (ADR 0036, plan hot-path-invalidation-boilerplate-convergence B1): the
      // pinned-theme-wins fallback that 21 views call sites previously
      // hand-wrote as `theme.unwrap_or(ctx.environment.theme)`. +3 lines, +3 pub.
      // Grouped `ViewSemanticsInfo` construction helpers (plan
      // cohesion-governance-convergence B1) are pure additions over the flat
      // 26-field struct and `new`: `hidden`/`transparent`/`leaf`/`container`/
      // `text_field` encode the five construction shapes observed across the
      // repo's 90+ `new()` call sites so controls stop restating
      // `composition=` on every leaf. The struct and `new` are unchanged.
      // +5 lines, +5 pub.
      // W1.2a ViewMemo: +6 lines, +3 pub; W1.4 caller-owned stats: +11, +8; W2.4 child_transform: +1, +0.
      // N1 ViewBuilderCache: +20 lines, +14 pub. The advanced surface needs
      // two keyed constructors, stats getters, manual remove/clear, and the
      // derived equality/debug declarations. It stays advanced core rather
      // than entering the root app facade.
      // ProgramStateTransport / ProgramStatePersistence (+16 lines, +10 pub):
      // the state-preserving dev restart contract (plan dev-state-persistence).
      // The two closure records stay pure in core so the runtime can restore
      // and save the model without an I/O dependency, while transports are
      // built at the composition root. Program::with_state_persistence and
      // the runtime_state_persistence accessor mirror the runtime_* pattern.
      // SpringSpec / SpringState / spring_progress (+32 lines, +19 pub, +2
      // pub(all)): plan spring-animation — physical damping-ratio springs for
      // TransitionSpec::with_spring plus the interruptible stateful solver
      // (value + velocity accessors) for app-driven motion. Motion value
      // types are core protocol surface like the rest of animation.mbt.
      // GestureEvent / GestureKind / GesturePhase / View::on_gesture /
      // AppEvent::Gesture (+33 lines, +26 pub, +3 pub(all)): plan §7 —
      // OS-recognized trackpad gestures join the core event protocol the same
      // way pointer/keyboard events live there; the host recognizer has
      // already done the multi-finger work, so core carries only the sample
      // DTO and the observer modifier.
      // TextLayoutInput.direction (+1 line, +0 pub: the field rides the
      // existing struct line; the ctor parameter widens the same line):
      // RTL step 1 — the measurement input carries the run-internal base
      // direction and the fallback provider honors it.
      // PinchGestureEvent / View::on_pinch (+~40 lines, +5 pub, +1 pub(all)):
      // plan §7 touch recognizer — the two-finger pinch/rotation recognizer
      // is a view-side modifier over the §4 id streams; core carries the
      // sample DTO, the recognition state, and the observer modifier.
      // ViewStateEntry (+1 pub(all)): ADR 0068 exports opaque slot entries so
      // the dev transport can move transient state without exposing slot
      // value types.
      // Desktop preset / LayoutScale (+11 lines, +11 pub, +1 pub(all)):
      // ADR 0071 — the size-only layout scale (control height/padding, row,
      // card/overlay/dialog padding), its default/desktop constructors, the
      // Theme accessor, and the desktop typography/radius/shadow/palette
      // constructors the preset resolver composes. The size values are
      // neutral protocol data, not control style tokens.
      // FontFeature (+8 pub): ADR 0071 typography slice.
      // GradientStop/GradientAxis/StopsGradientSpec + helpers (+14 lines,
      // +14 pub, +2 pub(all)): V3 gradient primitives, paint protocol data.
      // System accent (+1 line, +4 pub): `Environment.system_accent` plus
      // `with_system_accent`, `resolve_theme_with_accent`, and
      // `Color::from_argb` carry the host-reported OS accent as an additive
      // environment input; `resolve_desktop_theme` gains an optional argument.
      // Raw pointer/key observers (+2 lines, +2 pub): `View::on_pointer` and
      // `View::on_key` expose continuous canvas input without owning press
      // state; the p5 sketch adapter consumes them for hover/wheel/keyboard.
      // KeyboardEvent.code (+1 line): hosts report the DOM-style physical key
      // alongside the logical key; p5 passes it through unchanged.
      // View::on_keyboard_input (+1 line): one focusable wrapper carries both
      // keyboard and IME TextInput streams for canvas surfaces.
      // RgbaBuffer (+14 lines, +9 pub): the one neutral writable RGBA8
      // pixel buffer and its public PNG encode entry; no renderer dependency,
      // drawn via encoded ImageRun.
      // StrokeCap/StrokeJoin + PathSpec fields (+24 lines, +8 pub, +2 pub_all):
      // explicit path stroke styling for vector/creative canvases.
      // Path clip (path-clip-command plan) adds PushPathClip/PopPathClip and
      // PathSpec::shape_bounds: +3 lines, +1 pub. shape_bounds excludes stroke
      // inflation, which is what a clip scope needs.
      // TextRun stroke fields (+2 lines, +0 pub: fields ride existing struct
      // lines; the ctor widens the same lines): stroke-text protocol for
      // canvas-style outlined text; Skia draws the outline under the fill.
      // Advanced blend modes (+7 lines, +0 pub): Add/Difference/Exclusion/
      // HardLight/SoftLight/ColorDodge/ColorBurn join the layer blend enum;
      // Skia/Sun/Canvas2D implement them, WGPU/Metal degrade to source-over.
      // BlendMode::Source (+1 line): exact-replace compositing for pixel
      // overlays; Skia Src / Sun Source / Canvas2D copy.
      // Budget re-accounting 2026-11-19 (p5 canvas slice that landed
      // before dev had CI): measured 3058 / 1293 / 158. The additive
      // entries above (RgbaImage, on_pointer/on_key, KeyboardEvent.code,
      // on_keyboard_input, StrokeCap/StrokeJoin, PathSpec, blend modes)
      // shipped without their ceiling raise; this registration clears
      // the standing drift. The later buffer extraction renamed it to the
      // neutral RgbaBuffer and added its PNG encode entry: measured
      // 3059 / 1294 / 158.
      // 0.9.0 tree/label/menu increment: View::on_context_menu_key (+1 pub),
      // the keyboard route for the menu key that had only a pointer path.
      // 0.9.1 semantics completion: SemanticsRole::TabList/Toolbar/MenuItem
      // (+3 lines, +0 pub): three additive role variants so tab strips,
      // toolbars and menu rows stop collapsing into Group/Label.
      // Declarative in-app drag-and-drop (plan declarative-drag-and-drop):
      // DragPayload / DragSource / DropTarget / DragDeclaration / DragPhase /
      // ViewDragContext / ViewDragResult / DragEnd plus View::draggable,
      // View::drop_target, View::drag_declaration, View::dispatch_drag, the
      // ViewNode declaration channel, and the AnyModifier drag vtable slots.
      // This is cross-runtime pointer-protocol data (the runtime recognizer
      // consumes it; renderers never see it), so it belongs beside the
      // existing drag/gesture event protocol in core. Measured
      // 3134 / 1310 / 166; CommandIntent::Interrupt makes it 3135 (+1 line, +0 pub).
      // Slot-owned spring modifiers (plan spring-animation P2): View::spring_offset,
      // View::spring_opacity, View::spring_scale and SpringState::with_velocity
      // add four public declarations across four generated lines. Measured
      // 3137 / 1314 / 166.
      // Measured 3137 / 1314 / 166 before timeline animation.
      // Timeline animation (plan animation-timeline) adds the renderer-neutral
      // keyframe/composition/playback protocol and EasingCurve: measured
      // 3268 lines / 1356 pub / 179 pub(all). The 46 advanced-protocol
      // declarations reuse the existing animation family instead of creating
      // app-facing control vocabulary.
      // Event propagation adds EventPhase plus the explicit result controls:
      // measured 3297 / 1373 / 180.
      max_lines: 3297,
      max_pub_lines: 1373,
      max_pub_all_lines: 180,
      required_tokens: [
        "pub struct View[Msg]", "View::map", "pub(all) struct Theme", "type Program[Model, Msg]",
        "pub(all) struct SurfaceMetrics", "SurfaceMetrics::from_logical", "SurfaceMetrics::new",
        "pub(all) enum Effect", "type Subscription", "pub(all) struct DrawFrame",
        "pub struct SemanticsFramePayload", "pub(open) trait ViewNode", "View::from_node",
        "View::identity", "View::children", "View::layout", "View::paint", "View::event",
        "View::text_command_result", "View::accepts_focus", "pub(all) struct ViewIdentity",
        "pub(all) struct ViewLayoutContext", "pub(all) struct ViewLayoutResult",
        "pub(all) struct ViewPaintContext", "pub(all) struct ViewPaintPlan", "pub(all) struct ViewPaintLayer",
        "pub(all) struct ViewEventContext", "pub(all) struct ViewEventResult", "pub(all) enum ViewDirtyHint",
        "ViewClean", "ViewPaintDirty", "pub(all) struct ViewTextCommandResult", "pub(all) struct ViewSemanticsInfo",
        "pub(all) struct ViewStateContext", "pub struct DeclarationKey", "pub struct ViewDeclaration",
        "pub struct SemanticId", "pub struct SemanticsNodeId", "pub struct SemanticsGeneration",
        "pub(all) enum SemanticsActionKind", "pub(all) enum SemanticsAction", "pub(open) trait ViewStateValue",
        "pub struct ViewStateSlot", "pub struct ViewStateSlots", "ViewStateContext::read_slot",
        "RgbaBuffer::to_png_bytes", "ViewStateContext::with_slot", "ViewStateContext::without_slot",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui_theme", "\"wzzc-dev/moui_skia_renderer\"", "SkiaRasterRenderer",
        "VirtualNode", "View::virtual_node", "View::view_node", "View::virtual_node_ops",
        "View::view_node_ops", "View::ops", "View::custom", "View::node(", "pub struct ViewNode",
        "pub(all) struct ViewNode", "ViewNode::new", "type ViewNode[", "View::empty(",
        "View::text(", "View::button(", "View::image(", "View::web_view(", "View::flex(",
        "View::spacer(", "View::frame_node(", "View::stack(", "View::scroll(", "View::grid(",
        "View::list(", "View::custom_view(", "View::custom_children_layout(", "View::component(",
        "View::checkbox(", "View::controlled_checkbox(", "View::text_field(", "View::controlled_text_field(",
        "View::rich_text_editor(", "View::controlled_rich_text_editor(", "View::picker(",
        "View::controlled_picker(", "View::datepicker(", "View::controlled_datepicker(",
        "View::search_bar(", "View::controlled_search_bar(", "pub(all) struct EffectDescriptor",
        "pub(all) struct SubscriptionDescriptor", "type AppRuntime", "AppRuntime::",
        "ViewLoweringSink", "View::lower_for_runtime(", "View::primitive_empty_view(",
        "View::primitive_text_view(", "View::primitive_button_view(", "View::primitive_image_view(",
        "View::primitive_web_view(", "View::primitive_flex_view(", "View::primitive_spacer_view(",
        "View::primitive_frame_view(", "View::primitive_stack_view(", "View::primitive_scroll_view(",
        "View::primitive_grid_view(", "View::primitive_list_view(", "View::primitive_custom_view(",
        "View::primitive_custom_children_layout_view(", "View::primitive_component_view(",
        "View::primitive_checkbox_view(", "View::primitive_controlled_checkbox_view(",
        "View::primitive_text_field_view(", "View::primitive_controlled_text_field_view(",
        "View::primitive_rich_text_editor_view(", "View::primitive_controlled_rich_text_editor_view(",
        "View::primitive_picker_view(", "View::primitive_controlled_picker_view(",
        "View::primitive_datepicker_view(", "View::primitive_controlled_datepicker_view(",
        "View::primitive_search_bar_view(", "View::primitive_controlled_search_bar_view(",
        "type RuntimeKernel", "RuntimeKernel::", "type RuntimeState", "RuntimeState::",
        "type ElementNode", "ElementNode::", "type ElementTree", "ElementTree::",
        "type ViewSpec", "pub(all) enum ViewSpec", "pub enum ViewSpec", "pub(all) struct InspectorSnapshot",
        "pub(all) struct ProgramRuntimeSnapshot", "pub(all) struct RuntimeInspectorSnapshot",
        "pub(all) struct RenderInspectorSnapshot", "pub(all) struct ViewTreeInspectorSnapshot",
        "pub(all) struct LayoutInspectorSnapshot", "pub(all) struct SemanticsInspectorSnapshot",
        "pub(all) struct ViewInspectorSummary", "DatePickerMode", "EffectPlanSummary",
        "SubscriptionPlanSummary", "EffectRuntimeOp", "Effect::plan_summary(", "Effect::runtime_ops(",
        "Subscription::plan_summary(", "Theme::default(", "Environment::default(",
        "BuildContext", "ComponentContext::new(", "type FrameProfile", "FrameProfile::capture(",
        "InspectorSnapshot::from_runtime(", "RuntimeInspectorSnapshot::from_runtime(",
        "ViewTreeInspectorSnapshot::from_runtime(", "LayoutInspectorSnapshot::from_runtime(",
        "RenderInspectorSnapshot::from_runtime(", "SemanticsInspectorSnapshot::from_runtime(",
        "RouteFocusStore::restore(", "RouteFocusStore::restore_location(", "ComponentContext::new_for_runtime",
        "RichText", "SheetPresentationMode", "type ElementId", "ElementId::",
      ],
    },
    {
      label: "views facade",
      path: "moui/views/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/views\"",
      // 691 -> 694 / 329 -> 331 (+2 declarations, +3 lines): the flow/wrap
      // layout primitives join the facade (+2), and `text` / `tooltip` grew
      // one optional parameter each (`wrap`, `theme`). flow is used by the
      // framework's own data_filter_bar / data_selection_toolbar; wrap and
      // the extended text are the app-facing layout vocabulary.
      // Inert `layout_priority` / `intrinsic_width` / `intrinsic_height`
      // helpers removed with their core modifiers (-6 lines, -3 pub).
      // 694 -> 696 / 331 -> 333 (+2 declarations, +2 lines): `range_slider`
      // and `type SliderRange` join the facade — the two-thumb range control
      // is app-facing vocabulary alongside `slider`.
      // 696 -> 697 / 333 -> 334 (+1 declaration, +1 line): `carousel` joins
      // the facade — the swipeable page surface is app-facing vocabulary.
      // 697 -> 698 / 334 -> 335 (+1 declaration, +1 line):
      // `refresh_indicator` joins the facade — the pull-to-refresh surface is
      // app-facing vocabulary.
      // 698 -> 709 / 335 -> 341 (+6 declarations, +11 lines): the automatic
      // route transition parameters join the facade — `type RouteTransition`,
      // `type RouteTransitionKind`, and the four constructors behind
      // `router_stack`/`navigation_stack_selected`'s `transition~` parameter.
      // 709 -> 713 / 341 -> 343 (+2 declarations, +4 lines): `color_picker`
      // and `color_picker_default_swatches` join the facade — the token-grid
      // picker is app-facing vocabulary.
      // 713 -> 730 / 343 -> 349 (+5 declarations, +17 lines): ADR 0071 —
      // `desktop_light_theme` / `desktop_dark_theme` expose the first-party
      // preset, and `minimal_theme_spec` / `desktop_theme_spec` /
      // `theme_from_spec` give apps the resolver-driven path so a system
      // scheme change keeps the preset.
      // 730 -> 751 (+11 declarations): icon_svg/Lucide/SF bridge, plus
      // `material` and `scroll_edge` from the V3 material slice.
      // 751 -> 755 / 359 -> 361: `CursorStyle` and `CursorIcon` join the
      // facade (issue #25) so app code can name a pointer shape without
      // importing a platform package.
      // 755 -> 757 / 361 -> 362: `inline_edit` joins the facade (0.9.1).
      // 757 -> 759 / 362 -> 363: `button(size=...)` adds a `ButtonSize`
      // parameter and the facade re-exports `type ButtonSize` for apps.
      // 759 -> 763 / 363 -> 365: `switch` and `switch_control` join the
      // facade — `toggle` now delegates to the real track-and-thumb switch, and
      // apps can name it directly instead of inheriting a checkbox look.
      // 763 -> 765 / 365 -> 366: `tree_view_virtualized` joins the facade as
      // the additive fixed-height windowing entrypoint; `tree_view` keeps its
      // original signature, so callers opt in explicitly for large trees.
      // grid_template adds +1 constructor and +3 type re-exports (+8 lines).
      // table_virtualized adds the fixed-row-height windowed table (+2 lines).
      max_lines: 775,
      max_pub_lines: 371,
      max_pub_all_lines: 21,
      required_tokens: views_facade_required_tokens(),
      forbidden_tokens: [
        "pub using @core {type Color}", "pub using @core {type ColorScheme}", "pub using @core {type Point}",
        "pub using @core {type Brush}", "pub using @core {type FontSpec}", "pub using @core {type State}",
        "pub using @core {type Rect}", "ViewSpec", "ViewNode", "VirtualNode", "RuntimeState",
        "HostWindowRenderer", "SkiaRasterRenderer", "RichText", "rich_text_", "markdown_editor",
        "pub fn[Msg] raw_", "RawPickerOption", "RawDatePickerDisplayMode", "pub using @core {type ComponentContext}",
        "pub using @core {type FocusScope}", "pub using @core {type FocusScopeItem}",
        "pub using @core {type FontFamilyStack}", "pub using @core {type ImageFit}",
        "pub using @core {type ImageRun}", "pub using @core {type TextRun}", "pub using @core {type BlendMode}",
        "pub using @core {type Easing}", "pub using @core {type FilterEffect}", "pub using @core {type LayerMask}",
        "pub using @core {type LayerSpec}", "pub using @core {type PathSpec}", "pub using @core {type PathVerb}",
        "pub using @core {type RoundedRect}", "pub using @core {type ShaderEffectSpec}",
        "pub using @core {type ShadowSpec}", "pub using @core {type Transform2D}",
        "pub using @core {type TransitionSpec}", "pub using @core {type TransitionStyle}",
        "pub using @core {type ElementId}", "pub using @core {type SemanticsRole}",
      ],
    },
    {
      label: "backend protocols",
      path: "moui/backend/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/backend\"",
      // +1 line: Event::Gesture carries the core gesture sample through the
      // shared host event model (plan §7), so platform decode layers have one
      // host event type to land OS-recognized gestures on.
      // +1 line: Event::AccentColorChanged(UInt32) carries the host system
      // accent (packed 0xAARRGGBB) to the apphost driver.
      // Window chrome controls (issue #24): Maximize/Restore/SetFullscreen/
      // SetDecorationsWindow join WindowRequest (+2 lines) and WindowRecord
      // gains observed maximized/fullscreen state (+2). Both are logical window
      // state transitions, i.e. exactly what this layer owns.
      // +1 line / +1 pub: WindowRequests::is_unavailable lets backends detect
      // an unwired composition-root port and install their own request queue,
      // so app-driven window requests cannot vanish silently.
      // +1 line: Event::MaximizedChanged(Bool) carries the observed maximize
      // flip from the host (compositor shortcut, tiling gesture, CSD request,
      // double-click zoom) into the window record, so every maximize/restore
      // source converges on one observed-state event (window PR #3).
      max_lines: 737,
      max_pub_lines: 269,
      max_pub_all_lines: 55,
      required_tokens: [
        "pub(all) enum Event", "pub(all) struct WindowId", "pub struct WindowRequests",
        "pub struct HostServiceBridge", "pub struct PlatformViewPlugin",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui_skia_renderer\"", "\"wzzc-dev/moui_wgpu_renderer\"", "SkiaRasterRenderer",
        "WindowRegistry", "WindowRequestQueue", "ServiceAsyncQueue", "Coordinator",
      ],
    },
    {
      label: "render protocols",
      path: "moui/render/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/render\"",
      // HostSurface erases native handle meaning; RendererProvider binds one
      // per-window RendererSession at the composition boundary.
      // +2 lines: RendererBackendKind::TerminalAnsiNative and
      // RendererFamily::Terminal, the protocol names the cell projector needs.
      // +2 lines again: RendererBackendKind::NativeDirectGpu and
      // RendererFamily::Metal, the identity a no-Skia host GPU surface needs.
      // +11/+6/+1(all) for SurfaceDamageCapability; default FullSurfaceOnly.
      // +1 line / +1 pub (Phase 2C): RendererSession::reset_caches drops
      // source-keyed host caches after a dev-hot plugin swap (ADR 0077).
      // +23 / +11 / +2(all): the fail-closed partial-present contract adds
      // PartialPresentCapability, PartialPresentFrameDecision, and the optional
      // RendererSession::new wiring while every current presenter stays
      // Unsupported. Measured 679 / 297 / 34.
      max_lines: 679,
      max_pub_lines: 297,
      max_pub_all_lines: 34,
      required_tokens: [
        "RendererBackendKind", "RendererDescriptor", "RendererProvider", "RendererBindResult",
        "RendererSession", "HostSurface", "NativeSurface", "FrameToken", "RenderFrameSubmission",
        "RendererEvent", "RenderFrameResult",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui/backend\"", "SkiaRasterRenderer", "RendererProviderRegistry",
        "ImageResourceLifecycle", "AsyncImageLoader", "ImageResourceRepaintTracker",
        "RendererFactory", "RendererProviderBinding", "WindowRenderer", "SurfaceDescriptor",
        "SurfaceRoute", "Metal", "HWND", "Wayland", "Vulkan", "EGL", "D3D",
      ],
    },
    {
      label: "core diagnostics",
      path: "moui/core/diagnostics/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/core/diagnostics\"",
      // Leaf envelope shared by runtime/render/backend/devtools. It carries no
      // core/backend/render imports, so every layer can produce it without a
      // dependency inversion.
      max_lines: 69,
      max_pub_lines: 24,
      max_pub_all_lines: 3,
      required_tokens: [
        "pub(all) enum DiagnosticSeverity", "pub(all) enum DiagnosticDomain", "pub(all) struct DiagnosticEvent",
        "pub struct DiagnosticSink",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui/runtime\"", "\"wzzc-dev/moui/backend\"", "\"wzzc-dev/moui/render\"",
        "moui_theme",
      ],
    },
    {
      label: "render common",
      path: "moui/render/common/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/render/common\"",
      // `image_src_window` adds +2 lines, +1 pub: the clamp that turns a
      // caller-supplied atlas window into a drawable one, shared so every
      // raster renderer agrees that a window with no image overlap skips the
      // draw instead of falling back to the whole image.
      max_lines: 432,
      max_pub_lines: 167,
      max_pub_all_lines: 15,
      required_tokens: [
        "pub struct ImageResourceLifecycle", "pub fn resolve_renderer", "pub fn renderer_feature_capability",
        "pub struct GpuRenderWorker",
      ],
      forbidden_tokens: ["\"wzzc-dev/moui/backend\"", "SkiaRasterRenderer"],
    },
    {
      label: "native text model",
      path: "moui/render/native_text/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui/render/native_text\"",
      // Extracted from `moui_wgpu_renderer` so platform text providers
      // (CoreText / DirectWrite / fontconfig / cosmic) and any future
      // renderer share one model instead of importing the diagnostic wgpu
      // renderer package. Budget = current surface exactly: growth here is a
      // cross-renderer protocol change, not a renderer-local convenience.
      max_lines: 96,
      max_pub_lines: 46,
      max_pub_all_lines: 1,
      required_tokens: [
        "pub struct NativePlatformTextProvider", "pub struct NativeTextCache", "pub fn native_text_system_with_engine",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui_wgpu_renderer\"", "\"wzzc-dev/moui/backend\"", "SkiaRasterRenderer",
        "WgpuRenderer", "RendererHandle", "HostWgpuSurface",
      ],
    },
    {
      label: "skia renderer",
      path: "moui_skia_renderer/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui_skia_renderer\"",
      // SkiaSurfaceRoute derives Hash (hash/hash_combine) so renderer-side
      // struct-key caches can key routes without string interpolation:
      // +2 lines, +2 pub declarations.
      // +1 line / +1 pub (Phase 2C): reset_host_caches clears source-keyed
      // renderer caches after a dev-hot plugin swap (ADR 0077).
      // +31 lines / +18 pub / +1 pub(all): the partial-repaint observability
      // contract (issue #45) exposes the per-frame requested/effective damage,
      // fallback reason, target, and draw/copy/present timing, plus the
      // capability report that separates persistent backing from drawable
      // retention.
      // +4 lines / +3 pub: SkiaRendererError stage, recoverability, and
      // diagnostic accessors let renderer-binding failures degrade through the
      // provider rejection path with a machine-readable diagnostic.
      // +1 line / +1 pub: the capability report now exposes its typed
      // partial-present capability. Measured 331 / 190 / 8.
      max_lines: 331,
      max_pub_lines: 190,
      max_pub_all_lines: 8,
      required_tokens: [
        "SkiaRasterRenderer", "skia_available", "skia_image_load_completion",
      ],
      forbidden_tokens: ["\"wzzc-dev/moui/backend\""],
    },
    {
      label: "webgpu adapter",
      path: "moui_web_renderer/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui_web_renderer\"",
      max_lines: 190,
      max_pub_lines: 92,
      max_pub_all_lines: 2,
      required_tokens: [
        "WebGpuHostCall", "WebGpuHostError", "WebGpuWasmRenderer",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui/backend\"", "SkiaRasterRenderer", "WgpuRenderer",
      ],
    },
    {
      label: "native wgpu renderer",
      path: "moui_wgpu_renderer/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui_wgpu_renderer\"",
      // 154/77/3 -> 116/55/2: the native text model moved to
      // `moui/render/native_text`; what remains here is the re-export block
      // that keeps host entrypoints naming the engine through this renderer.
      max_lines: 119,
      max_pub_lines: 55,
      max_pub_all_lines: 2,
      required_tokens: [
        "NativeTextEngine", "HostWgpuSurface", "NativeTextLayout",
      ],
      forbidden_tokens: ["\"wzzc-dev/moui/backend\"", "SkiaRasterRenderer"],
    },
    {
      label: "native metal renderer",
      path: "moui_metal_renderer/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui_metal_renderer\"",
      // 34/9/0, then 48/13/0 with L2: the provider factory, its descriptor and
      // capability self-report, the offscreen pixel proof, the real-provider text
      // smoke, and `metal_frame_report` (the L2 "not silent" channel: a host can
      // ask what a command stream would cost on any host, since `RendererEvent`
      // has no diagnostics sink and an unread event variant would be decoration).
      // 53 with L2b/L2c, all of it inside the one report struct: image decode
      // counters, then the layer, blend, filter, retained-layer and shader-effect
      // counters. The renderer itself, its geometry, glyph atlas, image cache and
      // frame types stay package-private.
      // 56 with the retained-layer cache: three more fields of that same
      // `MetalFrameReport` (`retained_layers_cached` / `_updated` / `_evicted`) so
      // a host can tell a hit from a rebuild from an eviction. No new declaration,
      // type or function leaves the package — `metal_retained.mbt` is
      // package-private, and the cache is reachable only through the counters.
      // 57 with the decoded-image budget: one more `MetalFrameReport` field
      // (`image_textures_released`); no other public declaration changed.
      max_lines: 57,
      max_pub_lines: 13,
      max_pub_all_lines: 0,
      required_tokens: [
        "NativeTextEngine", "metal_proof_pixels", "metal_text_smoke",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui/backend\"", "SkiaRasterRenderer", "WgpuRenderer",
      ],
    },
    {
      label: "native text protocol",
      path: "moui_text_providers/text_protocol/pkg.generated.mbti",
      package_token: "package \"wzzc-dev/moui_text_providers/text_protocol\"",
      max_lines: 60,
      max_pub_lines: 23,
      max_pub_all_lines: 0,
      required_tokens: [
        "NativeFontRegistrationPayload", "native_measure_layout_from_bytes",
      ],
      forbidden_tokens: [
        "\"wzzc-dev/moui/backend\"", "HostWindowRenderer", "WgpuRenderer", "HostWgpuSurface",
        "RendererHandle",
      ],
    },
  ]
  budgets.append(backend_common_package_budgets())
  budgets
}

///|
fn legacy_core_family_budgets() -> Array[LegacyCoreFamilyBudget] {
  [
    {
      label: "control styles and picker model",
      tokens: [
        "ButtonStyle", "TextFieldStyle", "ChoiceControlStyle", "ProgressStyle", "SliderStyle",
        "PickerStyle", "FeedbackStyle", "BadgeStyle", "FormValidationStyle", "PickerItem",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "form workflow helpers",
      tokens: [
        "FormFieldError", "FormValidationResult", "FormValidationSummary", "FormValidationStyle",
        "FormFieldState", "FormValidationRule", "FormController", "required_field",
        "validate_form",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "rich text editor domain model",
      tokens: [
        "RichTextDocument", "RichTextBlock", "RichTextRun", "RichTextInputTransform",
        "RichTextFormatter", "RichTextTable", "RichTextTableCell", "RichTextSourceRange",
        "RichTextDecoration", "rich_text_document_", "rich_text_editor_",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "WebView platform service model",
      tokens: [
        "WebViewSpec", "WebViewCommand", "WebViewEvent", "WebViewNavigationPolicy",
        "PlatformViewPlacement::web_view", "WebView(String",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "routing and history controller",
      tokens: [
        "RouteHistoryState", "RouteDescriptor", "RouterState", "RouteFocusStore",
        "RouteLocation", "RouterSnapshot", "resolve_route",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "datepicker control semantics",
      tokens: ["DatePickerMode", "DatePickerDisplayMode"],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "runtime diagnostics summary contract",
      tokens: [
        "EffectPlanSummary", "SubscriptionPlanSummary", "EffectRuntimeOp", "plan_summary",
        "runtime_ops",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "design default theme helpers",
      tokens: [
        "Theme::default", "Environment::default", "Theme::light", "Theme::dark",
        "default_theme", "light_theme", "dark_theme",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
    {
      label: "runtime diagnostics snapshots",
      tokens: [
        "RuntimeInspectorSnapshot", "ProgramRuntimeSnapshot", "ViewTreeInspectorSnapshot",
        "RenderInspectorSnapshot", "InspectorSnapshot", "LayoutInspectorSnapshot",
        "SemanticsInspectorSnapshot", "ViewInspectorSummary",
      ],
      max_occurrences: 0,
      target_occurrences: 0,
    },
  ]
}

///|
fn line_count(text : String) -> Int32 {
  let end = for index = text.length(); index > 0; {
    if text[index - 1] == '\n' {
      continue index - 1
    } else {
      break index
    }
  } nobreak {
    0
  }
  if end == 0 {
    return 0
  }
  let mut count = 1
  for index in 0..<end {
    if text[index] == '\n' {
      count += 1
    }
  }
  count
}

///|
fn count_lines_with_prefix(text : String, prefix : String) -> Int32 {
  let mut count = 0
  for line_view in text.split("\n") {
    let line = line_view.to_owned()
    if line.has_prefix(prefix) {
      count += 1
    }
  }
  count
}

///|
fn read_repo_text(repo_root : String, path : String) -> Result[String, String] {
  @tools.read_required_text(@tools.resolve_path(repo_root, path), path)
}

///|
fn skipped_directory_name(name : String) -> Bool {
  name == ".git" ||
  name == ".mooncakes" ||
  name == "_build" ||
  name == "artifacts"
}

///|
fn read_dir_names(
  path : String,
  label : String,
) -> Result[Array[String], String] {
  if !@tools.directory_exists(path) {
    return Err(label + " is missing: " + path)
  }
  let entries : Array[String] = @fs.read_dir(path).to_owned() catch {
    _ => return Err(label + " could not be read: " + path)
  }
  entries.sort()
  Ok(entries)
}

///|
fn collect_mbt_files(
  repo_root : String,
  relative_dir : String,
  files : Array[String],
  failures : Array[String],
) -> Unit {
  let absolute_dir = @tools.resolve_path(repo_root, relative_dir)
  let entries = match read_dir_names(absolute_dir, relative_dir) {
    Ok(values) => values
    Err(message) => {
      failures.push(message)
      return
    }
  }
  for entry in entries {
    let relative = relative_dir + "/" + entry
    // External consumer checkouts are not MoUI source. They may exist locally
    // for the vendor workflow but must not enter this repository's API audit.
    if relative == "examples/momark" || relative == "moui_studio" {
      continue
    }
    let absolute = @tools.resolve_path(repo_root, relative)
    if @tools.directory_exists(absolute) {
      if !skipped_directory_name(entry) {
        collect_mbt_files(repo_root, relative, files, failures)
      }
    } else if @tools.file_exists(absolute) &&
      relative.has_suffix(".mbt") &&
      !relative.has_suffix("pkg.generated.mbti") {
      files.push(relative)
    }
  }
}

///|
fn collect_moon_pkg_files(
  repo_root : String,
  relative_dir : String,
  files : Array[String],
  failures : Array[String],
) -> Unit {
  let absolute_dir = @tools.resolve_path(repo_root, relative_dir)
  let entries = match read_dir_names(absolute_dir, relative_dir) {
    Ok(values) => values
    Err(message) => {
      failures.push(message)
      return
    }
  }
  for entry in entries {
    let relative = relative_dir + "/" + entry
    let absolute = @tools.resolve_path(repo_root, relative)
    if @tools.directory_exists(absolute) {
      if !skipped_directory_name(entry) {
        collect_moon_pkg_files(repo_root, relative, files, failures)
      }
    } else if @tools.file_exists(absolute) && entry == "moon.pkg" {
      files.push(relative)
    }
  }
}

///|
fn push_max_check(
  failures : Array[String],
  label : String,
  actual : Int32,
  max : Int32,
) -> Unit {
  if actual > max {
    failures.push(label + " is \{actual}, above budget \{max}")
  }
}

///|
fn push_required_token_checks(
  failures : Array[String],
  path : String,
  text : String,
  tokens : Array[String],
) -> Unit {
  for token in tokens {
    if !text.contains(token) {
      failures.push(path + ": expected token '" + token + "'")
    }
  }
}

///|
fn push_forbidden_token_checks(
  failures : Array[String],
  path : String,
  text : String,
  tokens : Array[String],
) -> Unit {
  for token in tokens {
    if text.contains(token) {
      failures.push(path + ": forbidden token '" + token + "'")
    }
  }
}

///|
fn validate_package_budget(
  repo_root : String,
  budget : PackageBudget,
  failures : Array[String],
  reports : Array[ApiPackageReport],
) -> Unit {
  let text = match read_repo_text(repo_root, budget.path) {
    Ok(value) => value
    Err(message) => {
      failures.push(message)
      return
    }
  }
  let lines = line_count(text)
  let pub_lines = count_lines_with_prefix(text, "pub ")
  let pub_all_lines = count_lines_with_prefix(text, "pub(all)")
  reports.push({
    label: budget.label,
    path: budget.path,
    lines,
    public_declarations: pub_lines,
    pub_all_declarations: pub_all_lines,
  })
  println(
    "api surface: " +
    budget.label +
    " lines=\{lines} pub=\{pub_lines} pub(all)=\{pub_all_lines}",
  )
  if !text.has_prefix("// Generated using `moon info`, DON'T EDIT IT") {
    failures.push(budget.path + ": expected moon info generated header")
  }
  if !text.contains(budget.package_token) {
    failures.push(
      budget.path + ": expected package token " + budget.package_token,
    )
  }
  push_max_check(failures, budget.path + " line count", lines, budget.max_lines)
  push_max_check(
    failures,
    budget.path + " public declaration count",
    pub_lines,
    budget.max_pub_lines,
  )
  push_max_check(
    failures,
    budget.path + " pub(all) declaration count",
    pub_all_lines,
    budget.max_pub_all_lines,
  )
  push_required_token_checks(
    failures,
    budget.path,
    text,
    budget.required_tokens,
  )
  push_forbidden_token_checks(
    failures,
    budget.path,
    text,
    budget.forbidden_tokens,
  )
}

///|
fn matching_signature_line(text : String, prefix : String) -> String? {
  for line_view in text.split("\n") {
    let line = line_view.to_owned()
    if line.has_prefix(prefix) {
      return Some(line)
    }
  }
  None
}

///|
fn validate_views_return_types(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let path = "moui/views/pkg.generated.mbti"
  let text = match read_repo_text(repo_root, path) {
    Ok(value) => value
    Err(message) => {
      failures.push(message)
      return
    }
  }
  for rule in view_return_rules() {
    match matching_signature_line(text, rule.signature_prefix) {
      Some(line) =>
        if !line.contains(rule.return_token) {
          failures.push(
            path + ": " + rule.name + " must return " + rule.return_token,
          )
        }
      None =>
        failures.push(
          path + ": missing app-facing constructor " + rule.signature_prefix,
        )
    }
  }
}

///|
/// Root `wzzc-dev/moui` forwards only the curated app-loop alias set.
fn validate_root_facade_shape(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let path = "moui/pkg.generated.mbti"
  let text = match read_repo_text(repo_root, path) {
    Ok(value) => value
    Err(message) => {
      failures.push(message)
      return
    }
  }
  if count_lines_with_prefix(text, "import {") != 1 {
    failures.push(path + ": root facade should keep a single import block")
  }
  let allowed = root_app_shape_tokens()
  let alias_prefix = "pub using @core {type "
  let mut aliases = 0
  for line_view in text.split("\n") {
    let line = line_view.to_owned()
    if line.has_prefix(alias_prefix) {
      aliases += 1
      let type_name = line[alias_prefix.length():line.length() - 1].to_owned()
      if !allowed.contains(type_name) {
        failures.push(
          path +
          ": root facade alias " +
          type_name +
          " is not in app-loop allowlist",
        )
      }
    }
  }
  if aliases != allowed.length() {
    failures.push(
      path +
      ": root facade should expose exactly the app-loop alias set; got \{aliases}, expected \{allowed.length()}",
    )
  }
}

///|
fn count_token_occurrences(text : String, token : String) -> Int32 {
  let mut count = 0
  let mut start = 0
  while start < text.length() {
    match text[start:].find(token) {
      Some(index) => {
        count += 1
        start += index + token.length()
      }
      None => break
    }
  }
  count
}

///|
fn validate_core_legacy_family_budgets(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let path = "moui/core/pkg.generated.mbti"
  let text = match read_repo_text(repo_root, path) {
    Ok(value) => value
    Err(message) => {
      failures.push(message)
      return
    }
  }
  for budget in legacy_core_family_budgets() {
    let mut count = 0
    for token in budget.tokens {
      count += count_token_occurrences(text, token)
    }
    println(
      "api surface: core legacy family " +
      budget.label +
      " occurrences=\{count} max=\{budget.max_occurrences} target=\{budget.target_occurrences}",
    )
    if count > budget.max_occurrences {
      failures.push(
        path +
        ": core legacy family " +
        budget.label +
        " occurrences=\{count}, above ratchet max \{budget.max_occurrences}; move new API to views/runtime/backend",
      )
    }
  }
}

///|
fn collect_shared_app_moon_pkgs(
  repo_root : String,
  paths : Array[String],
  failures : Array[String],
) -> Unit {
  let examples_root = @tools.resolve_path(repo_root, "examples")
  let entries = match read_dir_names(examples_root, "examples") {
    Ok(values) => values
    Err(message) => {
      failures.push(message)
      []
    }
  }
  for entry in entries {
    // MoMark is an external repository; a local vendor checkout under
    // `examples/momark` is not part of this repository's app boundary.
    if entry == "momark" {
      continue
    }
    let path = "examples/" + entry + "/app/moon.pkg"
    if @tools.file_exists(@tools.resolve_path(repo_root, path)) {
      paths.push(path)
    }
  }
  let website_app = "website/app/moon.pkg"
  if @tools.file_exists(@tools.resolve_path(repo_root, website_app)) {
    paths.push(website_app)
  }
}

///|
fn moon_pkg_has_default_import(text : String, package_token : String) -> Bool {
  let mut in_import_block = false
  let mut block_contains_package = false
  for line_view in text.split("\n") {
    let line = line_view.to_owned().trim().to_owned()
    if !in_import_block {
      if line == "import {" {
        in_import_block = true
        block_contains_package = false
      }
    } else {
      if line.contains(package_token) {
        block_contains_package = true
      }
      if line.has_prefix("}") {
        if block_contains_package &&
          !line.contains("for \"test\"") &&
          !line.contains("for \"wbtest\"") {
          return true
        }
        in_import_block = false
        block_contains_package = false
      }
    }
  }
  false
}

///|
fn core_control_consumer_roots() -> Array[String] {
  [
    "benchmarks", "examples", "moui/backend", "moui_tests", "moui_devtools", "website",
  ]
}

///|
fn app_api_hygiene_roots() -> Array[String] {
  ["examples", "docs", "website"]
}

///|
fn app_api_hygiene_forbidden_tokens() -> Array[ForbiddenSourceToken] {
  [
    { label: "Program type", token: "@core.Program[", },
    { label: "Program constructor", token: "@core.Program::", },
    { label: "View type", token: "@core.View[", },
    { label: "View constructor", token: "@core.View::", },
    { label: "State type", token: "@core.State[", },
    { label: "State constructor", token: "@core.State::", },
    { label: "Binding type", token: "@core.Binding[", },
    { label: "Binding constructor", token: "@core.Binding::", },
    { label: "Effect type", token: "@core.Effect[", },
    { label: "Effect constructor", token: "@core.Effect::", },
    { label: "Subscription type", token: "@core.Subscription[", },
    { label: "Subscription constructor", token: "@core.Subscription::", },
  ]
}

///|
fn app_api_hygiene_test_path(path : String) -> Bool {
  path.has_suffix("_test.mbt") || path.has_suffix("_wbtest.mbt")
}

///|
fn app_api_hygiene_allowed_core_view_line(line : String) -> Bool {
  line.contains("@core.View::from_node") ||
  line.contains("@core.View::primitive_")
}

///|
fn app_api_hygiene_line_allowed(path : String, line : String) -> Bool {
  app_api_hygiene_test_path(path) ||
  app_api_hygiene_allowed_core_view_line(line)
}

///|
fn collect_app_api_hygiene_files(
  repo_root : String,
  relative_dir : String,
  files : Array[String],
  failures : Array[String],
) -> Unit {
  let absolute_dir = @tools.resolve_path(repo_root, relative_dir)
  let entries = match read_dir_names(absolute_dir, relative_dir) {
    Ok(values) => values
    Err(message) => {
      failures.push(message)
      return
    }
  }
  for entry in entries {
    let relative = relative_dir + "/" + entry
    let absolute = @tools.resolve_path(repo_root, relative)
    if @tools.directory_exists(absolute) {
      if !skipped_directory_name(entry) {
        collect_app_api_hygiene_files(repo_root, relative, files, failures)
      }
    } else if @tools.file_exists(absolute) &&
      (relative.has_suffix(".mbt") || relative.has_suffix(".md")) &&
      !relative.has_suffix("pkg.generated.mbti") {
      files.push(relative)
    }
  }
}

///|
fn validate_runtime_entrypoint_usage(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = []
  for root in runtime_consumer_roots() {
    collect_mbt_files(repo_root, root, files, failures)
  }
  let mut direct_core_runtime_uses = 0
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    if text.contains("@core.AppRuntime") {
      direct_core_runtime_uses += 1
      failures.push(
        path +
        ": app/host runtime entrypoints must use @runtime.AppRuntime instead of @core.AppRuntime",
      )
    }
  }
  println(
    "api surface: direct @core.AppRuntime consumer files=\{direct_core_runtime_uses}",
  )
}

///|
fn validate_backend_runtime_interfaces(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let mut direct_core_runtime_interfaces = 0
  for path in backend_runtime_interface_paths() {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    if text.contains("@core.AppRuntime") ||
      text.contains("@wzzc-dev/moui/core.AppRuntime") ||
      text.contains("wzzc-dev/moui/core.AppRuntime") {
      direct_core_runtime_interfaces += 1
      failures.push(
        path +
        ": backend public interfaces must expose @runtime.AppRuntime, not @core.AppRuntime",
      )
    }
  }
  println(
    "api surface: backend @core.AppRuntime interface files=\{direct_core_runtime_interfaces}",
  )
}

///|
fn validate_shared_app_runtime_imports(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let paths : Array[String] = []
  collect_shared_app_moon_pkgs(repo_root, paths, failures)
  let mut runtime_imports = 0
  let mut unauthorized_runtime_imports = 0
  let allowed = allowed_shared_app_runtime_imports()
  for path in paths {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    if moon_pkg_has_default_import(text, "\"wzzc-dev/moui/runtime\"") {
      runtime_imports += 1
      if !allowed.contains(path) {
        unauthorized_runtime_imports += 1
        failures.push(
          path +
          ": shared app packages should not default-import runtime; add only explicit diagnostics/platform exceptions",
        )
      }
    }
  }
  let max_runtime_imports = max_shared_app_runtime_imports()
  if runtime_imports > max_runtime_imports {
    failures.push(
      "shared app default runtime imports are \{runtime_imports}, above budget \{max_runtime_imports}",
    )
  }
  println(
    "api surface: shared app default runtime imports=\{runtime_imports}/\{max_runtime_imports}; unauthorized=\{unauthorized_runtime_imports}",
  )
}

///|
fn validate_shared_app_core_imports(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let paths : Array[String] = []
  collect_shared_app_moon_pkgs(repo_root, paths, failures)
  let mut core_imports = 0
  let mut unauthorized_core_imports = 0
  let allowed = allowed_shared_app_core_imports()
  for path in paths {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    if moon_pkg_has_default_import(text, "\"wzzc-dev/moui/core\"") {
      core_imports += 1
      if !allowed.contains(path) {
        unauthorized_core_imports += 1
        failures.push(
          path +
          ": shared app packages should prefer @moui/domain facades; default-import core only for advanced kernel/diagnostics use",
        )
      }
    }
  }
  let max_core_imports = max_shared_app_core_imports()
  if core_imports > max_core_imports {
    failures.push(
      "shared app default core imports are \{core_imports}, above budget \{max_core_imports}",
    )
  }
  println(
    "api surface: shared app default core imports=\{core_imports}/\{max_core_imports}; unauthorized=\{unauthorized_core_imports}",
  )
}

///|
fn validate_core_control_entrypoint_usage(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = []
  for root in core_control_consumer_roots() {
    collect_mbt_files(repo_root, root, files, failures)
  }
  let mut direct_core_control_uses = 0
  let tokens = forbidden_core_control_tokens()
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    for rule in tokens {
      if text.contains(rule.token) {
        direct_core_control_uses += 1
        failures.push(
          path +
          ": app/host/test code must use moui/views for view construction (" +
          rule.label +
          ") instead of " +
          rule.token,
        )
      }
    }
  }
  println(
    "api surface: direct core view constructor uses=\{direct_core_control_uses}",
  )
}

///|
fn validate_app_api_hygiene(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = ["README.md"]
  for root in app_api_hygiene_roots() {
    collect_app_api_hygiene_files(repo_root, root, files, failures)
  }
  let mut direct_core_app_api_uses = 0
  let tokens = app_api_hygiene_forbidden_tokens()
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    let mut line_number = 1
    for line_view in text.split("\n") {
      let line = line_view.to_owned()
      if !app_api_hygiene_line_allowed(path, line) {
        for rule in tokens {
          if line.contains(rule.token) {
            direct_core_app_api_uses += 1
            failures.push(
              path +
              ":\{line_number}: ordinary app/docs examples should use domain sugar (@app/@state/@geometry/@graphics/@text) for " +
              rule.label +
              " instead of " +
              rule.token,
            )
          }
        }
      }
      line_number += 1
    }
  }
  println(
    "api surface: direct @core app-facing source/docs uses=\{direct_core_app_api_uses}",
  )
}

///|
fn validate_runtime_source_boundaries(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = []
  collect_mbt_files(repo_root, "moui/runtime", files, failures)
  let mut core_app_runtime_uses = 0
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    if text.contains("@core.AppRuntime") ||
      text.contains("inner : @core.AppRuntime") ||
      text.contains("@core.RuntimeKernel") {
      core_app_runtime_uses += 1
      failures.push(
        path +
        ": runtime must own state directly; do not wrap @core.AppRuntime or @core.RuntimeKernel",
      )
    }
  }
  println(
    "api surface: runtime @core.AppRuntime source uses=\{core_app_runtime_uses}",
  )
}

///|
fn validate_core_program_runtime_ownership(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = []
  collect_mbt_files(repo_root, "moui/core", files, failures)
  let mut source_hits = 0
  let tokens = forbidden_core_program_runtime_source_tokens()
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    for rule in tokens {
      if text.contains(rule.token) {
        source_hits += 1
        failures.push(
          path +
          ": program runtime implementation belongs in moui/runtime (" +
          rule.label +
          ") instead of core",
        )
      }
    }
  }
  let mut stale_files = 0
  for path in forbidden_core_program_runtime_source_paths() {
    if @tools.file_exists(@tools.resolve_path(repo_root, path)) {
      stale_files += 1
      failures.push(
        path + ": program runtime implementation file belongs in moui/runtime",
      )
    }
  }
  println(
    "api surface: core program-runtime source tokens=\{source_hits}; stale files=\{stale_files}",
  )
}

///|
fn validate_core_webview_ownership(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = []
  collect_mbt_files(repo_root, "moui/core", files, failures)
  let mut source_hits = 0
  let tokens = forbidden_core_webview_source_tokens()
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    for rule in tokens {
      if text.contains(rule.token) {
        source_hits += 1
        failures.push(
          path +
          ": WebView command/event/policy/spec ownership belongs in moui/backend (" +
          rule.label +
          ") instead of core",
        )
      }
    }
  }
  println("api surface: core WebView ownership source tokens=\{source_hits}")
}

///|
fn validate_core_routing_ownership(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = []
  collect_mbt_files(repo_root, "moui/core", files, failures)
  let mut source_hits = 0
  let tokens = forbidden_core_routing_source_tokens()
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    for rule in tokens {
      if text.contains(rule.token) {
        source_hits += 1
        failures.push(
          path +
          ": routing/history ownership belongs in moui/views (" +
          rule.label +
          ") instead of core",
        )
      }
    }
  }
  let stale_path = "moui/core/routing.mbt"
  if @tools.file_exists(@tools.resolve_path(repo_root, stale_path)) {
    source_hits += 1
    failures.push(
      stale_path + ": routing/history implementation belongs in moui/views",
    )
  }
  println("api surface: core routing ownership source tokens=\{source_hits}")
}

///|
fn validate_core_runtime_boundary(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let files : Array[String] = []
  collect_mbt_files(repo_root, "moui/core", files, failures)
  let mut source_hits = 0
  let tokens = forbidden_core_runtime_boundary_source_tokens()
  for path in files {
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    for rule in tokens {
      if text.contains(rule.token) {
        source_hits += 1
        failures.push(
          path +
          ": runtime implementation belongs in moui/runtime (" +
          rule.label +
          ") instead of core",
        )
      }
    }
  }
  let mut stale_files = 0
  for path in forbidden_core_runtime_boundary_source_paths() {
    if @tools.file_exists(@tools.resolve_path(repo_root, path)) {
      stale_files += 1
      failures.push(
        path + ": runtime implementation file belongs in moui/runtime",
      )
    }
  }
  println(
    "api surface: core runtime-boundary source tokens=\{source_hits}; stale files=\{stale_files}",
  )
}

///|
/// Model B (ADR 0014): `core` owns domain value types; domain packages are
/// facades over `core`. `core` must never import domain packages, and each
/// domain package must import only `core` (no domain cross-imports).
fn validate_domain_facade_dependency_direction(
  repo_root : String,
  failures : Array[String],
) -> Unit {
  let domain_packages = ["geometry", "graphics", "animation", "text", "state"]
  let core_pkg = "moui/core/moon.pkg"
  let core_text = match read_repo_text(repo_root, core_pkg) {
    Ok(value) => value
    Err(message) => {
      failures.push(message)
      return
    }
  }
  for domain in domain_packages {
    let token = "\"wzzc-dev/moui/" + domain + "\""
    if core_text.contains(token) {
      failures.push(
        core_pkg +
        ": core must not import domain package " +
        token +
        " (ADR 0014 model B)",
      )
    }
  }
  for domain in domain_packages {
    let path = "moui/" + domain + "/moon.pkg"
    let text = match read_repo_text(repo_root, path) {
      Ok(value) => value
      Err(message) => {
        failures.push(message)
        continue
      }
    }
    if !text.contains("\"wzzc-dev/moui/core\"") {
      failures.push(
        path + ": domain facade must import \"wzzc-dev/moui/core\" (ADR 0014)",
      )
    }
    for other in domain_packages {
      if other == domain {
        continue
      }
      let token = "\"wzzc-dev/moui/" + other + "\""
      if text.contains(token) {
        failures.push(
          path +
          ": domain facade must not cross-import " +
          token +
          " (ADR 0014 model B)",
        )
      }
    }
  }
  println("api surface: domain facade dependency direction checked")
}

///|
fn run_checks(
  repo_root : String,
  reports : Array[ApiPackageReport],
) -> Array[String] {
  let failures : Array[String] = []
  for budget in package_budgets() {
    validate_package_budget(repo_root, budget, failures, reports)
  }
  validate_api_surface_classifications(repo_root, failures)
  validate_root_facade_shape(repo_root, failures)
  validate_domain_facade_dependency_direction(repo_root, failures)
  validate_core_legacy_family_budgets(repo_root, failures)
  validate_views_return_types(repo_root, failures)
  validate_runtime_source_boundaries(repo_root, failures)
  validate_core_program_runtime_ownership(repo_root, failures)
  validate_core_webview_ownership(repo_root, failures)
  validate_core_routing_ownership(repo_root, failures)
  validate_core_runtime_boundary(repo_root, failures)
  validate_backend_runtime_interfaces(repo_root, failures)
  validate_embedded_runtime_internal_imports(repo_root, failures)
  validate_host_service_internal_imports(repo_root, failures)
  validate_runtime_entrypoint_usage(repo_root, failures)
  validate_shared_app_runtime_imports(repo_root, failures)
  validate_shared_app_core_imports(repo_root, failures)
  validate_core_control_entrypoint_usage(repo_root, failures)
  validate_app_api_hygiene(repo_root, failures)
  failures
}

///|
fn run(args : Array[String]) -> Int32 {
  match parse_cli(args) {
    Ok(options) if options.help => {
      println(usage())
      0
    }
    Ok(options) => {
      let reports : Array[ApiPackageReport] = []
      let failures = run_checks(options.repo_root, reports)
      match
        write_api_package_report(
          options.repo_root,
          options.report_path,
          reports,
        ) {
        Err(message) => failures.push(message)
        Ok(_) => ()
      }
      if failures.is_empty() {
        println("api surface guardrails: ok")
        0
      } else {
        for failure in failures {
          println(failure)
        }
        1
      }
    }
    Err(message) => {
      println(message)
      println(usage())
      2
    }
  }
}

///|
fn main {
  let code = run(@tools.args_without_program(@env.args()))
  if code != 0 {
    @sys.exit(code)
  }
}
