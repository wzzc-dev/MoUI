///|
/// Keyboard dispatch policy for a node.
///
/// `TopMostDismissal` marks an overlay host: it owns top-most-first dismissal
/// (Escape/Back) and receives keyboard events before its subtree, as
/// registered in the runtime layer stack. `ShortcutScope` marks a keyboard
/// shortcut wrapper whose own shortcut handling runs before children.
pub(all) enum KeyboardPolicy {
  Passthrough
  TopMostDismissal
  ShortcutScope
}

///|
/// Context for the post-layout overlay placement pass. Anchored overlay hosts
/// resolve their popup frames here — after base layout and anchor-registry
/// collection — instead of during layout, so anchoring never re-enters the
/// layout fixpoint nor keys layout caches.
pub(all) struct OverlayPlacementContext {
  viewport : Rect
  /// The host node's own placed frame. Base-sized hosts (control popups) use
  /// it as the default anchor for their popups.
  host_frame : Rect
  child_sizes : Array[Size]
  anchor_frames : Array[(String, Rect)]
  /// The host node's transient control state (e.g. `expanded` decides whether
  /// a control's popup participates in placement at all).
  state : ViewStateContext
  /// Reading direction of the placed tree, taken from the root environment.
  /// Overlays escape the base layout pass, so this is the only way a host can
  /// mirror its popup against the UI it is anchored to.
  layout_direction : LayoutDirection
}

///|
/// Message-independent behavior for a low-level custom view node.
///
/// One trait on purpose: only `identity` and `layout` are compiler-required,
/// the other 14 methods carry inert defaults, so a node opts into the work it
/// actually performs instead of stubbing the rest. `declaration()` is the third
/// contract in practice — enforced by invariant P17, not by the compiler.
///
/// The trait is open so downstream packages can define renderer-neutral
/// controls. Typed children and messages are attached with `View::from_node`.
/// `identity` controls element reuse: equal identities preserve transient
/// runtime control state, while a changed kind or key remounts the element.
/// `declaration` classifies immutable declaration data independently for
/// layout, paint, semantics, and platform work. Its conservative default marks
/// every channel uncacheable; performance-sensitive nodes opt into exact or
/// constant channels explicitly. Application state belongs in the TEA model
/// and transient interaction state belongs in runtime-owned element state
/// exposed through the typed adapters.
pub(open) trait ViewNode {
  fn identity(Self) -> ViewIdentity
  fn declaration(Self) -> ViewDeclaration = _
  fn child_constraints(Self, Constraints) -> Constraints = _
  fn child_environment(Self, Environment) -> Environment = _
  fn child_style(Self, ViewStyle) -> ViewStyle = _
  fn layout(Self, ViewLayoutContext) -> ViewLayoutResult
  /// Absolute frames for overlay-positioned children, indexed by child
  /// position. Layout positions these children provisionally (correct sizes,
  /// placeholder origins); the runtime re-places them at the returned frames
  /// after base layout. Returning `None` (the default) marks the node as
  /// having no overlay-positioned children.
  fn place_overlays(Self, OverlayPlacementContext) -> Array[(Int32, Rect)]? = _
  fn paint(Self, ViewPaintContext) -> ViewPaintPlan = _
  fn platform_views(Self, ViewPlatformContext) -> Array[PlatformViewPlacement] = _
  fn text_input_state(Self, ViewPaintContext) -> TextInputState? = _
  fn semantics(Self) -> ViewSemanticsInfo = _
  /// Drag-and-drop role this node declares for the runtime recognizer.
  /// `DragDeclaration::none()` (the default) means the element is neither a
  /// drag source nor a drop target. The node captures no pointer events for
  /// this: the runtime owns the recognizer and dispatches phases back through
  /// `View::dispatch_drag`.
  fn drag_declaration(Self) -> DragDeclaration = _
  fn focusable(Self) -> Bool = _
  fn focus_trap(Self) -> Bool = _
  fn keyboard_policy(Self) -> KeyboardPolicy = _
  fn flex_weight(Self) -> Double = _
  /// Pointer shape this node declares for its own frame. `Inherit` (the
  /// default) defers to the nearest ancestor that declares one; the runtime
  /// resolves the chain under the pointer, so a node may return a different
  /// value on any rebuild without invalidating anything.
  fn pointer_cursor(Self) -> CursorStyle = _
}

