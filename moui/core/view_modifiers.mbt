///|
pub fn[Msg, NextMsg] View::map(
  self : View[Msg],
  map : (Msg) -> NextMsg,
) -> View[NextMsg] {
  { adapter: self.adapter.map(map), }
}

///|
pub fn[Msg] View::key(self : View[Msg], value : String) -> View[Msg] {
  self.apply_modifier(KeyModifier::{ key: Key::new(value), }.to_any_modifier())
}

///|
pub fn[Msg] View::font(self : View[Msg], font : FontSpec) -> View[Msg] {
  self.apply_modifier(FontModifier::{ font, }.to_any_modifier())
}

///|
pub fn[Msg] View::foreground(self : View[Msg], color : Color) -> View[Msg] {
  self.apply_modifier(ForegroundModifier::{ color, }.to_any_modifier())
}

///|
pub fn[Msg] View::title(self : View[Msg]) -> View[Msg] {
  let theme = Theme::neutral()
  self.font(theme.typography.title)
}

///|
pub fn[Msg] View::caption(self : View[Msg]) -> View[Msg] {
  let theme = Theme::neutral()
  self.font(theme.typography.caption)
}

///|
pub fn[Msg] View::mono(self : View[Msg]) -> View[Msg] {
  let theme = Theme::neutral()
  self.font({ ..theme.typography.body, families: FontFamilyStack::monospace(), })
}

///|
pub fn[Msg] View::background(self : View[Msg], color : Color) -> View[Msg] {
  self.background_brush(Brush::solid(color))
}

///|
pub fn[Msg] View::background_brush(
  self : View[Msg],
  brush : Brush,
) -> View[Msg] {
  self.apply_modifier(BackgroundModifier::{ brush, }.to_any_modifier())
}

///|
pub fn[Msg] View::corner_radius(self : View[Msg], radius : Double) -> View[Msg] {
  self.apply_modifier(CornerRadiusModifier::{ radius, }.to_any_modifier())
}

///|
pub fn[Msg] View::opacity(self : View[Msg], opacity : Double) -> View[Msg] {
  self.apply_modifier(OpacityModifier::{ opacity, }.to_any_modifier())
}

///|
/// Adds an elevation shadow. `radius` shapes the shadow so a rounded panel
/// (dialog, toast, menu) does not cast a square-cornered shadow; omitted, the
/// paint pass falls back to the ambient `corner_radius` style.
pub fn[Msg] View::shadow(
  self : View[Msg],
  style : ShadowStyle,
  radius? : Double,
) -> View[Msg] {
  self.apply_modifier(ShadowModifier::{ style, radius, }.to_any_modifier())
}

///|
/// Strokes this node's own frame. `radius` shapes the stroke so a border on a
/// rounded surface (dialog, toast, pill) follows that surface's corners;
/// omitted, the paint pass falls back to the ambient `corner_radius` style,
/// which only a `.corner_radius()` on the same node sets.
pub fn[Msg] View::border(
  self : View[Msg],
  style : BorderStyle,
  radius? : Double,
) -> View[Msg] {
  self.apply_modifier(BorderModifier::{ style, radius, }.to_any_modifier())
}

///|
pub fn[Msg] View::offset(
  self : View[Msg],
  dx~ : Double = 0.0,
  dy~ : Double = 0.0,
) -> View[Msg] {
  self.apply_modifier(OffsetModifier::{ dx, dy, }.to_any_modifier())
}

///|
pub fn[Msg] View::clip(self : View[Msg]) -> View[Msg] {
  self.apply_modifier(ClipModifier::{ }.to_any_modifier())
}

///|
pub fn[Msg] View::scale(
  self : View[Msg],
  sx~ : Double = 1.0,
  sy~ : Double = 1.0,
) -> View[Msg] {
  self.apply_modifier(ScaleModifier::{ sx, sy, }.to_any_modifier())
}

