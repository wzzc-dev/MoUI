///|
#derive(Eq)
pub(all) struct ViewIdentity {
  kind : String
  key : Key?
}

///|
pub extend ViewIdentity with Eq::{not_equal, equal}

///|
pub(all) struct ViewLayoutContext {
  constraints : Constraints
  child_sizes : Array[Size]
  child_flex_weights : Array[Double]
  state : ViewStateContext
  text_system : TextSystem
  environment : Environment
  style : ViewStyle
}

///|
/// Ambient theme resolution for the layout pass (ADR 0036): the control's
/// pinned theme wins; otherwise the environment's theme is the single
/// resolution point so layout and paint cannot split onto different themes.
pub fn ViewLayoutContext::effective_theme(
  self : ViewLayoutContext,
  pinned~ : Theme? = None,
) -> Theme {
  pinned.unwrap_or(self.environment.theme)
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct ViewLayoutResult {
  size : Size
  child_frames : Array[Rect]
  /// Transform from the coordinate space of `child_frames` into this node's
  /// coordinate space. Scroll containers use it to keep content-local layout
  /// while presenting a viewport offset.
  child_transform : Transform2D
  /// True when this node clips its children to its own frame (scroll
  /// containers, clip modifiers). Boundary consumers intersect the screen
  /// frame with the accumulated clip; layout and paint caches remain
  /// content-local.
  clips_children : Bool
  /// True when the node's `child_frames` are final sizing constraints that
  /// may be tighter than the constraints a child was measured under (flex
  /// distributing main-axis slack by weight). The placement pass re-measures
  /// any child whose placed frame size differs from its measured size under
  /// tight constraints derived from that frame, so internal layout wraps to
  /// the extent the child actually occupies (ADR 0035).
  child_frames_tight : Bool
}

///|
pub extend ViewLayoutResult with Debug::{to_repr}

///|
pub extend ViewLayoutResult with Eq::{not_equal, equal}

///|
pub extend ViewLayoutResult with ToJson::{to_json}

///|
/// Recursive layout tree produced by the layout pass. Unlike
/// `ViewLayoutResult` (a single node's measured size + child frames),
/// `LayoutResult` is the fully-nested tree emitted by `AppRuntime::layout`.
#derive(Eq, Debug, ToJson)
pub(all) struct LayoutResult {
  frame : Rect
  children : Array[LayoutResult]
}

///|
pub extend LayoutResult with Debug::{to_repr}

///|
pub extend LayoutResult with Eq::{not_equal, equal}

///|
pub extend LayoutResult with ToJson::{to_json}

///|
pub fn hit_test(layout : LayoutResult, point : Point) -> Bool {
  if !layout.frame.contains(point) {
    false
  } else if layout.children.length() == 0 {
    true
  } else {
    layout.children.any(child => hit_test(child, point))
  }
}

///|
pub(all) struct ViewPaintContext {
  /// Node-local frame at the origin. Draw commands use this coordinate space;
  /// the runtime applies the accumulated parent/child transform around them.
  frame : Rect
  /// Child frames in this node's paint space, including `child_transform`.
  /// Hoisted overlay children keep their screen frame because they escape
  /// ancestor transforms.
  child_frames : Array[Rect]
  focused : Bool
  state : ViewStateContext
  text_control : TextControlStateContext
  environment : Environment
  style : ViewStyle
  text_system : TextSystem
  /// Current animation clock time in milliseconds, threaded from the runtime's
  /// `FrameTick`. Controls read this to compute transition `progress` between
  /// a state-change timestamp and `now_ms`. Stays 0.0 when no clock is active
  /// (e.g. the intrinsic-size layout path), which makes progress clamp to the
  /// terminal state so non-animated paint is unchanged.
  now_ms : Double
}

///|
/// Ambient theme resolution for the paint pass (ADR 0036): the control's
/// pinned theme wins; otherwise the environment's theme. The layout and paint
/// passes must resolve through the same contract.
pub fn ViewPaintContext::effective_theme(
  self : ViewPaintContext,
  pinned~ : Theme? = None,
) -> Theme {
  pinned.unwrap_or(self.environment.theme)
}

///|
/// Context for the platform-tree pass. Platform placements are produced
/// independently from paint so native child views can update without creating
/// draw commands or scheduling a renderer frame.
pub(all) struct ViewPlatformContext {
  /// Node-local frame at the origin. Returned placements must use this space;
  /// the runtime transforms them into screen space for `DrawFrame`.
  frame : Rect
  /// Child frames in this node's placement space, including
  /// `child_transform`. Hoisted overlay children are already screen-positioned.
  child_frames : Array[Rect]
  environment : Environment
  style : ViewStyle
}

///|
#derive(Eq, Debug)
pub(all) struct ViewPaintPlan {
  commands : Array[DrawCommand]
  child_layers : Array[ViewPaintLayer]
  post_commands : Array[DrawCommand]
  overlay_commands : Array[DrawCommand]
  repaint_boundary : Bool
  /// True when this paint pass is a mid-animation sample (progress < 1.0) and
  /// the runtime should keep requesting redraws until the animation settles.
  /// The runtime folds this across the painted tree to decide whether to keep
  /// ticking. Controls that hard-cut between states leave this false.
  animating : Bool
}

///|
pub extend ViewPaintPlan with Debug::{to_repr}

///|
pub extend ViewPaintPlan with Eq::{not_equal, equal}

///|
#derive(Eq, Debug)
pub(all) struct ViewPaintLayer {
  frame : Rect
  cache_key : String
  content_revision : Int32
  commands : Array[DrawCommand]
  overlay_commands : Array[DrawCommand]
}

///|
pub extend ViewPaintLayer with Debug::{to_repr}

///|
pub extend ViewPaintLayer with Eq::{not_equal, equal}

///|
/// Dispatch stage a `ViewEventContext` belongs to. The runtime sets this per
/// delivery: `Capture` runs top-down before the target, `Target` is the
/// hit/focused element itself, and `Bubble` is the existing child-first
/// unwind. Handlers can inspect the phase to filter events without adding a
/// second routing table.
#derive(Eq, Debug)
pub(all) enum EventPhase {
  Capture
  Target
  Bubble
}

///|
pub extend EventPhase with Debug::{to_repr}

///|
pub extend EventPhase with Eq::{not_equal, equal}

///|
pub(all) struct ViewEventContext {
  /// Screen-space frame and child frames. Pointer coordinates are screen-space
  /// too; controls should not apply an ancestor transform a second time.
  frame : Rect
  child_frames : Array[Rect]
  event : AppEvent
  /// Which propagation stage this delivery belongs to. The default is
  /// `Bubble`, matching the historical child-first traversal.
  phase : EventPhase
  focused : Bool
  state : ViewStateContext
  text_control : TextControlStateContext
  text_system : TextSystem
  environment : Environment
  style : ViewStyle
  /// Current animation clock time in ms, matching `ViewPaintContext.now_ms`.
  /// Event handlers read this to timestamp state transitions (e.g. recording
  /// when a button entered hover) so the next paint can interpolate progress.
  now_ms : Double
}

///|
/// Ambient theme resolution for the event pass (ADR 0036): the same contract
/// as `ViewLayoutContext::effective_theme` / `ViewPaintContext::effective_theme`.
pub fn ViewEventContext::effective_theme(
  self : ViewEventContext,
  pinned~ : Theme? = None,
) -> Theme {
  pinned.unwrap_or(self.environment.theme)
}

///|
#derive(Eq, Debug)
pub(all) enum ViewDirtyHint {
  ViewClean
  ViewPaintDirty
  ViewLayoutDirty
  ViewBuildDirty
}

///|
pub extend ViewDirtyHint with Debug::{to_repr}

///|
pub extend ViewDirtyHint with Eq::{not_equal, equal}

///|
#derive(Eq, Debug)
pub(all) struct ViewEventResult[Msg] {
  changed : Bool
  activated : Bool
  focused : Bool
  captured : Bool
  /// The handler consumed the event even when it caused no visual change.
  /// `message()` sets this together with the historical fields; inert results
  /// leave it false so existing routing is unchanged.
  handled : Bool
  /// Stop delivering this event to remaining phases, ancestors, or siblings.
  /// Phases already delivered are not undone. `message()` leaves this false.
  stop_propagation : Bool
  /// Suppress runtime routing defaults that would otherwise follow this
  /// dispatch: captured-stream scroll-ancestor bubbling, `ShortcutScope`
  /// child activation, Tab focus traversal, and the host wheel default. It
  /// never bypasses overlay covering or pointer-capture path selection.
  prevent_default : Bool
  state : ViewStateContext?
  text_control : TextControlStateContext?
  dirty : ViewDirtyHint
  messages : Array[Msg]
}

///|
pub extend ViewEventResult with Debug::{to_repr}

///|
pub extend ViewEventResult with Eq::{not_equal, equal}

///|
#derive(Eq, Debug)
pub(all) struct ViewTextCommandResult[Msg] {
  result : TextCommandResult
  text_control : TextControlStateContext?
  messages : Array[Msg]
}

///|
pub extend ViewTextCommandResult with Debug::{to_repr}

///|
pub extend ViewTextCommandResult with Eq::{not_equal, equal}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct ViewSemanticsInfo {
  composition : SemanticsComposition
  semantic_id : SemanticId?
  role : SemanticsRole?
  level : Int32?
  url : String?
  label : String?
  value : String?
  description : String?
  disabled : Bool?
  selected : Bool?
  pressed : Bool?
  checked : SemanticsCheckedState?
  expanded : Bool?
  invalid : Bool?
  required : Bool?
  read_only : Bool?
  busy : Bool?
  multiline : Bool?
  password : Bool?
  modal : Bool?
  numeric : SemanticsNumericValue?
  text : SemanticsTextValue?
  collection : SemanticsCollectionInfo?
  relations : SemanticsRelationsDeclaration?
  live : SemanticsLive?
  live_atomic : Bool?
}

///|
pub extend ViewSemanticsInfo with Debug::{to_repr}

///|
pub extend ViewSemanticsInfo with Eq::{not_equal, equal}

///|
pub extend ViewSemanticsInfo with ToJson::{to_json}

///|
#derive(Eq, Debug)
pub(all) struct ViewStateContext {
  focused : Bool
  hovered : Bool
  pressed : Bool
  selected : Bool
  checked : Bool
  expanded : Bool
  disabled : Bool
  slots : ViewStateSlots
}

///|
pub extend ViewStateContext with Debug::{to_repr}

///|
pub extend ViewStateContext with Eq::{not_equal, equal}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct TextControlStateContext {
  caret : Int32
  selection : TextRange?
  text_selection_anchor : Int32?
  /// Screen position where the current pointer selection gesture began
  /// (set on Down, cleared on Up). A Move landing on this point is the
  /// click's own event stream, not pointer travel: the selection must not
  /// extend, even when the view scrolled or re-laid out in between.
  text_selection_origin : Point?
  composition : String?
  composition_cursor : TextRange?
  undo_stack : Array[TextHistoryEntryContext]
  redo_stack : Array[TextHistoryEntryContext]
  /// 垂直移动的目标列（M6②，VS Code 口径）：ArrowUp/Down 播种并保持，
  /// 水平移动/点击/文本插入重置为 None。None = 尚无目标列。
  goal_column : Double?
  /// 表面坐标下希望被最近滚动祖先露出的矩形（caret 或选区）。运行时在
  /// 事件后的那一帧消费它并清回 None，所以视图只在 caret/选区变化时填写。
  reveal : Rect?
}

///|
pub extend TextControlStateContext with Debug::{to_repr}

///|
pub extend TextControlStateContext with Eq::{not_equal, equal}

///|
pub extend TextControlStateContext with ToJson::{to_json}

///|
pub fn ViewIdentity::new(kind~ : String, key~ : String? = None) -> ViewIdentity {
  {
    kind,
    key: match key {
      Some(value) => Some(Key::new(value))
      None => None
    },
  }
}

///|
pub fn ViewLayoutResult::new(
  size~ : Size,
  child_frames~ : Array[Rect] = [],
  child_transform~ : Transform2D = Transform2D::identity(),
  clips_children~ : Bool = false,
  child_frames_tight~ : Bool = false,
) -> ViewLayoutResult {
  { size, child_frames, child_transform, clips_children, child_frames_tight, }
}

///|
pub fn ViewPaintPlan::empty() -> ViewPaintPlan {
  {
    commands: [],
    child_layers: [],
    post_commands: [],
    overlay_commands: [],
    repaint_boundary: false,
    animating: false,
  }
}

///|
pub fn ViewPaintPlan::commands(commands : Array[DrawCommand]) -> ViewPaintPlan {
  {
    commands,
    child_layers: [],
    post_commands: [],
    overlay_commands: [],
    repaint_boundary: false,
    animating: false,
  }
}

///|
/// Like `ViewPaintPlan::commands` but flags the paint as a mid-animation
/// sample. The runtime keeps requesting redraws while any painted plan in the
/// tree reports `animating=true`. Controls set this when their transition
/// `progress < 1.0` (and `reduced_motion` is not in effect).
pub fn ViewPaintPlan::animating_commands(
  commands : Array[DrawCommand],
) -> ViewPaintPlan {
  { ..ViewPaintPlan::commands(commands), animating: true, }
}

///|
pub fn ViewPaintLayer::new(
  frame~ : Rect,
  cache_key~ : String,
  content_revision~ : Int32,
  commands~ : Array[DrawCommand] = [],
  overlay_commands~ : Array[DrawCommand] = [],
) -> ViewPaintLayer {
  { frame, cache_key, content_revision, commands, overlay_commands, }
}

///|
pub fn[Msg] ViewEventResult::ignored() -> ViewEventResult[Msg] {
  {
    changed: false,
    activated: false,
    focused: false,
    captured: false,
    handled: false,
    stop_propagation: false,
    prevent_default: false,
    state: None,
    text_control: None,
    dirty: ViewClean,
    messages: [],
  }
}

///|
pub fn[Msg] ViewEventResult::message(message : Msg) -> ViewEventResult[Msg] {
  {
    changed: true,
    activated: true,
    focused: false,
    captured: true,
    handled: true,
    stop_propagation: false,
    prevent_default: false,
    state: None,
    text_control: None,
    dirty: ViewPaintDirty,
    messages: [message],
  }
}

///|
/// Observe an event and emit a message without claiming activation or pointer
/// capture. Capture handlers should prefer this over `message()` when they
/// only filter or record the event; the target still gets to activate.
pub fn[Msg] ViewEventResult::observed(message : Msg) -> ViewEventResult[Msg] {
  {
    changed: true,
    activated: false,
    focused: false,
    captured: false,
    handled: true,
    stop_propagation: false,
    prevent_default: false,
    state: None,
    text_control: None,
    dirty: ViewPaintDirty,
    messages: [message],
  }
}

///|
/// Consume an event without a repaint or message.
pub fn[Msg] ViewEventResult::consumed() -> ViewEventResult[Msg] {
  { ..ViewEventResult::ignored(), handled: true, }
}

///|
/// Consume an event and stop further propagation.
pub fn[Msg] ViewEventResult::stopped() -> ViewEventResult[Msg] {
  { ..ViewEventResult::ignored(), handled: true, stop_propagation: true, }
}

///|
/// Consume an event and suppress the runtime routing default after dispatch.
pub fn[Msg] ViewEventResult::preventing_default() -> ViewEventResult[Msg] {
  { ..ViewEventResult::ignored(), handled: true, prevent_default: true, }
}

///|
pub fn[Msg] ViewEventResult::with_handled(
  self : ViewEventResult[Msg],
) -> ViewEventResult[Msg] {
  { ..self, handled: true, }
}

///|
pub fn[Msg] ViewEventResult::with_stop_propagation(
  self : ViewEventResult[Msg],
) -> ViewEventResult[Msg] {
  { ..self, stop_propagation: true, }
}

///|
pub fn[Msg] ViewEventResult::with_prevent_default(
  self : ViewEventResult[Msg],
) -> ViewEventResult[Msg] {
  { ..self, prevent_default: true, }
}

///|
pub fn[Msg] ViewTextCommandResult::ignored() -> ViewTextCommandResult[Msg] {
  { result: TextCommandResult::ignored(), text_control: None, messages: [], }
}

///|
pub fn[Msg] ViewTextCommandResult::new(
  result~ : TextCommandResult,
  text_control~ : TextControlStateContext? = None,
  messages~ : Array[Msg] = [],
) -> ViewTextCommandResult[Msg] {
  { result, text_control, messages, }
}

///|
pub fn ViewSemanticsInfo::new(
  composition~ : SemanticsComposition = Transparent,
  semantic_id? : SemanticId,
  role? : SemanticsRole,
  level? : Int32,
  url? : String,
  label? : String,
  value? : String,
  description? : String,
  disabled? : Bool,
  selected? : Bool,
  pressed? : Bool,
  checked? : SemanticsCheckedState,
  expanded? : Bool,
  invalid? : Bool,
  required? : Bool,
  read_only? : Bool,
  busy? : Bool,
  multiline? : Bool,
  password? : Bool,
  modal? : Bool,
  numeric? : SemanticsNumericValue,
  text? : SemanticsTextValue,
  collection? : SemanticsCollectionInfo,
  relations? : SemanticsRelationsDeclaration,
  live? : SemanticsLive,
  live_atomic? : Bool,
) -> ViewSemanticsInfo {
  {
    composition,
    semantic_id,
    role,
    level,
    url,
    label,
    value,
    description,
    disabled,
    selected,
    pressed,
    checked,
    expanded,
    invalid,
    required,
    read_only,
    busy,
    multiline,
    password,
    modal,
    numeric,
    text,
    collection,
    relations,
    live,
    live_atomic,
  }
}

///|
/// Grouped construction helpers for `ViewSemanticsInfo`.
///
/// They are pure additions over `new` and the flat 26-field struct: each one
/// encodes the composition decision plus the field shape observed at the
/// repository's real construction sites, and every field the helper does not
/// name stays `None` (via the all-default `new()`). The struct, `new`, and
/// per-field metadata modifiers are unchanged; rarer fields and overlays keep
/// composing through `new` + `overlaying`.

///|
/// A node excluded from the semantics tree entirely: decorative images,
/// presentation barriers, overlay markers. No other field is set.
pub fn ViewSemanticsInfo::hidden() -> ViewSemanticsInfo {
  { ..ViewSemanticsInfo::new(), composition: Hidden, }
}

///|
/// A node that contributes no semantics of its own (pure layout containers):
/// its subtree passes through unchanged. Identical to the all-default
/// `new()` but names the composition intent at the call site.
pub fn ViewSemanticsInfo::transparent() -> ViewSemanticsInfo {
  { ..ViewSemanticsInfo::new(), composition: Transparent, }
}

///|
/// A leaf control that reports its own identity and optional state:
/// `composition=Boundary` plus the field set observed across the control
/// catalog (role, label, value, and at most one state field: `selected`,
/// `checked`, or `numeric`). Interactive controls pass their state field;
/// text/pictorial leaves omit it. Fields outside this shape (`disabled`,
/// `expanded`, `level`, `url`, live rules, ...) still go through `new` or
/// metadata modifiers.
pub fn ViewSemanticsInfo::leaf(
  role~ : SemanticsRole,
  label? : String,
  value? : String,
  selected? : Bool,
  checked? : SemanticsCheckedState,
  numeric? : SemanticsNumericValue,
) -> ViewSemanticsInfo {
  {
    ..ViewSemanticsInfo::new(),
    composition: Boundary,
    role: Some(role),
    label,
    value,
    selected,
    checked,
    numeric,
  }
}

///|
/// A structural node whose composition is the decision being made: a boundary
/// grouping (ScrollView, Dialog, Separator), a merge-descendants grouping, or
/// a Transparent/Boundary choice computed at construction time (canvas-style
/// nodes that become semantic only when labeled). Role/label/value stay
/// optional.
pub fn ViewSemanticsInfo::container(
  composition~ : SemanticsComposition,
  role? : SemanticsRole,
  label? : String,
  value? : String,
) -> ViewSemanticsInfo {
  { ..ViewSemanticsInfo::new(), composition, role, label, value, }
}

///|
/// A text input leaf: `composition=Boundary`, `role=TextField`, and the
/// editable-text value shape shared by single-line inputs and text areas.
/// Read-only and password inputs keep composing `read_only`/`password`
/// through metadata modifiers instead of widening this constructor.
pub fn ViewSemanticsInfo::text_field(
  label? : String,
  value? : String,
  multiline~ : Bool = false,
  editable~ : Bool = true,
) -> ViewSemanticsInfo {
  {
    ..ViewSemanticsInfo::new(),
    composition: Boundary,
    role: Some(TextField),
    label,
    value,
    multiline: Some(multiline),
    text: Some(SemanticsTextValue::new(editable~)),
  }
}

///|
pub struct View[Msg] {
  priv adapter : ViewAdapter[Msg]
}

///|
/// Construct a typed view from a concrete message-independent node.
///
/// The node supplies layout, paint, semantics, focus, and reconciliation
/// behavior through `ViewNode`. Optional adapters attach typed children,
/// events, and text commands without erasing `Msg` from the
/// public view. Identity, declaration, semantics metadata, and static children
/// are sampled exactly once here. `View::map` maps only typed adapters and
/// preserves those frozen snapshots.
pub fn[Node : ViewNode, Msg] View::from_node(
  node : Node,
  children~ : (Node) -> Array[View[Msg]] = _node => [],
  event~ : (Node, ViewEventContext) -> ViewEventResult[Msg] = (_node, _context) => {
    ViewEventResult::ignored()
  },
  capture_event~ : (Node, ViewEventContext) -> ViewEventResult[Msg] = (
    _node,
    _context,
  ) => ViewEventResult::ignored(),
  text_command~ : (Node, ViewEventContext, CommandIntent, String?) -> ViewTextCommandResult[
    Msg,
  ] = (_node, _context, _intent, _paste_text) => {
    ViewTextCommandResult::ignored()
  },
  semantics_actions~ : (Node) -> Array[ViewSemanticsActionHandler[Msg]] = _node => {
    []
  },
  drag~ : (Node, ViewDragContext) -> ViewDragResult[Msg] = (_node, _context) => {
    ViewDragResult::none()
  },
) -> View[Msg] {
  let identity_snapshot = node.identity()
  let declaration_snapshot = node.declaration()
  let semantics_snapshot = node.semantics()
  let drag_declaration_snapshot = node.drag_declaration()
  let focusable_snapshot = node.focusable()
  let focus_trap_snapshot = node.focus_trap()
  let semantics_action_handlers = semantics_actions(node)
  let children_snapshot = children(node)
  {
    adapter: ViewAdapter::new(
      node=node as &ViewNode,
      identity=identity_snapshot,
      declaration=declaration_snapshot,
      semantics=semantics_snapshot,
      drag_declaration=drag_declaration_snapshot,
      focusable=focusable_snapshot,
      focus_trap=focus_trap_snapshot,
      semantics_action_handlers~,
      children=children_snapshot,
      event=context => event(node, context),
      capture_event=context => capture_event(node, context),
      drag=context => drag(node, context),
      text_command=(context, intent, paste_text) => {
        text_command(node, context, intent, paste_text)
      },
    ),
  }
}

///|
pub fn[Msg] View::identity(self : View[Msg]) -> ViewIdentity {
  self.adapter.identity_snapshot
}

///|
pub fn[Msg] View::declaration(self : View[Msg]) -> ViewDeclaration {
  self.adapter.declaration_snapshot
}

///|
/// The drag-and-drop role this view declares, if any. The runtime recognizer
/// reads it off the element tree; it never captures pointer events itself.
pub fn[Msg] View::drag_declaration(self : View[Msg]) -> DragDeclaration {
  self.adapter.drag_declaration()
}

///|
/// Translate one runtime drag phase into messages. Only the phases relevant to
/// this view's role produce messages; the runtime calls this on the drag source
/// and on the current drop target, not on their ancestors.
pub fn[Msg] View::dispatch_drag(
  self : View[Msg],
  context : ViewDragContext,
) -> ViewDragResult[Msg] {
  self.adapter.drag(context)
}

///|
pub fn[Msg] View::children(self : View[Msg]) -> Array[View[Msg]] {
  self.adapter.children()
}

///|
pub fn[Msg] View::child_constraints(
  self : View[Msg],
  constraints : Constraints,
) -> Constraints {
  self.adapter.node.child_constraints(constraints)
}

///|
pub fn[Msg] View::child_environment(
  self : View[Msg],
  environment : Environment,
) -> Environment {
  self.adapter.node.child_environment(environment)
}

///|
pub fn[Msg] View::child_style(self : View[Msg], style : ViewStyle) -> ViewStyle {
  self.adapter.node.child_style(style)
}

///|
pub fn[Msg] View::layout(
  self : View[Msg],
  context : ViewLayoutContext,
) -> ViewLayoutResult {
  self.adapter.node.layout(context)
}

///|
pub fn[Msg] View::place_overlays(
  self : View[Msg],
  context : OverlayPlacementContext,
) -> Array[(Int32, Rect)]? {
  self.adapter.node.place_overlays(context)
}

///|
/// Attach the runtime overlay-transition policy for overlay-positioned
/// children. `transitions` receives a child index and returns the transition
/// for that surface, or `None` to keep the framework's default fade. A
/// zero-duration `TransitionSpec` opts out of motion without falling back to
/// the default fade.
pub fn[Msg] View::with_overlay_child_transitions(
  self : View[Msg],
  transitions~ : (Int32) -> TransitionSpec?,
) -> View[Msg] {
  { adapter: self.adapter.with_overlay_child_transitions(transitions), }
}

///|
/// The runtime overlay transition for the overlay-positioned child at
/// `child_index`. `None` means the framework default fade; an explicit
/// zero-duration spec means no motion.
pub fn[Msg] View::overlay_child_transition(
  self : View[Msg],
  child_index : Int32,
) -> TransitionSpec? {
  self.adapter.overlay_child_transition(child_index)
}

///|
/// Compatibility alias for `with_overlay_child_transitions`: `true` keeps the
/// framework default fade, `false` installs an explicit zero-duration
/// transition.
pub fn[Msg] View::with_overlay_child_fades(
  self : View[Msg],
  fades~ : (Int32) -> Bool,
) -> View[Msg] {
  self.with_overlay_child_transitions(transitions=child_index => {
    if fades(child_index) {
      None
    } else {
      Some(TransitionSpec::new(duration_ms=0.0))
    }
  })
}

///|
/// Compatibility alias for `overlay_child_transition`: true when the child
/// keeps the default fade or has a non-zero transition.
pub fn[Msg] View::overlay_child_fades(
  self : View[Msg],
  child_index : Int32,
) -> Bool {
  match self.overlay_child_transition(child_index) {
    None => true
    Some(spec) => spec.duration_ms > 0.0
  }
}

///|
pub fn[Msg] View::paint(
  self : View[Msg],
  context : ViewPaintContext,
) -> ViewPaintPlan {
  self.adapter.node.paint(context)
}

///|
pub fn[Msg] View::platform_views(
  self : View[Msg],
  context : ViewPlatformContext,
) -> Array[PlatformViewPlacement] {
  self.adapter.node.platform_views(context)
}

///|
pub fn[Msg] View::event(
  self : View[Msg],
  context : ViewEventContext,
) -> ViewEventResult[Msg] {
  self.adapter.event(context)
}

///|
/// Capture-phase delivery hook. It defaults to `ignored()`, so existing views
/// never run their ordinary event handler twice. Attach a handler with
/// `.on_capture(...)` or the `capture_event~` argument of `View::from_node`.
pub fn[Msg] View::capture_event(
  self : View[Msg],
  context : ViewEventContext,
) -> ViewEventResult[Msg] {
  self.adapter.capture_event(context)
}

///|
pub fn[Msg] View::text_input_state(
  self : View[Msg],
  context : ViewPaintContext,
) -> TextInputState? {
  self.adapter.node.text_input_state(context)
}

///|
pub fn[Msg] View::text_command(
  self : View[Msg],
  context : ViewEventContext,
  intent : CommandIntent,
  paste_text~ : String? = None,
) -> TextCommandResult {
  self.adapter.text_command_result(context, intent, paste_text~).result
}

///|
pub fn[Msg] View::text_command_result(
  self : View[Msg],
  context : ViewEventContext,
  intent : CommandIntent,
  paste_text~ : String? = None,
) -> ViewTextCommandResult[Msg] {
  self.adapter.text_command_result(context, intent, paste_text~)
}

///|
pub fn[Msg] View::semantics(self : View[Msg]) -> ViewSemanticsInfo {
  self.adapter.semantics_snapshot
}

///|
pub fn[Msg] View::keyboard_policy(self : View[Msg]) -> KeyboardPolicy {
  self.adapter.node.keyboard_policy()
}

///|
/// The pointer cursor this view declares for its own frame. `Inherit` means the
/// view defers to an ancestor; the runtime resolves the chain under the pointer.
/// Sampled live (not frozen at construction like identity/declaration) because a
/// declaration change must reach the host without a remount.
pub fn[Msg] View::pointer_cursor(self : View[Msg]) -> CursorStyle {
  self.adapter.node.pointer_cursor()
}

///|
pub fn[Msg] View::accepts_focus(self : View[Msg]) -> Bool {
  self.adapter.focusable_snapshot
}

///|
pub fn[Msg] View::traps_focus(self : View[Msg]) -> Bool {
  self.adapter.focus_trap_snapshot
}

///|
pub fn[Msg] View::semantics_action_kinds(
  self : View[Msg],
) -> Array[SemanticsActionKind] {
  self.adapter.semantics_action_kinds()
}

///|
pub fn[Msg] View::dispatch_semantics_action(
  self : View[Msg],
  context : ViewSemanticsActionContext,
  action : SemanticsAction,
) -> ViewSemanticsActionResult[Msg] {
  self.adapter.dispatch_semantics_action(context, action)
}

///|
pub fn[Msg] View::flex_weight(self : View[Msg]) -> Double {
  self.adapter.node.flex_weight()
}