// Design note: one fat trait is deliberate. Only `identity` and `layout` are
// compiler-required; the other 14 methods default to inert values, so a node
// overrides the channels it participates in. `declaration` is a third contract
// in practice (57 of the 63 node types hand-build its cache keys anyway), policed
// by invariant P17 rather than the compiler — so the defaults are not what makes
// authoring cheap, and removing them would buy nothing.
//
// Decomposing into LayoutNode/PaintNode/SemanticsNode/FocusNode is blocked by
// three separate MoonBit limits, not by blanket impls alone (verified with moon
// 0.1.20261016):
// - `impl[T : Bound] Agg for T` is rejected — E4053 requires the impl target to
//   be a type constructor, so the aggregate cannot be derived from sub-traits;
// - `trait Agg : LayoutNode` inherits one parent only, and each level still
//   needs its own impl — more boilerplate than the current single impl;
// - a `&ViewNode` trait object upcasts but cannot be narrowed back to a
//   capability trait (E4018), so "what can this node do" must stay encoded as
//   data (ViewDeclaration channels, Option-returning hooks above).
// Tracked as debt: docs/plans/debt/viewnode-trait-decomposition.md.

///|
impl ViewNode with fn declaration(_self) {
  ViewDeclaration::uncacheable()
}

///|
impl ViewNode with fn child_constraints(_self, constraints) {
  constraints.loosen()
}

///|
impl ViewNode with fn child_environment(_self, environment) {
  environment
}

///|
impl ViewNode with fn child_style(_self, style) {
  style
}

///|
impl ViewNode with fn place_overlays(_self, _context) {
  None
}

///|
impl ViewNode with fn paint(_self, _context) {
  ViewPaintPlan::empty()
}

///|
impl ViewNode with fn platform_views(_self, _context) {
  []
}

///|
impl ViewNode with fn text_input_state(_self, _context) {
  None
}

///|
impl ViewNode with fn semantics(_self) {
  ViewSemanticsInfo::new()
}

///|
impl ViewNode with fn drag_declaration(_self) {
  DragDeclaration::none()
}

///|
impl ViewNode with fn focusable(_self) {
  false
}

///|
impl ViewNode with fn focus_trap(_self) {
  false
}

///|
impl ViewNode with fn keyboard_policy(_self) {
  Passthrough
}

///|
impl ViewNode with fn flex_weight(_self) {
  0.0
}

///|
impl ViewNode with fn pointer_cursor(_self) {
  Inherit
}

///|
priv struct EmptyViewNode {}

///|
impl ViewNode for EmptyViewNode with fn identity(_self) {
  ViewIdentity::new(kind="Empty")
}

///|
impl ViewNode for EmptyViewNode with fn declaration(_self) {
  ViewDeclaration::constant()
}

///|
impl ViewNode for EmptyViewNode with fn layout(_self, context) {
  ViewLayoutResult::new(
    size=context.constraints.constrain(Size::new(width=0.0, height=0.0)),
  )
}

///|
fn[Msg] empty_view() -> View[Msg] {
  View::from_node(EmptyViewNode::{ })
}