///|
/// Animate a paint-time translation from a `ViewStateSlot`-owned spring. The
/// first target starts from the slot's initial value (`0, 0`); later target
/// changes keep the current velocity, so reversing mid-flight hands the
/// momentum to the new destination instead of restarting. `reduced_motion`
/// snaps to the target and never marks the paint plan animating.
pub fn[Msg] View::spring_offset(
  self : View[Msg],
  dx~ : Double = 0.0,
  dy~ : Double = 0.0,
  spec~ : SpringSpec = SpringSpec::snappy(),
  key? : String,
  reduced_motion~ : Bool = false,
) -> View[Msg] {
  self.apply_modifier(
    SpringModifier::{
      property: Offset,
      target_x: dx,
      target_y: dy,
      spec,
      key: key.unwrap_or("default"),
      reduced_motion,
    }.to_any_modifier(),
  )
}

///|
/// Animate a child subtree's opacity with a slot-owned spring. The sampled
/// value is clamped to `0..1` for paint; the unclamped spring state still
/// carries its velocity across target changes.
pub fn[Msg] View::spring_opacity(
  self : View[Msg],
  target~ : Double,
  spec~ : SpringSpec = SpringSpec::snappy(),
  key? : String,
  reduced_motion~ : Bool = false,
) -> View[Msg] {
  self.apply_modifier(
    SpringModifier::{
      property: Opacity,
      target_x: target,
      target_y: 0.0,
      spec,
      key: key.unwrap_or("default"),
      reduced_motion,
    }.to_any_modifier(),
  )
}

///|
/// Animate a child subtree's scale with one spring per axis. Underdamped
/// specs may overshoot the target (the visible bounce) before settling.
pub fn[Msg] View::spring_scale(
  self : View[Msg],
  sx~ : Double = 1.0,
  sy~ : Double = 1.0,
  spec~ : SpringSpec = SpringSpec::snappy(),
  key? : String,
  reduced_motion~ : Bool = false,
) -> View[Msg] {
  self.apply_modifier(
    SpringModifier::{
      property: Scale,
      target_x: sx,
      target_y: sy,
      spec,
      key: key.unwrap_or("default"),
      reduced_motion,
    }.to_any_modifier(),
  )
}

///|
/// Apply a transition. `progress` is the normalized 0..1 position for
/// progress-driven callers; pass `elapsed_ms` instead to let a spring (or the
/// fixed duration) drive the sample. When both are provided, `elapsed_ms`
/// wins.
pub fn[Msg] View::transition(
  self : View[Msg],
  spec~ : TransitionSpec = TransitionSpec::new(),
  progress~ : Double = 1.0,
  elapsed_ms? : Double,
  reduced_motion~ : Bool = false,
) -> View[Msg] {
  let sample = match elapsed_ms {
    Some(elapsed) => spec.sample_elapsed(elapsed, reduced_motion~)
    None => spec.sample(progress, reduced_motion~)
  }
  self.apply_transition_style(sample.style)
}

///|
/// Keep content mounted while a presence transition is running. `progress`
/// is the normalized 0..1 position; `elapsed_ms` opts into duration/spring
/// sampling and wins when both are provided.
pub fn[Msg] View::presence(
  self : View[Msg],
  present~ : Bool,
  spec~ : TransitionSpec = TransitionSpec::fade(),
  progress~ : Double = 1.0,
  elapsed_ms? : Double,
  reduced_motion~ : Bool = false,
) -> View[Msg] {
  let sample = match elapsed_ms {
    Some(elapsed) => spec.presence_elapsed(present~, elapsed, reduced_motion~)
    None => spec.presence(present~, progress~, reduced_motion~)
  }
  if sample.present {
    self.apply_transition_style(sample.style)
  } else {
    empty_view()
  }
}

///|
fn[Msg] View::apply_transition_style(
  self : View[Msg],
  style : TransitionStyle,
) -> View[Msg] {
  let mut view = self
  view = view.opacity(style.opacity)
  if style.offset.x != 0.0 || style.offset.y != 0.0 {
    view = view.offset(dx=style.offset.x, dy=style.offset.y)
  }
  if style.scale.x != 1.0 || style.scale.y != 1.0 {
    view = view.scale(sx=style.scale.x, sy=style.scale.y)
  }
  match style.foreground {
    Some(color) => view.foreground(color)
    None => view
  }
}

///|
pub fn[Msg] View::disabled(
  self : View[Msg],
  disabled~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(DisabledModifier::{ disabled, }.to_any_modifier())
}

///|
pub fn[Msg] View::accessibility_label(
  self : View[Msg],
  label : String,
) -> View[Msg] {
  self.apply_modifier(AccessibilityLabelModifier::{ label, }.to_any_modifier())
}

///|
/// Declares the application-owned address of this effective semantic boundary.
///
/// The value is validated by `SemanticId::new`, so an invalid literal aborts
/// the process at the first view construction.
pub fn[Msg] View::semantic_id(
  self : View[Msg],
  semantic_id : String,
) -> View[Msg] {
  self.apply_modifier(
    SemanticIdModifier::{ semantic_id: SemanticId::new(semantic_id), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_composition(
  self : View[Msg],
  composition : SemanticsComposition,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsCompositionModifier::{ composition, }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_boundary(self : View[Msg]) -> View[Msg] {
  self.semantics_composition(Boundary)
}

///|
pub fn[Msg] View::merge_descendant_semantics(self : View[Msg]) -> View[Msg] {
  self.semantics_composition(MergeDescendants)
}

///|
pub fn[Msg] View::hide_semantics(self : View[Msg]) -> View[Msg] {
  self.semantics_composition(Hidden)
}

///|
pub fn[Msg] View::semantics_role(
  self : View[Msg],
  role : SemanticsRole,
) -> View[Msg] {
  self.apply_modifier(SemanticsRoleModifier::{ role, }.to_any_modifier())
}

///|
pub fn[Msg] View::semantics_level(self : View[Msg], level : Int32) -> View[Msg] {
  self.apply_modifier(SemanticsLevelModifier::{ level, }.to_any_modifier())
}

///|
pub fn[Msg] View::semantics_url(self : View[Msg], url : String) -> View[Msg] {
  self.apply_modifier(SemanticsUrlModifier::{ url, }.to_any_modifier())
}

///|
pub fn[Msg] View::semantics_selected(
  self : View[Msg],
  selected~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsSelectedModifier::{ selected, }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_pressed(
  self : View[Msg],
  pressed~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(SemanticsPressedModifier::{ pressed, }.to_any_modifier())
}

///|
pub fn[Msg] View::semantics_checked(
  self : View[Msg],
  checked~ : SemanticsCheckedState = Checked,
) -> View[Msg] {
  self.apply_modifier(SemanticsCheckedModifier::{ checked, }.to_any_modifier())
}

///|
pub fn[Msg] View::semantics_expanded(
  self : View[Msg],
  expanded~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsExpandedModifier::{ expanded, }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_invalid(
  self : View[Msg],
  invalid~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(SemanticsInvalidModifier::{ invalid, }.to_any_modifier())
}

///|
pub fn[Msg] View::semantics_required(
  self : View[Msg],
  required~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsRequiredModifier::{ required, }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_description(
  self : View[Msg],
  description : String,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsDescriptionModifier::{ description, }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_state(
  self : View[Msg],
  read_only? : Bool,
  busy? : Bool,
  multiline? : Bool,
  password? : Bool,
  modal? : Bool,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsMetadataModifier::{
      info: ViewSemanticsInfo::new(
        read_only?,
        busy?,
        multiline?,
        password?,
        modal?,
      ),
    }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_numeric(
  self : View[Msg],
  numeric : SemanticsNumericValue,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsMetadataModifier::{ info: ViewSemanticsInfo::new(numeric~), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_text_metadata(
  self : View[Msg],
  text : SemanticsTextValue,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsMetadataModifier::{ info: ViewSemanticsInfo::new(text~), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_collection(
  self : View[Msg],
  collection : SemanticsCollectionInfo,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsMetadataModifier::{ info: ViewSemanticsInfo::new(collection~), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_relations(
  self : View[Msg],
  relations : SemanticsRelationsDeclaration,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsMetadataModifier::{ info: ViewSemanticsInfo::new(relations~), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::semantics_live(
  self : View[Msg],
  live : SemanticsLive,
  live_atomic~ : Bool = false,
) -> View[Msg] {
  self.apply_modifier(
    SemanticsMetadataModifier::{
      info: ViewSemanticsInfo::new(live~, live_atomic~),
    }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::focusable(
  self : View[Msg],
  focusable~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(FocusableModifier::{ focusable, }.to_any_modifier())
}

///|
pub fn[Msg] View::focus_trap(
  self : View[Msg],
  enabled~ : Bool = true,
) -> View[Msg] {
  self.apply_modifier(FocusTrapModifier::{ trap: enabled, }.to_any_modifier())
}

///|
pub fn[Msg] View::on_tap(self : View[Msg], message : Msg) -> View[Msg] {
  self.apply_modifier(OnTapModifier::{ message, }.to_any_modifier())
}

///|
pub fn[Msg] View::on_secondary_tap(
  self : View[Msg],
  message : Msg,
) -> View[Msg] {
  self.apply_modifier(OnSecondaryTapModifier::{ message, }.to_any_modifier())
}

///|
pub fn[Msg] View::on_long_press(self : View[Msg], message : Msg) -> View[Msg] {
  self.apply_modifier(OnLongPressModifier::{ message, }.to_any_modifier())
}

///|
pub fn[Msg] View::on_double_tap(self : View[Msg], message : Msg) -> View[Msg] {
  self.apply_modifier(OnDoubleTapModifier::{ message, }.to_any_modifier())
}

///|
pub fn[Msg] View::on_drag(
  self : View[Msg],
  handler : (DragGestureEvent) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnDragModifier::{ handler, }.to_any_modifier())
}

///|
/// Observe a two-finger pinch/rotation over this subtree: the recognizer
/// tracks the first two `PointerEvent.id` streams that press inside the view,
/// emits a `Started` sample when the second finger lands, one `Moved` sample
/// per movement of either finger (span ratio + wrapped angle delta since the
/// previous sample), and `Ended` when a tracked finger lifts. Samples claim
/// their pointer stream in the gesture arena, so a child tap wins over an
/// armed-but-unmoved pinch.
pub fn[Msg] View::on_pinch(
  self : View[Msg],
  handler : (PinchGestureEvent) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnPinchModifier::{ handler, }.to_any_modifier())
}

///|
/// Observe OS-recognized gestures — trackpad pinch, rotation, pan, double
/// tap, and pressure — over this subtree. The runtime targets the content
/// under the last known primary pointer position, so a trackpad pinch zooms
/// what the cursor is over; every sample of the stream is delivered as-is and
/// the app accumulates its own transform state (the host recognizer has
/// already done the multi-finger work).
pub fn[Msg] View::on_gesture(
  self : View[Msg],
  handler : (GestureEvent) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnGestureModifier::{ handler, }.to_any_modifier())
}

///|
pub fn[Msg] View::on_drag_with_frame(
  self : View[Msg],
  handler : (DragGestureEvent, Rect) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnDragWithFrameModifier::{ handler, }.to_any_modifier())
}

///|
/// Tap with hit-test geometry: fires on a plain click (press+release inside
/// the view) and hands the pointer position plus the child frame to the
/// handler. Use for canvas/custom-drawn surfaces that need the tap point;
/// pair with `on_drag_with_frame` for drag support on the same surface.
pub fn[Msg] View::on_tap_with_frame(
  self : View[Msg],
  handler : (Point, Rect) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnTapWithFrameModifier::{ handler, }.to_any_modifier())
}

///|
/// Raw pointer observer: forwards every `PointerEvent` plus the child frame.
///
/// Use this for canvas/custom-drawn surfaces that need continuous hover,
/// exact press/release phases, or wheel deltas. `on_drag_with_frame` only
/// starts after drag slop and `on_tap_with_frame` only fires on a completed
/// tap, so neither can drive a p5-style `mouseX`/`mouseMoved` stream.
pub fn[Msg] View::on_pointer(
  self : View[Msg],
  handler : (PointerEvent, Rect) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnPointerModifier::{ handler, }.to_any_modifier())
}

///|
/// Raw keyboard observer. Makes the element focusable and forwards every
/// `KeyboardEvent` while it is focused. Pair with `on_pointer` when a press
/// should focus the surface.
pub fn[Msg] View::on_key(
  self : View[Msg],
  handler : (KeyboardEvent) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnKeyModifier::{ handler, }.to_any_modifier())
}

///|
/// Combined keyboard + IME observer. Use this instead of stacking `on_key`
/// with a separate text-input observer: the combined modifier is one focusable
/// wrapper, so keyboard and `TextInputEvent` streams reach the same element.
pub fn[Msg] View::on_keyboard_input(
  self : View[Msg],
  key_handler~ : (KeyboardEvent) -> Msg,
  text_input_handler~ : (TextInputEvent) -> Msg,
) -> View[Msg] {
  self.apply_modifier(
    OnKeyboardInputModifier::{ key_handler, text_input_handler, }.to_any_modifier(),
  )
}

///|
/// Generic bubble/target event observer.
///
/// Unlike the typed observers this hands the caller the complete
/// `ViewEventResult`, so it can choose propagation policy:
/// `handled` consumes without repainting, `stop_propagation` prevents
/// ancestors/siblings from receiving the event, and `prevent_default`
/// suppresses the runtime routing default after dispatch. Use `.on_capture()`
/// for the top-down phase before the target.
pub fn[Msg] View::on_event(
  self : View[Msg],
  handler : (ViewEventContext) -> ViewEventResult[Msg],
) -> View[Msg] {
  self.apply_modifier(OnEventModifier::{ handler, }.to_any_modifier())
}

///|
/// Capture-phase event filter. Runs top-down on the hit/focused path before
/// the target and before ordinary bubble handlers. Returning
/// `stop_propagation` keeps the event away from the target and its ancestors;
/// returning `handled` alone records consumption without stopping delivery.
///
/// Observe with `ViewEventResult::observed(msg)` when the capture handler is
/// only filtering; `message(msg)` would claim activation/capture too.
pub fn[Msg] View::on_capture(
  self : View[Msg],
  handler : (ViewEventContext) -> ViewEventResult[Msg],
) -> View[Msg] {
  self.apply_modifier(CaptureEventModifier::{ handler, }.to_any_modifier())
}

///|
/// Secondary (right-button) tap with hit-test geometry: hands the pointer
/// position plus the child frame, so a context-menu host can hit-test *which*
/// item the menu belongs to.
///
/// Why this exists next to `on_secondary_tap`: that one carries a fixed
/// message, which is enough for "open the context menu" but not for "open the
/// context menu **for the block under the cursor**". Canvas surfaces that own
/// their own hit-testing (the blocks canvas) need the point.
pub fn[Msg] View::on_secondary_tap_with_frame(
  self : View[Msg],
  handler : (Point, Rect) -> Msg,
) -> View[Msg] {
  self.apply_modifier(
    OnSecondaryTapWithFrameModifier::{ handler, }.to_any_modifier(),
  )
}

///|
/// Hover observer: calls `handler` with `true` when the pointer enters this
/// view and `false` when it leaves.
///
/// The handler runs only on transitions. The runtime delivers a `Move` for
/// every pointer sample inside the view, so a per-`Move` callback would flood
/// the app's update loop; continuous motion inside the view emits nothing.
///
/// Deliberately transparent, matching `on_secondary_tap`: hover feedback is an
/// observer, not a control. It adds no semantics role, no semantics action, and
/// no focus stop, and it never captures the pointer or alters press state, so
/// wrapping a region does not turn a container into a Button or break clicking
/// and dragging inside it. Pair it with an app-owned `Model` flag to restyle
/// the region.
pub fn[Msg] View::on_hover(
  self : View[Msg],
  handler : (Bool) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnHoverModifier::{ handler, }.to_any_modifier())
}

///|
/// Declare the pointer cursor for the region this view occupies.
///
/// The declaration is resolved by the runtime against the pointer's hit chain:
/// the innermost declaration wins, `Inherit` keeps walking outward to the
/// nearest ancestor that declares a shape, and `Default` forces the arrow
/// without consulting ancestors. Resolution is read-only — a pointer move that
/// crosses a declaration never dirties layout, paint, or semantics — and the
/// host is told only when the resolved shape changes.
///
/// Like `on_hover`, this is transparent: no semantics role, no focus stop, no
/// pointer capture. Declare it on the hit area (an 8px splitter gutter, a link,
/// a canvas) and let the framework reset it when the pointer leaves, the
/// declaring view unmounts, or the window loses focus. While a press is active
/// the style of the pressed element is kept, so a splitter drag that leaves the
/// gutter keeps its resize cursor.
///
/// ```moonbit nocheck
/// @views.container(..).cursor(@core.CursorStyle::Icon(@core.CursorIcon::ColResize))
/// ```
pub fn[Msg] View::cursor(self : View[Msg], style : CursorStyle) -> View[Msg] {
  self.apply_modifier(CursorModifier::{ style, }.to_any_modifier())
}

///|
pub fn[Msg] View::on_file_drop(
  self : View[Msg],
  handler : (Array[String], Point) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnFileDropModifier::{ handler, }.to_any_modifier())
}

///|
pub fn[Msg] View::keyboard_shortcut(
  self : View[Msg],
  shortcut : KeyboardShortcut,
  stop_propagation~ : Bool = false,
) -> View[Msg] {
  self.apply_modifier(
    KeyboardShortcutModifier::{ shortcut, stop_propagation, }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::flexible(
  self : View[Msg],
  weight~ : Double = 1.0,
) -> View[Msg] {
  self.apply_modifier(
    FlexibleModifier::{ weight: max_double(0.0, weight), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::expanded(
  self : View[Msg],
  weight~ : Double = 1.0,
) -> View[Msg] {
  self.flexible(weight~)
}

///|
pub fn[Msg] View::align(
  self : View[Msg],
  alignment~ : Alignment = Alignment::center(),
) -> View[Msg] {
  self.apply_modifier(AlignModifier::{ alignment, }.to_any_modifier())
}

///|
pub fn[Msg] View::aspect_ratio(self : View[Msg], ratio : Double) -> View[Msg] {
  self.apply_modifier(
    AspectRatioModifier::{ ratio: max_double(0.01, ratio), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::repaint_boundary(self : View[Msg]) -> View[Msg] {
  self.apply_modifier(RepaintBoundaryModifier::{ }.to_any_modifier())
}

///|
pub fn[Msg] View::padding(self : View[Msg], value : Double) -> View[Msg] {
  self.apply_modifier(
    PaddingModifier::{ insets: Insets::all(value), }.to_any_modifier(),
  )
}

///|
pub fn[Msg] View::theme(self : View[Msg], theme : Theme) -> View[Msg] {
  self.apply_modifier(ThemeModifier::{ theme, }.to_any_modifier())
}

///|
pub fn[Msg] View::environment(
  self : View[Msg],
  environment : Environment,
) -> View[Msg] {
  self.apply_modifier(EnvironmentModifier::{ environment, }.to_any_modifier())
}

///|
pub fn[Msg] View::frame(
  self : View[Msg],
  width? : Double,
  height? : Double,
  min_width? : Double,
  min_height? : Double,
  max_width? : Double,
  max_height? : Double,
) -> View[Msg] {
  self.apply_modifier(
    FrameModifier::{
      width,
      height,
      min_width,
      min_height,
      max_width,
      max_height,
    }.to_any_modifier(),
  )
}

///|
/// Keyboard context-menu trigger with geometry: fires while the element is
/// focused and the user presses the platform menu key (Shift+F10 or the
/// Menu/ContextMenu key), handing over an anchor point plus the child frame
/// exactly like `on_secondary_tap_with_frame`.
///
/// Pair the two when a context menu must be reachable without a pointer: the
/// same handler and the same anchor arithmetic then serve right-click and
/// keyboard invocation. Like the other observer modifiers it adds no semantics
/// role and no press state; it does make the element focusable, because the
/// key has to land somewhere.
pub fn[Msg] View::on_context_menu_key(
  self : View[Msg],
  handler : (Point, Rect) -> Msg,
) -> View[Msg] {
  self.apply_modifier(OnContextMenuKeyModifier::{ handler, }.to_any_modifier())
}