///|
priv struct ViewAdapter[Msg] {
  node : &ViewNode
  identity_snapshot : ViewIdentity
  declaration_snapshot : ViewDeclaration
  semantics_snapshot : ViewSemanticsInfo
  drag_declaration_snapshot : DragDeclaration
  focusable_snapshot : Bool
  focus_trap_snapshot : Bool
  semantics_action_handlers : Array[ViewSemanticsActionHandler[Msg]]
  children_snapshot : Array[View[Msg]]
  event_fn : (ViewEventContext) -> ViewEventResult[Msg]
  capture_event_fn : (ViewEventContext) -> ViewEventResult[Msg]
  drag_fn : (ViewDragContext) -> ViewDragResult[Msg]
  text_command_fn : (ViewEventContext, CommandIntent, String?) -> ViewTextCommandResult[
    Msg,
  ]
  /// Runtime overlay-transition policy for this view's overlay-positioned
  /// children. `None` keeps the framework default fade; `Some(spec)` supplies
  /// an explicit transition, including a zero-duration spec for no motion.
  overlay_child_transitions_fn : (Int32) -> TransitionSpec?
}

///|
fn[Msg] ViewAdapter::new(
  node~ : &ViewNode,
  identity~ : ViewIdentity,
  declaration~ : ViewDeclaration,
  semantics~ : ViewSemanticsInfo,
  drag_declaration~ : DragDeclaration,
  focusable~ : Bool,
  focus_trap~ : Bool,
  semantics_action_handlers~ : Array[ViewSemanticsActionHandler[Msg]],
  children~ : Array[View[Msg]],
  event~ : (ViewEventContext) -> ViewEventResult[Msg],
  capture_event~ : (ViewEventContext) -> ViewEventResult[Msg],
  drag~ : (ViewDragContext) -> ViewDragResult[Msg],
  text_command~ : (ViewEventContext, CommandIntent, String?) -> ViewTextCommandResult[
    Msg,
  ],
  overlay_child_transitions~ : (Int32) -> TransitionSpec? = _child_index => None,
) -> ViewAdapter[Msg] {
  {
    node,
    identity_snapshot: identity,
    declaration_snapshot: declaration,
    semantics_snapshot: semantics,
    drag_declaration_snapshot: drag_declaration,
    focusable_snapshot: focusable,
    focus_trap_snapshot: focus_trap,
    semantics_action_handlers: semantics_action_handlers.copy(),
    // Defensive snapshot: `from_node`'s producer closures are app code that
    // may hand over a retained, mutable array (pinned by
    // `view_node_test.mbt`'s producer-owned-children contract), so the
    // adapter must own its copy.
    children_snapshot: children.copy(),
    event_fn: event,
    capture_event_fn: capture_event,
    drag_fn: drag,
    text_command_fn: text_command,
    overlay_child_transitions_fn: overlay_child_transitions,
  }
}

///|
fn[Msg] ViewAdapter::children(self : ViewAdapter[Msg]) -> Array[View[Msg]] {
  self.children_snapshot.copy()
}

///|
fn[Msg] ViewAdapter::overlay_child_transition(
  self : ViewAdapter[Msg],
  child_index : Int32,
) -> TransitionSpec? {
  (self.overlay_child_transitions_fn)(child_index)
}

///|
fn[Msg] ViewAdapter::with_overlay_child_transitions(
  self : ViewAdapter[Msg],
  transitions : (Int32) -> TransitionSpec?,
) -> ViewAdapter[Msg] {
  ViewAdapter::new(
    node=self.node,
    identity=self.identity_snapshot,
    declaration=self.declaration_snapshot,
    semantics=self.semantics_snapshot,
    drag_declaration=self.drag_declaration_snapshot,
    focusable=self.focusable_snapshot,
    focus_trap=self.focus_trap_snapshot,
    semantics_action_handlers=self.semantics_action_handlers,
    children=self.children_snapshot,
    event=self.event_fn,
    capture_event=self.capture_event_fn,
    drag=self.drag_fn,
    text_command=self.text_command_fn,
    overlay_child_transitions=transitions,
  )
}

///|
fn[Msg] ViewAdapter::event(
  self : ViewAdapter[Msg],
  context : ViewEventContext,
) -> ViewEventResult[Msg] {
  (self.event_fn)(context)
}

///|
fn[Msg] ViewAdapter::capture_event(
  self : ViewAdapter[Msg],
  context : ViewEventContext,
) -> ViewEventResult[Msg] {
  (self.capture_event_fn)(context)
}

///|
fn[Msg] ViewAdapter::drag_declaration(
  self : ViewAdapter[Msg],
) -> DragDeclaration {
  self.drag_declaration_snapshot
}

///|
fn[Msg] ViewAdapter::drag(
  self : ViewAdapter[Msg],
  context : ViewDragContext,
) -> ViewDragResult[Msg] {
  (self.drag_fn)(context)
}

///|
fn[Msg] ViewAdapter::text_command_result(
  self : ViewAdapter[Msg],
  context : ViewEventContext,
  intent : CommandIntent,
  paste_text~ : String? = None,
) -> ViewTextCommandResult[Msg] {
  (self.text_command_fn)(context, intent, paste_text)
}

///|
fn[Msg, NextMsg] ViewAdapter::map(
  self : ViewAdapter[Msg],
  map : (Msg) -> NextMsg,
) -> ViewAdapter[NextMsg] {
  ViewAdapter::new(
    node=self.node,
    identity=self.identity_snapshot,
    declaration=self.declaration_snapshot,
    semantics=self.semantics_snapshot,
    drag_declaration=self.drag_declaration_snapshot,
    focusable=self.focusable_snapshot,
    focus_trap=self.focus_trap_snapshot,
    semantics_action_handlers=self.semantics_action_handlers.map(handler => {
      handler.map(map)
    }),
    children=self.children_snapshot.map(child => child.map(map)),
    event=context => {
      let result = self.event(context)
      {
        changed: result.changed,
        activated: result.activated,
        focused: result.focused,
        captured: result.captured,
        handled: result.handled,
        stop_propagation: result.stop_propagation,
        prevent_default: result.prevent_default,
        state: result.state,
        text_control: result.text_control,
        dirty: result.dirty,
        messages: result.messages.map(message => map(message)),
      }
    },
    capture_event=context => {
      let result = self.capture_event(context)
      {
        changed: result.changed,
        activated: result.activated,
        focused: result.focused,
        captured: result.captured,
        handled: result.handled,
        stop_propagation: result.stop_propagation,
        prevent_default: result.prevent_default,
        state: result.state,
        text_control: result.text_control,
        dirty: result.dirty,
        messages: result.messages.map(message => map(message)),
      }
    },
    drag=context => {
      let result = self.drag(context)
      {
        changed: result.changed,
        messages: result.messages.map(message => map(message)),
      }
    },
    overlay_child_transitions=self.overlay_child_transitions_fn,
    text_command=(context, intent, paste_text) => {
      let result = self.text_command_result(context, intent, paste_text~)
      {
        result: result.result,
        text_control: result.text_control,
        messages: result.messages.map(message => map(message)),
      }
    },
  )
}

///|
fn[Msg] ViewAdapter::semantics_action_kinds(
  self : ViewAdapter[Msg],
) -> Array[SemanticsActionKind] {
  let kinds : Array[SemanticsActionKind] = []
  if self.focusable_snapshot {
    kinds.push(Focus)
  }
  for handler in self.semantics_action_handlers {
    if !kinds.contains(handler.kind()) {
      kinds.push(handler.kind())
    }
  }
  kinds
}

///|
fn[Msg] ViewAdapter::dispatch_semantics_action(
  self : ViewAdapter[Msg],
  context : ViewSemanticsActionContext,
  action : SemanticsAction,
) -> ViewSemanticsActionResult[Msg] {
  let kind = action.kind()
  for handler in self.semantics_action_handlers {
    if handler.kind() == kind {
      return handler.dispatch(context, action)
    }
  }
  ViewSemanticsActionResult::rejected()
}
